"""Offline tests for telnet.py and bridge.py (no Chameleon needed).

  python -m unittest test_bridge
"""

import socket
import time
import unittest

from bridge import Bridge
from telnet import Telnet, IAC, WILL, WONT, DO, DONT, SB, SE


class FakeLink:
    """Stands in for SerialLink: a 255-byte receive buffer and a send queue."""
    def __init__(self):
        self.from_cpm = bytearray()
        self.to_cpm = bytearray()
        self.room = 255
        self.events = []
        self.dcd = False

    def poll(self):
        d = bytes(self.from_cpm)
        self.from_cpm.clear()
        ev, self.events = self.events, []
        return d, ev

    def write(self, data):
        n = min(len(data), self.room - len(self.to_cpm))
        self.to_cpm += data[:n]
        return n

    def set_lines(self, dcd=None, **kw):
        if dcd is not None:
            self.dcd = dcd


class TelnetTest(unittest.TestCase):
    def test_options(self):
        t = Telnet()
        out, back = t.receive(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24]) + b"hi")
        self.assertEqual(out, b"hi")
        self.assertEqual(back, bytes([IAC, DO, 1, IAC, DO, 3, IAC, WONT, 24]))
        # the same request again is not answered again
        self.assertEqual(t.receive(bytes([IAC, WILL, 1]))[1], b"")

    def test_split_and_escapes(self):
        t = Telnet()
        out = b""
        for b in bytes([65, IAC]) + bytes([IAC, 66, 13, 0, 67, IAC, SB, 24, 1, IAC, SE, 68]):
            out += t.receive(bytes([b]))[0]
        self.assertEqual(out, b"A\xffB\rCD")

    def test_send(self):
        t = Telnet()
        self.assertEqual(t.send(b"a\rb\r\n\xff"), b"a\r\0b\r\n\xff\xff")
        t.binary = True
        self.assertEqual(t.send(b"a\r"), b"a\r")


class BridgeTest(unittest.TestCase):
    def setUp(self):
        self.link = FakeLink()
        self.b = Bridge(self.link, log=lambda m: None)
        self.a, s = socket.socketpair()
        self.b.attach(s, telnet=False)

    def tearDown(self):
        self.a.close()
        self.b.hangup()

    def pump(self, n=50):
        for _ in range(n):
            self.b.step()
            time.sleep(0.001)

    def test_both_ways(self):
        self.assertTrue(self.link.dcd)
        self.link.from_cpm += b"hello net"
        self.pump()
        self.assertEqual(self.a.recv(100), b"hello net")
        self.a.sendall(b"hello cpm")
        self.pump()
        self.assertEqual(bytes(self.link.to_cpm), b"hello cpm")

    def test_backpressure(self):
        big = bytes(range(256)) * 40          # 10 KB, CP/M takes 255 at a time
        self.a.sendall(big)
        got = bytearray()
        t_end = time.monotonic() + 5
        while time.monotonic() < t_end:
            if not self.b.step():
                time.sleep(0.001)
            got += self.link.to_cpm
            self.link.to_cpm.clear()
            if len(got) == len(big):
                break
        self.assertEqual(bytes(got), big)

    def test_dtr_drop_hangs_up(self):
        self.link.events.append(("dtr", False))
        self.pump(2)
        self.assertFalse(self.b.connected)
        self.assertFalse(self.link.dcd)

    def test_remote_close(self):
        self.a.close()
        self.pump(5)
        self.assertFalse(self.b.connected)
        self.assertFalse(self.link.dcd)


if __name__ == "__main__":
    unittest.main()
