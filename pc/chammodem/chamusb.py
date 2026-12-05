"""Chameleon V1 USB link (HID, VID 18D8, PID 201D).

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

Packets are 34 bytes both ways (command, control, 32 data bytes), sent as HID reports
without a report ID (Chameleon_USB.pdf, Beta 9h). Memory commands reach the running
core through chameleon_usb.vhd:

  90h addr(4, LSB first)        -> reply 80h, 20h, 32 bytes from addr
  92h addr(4)                   -> start a write at addr
  93h ctrl=n, n data bytes      -> write n bytes (n <= 32), address increments
  9Fh                           -> end the write
  F0h                           -> reply: F0h, 0, SD present, firmware version

Only one program may use the link at a time: chacocmd and this module would mix
their packets. Linux needs read/write access to the hidraw device (udev rule in
docs/SERIAL.md).
"""

import struct
import sys
import time

try:
    import hid
except ImportError:            # offline tests and --help work without hidapi
    hid = None

VID, PID = 0x18D8, 0x201D


class ChameleonError(Exception):
    pass


class Chameleon:
    def __init__(self, timeout_ms=500):
        self.timeout = timeout_ms
        self.dev = None

    # ----- connection
    def open(self):
        if self.dev:
            return
        if hid is None:
            raise ChameleonError("the Python package hidapi is missing: pip install hidapi")
        d = hid.device()
        try:
            d.open(VID, PID)
        except (IOError, OSError) as e:
            raise ChameleonError("Chameleon not found on USB (%s)" % e)
        self.dev = d

    def close(self):
        if self.dev:
            self.dev.close()
            self.dev = None

    def __enter__(self):
        self.open()
        return self

    def __exit__(self, *a):
        self.close()

    @staticmethod
    def present():
        return bool(hid and hid.enumerate(VID, PID))

    # ----- packets
    def xfer(self, cmd, ctrl=0, data=b""):
        if not self.dev:
            raise ChameleonError("not open")
        pkt = bytes([cmd, ctrl]) + bytes(data)
        if len(pkt) > 34:
            raise ValueError("packet too long")
        pkt += bytes(34 - len(pkt))
        try:
            self.dev.write(b"\0" + pkt)
            r = bytes(self.dev.read(34, self.timeout))
        except (IOError, OSError, ValueError) as e:
            self.close()
            raise ChameleonError("USB error: %s" % e)
        if len(r) != 34:
            raise ChameleonError("no reply to command %02Xh" % cmd)
        return r

    def version(self):
        r = self.xfer(0xF0)
        return {"sd_present": r[2], "firmware": r[3]}

    # ----- memory (SDRAM byte address, or 4000_0000h + n for the core's debug window)
    def read32(self, addr):
        r = self.xfer(0x90, 0, struct.pack("<I", addr))
        if r[0] != 0x80:
            raise ChameleonError("bad read reply %02Xh" % r[0])
        return r[2:34]

    def read(self, addr, length):
        out = bytearray()
        while len(out) < length:
            out += self.read32(addr + len(out))
        return bytes(out[:length])

    def write(self, addr, data):
        data = bytes(data)
        self.xfer(0x92, 0, struct.pack("<I", addr))
        try:
            for i in range(0, len(data), 32):
                chunk = data[i:i + 32]
                self.xfer(0x93, len(chunk), chunk)
        finally:
            if self.dev:
                self.xfer(0x9F)


# ----- command line: a small chacocmd replacement for the memory functions
def hexdump(addr, data, out=sys.stdout):
    for i in range(0, len(data), 16):
        row = data[i:i + 16]
        h = " ".join("%02x" % b for b in row[:8]) + "  " + " ".join("%02x" % b for b in row[8:])
        a = "".join(chr(b) if 32 <= b < 127 else "." for b in row)
        out.write("%08x: %-49s %s\n" % (addr + i, h, a))


def main(argv=None):
    import argparse
    p = argparse.ArgumentParser(description="Chameleon USB memory access")
    p.add_argument("--info", action="store_true", help="firmware version")
    p.add_argument("--dump", nargs=2, metavar=("ADDR", "LEN"), help="hex dump")
    p.add_argument("--read", nargs=3, metavar=("ADDR", "LEN", "FILE"), help="memory to file")
    p.add_argument("--write", nargs=2, metavar=("ADDR", "FILE"), help="file to memory")
    p.add_argument("--speed", action="store_true", help="measure packets per second")
    a = p.parse_args(argv)
    num = lambda s: int(s, 0)
    with Chameleon() as c:
        if a.info:
            print(c.version())
        if a.dump:
            addr = num(a.dump[0])
            hexdump(addr, c.read(addr, num(a.dump[1])))
        if a.read:
            open(a.read[2], "wb").write(c.read(num(a.read[0]), num(a.read[1])))
        if a.write:
            c.write(num(a.write[0]), open(a.write[1], "rb").read())
        if a.speed:
            n = 300
            t = time.perf_counter()
            for _ in range(n):
                c.read32(0x40000000)
            dt = time.perf_counter() - t
            print("read: %d packets in %.2f s = %.0f packets/s, %.0f bytes/s, %.1f ms each"
                  % (n, dt, n / dt, 32 * n / dt, 1000 * dt / n))


if __name__ == "__main__":
    main()
