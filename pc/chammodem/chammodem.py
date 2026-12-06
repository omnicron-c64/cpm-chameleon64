"""ChamModem: the PC end of the Chameleon CP/M core's serial port, with a window.

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

  python chammodem.py               window: modem, terminal monitor, phonebook,
                                    settings, USB debug panel, log
  python chammodem.py --nogui       the modem alone in a console (as modem.py)
  python chammodem.py --demo        window without a Chameleon: the terminal pane
                                    plays the CP/M side
  --config FILE                     settings and phonebook (default ~/.chammodem.json)

While ChamModem runs it owns the Chameleon's USB link. "Release USB" lets go of it so
chacocmd (or flashing) can use it; "Attach" takes it back.
"""

import io
import json
import os
import queue
import sys
import threading
import time

import modem as modem_mod
from modem import Modem, VERSION, CONFIG, load_config
from chamusb import Chameleon, ChameleonError, hexdump
from serlink import SerialLink, BASE, BAUD, DCD, RI, CTS, DSR, DTR, RTS

LINE_NAMES = (("DCD", "lines", DCD), ("RI", "lines", RI), ("CTS", "lines", CTS),
              ("DSR", "lines", DSR), ("DTR", "out", DTR), ("RTS", "out", RTS))


class MonitorLink:
    """Passes everything to the real link and shows the data in the monitor."""

    def __init__(self, link, sink):
        self.link = link
        self.sink = sink

    def __getattr__(self, name):
        return getattr(self.link, name)

    def poll(self):
        data, events = self.link.poll()
        if data:
            self.sink("from", data)
        return data, events

    def write(self, data):
        n = self.link.write(data)
        if n:
            self.sink("to", bytes(data[:n]))
        return n


class DemoLink:
    """No Chameleon: what is typed in the terminal pane is what CP/M sends."""

    def __init__(self):
        self.from_cpm = bytearray()
        self.lines = CTS
        self.out = DTR | RTS
        self.baud = 9600
        self.events = [("dtr", True), ("rts", True)]

    def poll(self):
        d = bytes(self.from_cpm)
        self.from_cpm.clear()
        ev, self.events = self.events, []
        return d, ev

    def write(self, data):
        return len(data)

    def set_lines(self, dcd=None, ri=None, cts=None, dsr=None):
        for bit, v in ((DCD, dcd), (RI, ri), (CTS, cts), (DSR, dsr)):
            if v is not None:
                self.lines = (self.lines | bit) if v else (self.lines & ~bit)


def show_bytes(data):
    """Bytes as text for the monitor: CR LF as a new line, other controls as ^X."""
    out = []
    for b in data:
        if b == 10:
            out.append("\n")
        elif b == 13:
            continue
        elif b < 32:
            out.append("^" + chr(b + 64))
        elif b == 127:
            out.append("^?")
        else:
            out.append(chr(b))
    return "".join(out)


class App:
    def __init__(self, root, args):
        import tkinter as tk
        from tkinter import ttk
        self.tk, self.ttk = tk, ttk
        self.root = root
        self.args = args
        self.cfg_path = args.config or CONFIG
        self.cfg = load_config(self.cfg_path)
        self.cham = None
        self.link = None
        self.modem = None
        self.released = False
        self.t_retry = 0.0
        self.t_status = 0.0
        self.pw_requests = queue.Queue()
        self.monitor_q = []

        root.title(VERSION + (" (demo)" if args.demo else ""))
        root.geometry("860x600")
        root.protocol("WM_DELETE_WINDOW", self.quit)
        self.mono = ("Consolas", 10) if sys.platform == "win32" else ("Monospace", 10)

        self._build_status()
        nb = ttk.Notebook(root)
        nb.pack(fill="both", expand=True, padx=4, pady=4)
        self._build_terminal(nb)
        self._build_phonebook(nb)
        self._build_settings(nb)
        self._build_debug(nb)
        self._build_log(nb)

        self.attach()
        self.after_id = root.after(10, self.tick)

    # ----- window parts
    def _build_status(self):
        tk, ttk = self.tk, self.ttk
        f = ttk.Frame(self.root)
        f.pack(fill="x", padx=4, pady=(4, 0))
        self.v_usb = tk.StringVar(value="USB: -")
        self.v_state = tk.StringVar(value="-")
        self.v_count = tk.StringVar(value="")
        ttk.Label(f, textvariable=self.v_usb, width=22).pack(side="left")
        ttk.Label(f, textvariable=self.v_state, width=34).pack(side="left")
        self.lamps = {}
        for name, _, _ in LINE_NAMES:
            lb = tk.Label(f, text=name, width=4, relief="groove", bg="grey80")
            lb.pack(side="left", padx=1)
            self.lamps[name] = lb
        ttk.Label(f, textvariable=self.v_count, width=22).pack(side="left", padx=6)
        self.b_usb = ttk.Button(f, text="Release USB", command=self.toggle_usb)
        self.b_usb.pack(side="right")
        ttk.Button(f, text="Hang up", command=self.hangup).pack(side="right", padx=4)

    def _text(self, parent, height=20):
        tk, ttk = self.tk, self.ttk
        fr = ttk.Frame(parent)
        t = tk.Text(fr, height=height, font=self.mono, wrap="char", undo=False)
        sb = ttk.Scrollbar(fr, command=t.yview)
        t.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        t.pack(side="left", fill="both", expand=True)
        return fr, t

    def _build_terminal(self, nb):
        tk, ttk = self.tk, self.ttk
        f = ttk.Frame(nb)
        nb.add(f, text="Terminal")
        top = ttk.Frame(f)
        top.pack(fill="x")
        self.v_mon = tk.BooleanVar(value=True)
        ttk.Checkbutton(top, text="Monitor", variable=self.v_mon).pack(side="left")
        ttk.Label(top, text="green: from CP/M   blue: to CP/M").pack(side="left", padx=8)
        ttk.Button(top, text="Clear", command=lambda: self.term.delete("1.0", "end")
                   ).pack(side="right")
        fr, self.term = self._text(f)
        fr.pack(fill="both", expand=True)
        self.term.tag_configure("from", foreground="#006000")
        self.term.tag_configure("to", foreground="#0000a0")
        bot = ttk.Frame(f)
        bot.pack(fill="x", pady=2)
        label = "Type as CP/M:" if self.args.demo else "Send to CP/M:"
        ttk.Label(bot, text=label).pack(side="left")
        self.v_send = tk.StringVar()
        e = ttk.Entry(bot, textvariable=self.v_send, font=self.mono)
        e.pack(side="left", fill="x", expand=True, padx=4)
        e.bind("<Return>", lambda ev: self.send_line())
        self.v_cr = tk.BooleanVar(value=True)
        ttk.Checkbutton(bot, text="+CR", variable=self.v_cr).pack(side="left")
        ttk.Button(bot, text="Send", command=self.send_line).pack(side="left")

    def _build_phonebook(self, nb):
        ttk = self.ttk
        f = ttk.Frame(nb)
        nb.add(f, text="Phonebook")
        cols = ("name", "type", "host", "port", "user", "login")
        self.pb = ttk.Treeview(f, columns=cols, show="headings", height=12)
        for c, w in zip(cols, (140, 60, 220, 60, 100, 90)):
            self.pb.heading(c, text=c.capitalize())
            self.pb.column(c, width=w)
        self.pb.pack(fill="both", expand=True)
        self.pb.bind("<Double-1>", lambda ev: self.pb_edit())
        bot = ttk.Frame(f)
        bot.pack(fill="x", pady=2)
        ttk.Button(bot, text="Add", command=lambda: self.pb_edit(new=True)).pack(side="left")
        ttk.Button(bot, text="Edit", command=self.pb_edit).pack(side="left", padx=4)
        ttk.Button(bot, text="Delete", command=self.pb_delete).pack(side="left")
        ttk.Label(bot, text="CP/M dials an entry with ATDT name or ATDT number"
                  ).pack(side="left", padx=10)
        self.pb_fill()

    def _build_settings(self, nb):
        tk, ttk = self.tk, self.ttk
        f = ttk.Frame(nb, padding=8)
        nb.add(f, text="Settings")
        self.set_vars = {}
        rows = (("listen", "Listen port (0 = no calls)", 6400),
                ("bind", "Listen address (empty = all, 127.0.0.1 = this PC)", ""),
                ("term", "SSH terminal type", "adm31"),
                ("columns", "SSH columns", 80),
                ("rows", "SSH rows", 24),
                ("folder", "PCGET / PCPUT folder", modem_mod.FOLDER))
        for i, (key, text, default) in enumerate(rows):
            ttk.Label(f, text=text).grid(row=i, column=0, sticky="w", pady=2)
            v = tk.StringVar(value=str(self.cfg.get(key, default)))
            ttk.Entry(f, textvariable=v, width=24).grid(row=i, column=1, sticky="w")
            self.set_vars[key] = v
        self.v_tn = tk.BooleanVar(value=self.cfg.get("answer_telnet", True))
        ttk.Checkbutton(f, text="Incoming calls use telnet", variable=self.v_tn
                        ).grid(row=len(rows), column=0, sticky="w", pady=2)
        ttk.Button(f, text="Apply and save", command=self.apply_settings
                   ).grid(row=len(rows) + 1, column=0, sticky="w", pady=8)
        ttk.Label(f, text="Settings file: " + self.cfg_path).grid(
            row=len(rows) + 2, column=0, columnspan=2, sticky="w")
        ttk.Label(f, text="AT settings (ATE, ATS0, &C, ...) are kept with AT&W."
                  ).grid(row=len(rows) + 3, column=0, columnspan=2, sticky="w")

    def _build_debug(self, nb):
        tk, ttk = self.tk, self.ttk
        f = ttk.Frame(nb)
        nb.add(f, text="USB debug")
        top = ttk.Frame(f)
        top.pack(fill="x", pady=2)
        ttk.Label(top, text="Address").pack(side="left")
        self.v_addr = tk.StringVar(value="0x40000000")
        ttk.Entry(top, textvariable=self.v_addr, width=12, font=self.mono).pack(side="left")
        ttk.Label(top, text="Length").pack(side="left", padx=(6, 0))
        self.v_len = tk.StringVar(value="0x100")
        ttk.Entry(top, textvariable=self.v_len, width=8, font=self.mono).pack(side="left")
        ttk.Button(top, text="Read", command=self.dbg_read).pack(side="left", padx=4)
        ttk.Button(top, text="CPU samples", command=lambda: self.dbg_read(0x40000000, 0x100)
                   ).pack(side="left")
        ttk.Button(top, text="Serial registers", command=self.dbg_serial).pack(side="left",
                                                                              padx=4)
        ttk.Button(top, text="Firmware", command=self.dbg_version).pack(side="left")
        wr = ttk.Frame(f)
        wr.pack(fill="x", pady=2)
        ttk.Label(wr, text="Write hex bytes at the address:").pack(side="left")
        self.v_wdata = tk.StringVar()
        ttk.Entry(wr, textvariable=self.v_wdata, font=self.mono).pack(side="left", fill="x",
                                                                     expand=True, padx=4)
        ttk.Button(wr, text="Write", command=self.dbg_write).pack(side="left")
        fr, self.dbg = self._text(f)
        fr.pack(fill="both", expand=True)

    def _build_log(self, nb):
        f = self.ttk.Frame(nb)
        nb.add(f, text="Log")
        fr, self.logt = self._text(f)
        fr.pack(fill="both", expand=True)

    # ----- USB attach / release
    def attach(self):
        try:
            if self.args.demo:
                link = DemoLink()
            else:
                self.cham = Chameleon()
                self.cham.open()
                link = SerialLink(self.cham)
                link.poll()
        except ChameleonError as e:
            self.cham = None
            self.v_usb.set("USB: not found")
            self.log(str(e))
            self.t_retry = time.monotonic() + 3
            return False
        self.link = link
        self.modem = Modem(MonitorLink(link, self.traffic), self.cfg, self.cfg_path,
                           log=self.log)
        self.modem.ask_password = self.ask_password
        if getattr(self.args, "folder", None):
            self.modem.files.folder = os.path.abspath(self.args.folder)
        port = int(self.cfg.get("listen", 6400) if self.args.listen is None
                   else self.args.listen)
        try:
            self.modem.listen(port or None, self.cfg.get("bind", "")
                              if self.args.bind is None else self.args.bind)
        except OSError as e:
            self.log("cannot take calls on port %d: %s" % (port, e))
        self.released = False
        self.v_usb.set("USB: demo" if self.args.demo else "USB: attached")
        self.b_usb.configure(text="Release USB")
        self.log("%s ready (serial %d baud)" % (VERSION, link.baud))
        self.log("PCGET / PCPUT folder: %s" % self.modem.files.folder)
        return True

    def detach(self, why):
        if self.modem:
            try:
                self.modem.close()
            except ChameleonError:
                pass
            self.modem = None
        if self.cham:
            self.cham.close()
            self.cham = None
        self.link = None
        self.log(why)

    def toggle_usb(self):
        if self.modem:
            self.detach("USB released: chacocmd can use the Chameleon now")
            self.released = True
            self.v_usb.set("USB: released")
            self.b_usb.configure(text="Attach")
        else:
            self.attach()

    # ----- the main loop: modem steps between window events
    def tick(self):
        now = time.monotonic()
        delay = 10
        if self.modem:
            t_end = now + 0.03
            try:
                while self.modem.step() and time.monotonic() < t_end:
                    delay = 1
            except ChameleonError as e:
                self.detach("USB lost: %s" % e)
                self.v_usb.set("USB: lost, retrying")
                self.t_retry = now + 3
        elif not self.released and now >= self.t_retry and not self.args.demo:
            if not self.attach():
                self.v_usb.set("USB: not found, retrying")
        self.flush_monitor()
        while not self.pw_requests.empty():
            self.answer_password(*self.pw_requests.get())
        if now - self.t_status > 0.2:
            self.t_status = now
            self.update_status()
        self.after_id = self.root.after(delay, self.tick)

    def update_status(self):
        m = self.modem
        if not m:
            self.v_state.set("-")
            self.v_count.set("")
            for lb in self.lamps.values():
                lb.configure(bg="grey80")
            return
        state = {"command": "command mode", "dialing": "dialling", "ringing": "ringing",
                 "online": "online"}[m.state]
        if m.b.connected:
            state += ": " + m.peer
        self.v_state.set("%s, %d baud" % (state, self.link.baud))
        self.v_count.set("to CP/M %(to_cpm)d  from %(from_cpm)d" % m.b.stats)
        for name, attr, bit in LINE_NAMES:
            on = getattr(self.link, attr) & bit
            self.lamps[name].configure(bg="#40d040" if on else "grey80")

    # ----- terminal
    def traffic(self, direction, data):
        if self.modem and self.modem.state != "online" and (
                data[:1] == b"\x01" or self.modem.files.active):
            return                      # PCGET / PCPUT packets: the log has the files
        if self.v_mon.get():
            self.monitor_q.append((direction, data))

    def flush_monitor(self):
        if not self.monitor_q:
            return
        q, self.monitor_q = self.monitor_q, []
        for direction, data in q:
            self.term.insert("end", show_bytes(data), direction)
        lines = int(self.term.index("end").split(".")[0])
        if lines > 3000:
            self.term.delete("1.0", "%d.0" % (lines - 3000))
        self.term.see("end")

    def send_line(self):
        if not self.modem:
            return
        data = self.v_send.get().encode("latin-1", "replace")
        if self.v_cr.get():
            data += b"\r"
        self.v_send.set("")
        if self.args.demo:
            self.link.from_cpm += data          # the monitor shows it when polled
        else:
            self.modem.b.send_serial(data)

    def hangup(self):
        m = self.modem
        if m and (m.b.connected or m.state in ("dialing", "ringing")):
            m.hangup()
            m.result("NO CARRIER")

    # ----- SSH password, asked for in the window (called from the dial thread)
    def ask_password(self, user, host):
        ev = threading.Event()
        box = {}
        self.pw_requests.put((user, host, ev, box))
        ev.wait(120)
        return box.get("pw")

    def answer_password(self, user, host, ev, box):
        from tkinter import simpledialog
        box["pw"] = simpledialog.askstring(
            "SSH login", "Password for %s@%s:" % (user, host), show="*", parent=self.root)
        ev.set()

    # ----- phonebook
    def pb_fill(self):
        self.pb.delete(*self.pb.get_children())
        for name, e in sorted(self.cfg.get("phonebook", {}).items()):
            kind = e.get("type", "telnet")
            login = "key" if e.get("key") else "password" if e.get("password") else ""
            self.pb.insert("", "end", iid=name, values=(
                name, kind, e.get("host", ""), e.get("port", 22 if kind == "ssh" else 23),
                e.get("user", ""), login))

    def pb_edit(self, new=False):
        tk, ttk = self.tk, self.ttk
        sel = self.pb.selection()
        if not new and not sel:
            return
        name = "" if new else sel[0]
        e = {} if new else dict(self.cfg["phonebook"][name])
        w = tk.Toplevel(self.root)
        w.title("Phonebook entry")
        w.transient(self.root)
        fields = (("name", "Name or number", name), ("type", "Type", e.get("type", "telnet")),
                  ("host", "Host", e.get("host", "")), ("port", "Port", e.get("port", "")),
                  ("user", "SSH user", e.get("user", "")),
                  ("password", "SSH password (kept in the settings file)",
                   e.get("password", "")),
                  ("key", "SSH key file", e.get("key", "")),
                  ("term", "SSH terminal type (empty = default)", e.get("term", "")))
        vs = {}
        for i, (k, text, val) in enumerate(fields):
            ttk.Label(w, text=text).grid(row=i, column=0, sticky="w", padx=6, pady=2)
            v = tk.StringVar(value=str(val))
            if k == "type":
                wd = ttk.Combobox(w, textvariable=v, values=("telnet", "raw", "ssh"),
                                  state="readonly", width=30)
            else:
                wd = ttk.Entry(w, textvariable=v, width=32, show="*" if k == "password" else "")
            wd.grid(row=i, column=1, padx=6, pady=2)
            vs[k] = v

        def save():
            n = vs["name"].get().strip()
            if not n or not vs["host"].get().strip():
                return
            ent = {"host": vs["host"].get().strip(), "type": vs["type"].get()}
            if vs["port"].get().strip():
                ent["port"] = int(vs["port"].get())
            for k in ("user", "password", "key", "term"):
                if vs[k].get().strip():
                    ent[k] = vs[k].get().strip()
            book = self.cfg.setdefault("phonebook", {})
            if name and name != n:
                book.pop(name, None)
            book[n] = ent
            self.save_cfg()
            self.pb_fill()
            w.destroy()

        b = ttk.Frame(w)
        b.grid(row=len(fields), column=0, columnspan=2, pady=6)
        ttk.Button(b, text="Save", command=save).pack(side="left", padx=4)
        ttk.Button(b, text="Cancel", command=w.destroy).pack(side="left")

    def pb_delete(self):
        for name in self.pb.selection():
            self.cfg.get("phonebook", {}).pop(name, None)
        self.save_cfg()
        self.pb_fill()

    # ----- settings
    def apply_settings(self):
        try:
            for key in ("listen", "columns", "rows"):
                self.cfg[key] = int(self.set_vars[key].get())
        except ValueError:
            self.log("settings: port, columns and rows must be numbers")
            return
        for key in ("bind", "term", "folder"):
            self.cfg[key] = self.set_vars[key].get().strip()
        self.cfg["answer_telnet"] = self.v_tn.get()
        self.save_cfg()
        if self.modem:
            self.modem.files.folder = self.cfg["folder"] or modem_mod.FOLDER
            try:
                self.modem.listen(self.cfg["listen"] or None, self.cfg["bind"])
            except OSError as e:
                self.log("cannot take calls on port %d: %s" % (self.cfg["listen"], e))
            if not self.cfg["listen"]:
                self.log("not taking calls")

    def save_cfg(self):
        try:
            with open(self.cfg_path, "w") as f:
                json.dump(self.cfg, f, indent=2)
        except OSError as e:
            self.log("cannot save %s: %s" % (self.cfg_path, e))

    # ----- USB debug panel
    def _dbg_out(self, text):
        self.dbg.delete("1.0", "end")
        self.dbg.insert("end", text)

    def _need_usb(self):
        if not self.cham:
            self._dbg_out("The USB link is not attached%s.\n"
                          % (" (demo mode)" if self.args.demo else ""))
            return False
        return True

    def dbg_read(self, addr=None, length=None):
        if not self._need_usb():
            return
        try:
            addr = int(self.v_addr.get(), 0) if addr is None else addr
            length = int(self.v_len.get(), 0) if length is None else length
            length = max(1, min(length, 0x10000))
        except ValueError:
            self._dbg_out("Address and length are numbers (0x.. for hex).\n")
            return
        try:
            data = self.cham.read(addr, length)
        except ChameleonError as e:
            self._dbg_out("USB error: %s\n" % e)
            return
        s = io.StringIO()
        hexdump(addr, data, s)
        self._dbg_out(s.getvalue())

    def dbg_write(self):
        if not self._need_usb():
            return
        try:
            addr = int(self.v_addr.get(), 0)
            data = bytes.fromhex(self.v_wdata.get().replace(",", " "))
        except ValueError:
            self._dbg_out("Write: an address and hex bytes like 3e 01 c9.\n")
            return
        try:
            self.cham.write(addr, data)
        except ChameleonError as e:
            self._dbg_out("USB error: %s\n" % e)
            return
        self._dbg_out("wrote %d bytes at %08x\n" % (len(data), addr))

    def dbg_serial(self):
        if not self._need_usb():
            return
        try:
            r = self.cham.read(BASE, 16)
        except ChameleonError as e:
            self._dbg_out("USB error: %s\n" % e)
            return
        lines = r[8]
        out = r[9]
        self._dbg_out(
            "magic        %r\n"
            "TX ring      write %3d (core)  read %3d (PC)   %3d bytes waiting\n"
            "RX ring      write %3d (PC)    read %3d (core) %3d bytes waiting\n"
            "to CP/M      DCD %d  RI %d  CTS %d  DSR %d\n"
            "from CP/M    DTR %d  RTS %d\n"
            "baud         code %d = %d\n"
            "Z80 resets   %d\n"
            % (bytes(r[0:4]), r[4], r[5], (r[4] - r[5]) & 255, r[6], r[7],
               (r[6] - r[7]) & 255, lines & 1, lines >> 1 & 1, lines >> 2 & 1,
               lines >> 3 & 1, out & 1, out >> 1 & 1, r[10] & 15, BAUD[r[10] & 15], r[11]))

    def dbg_version(self):
        if not self._need_usb():
            return
        try:
            v = self.cham.version()
        except ChameleonError as e:
            self._dbg_out("USB error: %s\n" % e)
            return
        self._dbg_out("firmware %02Xh, SD card %s\n"
                      % (v["firmware"], "present" if v["sd_present"] else "absent"))

    # ----- log, quit
    def log(self, msg):
        line = time.strftime("%H:%M:%S ") + msg + "\n"
        try:
            self.logt.insert("end", line)
            self.logt.see("end")
        except Exception:
            pass
        if self.args.verbose:
            print(line, end="", flush=True)

    def quit(self):
        self.root.after_cancel(self.after_id)
        self.detach("closing")
        self.root.destroy()


def main():
    import argparse
    p = argparse.ArgumentParser(description="Modem for the Chameleon CP/M serial port")
    p.add_argument("--nogui", action="store_true", help="no window (as modem.py)")
    p.add_argument("--demo", action="store_true", help="window without a Chameleon")
    p.add_argument("--listen", type=int, metavar="PORT", help="TCP port for calls (0: none)")
    p.add_argument("--bind", metavar="ADDR", help="listen address (default all)")
    p.add_argument("--config", metavar="FILE", help="settings file (~/.chammodem.json)")
    p.add_argument("--folder", metavar="DIR", help="PCGET / PCPUT folder (~/ChamFiles)")
    p.add_argument("--verbose", action="store_true", help="also print the log")
    p.add_argument("--quit-after", type=float, help=argparse.SUPPRESS)  # tests
    args = p.parse_args()
    if args.nogui:
        try:
            modem_mod.run(args)
        except ChameleonError as e:
            raise SystemExit(str(e))
        return
    try:
        import tkinter as tk
        root = tk.Tk()
    except ImportError:
        raise SystemExit("tkinter is missing (Debian/Ubuntu: apt install python3-tk); "
                         "--nogui runs without a window")
    except tk.TclError as e:
        raise SystemExit("cannot open a window (%s); --nogui runs without one" % e)
    app = App(root, args)
    if args.quit_after:
        root.after(int(args.quit_after * 1000), app.quit)
    root.mainloop()


if __name__ == "__main__":
    main()
