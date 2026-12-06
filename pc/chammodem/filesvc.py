"""File service for PCGET and PCPUT (util/pcget.asm, util/pcput.asm).

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

CP/M copies files to and from one folder on the PC over the serial port while the
modem is in command mode (not during a call). CP/M asks, the PC answers; every packet
is

  SOH  type  seq  len-lo  len-hi  payload (len bytes, at most 1024)  crc-hi  crc-lo

with CRC-16/XMODEM over type .. payload. The answer repeats the request's seq. CP/M
resends a request when no good answer comes, so every request can be repeated safely.
Names travel as 11 bytes in FCB form ("NOEL    COM"), patterns with "?".

  L  idx(2) pattern(11)   ->  N  name(11) size(4), or N with no payload: no more
  R  block(2) name(11)    ->  D  1 KB of the file from block*1024, padded with ^Z to
                                 whole 128-byte records; short or empty: end of file
  C  name(11)             ->  K  (a new file is open for writing, as name.part)
  W  block(2) data        ->  K  (blocks in order from 0; a repeat is not written again)
  F  name(11)             ->  K  (closed and renamed; text files cut at their ^Z)
  A                       ->  K  (the open file is dropped)
  any                     ->  E  message, when the request cannot be done
"""

import os
import time

SOH = 0x01
MAXDATA = 1024
TYPES = b"LRCWFA"
OK_CHARS = set(b"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'()-@^_`{}~")
TEXT_EXT = {"TXT", "ASM", "MAC", "Z80", "BAS", "DOC", "LST", "PRN", "SUB", "LIB",
            "INC", "C", "H", "MD", "PAS", "FOR", "HEX", "ME", "NEW", "INF", "CFG"}

_TABLE = []
for _i in range(256):
    _c = _i << 8
    for _ in range(8):
        _c = ((_c << 1) ^ 0x1021) if _c & 0x8000 else _c << 1
    _TABLE.append(_c & 0xFFFF)


def crc16(data, crc=0):
    for b in data:
        crc = ((crc << 8) & 0xFFFF) ^ _TABLE[(crc >> 8) ^ b]
    return crc


def packet(typ, seq, payload=b""):
    body = bytes([typ, seq, len(payload) & 255, len(payload) >> 8]) + bytes(payload)
    c = crc16(body)
    return bytes([SOH]) + body + bytes([c >> 8, c & 255])


def cpm_name(filename):
    """The 11-byte FCB name for a PC file name, or None if it has no 8.3 form."""
    u = filename.upper()
    base, ext = u.rsplit(".", 1) if "." in u else (u, "")
    if not 1 <= len(base) <= 8 or len(ext) > 3:
        return None
    try:
        raw = (base + ext).encode("ascii")
    except UnicodeEncodeError:
        return None
    if any(ch not in OK_CHARS for ch in raw):
        return None
    return (base.ljust(8) + ext.ljust(3)).encode("ascii")


def pc_name(fcb):
    """'NAME.EXT' for an 11-byte FCB name, or None if it is not a plain file name."""
    raw = bytes(b & 0x7F for b in fcb[:11])
    base, ext = raw[:8].rstrip(b" "), raw[8:].rstrip(b" ")
    if not base or any(ch not in OK_CHARS for ch in base + ext) \
            or b" " in base or b" " in ext:
        return None
    return (base + (b"." + ext if ext else b"")).decode("ascii")


def matches(pattern, name):
    return all(p == 0x3F or p == n for p, n in
               zip((b & 0x7F for b in pattern[:11]), name[:11]))


class FileService:
    def __init__(self, folder, send, log=print):
        self.folder = folder
        self.send = send                # callback(bytes) to CP/M
        self.log = log
        self.buf = bytearray()
        self.t = 0.0
        self.wfile = None               # file being received
        self.wname = None               # its FCB name
        self.wpath = None               # its final path
        self.wblock = 0                 # next block expected
        self.wbytes = 0
        self.done = None                # FCB name of the last file finished
        self.stats = {"sent": 0, "received": 0}
        self.t_pkt = -10.0              # time of the last packet byte

    @property
    def active(self):
        """A transfer is going on (a packet byte in the last 2 s)."""
        return time.monotonic() - self.t_pkt < 2.0

    # ----- bytes from CP/M; True if the byte belongs to a packet
    def feed(self, ch):
        now = time.monotonic()
        if self.buf and now - self.t > 1.0:
            self.buf.clear()            # a packet that never finished
        if not self.buf and ch != SOH:
            return False
        self.buf.append(ch)
        self.t = self.t_pkt = now
        n = len(self.buf)
        if n == 2 and ch not in TYPES:
            self.buf.clear()
        elif n >= 5:
            size = self.buf[3] | self.buf[4] << 8
            if size > MAXDATA + 13:
                self.buf.clear()
            elif n == size + 7:
                pkt, self.buf = bytes(self.buf), bytearray()
                if crc16(pkt[1:-2]) == (pkt[-2] << 8 | pkt[-1]):
                    self._request(pkt[1], pkt[2], pkt[5:-2])
        return True

    # ----- requests
    def _request(self, typ, seq, p):
        def reply(t, payload=b""):
            self.send(packet(t, seq, payload))
        try:
            r = {ord("L"): self._list, ord("R"): self._read, ord("C"): self._create,
                 ord("W"): self._write, ord("F"): self._finish,
                 ord("A"): self._abort}[typ](p)
            reply(*r)
        except OSError as e:
            reply(ord("E"), ("%s" % (e.strerror or e))[:120].encode("latin-1", "replace"))
        except _Refuse as e:
            reply(ord("E"), str(e).encode("latin-1", "replace"))

    def _files(self):
        """(fcb name, path) of the folder's files with an 8.3 name, sorted."""
        try:
            os.makedirs(self.folder, exist_ok=True)
        except OSError:
            raise _Refuse("cannot use the PC folder " + self.folder)
        seen, out = set(), []
        for fn in sorted(os.listdir(self.folder), key=str.upper):
            path = os.path.join(self.folder, fn)
            name = cpm_name(fn)
            if name and name not in seen and os.path.isfile(path):
                seen.add(name)
                out.append((name, path))
        return out

    def _find(self, name):
        for n, path in self._files():
            if n == name:
                return path
        return None

    def _list(self, p):
        if len(p) < 13:
            raise _Refuse("bad request")
        idx = p[0] | p[1] << 8
        hits = [(n, path) for n, path in self._files() if matches(p[2:13], n)]
        if idx >= len(hits):
            return ord("N"), b""
        n, path = hits[idx]
        return ord("N"), n + os.path.getsize(path).to_bytes(4, "little")

    def _read(self, p):
        if len(p) < 13:
            raise _Refuse("bad request")
        block = p[0] | p[1] << 8
        name = bytes(b & 0x7F for b in p[2:13])
        path = self._find(name)
        if not path:
            raise _Refuse("not on the PC: %s" % pc_name(name))
        with open(path, "rb") as f:
            f.seek(block * MAXDATA)
            data = f.read(MAXDATA)
        if block == 0:
            self.log("PCGET %s" % os.path.basename(path))
        if len(data) % 128:
            data += b"\x1a" * (128 - len(data) % 128)
        self.stats["sent"] += len(data)
        return ord("D"), data

    def _create(self, p):
        name = pc_name(p[:11]) if len(p) >= 11 else None
        if not name:
            raise _Refuse("bad file name")
        self._abort(b"")
        os.makedirs(self.folder, exist_ok=True)
        fcb = cpm_name(name)
        self.wpath = self._find(fcb) or os.path.join(self.folder, name)
        self.wfile = open(self.wpath + ".part", "wb")
        self.wname, self.wblock, self.wbytes = fcb, 0, 0
        self.done = None
        return ord("K"), b""

    def _write(self, p):
        if not self.wfile:
            raise _Refuse("no file open on the PC")
        if len(p) < 2:
            raise _Refuse("bad request")
        block = p[0] | p[1] << 8
        if block == self.wblock:
            self.wfile.write(p[2:])
            self.wblock += 1
            self.wbytes += len(p) - 2
            self.stats["received"] += len(p) - 2
        elif block != self.wblock - 1:
            raise _Refuse("block %d out of order" % block)
        return ord("K"), b""

    def _finish(self, p):
        name = bytes(b & 0x7F for b in p[:11])
        if not self.wfile:
            if name == self.done:
                return ord("K"), b""    # the answer to the first F was lost
            raise _Refuse("no file open on the PC")
        if name != self.wname:
            raise _Refuse("wrong file")
        self.wfile.close()
        self.wfile = None
        tmp = self.wpath + ".part"
        if name[8:11].rstrip(b" ").decode("ascii") in TEXT_EXT:
            with open(tmp, "r+b") as f:
                size = os.path.getsize(tmp)
                f.seek(max(0, size - 128))
                cut = f.read().find(b"\x1a")
                if cut >= 0:
                    f.truncate(max(0, size - 128) + cut)
        os.replace(tmp, self.wpath)
        self.done = name
        self.log("PCPUT %s (%d bytes)" % (os.path.basename(self.wpath),
                                         os.path.getsize(self.wpath)))
        return ord("K"), b""

    def _abort(self, p):
        if self.wfile:
            self.wfile.close()
            self.wfile = None
            try:
                os.remove(self.wpath + ".part")
            except OSError:
                pass
        return ord("K"), b""

    def close(self):
        self._abort(b"")


class _Refuse(Exception):
    pass
