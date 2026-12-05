"""Direct bridge: the CP/M serial port to one TCP connection (no modem commands).

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

  python bridge.py --connect host[:port]   call out (telnet, port 23 by default)
  python bridge.py --listen 6400           take calls; a second caller is told busy
  --raw                                    no telnet handling (plain TCP)
  --keep                                   stay connected when CP/M drops DTR

DCD follows the connection. CP/M dropping DTR hangs up (unless --keep). The Bridge
class does one step per call so the modem and the GUI can drive it.
"""

import select
import socket
import time

from chamusb import Chameleon, ChameleonError
from serlink import SerialLink
from telnet import Telnet

NET_BACKLOG = 4096     # stop reading the network while this much waits for CP/M


class Bridge:
    def __init__(self, link, log=print):
        self.link = link
        self.log = log
        self.sock = None
        self.tn = None
        self.to_serial = bytearray()
        self.to_net = bytearray()
        self.hang_on_dtr = True
        self.dtr = False
        self.on_serial = None          # callback(bytes) for data while not connected
        self.on_event = None           # callback(name, value)
        self.stats = {"to_cpm": 0, "from_cpm": 0}

    # ----- connection
    def attach(self, sock, telnet=True, server=False):
        sock.setblocking(False)
        try:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except OSError:            # not TCP (the tests' socketpair on Linux)
            pass
        self.sock = sock
        self.tn = Telnet(server=server) if telnet else None
        self.to_net = bytearray(self.tn.greeting() if self.tn else b"")
        self.link.set_lines(dcd=True)

    def connect(self, host, port, telnet=True, timeout=15):
        s = socket.create_connection((host, port), timeout=timeout)
        self.attach(s, telnet)
        self.log("connected to %s:%d" % (host, port))

    def hangup(self, why="hung up"):
        if self.sock:
            try:
                self.sock.close()
            except OSError:
                pass
            self.sock = None
            self.log(why)
            if self.on_event:
                self.on_event("hangup", why)
        self.to_net.clear()
        self.link.set_lines(dcd=False)

    @property
    def connected(self):
        return self.sock is not None

    def send_serial(self, data):
        """Queue bytes for CP/M (modem result codes, local typing)."""
        self.to_serial += data

    # ----- one step; returns True if anything moved
    def step(self):
        moved = False
        data, events = self.link.poll()
        for ev, on in events:
            if ev == "dtr":
                self.dtr = on
                if not on and self.hang_on_dtr and self.sock:
                    self.hangup("CP/M dropped DTR")
            if self.on_event:
                self.on_event(ev, on)
        if data:
            moved = True
            self.stats["from_cpm"] += len(data)
            if self.sock:
                self.to_net += self.tn.send(data) if self.tn else data
            elif self.on_serial:
                self.on_serial(data)

        if self.sock:
            rl = [self.sock] if len(self.to_serial) < NET_BACKLOG else []
            wl = [self.sock] if self.to_net else []
            try:
                # (Windows: select() with no sockets at all is an error)
                r, w, _ = select.select(rl, wl, [], 0) if rl or wl else ([], [], [])
                if r:
                    got = self.sock.recv(4096)
                    if not got:
                        self.hangup("remote closed the connection")
                    else:
                        moved = True
                        if self.tn:
                            got, back = self.tn.receive(got)
                            self.to_net += back
                        self.to_serial += got
                if w and self.sock:
                    n = self.sock.send(self.to_net)
                    del self.to_net[:n]
                    moved = moved or n > 0
            except OSError as e:
                self.hangup("connection error: %s" % e)

        if self.to_serial:
            n = self.link.write(self.to_serial)
            if n:
                del self.to_serial[:n]
                self.stats["to_cpm"] += n
                moved = True
        return moved


def run(args):
    with Chameleon() as c:
        link = SerialLink(c)
        link.poll()
        b = Bridge(link, log=lambda m: print(m, flush=True))
        b.hang_on_dtr = not args.keep
        lsock = None
        link.set_lines(dcd=False, cts=True, dsr=True)
        if args.connect:
            host, _, port = args.connect.partition(":")
            b.connect(host, int(port or 23), telnet=not args.raw)
        else:
            lsock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            lsock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            lsock.bind(("", args.listen))
            lsock.listen(2)
            lsock.setblocking(False)
            print("listening on port %d" % args.listen, flush=True)
        t_end = time.monotonic() + args.time if args.time else None
        while t_end is None or time.monotonic() < t_end:
            if lsock:
                try:
                    s, addr = lsock.accept()
                    if b.connected:
                        s.sendall(b"BUSY - the Chameleon is on another call\r\n")
                        s.close()
                    else:
                        b.attach(s, telnet=not args.raw, server=True)
                        print("call from %s:%d" % addr, flush=True)
                except BlockingIOError:
                    pass
            elif not b.connected and not b.to_serial:
                break                   # outgoing call ended
            if not b.step():
                time.sleep(0.003)
        b.hangup("bridge stopped")
        print("to CP/M %(to_cpm)d bytes, from CP/M %(from_cpm)d bytes" % b.stats)


if __name__ == "__main__":
    import argparse
    p = argparse.ArgumentParser(description="CP/M serial port <-> TCP")
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--connect", metavar="HOST[:PORT]")
    g.add_argument("--listen", metavar="PORT", type=int)
    p.add_argument("--raw", action="store_true", help="plain TCP, no telnet handling")
    p.add_argument("--keep", action="store_true", help="ignore CP/M dropping DTR")
    p.add_argument("--time", type=float, help="stop after this many seconds")
    try:
        run(p.parse_args())
    except ChameleonError as e:
        raise SystemExit(str(e))
