"""GUI smoke test in demo mode (needs a display; skipped without one).

  python -m unittest test_gui
"""

import os
import socket
import tempfile
import time
import unittest


def have_display():
    try:
        import tkinter as tk
        r = tk.Tk()
        r.destroy()
        return True
    except Exception:
        return False


@unittest.skipUnless(have_display(), "no display")
class GuiTest(unittest.TestCase):
    def setUp(self):
        import tkinter as tk
        from chammodem import App

        s = socket.socket()
        s.bind(("127.0.0.1", 0))
        free = s.getsockname()[1]
        s.close()

        class Args:
            demo = True
            listen = free
            bind = "127.0.0.1"
            verbose = False
            config = os.path.join(tempfile.mkdtemp(), "cm.json")
        self.root = tk.Tk()
        self.app = App(self.root, Args)

    def tearDown(self):
        self.app.quit()

    def run_for(self, seconds, until=None):
        t_end = time.monotonic() + seconds
        while time.monotonic() < t_end:
            self.root.update()
            if until and until():
                return True
            time.sleep(0.005)
        return False

    def typed(self, text):
        self.app.v_send.set(text)
        self.app.send_line()

    def term(self):
        return self.app.term.get("1.0", "end")

    def test_at_and_dial(self):
        self.typed("AT")
        self.assertTrue(self.run_for(2, lambda: "OK" in self.term()))
        ls = socket.socket()
        ls.bind(("127.0.0.1", 0))
        ls.listen(1)
        self.typed("ATDT raw:127.0.0.1:%d" % ls.getsockname()[1])
        self.run_for(0.5)
        ls.settimeout(5)
        remote, _ = ls.accept()
        ls.close()
        self.assertTrue(self.run_for(3, lambda: "CONNECT" in self.term()))
        self.run_for(0.3)
        self.assertIn("online", self.app.v_state.get())
        self.assertEqual(self.app.lamps["DCD"].cget("bg"), "#40d040")
        remote.sendall(b"hello from net\r\n")
        self.assertTrue(self.run_for(2, lambda: "hello from net" in self.term()))
        self.app.hangup()
        self.assertTrue(self.run_for(2, lambda: "NO CARRIER" in self.term()))
        remote.close()

    def test_incoming_ring(self):
        port = self.app.modem.lsock.getsockname()[1]
        c = socket.create_connection(("127.0.0.1", port))
        self.assertTrue(self.run_for(3, lambda: "RING" in self.term()))
        self.typed("ATA")
        self.assertTrue(self.run_for(2, lambda: "CONNECT" in self.term()))
        c.close()

    def test_phonebook_and_release(self):
        self.app.cfg.setdefault("phonebook", {})["test"] = {"host": "127.0.0.1",
                                                           "port": 2323}
        self.app.save_cfg()
        self.app.pb_fill()
        self.assertEqual(self.app.pb.get_children(), ("test",))
        self.app.toggle_usb()
        self.assertIsNone(self.app.modem)
        self.assertEqual(self.app.v_usb.get(), "USB: released")
        self.app.toggle_usb()
        self.assertIsNotNone(self.app.modem)


if __name__ == "__main__":
    unittest.main()
