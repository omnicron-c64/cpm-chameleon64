"""Offline tests for filesvc.py and its use in the modem (no Chameleon needed).

  python -m unittest test_filesvc
"""

import os
import shutil
import tempfile
import unittest

from filesvc import FileService, packet, crc16, cpm_name, pc_name, matches
from modem import Modem
from test_modem import FakeLink


def parse(data):
    """Packets in data as (type, seq, payload); checks the CRC."""
    out, i = [], 0
    while i < len(data):
        if data[i] != 1:
            i += 1
            continue
        n = data[i + 3] | data[i + 4] << 8
        pkt = data[i + 1:i + 7 + n]
        assert crc16(pkt[:-2]) == (pkt[-2] << 8 | pkt[-1]), "bad CRC"
        out.append((chr(pkt[0]), pkt[1], bytes(pkt[4:-2])))
        i += 7 + n
    return out


class Base(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.got = bytearray()
        self.fs = FileService(self.dir, self.got.extend, log=lambda m: None)

    def tearDown(self):
        self.fs.close()
        shutil.rmtree(self.dir)

    def put(self, name, data):
        with open(os.path.join(self.dir, name), "wb") as f:
            f.write(data)

    def ask(self, typ, payload=b"", seq=7):
        self.got.clear()
        for ch in packet(ord(typ), seq, payload):
            self.assertTrue(self.fs.feed(ch))
        r = parse(self.got)
        self.assertEqual(len(r), 1)
        self.assertEqual(r[0][1], seq)
        return r[0][0], r[0][2]


class TestNames(unittest.TestCase):
    def test_names(self):
        self.assertEqual(cpm_name("noel.com"), b"NOEL    COM")
        self.assertEqual(cpm_name("README"), b"README     ")
        self.assertIsNone(cpm_name("toolongname.com"))
        self.assertIsNone(cpm_name("a.b.c"))
        self.assertIsNone(cpm_name("x.html"))
        self.assertIsNone(cpm_name("sp ace.txt"))
        self.assertEqual(pc_name(b"NOEL    COM"), "NOEL.COM")
        self.assertEqual(pc_name(b"README     "), "README")
        self.assertEqual(pc_name(bytes([0x4E | 0x80]) + b"OEL    COM"), "NOEL.COM")
        self.assertIsNone(pc_name(b"NO?L    COM"))
        self.assertTrue(matches(b"????????COM", b"NOEL    COM"))
        self.assertFalse(matches(b"????????COM", b"NOEL    TXT"))

    def test_crc(self):
        self.assertEqual(crc16(b"123456789"), 0x31C3)     # CRC-16/XMODEM check value


class TestService(Base):
    def test_list(self):
        self.put("b.com", b"x" * 300)
        self.put("A.COM", b"")
        self.put("c.txt", b"")
        self.put("long-name.com", b"")
        os.mkdir(os.path.join(self.dir, "dir.com"))
        names = []
        for i in range(5):
            t, p = self.ask("L", bytes([i, 0]) + b"????????COM")
            self.assertEqual(t, "N")
            if not p:
                break
            names.append((p[:11], int.from_bytes(p[11:15], "little")))
        self.assertEqual(names, [(b"A       COM", 0), (b"B       COM", 300)])

    def test_read(self):
        data = bytes(range(256)) * 9 + b"end"          # 2307 bytes
        self.put("Big.Bin", data)
        name = b"BIG     BIN"
        back = b""
        for blk in range(4):
            t, p = self.ask("R", bytes([blk, 0]) + name)
            self.assertEqual(t, "D")
            self.assertEqual(len(p) % 128, 0)
            back += p
            if len(p) < 1024:
                break
        self.assertEqual(blk, 2)
        self.assertEqual(back[:len(data)], data)
        self.assertEqual(back[len(data):], b"\x1a" * (2432 - len(data)))
        t, p = self.ask("R", bytes([0, 0]) + b"NONE    COM")
        self.assertEqual(t, "E")
        self.assertIn(b"NONE.COM", p)

    def test_write(self):
        self.assertEqual(self.ask("C", b"OUT     COM")[0], "K")
        blk0, blk1 = b"a" * 1024, b"b" * 256
        self.assertEqual(self.ask("W", b"\0\0" + blk0)[0], "K")
        self.assertEqual(self.ask("W", b"\0\0" + blk0)[0], "K")    # a repeat
        self.assertEqual(self.ask("W", b"\1\0" + blk1)[0], "K")
        self.assertEqual(self.ask("W", b"\5\0" + blk1)[0], "E")    # a gap
        self.assertFalse(os.path.exists(os.path.join(self.dir, "OUT.COM")))
        self.assertEqual(self.ask("F", b"OUT     COM")[0], "K")
        self.assertEqual(self.ask("F", b"OUT     COM")[0], "K")    # a repeat
        with open(os.path.join(self.dir, "OUT.COM"), "rb") as f:
            self.assertEqual(f.read(), blk0 + blk1)
        self.assertEqual(os.listdir(self.dir), ["OUT.COM"])

    def test_write_text_and_existing(self):
        self.put("notes.txt", b"old")
        self.ask("C", b"NOTES   TXT")
        self.ask("W", b"\0\0" + b"hello\r\n" + b"\x1a" * 121)
        self.ask("F", b"NOTES   TXT")
        self.assertEqual(os.listdir(self.dir), ["notes.txt"])      # same file, replaced
        with open(os.path.join(self.dir, "notes.txt"), "rb") as f:
            self.assertEqual(f.read(), b"hello\r\n")

    def test_abort(self):
        self.ask("C", b"GONE    COM")
        self.ask("W", b"\0\0" + b"x" * 128)
        self.assertEqual(self.ask("A")[0], "K")
        self.assertEqual(os.listdir(self.dir), [])

    def test_bad_crc_and_noise(self):
        pkt = bytearray(packet(ord("L"), 1, b"\0\0???????????"))
        pkt[-1] ^= 1
        for ch in pkt:
            self.fs.feed(ch)
        self.assertEqual(self.got, b"")
        self.assertFalse(self.fs.feed(ord("A")))       # not in a packet: modem's byte
        self.fs.feed(1)
        self.fs.feed(ord("Z"))                          # not a packet type: dropped
        self.assertFalse(self.fs.feed(ord("T")))
        self.assertEqual(self.ask("L", b"\0\0???????????"), ("N", b""))

    def test_folder(self):
        self.fs.folder = os.path.join(self.dir, "new")          # made when first used
        self.assertEqual(self.ask("L", b"\0\0???????????"), ("N", b""))
        self.assertTrue(os.path.isdir(self.fs.folder))
        self.put("file", b"")
        self.fs.folder = os.path.join(self.dir, "file", "x")    # cannot be made
        t, p = self.ask("L", b"\0\0???????????")
        self.assertEqual(t, "E")
        self.assertIn(b"folder", p)


class TestInModem(unittest.TestCase):
    def test_modem(self):
        d = tempfile.mkdtemp()
        try:
            with open(os.path.join(d, "hi.txt"), "wb") as f:
                f.write(b"hi")
            link = FakeLink()
            m = Modem(link, {"folder": d}, log=lambda s: None)
            link.from_cpm += b"AT\r"
            m.step()
            m.step()
            self.assertIn(b"OK", link.to_cpm)
            link.to_cpm.clear()
            link.from_cpm += packet(ord("R"), 3, b"\0\0HI      TXT")
            for _ in range(5):
                m.step()
            r = parse(link.to_cpm)                      # no echo, no result codes
            self.assertEqual(r, [("D", 3, b"hi" + b"\x1a" * 126)])
            link.to_cpm.clear()
            link.from_cpm += b"ATI\r"
            m.step()
            m.step()
            self.assertIn(b"OK", link.to_cpm)
            m.close()
        finally:
            shutil.rmtree(d)


if __name__ == "__main__":
    unittest.main()
