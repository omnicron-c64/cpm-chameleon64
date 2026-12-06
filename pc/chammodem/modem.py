"""ChamModem: a Hayes-style modem on the CP/M serial port.

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

  python modem.py                      modem on the Chameleon, takes calls on port 6400
  python modem.py --listen 0           no incoming calls
  python modem.py --config FILE        settings and phonebook (default ~/.chammodem.json)

Dialling (ATDT / ATDP / ATD):
  ATDT bbs.example.com            telnet, port 23
  ATDT bbs.example.com:6400       telnet, another port
  ATDT raw:host:port              plain TCP, no telnet handling
  ATDT ssh:user@host[:port]       SSH (needs paramiko)
  ATDT 5551234 / ATDS name        phonebook entry, by number or name

Commands: A, D, E0/1, H0/1, I, L, M, O, Q0/1, Sn=v, Sn?, V0/1, X0-4, Z, &C0/1, &D0-3,
&F, &V, &W, A/ (repeat). Escape to command mode: guard time, "+++", guard time.
A caller on the listen port makes RING (and RI) every 6 s; ATA or S0 answers.

In command mode the modem also serves files to PCGET and PCPUT in CP/M from one folder
(--folder, or "folder" in the settings; default ~/ChamFiles); see filesvc.py.
"""

import json
import os
import socket
import threading
import time

from bridge import Bridge
from filesvc import FileService
from telnet import Telnet  # noqa: F401  (used through Bridge)

VERSION = "ChamModem 1.1"
CONFIG = os.path.join(os.path.expanduser("~"), ".chammodem.json")
FOLDER = os.path.join(os.path.expanduser("~"), "ChamFiles")

RESULTS = {"OK": 0, "CONNECT": 1, "RING": 2, "NO CARRIER": 3, "ERROR": 4,
           "NO DIALTONE": 6, "BUSY": 7, "NO ANSWER": 8}
SPEED_CODES = {1200: 5, 2400: 10, 4800: 11, 9600: 12, 19200: 14}

DEFAULT_S = {0: 0, 1: 0, 2: 43, 3: 13, 4: 10, 5: 8, 7: 50, 12: 50}
DEFAULT_PROFILE = {"E": 1, "Q": 0, "V": 1, "X": 4, "&C": 1, "&D": 2}

RING_EVERY = 6.0       # seconds between RINGs
RI_TIME = 2.0          # RI is on for this long per ring
MAX_RINGS = 10         # the caller is sent away after this many


class DialError(Exception):
    def __init__(self, result, why):
        super().__init__(why)
        self.result = result


def load_config(path):
    try:
        with open(path) as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


class Modem:
    def __init__(self, link, config=None, config_path=None, log=print):
        self.link = link
        self.log = log
        self.cfg = config if config is not None else {}
        self.config_path = config_path
        self.b = Bridge(link, log=log)
        self.b.hang_on_dtr = False      # the modem follows &D itself
        self.b.dcd_follows = False      # and &C
        self.b.on_serial = self._from_cpm
        self.b.on_event = self._event
        self.b.tap = self._watch_escape
        self.files = FileService(self.cfg.get("folder") or FOLDER, self.b.send_serial,
                                 log=log)
        self.state = "command"          # command, dialing, ringing, online
        self.line = bytearray()
        self.last_cmd = b""
        self.lsock = None
        self.caller = None              # (socket, address) while ringing
        self.rings = 0
        self.t_ring = 0.0
        self.dial_thread = None
        self.dial_result = None
        self.dial_abort = False
        self.dial_token = None
        self.dial_target = None
        self.esc = 0
        self.t_last = 0.0               # time of the last byte from CP/M while online
        self.local_hangup = False
        self.ask_password = None        # callback(user, host) -> password or None
        self.peer = ""                  # who the call is with, for the GUI
        self.reset_profile()

    # ----- settings
    def reset_profile(self):
        saved = self.cfg.get("profile", {})
        self.p = dict(DEFAULT_PROFILE)
        self.p.update({k: v for k, v in saved.items() if k in DEFAULT_PROFILE})
        self.s = dict(DEFAULT_S)
        for k, v in self.cfg.get("sregs", {}).items():
            self.s[int(k)] = int(v)
        self._set_dcd()

    def factory(self):
        self.p = dict(DEFAULT_PROFILE)
        self.s = dict(DEFAULT_S)
        self._set_dcd()

    def save_profile(self):
        self.cfg["profile"] = dict(self.p)
        self.cfg["sregs"] = {str(k): v for k, v in self.s.items()}
        if self.config_path:
            with open(self.config_path, "w") as f:
                json.dump(self.cfg, f, indent=2)

    # ----- incoming calls
    def listen(self, port, addr=""):
        """Take calls on a TCP port (None: no calls; 0: any free port, for tests)."""
        if self.lsock:
            self.lsock.close()
            self.lsock = None
        if port is None:
            return
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind((addr, port))
        s.listen(2)
        s.setblocking(False)
        self.lsock = s
        self.log("taking calls on port %d" % s.getsockname()[1])

    def _accept(self):
        try:
            s, addr = self.lsock.accept()
        except (BlockingIOError, InterruptedError):
            return
        s.setblocking(True)
        if self.state != "command" or self.b.connected:
            self.log("call from %s:%d: busy" % addr)
            try:
                s.sendall(b"BUSY - the Chameleon is on another call\r\n")
            except OSError:
                pass
            s.close()
            return
        self.log("call from %s:%d: ringing" % addr)
        try:
            s.sendall(b"Ringing the Chameleon...\r\n")
        except OSError:
            pass
        s.setblocking(False)
        self.caller = (s, addr)
        self.state = "ringing"
        self.rings = 0
        self.t_ring = 0.0
        self.s[1] = 0

    def _ringing(self, now):
        s, addr = self.caller
        try:                                    # did the caller give up?
            if s.recv(1, socket.MSG_PEEK) == b"":
                self.log("caller hung up")
                self._end_ring()
                return
        except (BlockingIOError, InterruptedError):
            pass
        except OSError:
            self._end_ring()
            return
        if self.t_ring and now - self.t_ring >= RI_TIME and self.link.lines & 2:
            self.link.set_lines(ri=False)
        if now - self.t_ring >= RING_EVERY:
            if self.rings >= MAX_RINGS:
                self.log("no answer")
                try:
                    s.sendall(b"NO ANSWER\r\n")
                except OSError:
                    pass
                self._end_ring()
                return
            self.t_ring = now
            self.rings += 1
            self.s[1] = self.rings
            self.link.set_lines(ri=True)
            self.result("RING")
            if self.s[0] and self.rings >= self.s[0] and self.b.dtr:
                self.answer()

    def _end_ring(self):
        if self.caller:
            self.caller[0].close()
            self.caller = None
        self.link.set_lines(ri=False)
        self.state = "command"
        self.s[1] = 0

    def answer(self):
        if self.state != "ringing":
            self.result("NO CARRIER")
            return
        s, addr = self.caller
        self.caller = None
        self.link.set_lines(ri=False)
        self.s[1] = 0
        self.log("answered %s:%d" % addr)
        self.peer = "call from %s:%d" % addr
        self._online(s, telnet=self.cfg.get("answer_telnet", True), server=True)

    # ----- dialling
    def lookup(self, target):
        """Dial string -> (kind, host, port, entry) where kind is telnet, raw or ssh."""
        book = self.cfg.get("phonebook", {})
        t = target.strip()
        digits = "".join(ch for ch in t if ch.isdigit())
        for name, e in book.items():
            if name.lower() == t.lower() or (digits and digits == "".join(
                    ch for ch in name if ch.isdigit()) and not any(
                    ch.isalpha() for ch in t)):
                kind = e.get("type", "telnet")
                port = int(e.get("port", 22 if kind == "ssh" else 23))
                return kind, e["host"], port, e
        low = t.lower()
        for kind in ("ssh", "raw", "telnet"):
            if low.startswith(kind + ":"):
                rest = t[len(kind) + 1:].lstrip("/")
                break
        else:
            kind, rest = "telnet", t
        entry = {}
        if kind == "ssh" and "@" in rest:
            entry["user"], rest = rest.rsplit("@", 1)
        rest = rest.replace(" ", ":")
        host, _, port = rest.partition(":")
        if not host or (kind == "telnet" and host.replace("-", "").isdigit()):
            raise DialError("NO CARRIER", "%s is not in the phonebook" % t)
        try:
            port = int(port) if port else (22 if kind == "ssh" else 23)
        except ValueError:
            raise DialError("NO CARRIER", "bad port in %s" % t)
        return kind, host, port, entry

    def dial(self, target):
        try:
            kind, host, port, entry = self.lookup(target)
        except DialError as e:
            self.log(str(e))
            self.result(e.result)
            return
        self.dial_target = (kind, host, port)
        self.log("dialling %s %s:%d" % (kind, host, port))
        self.state = "dialing"
        self.dial_abort = False
        self.dial_result = None
        timeout = max(5, self.s[7])
        token = object()
        self.dial_token = token

        def work():
            conn = None
            try:
                if kind == "ssh":
                    import sshconn

                    def ssh(password):
                        return sshconn.connect(
                            host, port, entry.get("user"), password,
                            entry.get("key") and os.path.expanduser(entry["key"]),
                            timeout=timeout,
                            term=entry.get("term", self.cfg.get("term", "adm31")),
                            width=self.cfg.get("columns", 80),
                            height=self.cfg.get("rows", 24), log=self.log)
                    try:
                        conn = ssh(entry.get("password"))
                    except sshconn.AuthError:
                        if not self.ask_password or entry.get("password"):
                            raise
                        pw = self.ask_password(entry.get("user") or "", host)
                        if not pw or self.dial_token is not token:
                            raise
                        conn = ssh(pw)
                else:
                    conn = socket.create_connection((host, port), timeout=timeout)
                r = conn
            except ConnectionRefusedError:
                r = DialError("BUSY", "connection refused")
            except socket.timeout:
                r = DialError("NO ANSWER", "no answer")
            except OSError as e:
                r = DialError("NO CARRIER", str(e))
            if self.dial_token is token:
                self.dial_result = r
            elif conn is not None:          # the dial was abandoned meanwhile
                conn.close()

        self.dial_thread = threading.Thread(target=work, daemon=True)
        self.dial_thread.start()

    def _dialing(self):
        if self.dial_abort:                 # don't wait: the thread cleans up
            self.dial_token = None
            self.dial_thread = None
            self.dial_result = None
            self.state = "command"
            self.log("dial aborted")
            self.result("NO CARRIER")
            return
        if self.dial_thread.is_alive():
            return
        r, self.dial_result = self.dial_result, None
        self.dial_thread = None
        kind = self.dial_target[0]
        if isinstance(r, DialError):
            self.log("dial failed: %s" % r)
            self.state = "command"
            self.result(r.result)
        else:
            self.peer = "%s %s:%d" % self.dial_target
            self._online(r, telnet=kind == "telnet", server=False)

    def _online(self, conn, telnet, server):
        self.result("CONNECT")
        self.b.attach(conn, telnet=telnet, server=server)
        self.state = "online"
        self.esc = 0
        self.t_last = time.monotonic()
        self._set_dcd()

    def hangup(self):
        if self.b.connected:
            self.local_hangup = True
            self.b.hangup("hung up")
            self.local_hangup = False
        if self.state == "dialing":
            self.dial_abort = True
        if self.state == "ringing":
            self._end_ring()
        if self.state != "dialing":
            self.state = "command"
        self.b.online = False
        self._set_dcd()

    # ----- result codes
    def result(self, text):
        if self.p["Q"]:
            return
        if text == "CONNECT" and self.p["X"] > 0:
            baud = self.link.baud
            if self.p["V"]:
                text = "CONNECT %d" % baud
            else:
                self.b.send_serial(b"%d\r" % SPEED_CODES.get(baud, 1))
                return
        if text in ("BUSY", "NO ANSWER") and self.p["X"] < 3:
            text = "NO CARRIER"
        cr, lf = bytes([self.s[3]]), bytes([self.s[4]])
        if self.p["V"]:
            self.b.send_serial(cr + lf + text.encode() + cr + lf)
        else:
            self.b.send_serial(b"%d" % RESULTS.get(text, 4) + cr)

    def _info(self, text):
        cr, lf = bytes([self.s[3]]), bytes([self.s[4]])
        self.b.send_serial(cr + lf + text.encode().replace(b"\n", cr + lf) + cr + lf)

    def _set_dcd(self):
        self.link.set_lines(dcd=bool(not self.p["&C"] or self.b.connected),
                            cts=True, dsr=True)

    # ----- data from CP/M while not online: commands
    def _from_cpm(self, data):
        if self.state == "dialing":
            self.dial_abort = True              # any key aborts a dial
            return
        for ch in data:
            if self.state != "command" and self.state != "ringing":
                return
            if self.files.feed(ch):             # PCGET / PCPUT
                continue
            if ch == self.s[3]:
                if self.p["E"]:
                    self.b.send_serial(bytes([ch]))
                line, self.line = bytes(self.line), bytearray()
                self.command(line)
            elif ch in (self.s[5], 0x7F):
                if self.line:
                    del self.line[-1]
                    if self.p["E"]:
                        self.b.send_serial(b"\b \b")
            elif ch == ord("/") and self.line.upper() == b"A":
                if self.p["E"]:
                    self.b.send_serial(b"/")
                self.line = bytearray()
                self.command(self.last_cmd)
            elif ch >= 32 and len(self.line) < 80:
                self.line.append(ch)
                if self.p["E"]:
                    self.b.send_serial(bytes([ch]))

    def command(self, line):
        u = line.upper()
        i = u.find(b"AT")
        if i < 0:
            return
        self.last_cmd = line[i:]
        text = line[i + 2:].decode("latin-1")
        r = self.execute(text)
        if r:
            self.result(r)

    def execute(self, text):
        """Run the commands after AT. Returns the final result, or None when a
        command (D, A, O) produces its own."""
        pos = 0
        n = len(text)

        def number(default=0):
            nonlocal pos
            j = pos
            while pos < n and text[pos].isdigit():
                pos += 1
            return int(text[j:pos]) if pos > j else default

        while pos < n:
            c = text[pos].upper()
            pos += 1
            if c == " ":
                continue
            if c == "D":
                rest = text[pos:].strip()
                if rest[:1].upper() in ("T", "P"):
                    rest = rest[1:].strip()
                elif rest[:1].upper() == "S":       # ATDS name / ATDS=n
                    rest = rest[1:].lstrip("= ").strip()
                if rest.endswith(";"):
                    rest = rest[:-1]
                if not rest:
                    return "ERROR"
                if self.b.connected:
                    return "ERROR"
                self.dial(rest)
                return None
            if c == "A":
                self.answer()
                return None
            if c == "O":
                number()
                if not self.b.connected:
                    return "NO CARRIER"
                self.b.online = True
                self.state = "online"
                self.esc = 0
                self.t_last = time.monotonic()
                self.result("CONNECT")
                return None
            if c == "H":
                if number() == 0:
                    self.hangup()
                continue
            if c == "Z":
                number()
                self.hangup()
                self.reset_profile()
                continue
            if c in "EQV":
                v = number()
                if v > 1:
                    return "ERROR"
                self.p[c] = v
                continue
            if c == "X":
                v = number()
                if v > 4:
                    return "ERROR"
                self.p["X"] = v
                continue
            if c == "I":
                v = number()
                if v in (0, 3):
                    self._info(VERSION)
                elif v == 4:
                    self._info(self._profile_text())
                continue
            if c == "S":
                reg = number(-1)
                if reg < 0 or reg > 255:
                    return "ERROR"
                if pos < n and text[pos] == "=":
                    pos += 1
                    v = number()
                    if v > 255:
                        return "ERROR"
                    if reg != 1:            # S1 is the ring count, read only
                        self.s[reg] = v
                elif pos < n and text[pos] == "?":
                    pos += 1
                    self._info("%03d" % self.s.get(reg, 0))
                continue
            if c in "LMBNWY":                   # speaker, protocol options: accepted
                number()
                continue
            if c == "&":
                if pos >= n:
                    return "ERROR"
                k = text[pos].upper()
                pos += 1
                v = number()
                if k == "C" and v <= 1:
                    self.p["&C"] = v
                    self._set_dcd()
                elif k == "D" and v <= 3:
                    self.p["&D"] = v
                elif k == "F":
                    self.factory()
                elif k == "V":
                    self._info(self._profile_text())
                elif k == "W":
                    self.save_profile()
                elif k not in "KSQRYGJLMPTZ":   # other common & settings: accepted
                    return "ERROR"
                continue
            if c in "\\%":
                if pos < n:
                    pos += 1
                    number()
                continue
            return "ERROR"
        return "OK"

    def _profile_text(self):
        p = self.p
        s = " ".join("S%02d:%03d" % (k, v) for k, v in sorted(self.s.items()))
        port = self.lsock.getsockname()[1] if self.lsock else 0
        return ("E%d Q%d V%d X%d &C%d &D%d\n%s\nlisten port %d, serial %d baud"
                % (p["E"], p["Q"], p["V"], p["X"], p["&C"], p["&D"], s, port,
                   self.link.baud))

    # ----- events
    def _event(self, ev, value):
        if ev == "hangup":
            if not self.local_hangup:           # the remote end or a network error
                self.state = "command"
                self.b.online = False
                self._set_dcd()
                self.result("NO CARRIER")
        elif ev == "dtr" and not value:
            d = self.p["&D"]
            if d == 0:
                return
            if self.state == "dialing":
                self.dial_abort = True
            if d == 1:
                if self.state == "online":
                    self.state = "command"
                    self.b.online = False
                    self.result("OK")
            elif self.b.connected or self.state == "online":
                self.hangup()
                self.result("NO CARRIER")
            if d == 3:
                self.reset_profile()
        elif ev == "reset":
            self.log("CP/M was reset")

    def _watch_escape(self, data):
        now = time.monotonic()
        guard = self.s[12] / 50.0
        esc = self.s[2]
        for ch in data:
            if esc < 128 and ch == esc and self.esc < 3 and (
                    self.esc > 0 or now - self.t_last >= guard):
                self.esc += 1
            else:
                self.esc = 0
            self.t_last = now

    # ----- one step; True if anything moved
    def step(self):
        now = time.monotonic()
        if self.lsock:
            self._accept()
        if self.state == "ringing":
            self._ringing(now)
        elif self.state == "dialing":
            self._dialing()
        elif self.state == "online" and self.esc == 3 \
                and now - self.t_last >= self.s[12] / 50.0:
            self.esc = 0
            self.state = "command"
            self.b.online = False
            self.log("escape to command mode")
            self.result("OK")
        return self.b.step()

    def close(self):
        self.hangup()
        self.files.close()
        if self.lsock:
            self.lsock.close()
            self.lsock = None


def run(args):
    from chamusb import Chameleon
    from serlink import SerialLink
    path = args.config or CONFIG
    cfg = load_config(path)
    out = lambda m: print(time.strftime("%H:%M:%S ") + m, flush=True)
    with Chameleon() as c:
        link = SerialLink(c)
        m = Modem(link, cfg, path, log=out)
        if getattr(args, "folder", None):
            m.files.folder = os.path.abspath(args.folder)
        port = args.listen if args.listen is not None else cfg.get("listen", 6400)
        m.listen(port or None, args.bind if args.bind is not None else cfg.get("bind", ""))
        out("%s ready (serial %d baud)" % (VERSION, link.baud))
        out("PCGET / PCPUT folder: %s" % m.files.folder)
        try:
            while True:
                if not m.step():
                    time.sleep(0.003)
        except KeyboardInterrupt:
            pass
        finally:
            m.close()


if __name__ == "__main__":
    import argparse
    from chamusb import ChameleonError
    p = argparse.ArgumentParser(description="Hayes modem on the CP/M serial port")
    p.add_argument("--listen", type=int, metavar="PORT",
                   help="take calls on this TCP port (0: none; default 6400)")
    p.add_argument("--bind", metavar="ADDR", help="listen address (default all)")
    p.add_argument("--config", metavar="FILE", help="settings file (~/.chammodem.json)")
    p.add_argument("--folder", metavar="DIR", help="PCGET / PCPUT folder (~/ChamFiles)")
    try:
        run(p.parse_args())
    except ChameleonError as e:
        raise SystemExit(str(e))
