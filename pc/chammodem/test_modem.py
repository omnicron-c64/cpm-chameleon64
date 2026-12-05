"""Offline tests for modem.py (no Chameleon needed; uses 127.0.0.1 only).

  python -m unittest test_modem
"""

import socket
import time
import unittest

import modem
from modem import Modem


class FakeLink:
    """Stands in for SerialLink."""
    def __init__(self):
        self.from_cpm = bytearray()
        self.to_cpm = bytearray()
        self.events = []
        self.lines = 4
        self.baud = 9600

    def poll(self):
        d = bytes(self.from_cpm)
        self.from_cpm.clear()
        ev, self.events = self.events, []
        return d, ev

    def write(self, data):
        n = min(len(data), 255)
        self.to_cpm += data[:n]
        return n

    def set_lines(self, dcd=None, ri=None, cts=None, dsr=None):
        for bit, v in ((1, dcd), (2, ri), (4, cts), (8, dsr)):
            if v is not None:
                self.lines = (self.lines | bit) if v else (self.lines & ~bit)

    @property
    def dcd(self):
        return bool(self.lines & 1)

    @property
    def ri(self):
        return bool(self.lines & 2)


class Server:
    """A local TCP server that accepts one connection."""
    def __init__(self):
        self.ls = socket.socket()
        self.ls.bind(("127.0.0.1", 0))
        self.ls.listen(1)
        self.port = self.ls.getsockname()[1]
        self.ls.settimeout(5)

    def accept(self):
        s, _ = self.ls.accept()
        s.settimeout(5)
        return s

    def close(self):
        self.ls.close()


class ModemTest(unittest.TestCase):
    def setUp(self):
        modem.RING_EVERY = 0.2
        modem.RI_TIME = 0.1
        self.link = FakeLink()
        self.m = Modem(self.link, {}, log=lambda msg: None)
        self.socks = []

    def tearDown(self):
        self.m.close()
        for s in self.socks:
            s.close()

    def pump(self, seconds=0.3, until=None):
        t_end = time.monotonic() + seconds
        while time.monotonic() < t_end:
            self.m.step()
            if until and until():
                return True
            time.sleep(0.002)
        return False

    def typed(self, text):
        self.link.from_cpm += text.encode()
        self.pump(0.05)

    def got(self, wait=0.3, want=None):
        if want:
            self.pump(wait, until=lambda: want.encode() in self.link.to_cpm)
        else:
            self.pump(wait)
        out = bytes(self.link.to_cpm).decode("latin-1")
        self.link.to_cpm.clear()
        return out

    def online_raw(self):
        srv = Server()
        self.typed("ATDT raw:127.0.0.1:%d\r" % srv.port)
        remote = srv.accept()
        srv.close()
        self.socks.append(remote)
        self.assertIn("CONNECT 9600", self.got(want="CONNECT"))
        return remote

    # ----- command mode
    def test_at_ok_and_echo(self):
        self.assertEqual(self.got(0.05), "")
        self.typed("AT\r")
        self.assertEqual(self.got(), "AT\r\r\nOK\r\n")
        self.typed("ATE0\r")
        self.got()
        self.typed("AT\r")
        self.assertEqual(self.got(), "\r\nOK\r\n")

    def test_numeric_and_quiet(self):
        self.typed("ATE0V0\r")
        self.assertEqual(self.got(), "ATE0V0\r0\r")     # echoed before E0 took effect
        self.typed("ATQ1\r")
        self.assertEqual(self.got(), "")
        self.typed("ATQ0 K\r")
        self.assertEqual(self.got(), "4\r")

    def test_sregs_and_repeat(self):
        self.typed("ATE0S0=2\r")
        self.got()
        self.typed("ATS0?\r")                           # as a Hayes modem prints it
        self.assertEqual(self.got(), "\r\n002\r\n\r\nOK\r\n")
        self.typed("A/")
        self.assertEqual(self.got(), "\r\n002\r\n\r\nOK\r\n")

    def test_backspace_and_garbage(self):
        self.typed("ATX\b0\r")              # becomes ATX0... no: AT0 -> ERROR
        out = self.got()
        self.assertIn("ERROR", out)
        self.typed("hello\r")               # no AT: ignored
        self.assertEqual(self.got().strip(), "hello")

    def test_init_string(self):
        self.typed("ATZ\r")
        self.typed("AT&FE1V1X4&C1&D2S7=30M1L2\\N3&K3\r")
        self.assertTrue(self.got().endswith("\r\nOK\r\n"))
        self.assertEqual(self.m.s[7], 30)

    # ----- dialling
    def test_dial_data_and_remote_hangup(self):
        self.assertFalse(self.link.dcd)
        remote = self.online_raw()
        self.assertTrue(self.link.dcd)
        self.link.from_cpm += b"hello net"
        self.pump(0.1)
        self.assertEqual(remote.recv(100), b"hello net")
        remote.sendall(b"hello cpm")
        self.assertEqual(self.got(want="cpm"), "hello cpm")
        remote.close()
        self.assertIn("NO CARRIER", self.got(want="NO CARRIER"))
        self.assertFalse(self.link.dcd)
        self.assertEqual(self.m.state, "command")

    def test_dial_refused_is_busy(self):
        srv = Server()
        port = srv.port
        srv.close()
        self.typed("ATDT raw:127.0.0.1:%d\r" % port)
        self.assertIn("BUSY", self.got(3, want="BUSY"))

    def test_unknown_number(self):
        self.typed("ATDT 5551234\r")
        self.assertIn("NO CARRIER", self.got())

    def test_phonebook(self):
        srv = Server()
        self.m.cfg["phonebook"] = {"555-1234": {"host": "127.0.0.1", "port": srv.port,
                                                "type": "raw"}}
        self.typed("ATDT5551234\r")
        self.socks.append(srv.accept())
        srv.close()
        self.assertIn("CONNECT", self.got(want="CONNECT"))

    def test_dial_abort(self):
        # 10.255.255.1 normally does not answer; any key aborts the dial
        self.typed("ATDT raw:10.255.255.1:23\r")
        self.assertEqual(self.m.state, "dialing")
        self.typed("x")
        self.pump(20, until=lambda: self.m.state == "command")
        self.assertIn("NO CARRIER", self.got())

    def test_escape_and_return(self):
        self.typed("ATS12=5\r")           # guard time 0.1 s
        self.got()
        remote = self.online_raw()
        self.pump(0.15)
        self.typed("+++")
        self.assertIn("OK", self.got(0.5, want="OK"))
        self.assertEqual(self.m.state, "command")
        self.assertEqual(remote.recv(10), b"+++")   # a modem passes them on
        self.typed("ATO\r")
        self.assertIn("CONNECT", self.got(want="CONNECT"))
        self.pump(0.15)
        self.typed("+++")
        self.got(0.5, want="OK")
        self.assertEqual(remote.recv(10), b"+++")
        self.typed("ATH0\r")
        out = self.got(want="OK")
        self.assertIn("OK", out)
        self.assertNotIn("NO CARRIER", out)
        self.assertFalse(self.link.dcd)
        remote.settimeout(2)
        self.assertEqual(remote.recv(10), b"")

    def test_plus_inside_data_is_not_escape(self):
        self.typed("ATS12=5\r")
        self.got()
        self.online_raw()
        self.typed("a+++b")
        self.pump(0.3)
        self.assertEqual(self.m.state, "online")

    def test_dtr_drop_hangs_up(self):
        remote = self.online_raw()
        self.link.events.append(("dtr", False))
        self.assertIn("NO CARRIER", self.got(want="NO CARRIER"))
        self.assertFalse(self.m.b.connected)
        remote.settimeout(2)
        self.assertEqual(remote.recv(10), b"")

    # ----- incoming calls
    def test_ring_answer_busy(self):
        self.m.listen(0, "127.0.0.1")
        port = self.m.lsock.getsockname()[1]
        caller = socket.create_connection(("127.0.0.1", port))
        self.socks.append(caller)
        self.assertIn("RING", self.got(1, want="RING"))
        self.assertTrue(self.link.ri)
        self.typed("ATA\r")
        self.assertIn("CONNECT", self.got(want="CONNECT"))
        self.assertTrue(self.link.dcd)
        self.assertFalse(self.link.ri)
        caller.settimeout(2)
        hello = caller.recv(100)
        self.assertIn(b"Ringing", hello)
        second = socket.create_connection(("127.0.0.1", port))
        self.socks.append(second)
        self.pump(0.2)
        second.settimeout(2)
        self.assertIn(b"BUSY", second.recv(100))
        caller.sendall(b"hi")
        self.assertIn("hi", self.got(want="hi"))

    def test_auto_answer(self):
        self.link.events.append(("dtr", True))
        self.typed("ATS0=2\r")
        self.m.listen(0, "127.0.0.1")
        port = self.m.lsock.getsockname()[1]
        self.socks.append(socket.create_connection(("127.0.0.1", port)))
        out = self.got(2, want="CONNECT")
        self.assertEqual(out.count("RING"), 2)
        self.assertIn("CONNECT 9600", out)

    def test_caller_gives_up(self):
        self.m.listen(0, "127.0.0.1")
        port = self.m.lsock.getsockname()[1]
        caller = socket.create_connection(("127.0.0.1", port))
        self.got(1, want="RING")
        caller.close()
        self.pump(0.5, until=lambda: self.m.state == "command")
        self.assertEqual(self.m.state, "command")
        self.assertFalse(self.link.ri)


class FakeChan:
    def __init__(self, parts):
        self.parts = list(parts)
        self.eof_received = self.closed = False

    def settimeout(self, t):
        pass

    def recv_ready(self):
        return bool(self.parts)

    def recv(self, n):
        return self.parts.pop(0)


class SSHFilterTest(unittest.TestCase):
    def test_bracketed_paste_removed(self):
        from sshconn import SSHConn
        parts = [b"a\x1b[?20", b"04hb\x1b", b"[?2004l", b"c\x1b[Kd\x1b"]
        c = SSHConn(None, FakeChan(parts))
        out = b""
        while c.chan.recv_ready():
            out += c.recv() or b""
        self.assertEqual(out, b"abc\x1b[Kd")
        self.assertEqual(c.held, b"\x1b")


if __name__ == "__main__":
    unittest.main()
