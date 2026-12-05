"""Serial port of the Chameleon CP/M core, PC side (core v0.6p5+, docs/SERIAL.md).

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

The core keeps two 256-byte rings in its USB debug window:

  4000_0100h "SER1"   104h tx_wr (core)   105h tx_rd (PC)   106h rx_wr (PC)
  107h rx_rd (core)   108h lines to CP/M: bit 0 DCD, 1 RI, 2 CTS, 3 DSR
  109h lines from CP/M: bit 0 DTR, 1 RTS   10Ah baud code   10Bh core resets
  4000_0200h TX ring (CP/M -> PC)          4000_0300h RX ring (PC -> CP/M)

Each side writes only its own index. CP/M sees "PC link up" while this side writes a
register at least every 1.8 s (poll() does so every 0.5 s).
"""

import time

from chamusb import Chameleon, ChameleonError

BASE = 0x40000100
TXRING = 0x40000200
RXRING = 0x40000300

DCD, RI, CTS, DSR = 1, 2, 4, 8
DTR, RTS = 1, 2

# Kaypro baud rate codes (port 00h, COM8116)
BAUD = [50, 75, 110, 134, 150, 300, 600, 1200, 1800, 2000, 2400, 3600, 4800, 7200,
        9600, 19200]


class SerialLink:
    def __init__(self, cham):
        self.c = cham
        self.synced = False
        self.tx_rd = 0
        self.rx_wr = 0
        self.rx_rd = 0
        self.lines = CTS
        self.out = 0          # DTR / RTS from CP/M
        self.baud = 9600
        self.resets = None
        self.last_beat = 0.0

    def _regs(self):
        r = self.c.read32(BASE)
        if r[0:4] != b"SER1":
            raise ChameleonError("no serial port in this core (needs v0.6p5 or later)")
        return r

    def poll(self):
        """Read new bytes from CP/M. Returns (data, events); events lists
        'reset', 'dtr', 'rts' changes as ('dtr', True) etc."""
        r = self._regs()
        tx_wr, tx_rd, rx_wr, rx_rd = r[4], r[5], r[6], r[7]
        events = []
        if not self.synced:
            # adopt the indexes the core holds (they survive a restart of this program)
            self.tx_rd, self.rx_wr = tx_rd, rx_wr
            self.synced = True
            self.resets = r[11]
        if r[11] != self.resets:
            self.resets = r[11]
            events.append(("reset", True))
        out = r[9] & 3
        if out != self.out:
            if (out ^ self.out) & DTR:
                events.append(("dtr", bool(out & DTR)))
            if (out ^ self.out) & RTS:
                events.append(("rts", bool(out & RTS)))
            self.out = out
        self.baud = BAUD[r[10] & 15]
        self.rx_rd = rx_rd

        data = bytearray()
        n = (tx_wr - self.tx_rd) & 0xFF
        while n:
            run = min(n, 256 - self.tx_rd, 32)
            data += self.c.read32(TXRING + self.tx_rd)[:run]
            self.tx_rd = (self.tx_rd + run) & 0xFF
            n -= run
        if data:
            self.c.write(BASE + 5, [self.tx_rd])
            self.last_beat = time.monotonic()
        elif time.monotonic() - self.last_beat > 0.5:
            self.c.write(BASE + 8, [self.lines])
            self.last_beat = time.monotonic()
        return bytes(data), events

    def space(self):
        return (self.rx_rd - self.rx_wr - 1) & 0xFF

    def write(self, data):
        """Send bytes to CP/M; returns how many fitted (call poll() first)."""
        data = bytes(data)[: self.space()]
        pos = 0
        while pos < len(data):
            run = min(len(data) - pos, 256 - self.rx_wr)
            self.c.write(RXRING + self.rx_wr, data[pos:pos + run])
            self.rx_wr = (self.rx_wr + run) & 0xFF
            pos += run
        if data:
            self.c.write(BASE + 6, [self.rx_wr])
        return len(data)

    def set_lines(self, dcd=None, ri=None, cts=None, dsr=None):
        for bit, v in ((DCD, dcd), (RI, ri), (CTS, cts), (DSR, dsr)):
            if v is not None:
                self.lines = (self.lines | bit) if v else (self.lines & ~bit)
        self.c.write(BASE + 8, [self.lines])
        self.last_beat = time.monotonic()


def echo_test(seconds=None, log=print):
    """Echo test: greets when DTR comes up, echoes every byte back (letters swapped
    upper/lower case), carrier on while DTR is on."""
    with Chameleon() as c:
        s = SerialLink(c)
        s.set_lines(dcd=False, cts=True, dsr=True)
        log("serial link up, waiting for DTR (run STERM)")
        t0 = time.monotonic()
        rx_total = 0
        pending = b""
        while seconds is None or time.monotonic() - t0 < seconds:
            data, events = s.poll()
            for ev, on in events:
                log("%s %s" % (ev, "on" if on else "off"))
                if ev == "dtr":
                    s.set_lines(dcd=on)
                    if on:
                        pending += b"\r\nHello from the PC. Type, and I echo it back.\r\n"
            if data:
                rx_total += len(data)
                log("rx %r" % data)
                pending += data.swapcase().replace(b"\r", b"\r\n")
            if pending:
                k = s.write(pending)
                pending = pending[k:]
            if not data:
                time.sleep(0.005)
        log("done, %d bytes received" % rx_total)


def sink(log=print, quiet=3.0):
    """Counterpart of SERTEST T: take the pattern 0,1,..255,0,.. and measure the speed."""
    with Chameleon() as c:
        s = SerialLink(c)
        s.set_lines(dcd=True, cts=True, dsr=True)
        log("waiting for SERTEST T ...")
        n = errs = 0
        expect = 0
        t0 = t_last = None
        while True:
            data, _ = s.poll()
            now = time.monotonic()
            if data:
                if t0 is None:
                    t0 = now
                t_last = now
                for b in data:
                    if b != expect:
                        errs += 1
                    expect = (b + 1) & 0xFF
                n += len(data)
            elif t0 is not None and now - t_last > quiet:
                break
            else:
                time.sleep(0.002)
        dt = t_last - t0
        log("received %d bytes, %d pattern errors, %.0f bytes/s" % (n, errs, n / dt if dt else 0))


def source(nbytes, log=print):
    """Counterpart of SERTEST R: send the pattern and measure the speed."""
    with Chameleon() as c:
        s = SerialLink(c)
        s.set_lines(dcd=True, cts=True, dsr=True)
        data = bytes(i & 0xFF for i in range(nbytes))
        s.poll()
        first = s.rx_rd
        t0 = None                      # timing starts when CP/M takes the first byte
        sent = 0
        while sent < nbytes or s.rx_rd != s.rx_wr:
            s.poll()
            if t0 is None and s.rx_rd != first:
                t0 = time.monotonic()
            sent += s.write(data[sent:sent + 255])
        dt = time.monotonic() - (t0 or time.monotonic())
        log("sent %d bytes, %.0f bytes/s (taken by CP/M)" % (nbytes, nbytes / dt))


if __name__ == "__main__":
    import argparse
    p = argparse.ArgumentParser(description="Chameleon serial port tests")
    p.add_argument("--echo", type=float, metavar="SECONDS", help="echo test for STERM")
    p.add_argument("--sink", action="store_true", help="receive SERTEST T, measure")
    p.add_argument("--source", type=int, metavar="BYTES", help="send to SERTEST R, measure")
    a = p.parse_args()
    out = lambda m: print(m, flush=True)
    if a.sink:
        sink(out)
    elif a.source:
        source(a.source, out)
    else:
        echo_test(a.echo, out)
