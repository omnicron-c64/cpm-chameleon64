#!/usr/bin/env python3
"""End-to-end test of PCGET / PCPUT against ChamModem's file service.

Builds a copy of RunCPM whose ports 04h / 06h / E8h (the SIO data, status and line
ports) go over a TCP connection on 127.0.0.1 to this script, which runs the real
modem.py + filesvc.py on that link. Assembles util/pcget.asm and util/pcput.asm, runs
them under RunCPM and checks the files on both sides, including a damaged answer that
must be asked again.

  tools/pctest.py [RunCPM source dir]     (default /root/cpm3dl/RunCPM)
"""

import os
import random
import shutil
import socket
import subprocess
import sys
import threading
import time

C = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(C, "pc", "chammodem"))
from modem import Modem  # noqa: E402

SRC = sys.argv[1] if len(sys.argv) > 1 else "/root/cpm3dl/RunCPM"
T = "/tmp/pctest"

PORTS = r'''
#include <sys/socket.h>
#include <netinet/in.h>
static int ser_fd = -1, ser_have = 0;
static uint8 ser_byte;
static void _HardwareInit(void) {
    char *p = getenv("RCPM_SER");
    struct sockaddr_in a;
    if (!p) return;
    ser_fd = socket(AF_INET, SOCK_STREAM, 0);
    memset(&a, 0, sizeof a);
    a.sin_family = AF_INET;
    a.sin_port = htons(atoi(p));
    a.sin_addr.s_addr = htonl(0x7F000001);
    if (connect(ser_fd, (struct sockaddr *)&a, sizeof a)) ser_fd = -1;
}
static void ser_poll(void) {
    if (ser_fd >= 0 && !ser_have && recv(ser_fd, &ser_byte, 1, MSG_DONTWAIT) == 1)
        ser_have = 1;
}
static void _HardwareOut(const uint32 Port, const uint32 Value) {
    uint8 b = Value;
    if (Port == 4 && ser_fd >= 0) send(ser_fd, &b, 1, 0);
}
static uint32 _HardwareIn(const uint32 Port) {
    if (Port == 6) { ser_poll(); return (ser_have ? 1 : 0) | 4; }
    if (Port == 4) { ser_poll(); ser_have = 0; return ser_byte; }
    if (Port == 0xE8) return ser_fd >= 0 ? 0x1F : 0xFF;
    return 0;
}
'''


def build_runcpm():
    exe = os.path.join(T, "rcpm", "RunCPM", "RunCPM")
    if os.path.exists(exe):
        return exe
    shutil.rmtree(os.path.join(T, "rcpm"), ignore_errors=True)
    shutil.copytree(SRC, os.path.join(T, "rcpm"), ignore=shutil.ignore_patterns("*.o", "A", "B"))
    h = os.path.join(T, "rcpm", "RunCPM", "abstraction_posix.h")
    s = open(h).read()
    a = s.index("static void _HardwareInit(void) {")
    b = s.index("/* Host initialization functions */")
    open(h, "w").write(s[:a] + PORTS + "\n" + s[b:])
    d = os.path.join(T, "rcpm", "RunCPM")
    subprocess.run(["make", "-f", "Makefile.posix", "clean"], cwd=d, capture_output=True)
    r = subprocess.run(["make", "-f", "Makefile.posix", "CCP=DR"], cwd=d,
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit("RunCPM build failed:\n" + r.stderr[-2000:])
    return exe


class SockLink:
    """SerialLink's interface on a socket; can damage one byte going to CP/M."""
    def __init__(self, sock):
        self.s = sock
        self.s.setblocking(False)
        self.baud = 9600
        self.sent = 0
        self.damage_at = None

    def poll(self):
        try:
            d = self.s.recv(4096)
        except BlockingIOError:
            d = b""
        return d, []

    def write(self, data):
        data = bytearray(data)
        if self.damage_at is not None and self.sent <= self.damage_at < self.sent + len(data):
            data[self.damage_at - self.sent] ^= 0x55
            self.damage_at = None
        self.s.setblocking(True)
        self.s.sendall(data)
        self.s.setblocking(False)
        self.sent += len(data)
        return len(data)

    def set_lines(self, **kw):
        pass


def run_cpm(exe, cmds, folder, damage_at=None, timeout=60):
    """Run the CP/M commands with a modem serving folder; returns RunCPM's output."""
    ls = socket.socket()
    ls.bind(("127.0.0.1", 0))
    ls.listen(1)
    env = dict(os.environ, RCPM_SER=str(ls.getsockname()[1]))
    p = subprocess.Popen([exe], cwd=T, env=env, stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    ls.settimeout(10)
    conn, _ = ls.accept()
    link = SockLink(conn)
    link.damage_at = damage_at
    m = Modem(link, {"folder": folder}, log=lambda s: None)
    stop = threading.Event()

    def serve():
        while not stop.is_set():
            if not m.step():
                time.sleep(0.001)
    th = threading.Thread(target=serve)
    th.start()
    out = b""
    try:
        time.sleep(0.5)
        for c in cmds:
            p.stdin.write(c.encode() + b"\r")
            p.stdin.flush()
            time.sleep(0.3)
        p.stdin.write(b"EXIT\r")
        p.stdin.flush()
        out = p.communicate(timeout=timeout)[0]
    except subprocess.TimeoutExpired:
        p.kill()
        out = p.communicate()[0]
    finally:
        stop.set()
        th.join()
        conn.close()
        ls.close()
    return out.decode("latin-1"), m


def main():
    os.makedirs(T, exist_ok=True)
    exe = build_runcpm()
    for d in ("A/0", "B/0", "src", "pc"):
        shutil.rmtree(os.path.join(T, d), ignore_errors=True)
        os.makedirs(os.path.join(T, d))
    for n in ("pcget", "pcput"):
        shutil.copy(os.path.join(C, "util", n + ".asm"), os.path.join(T, "src"))
    shutil.copy(os.path.join(C, "util", "pcxfer.inc"), os.path.join(T, "src"))
    for n in ("pcget", "pcput"):
        r = subprocess.run(["z80asm", "-o", "%s/A/0/%s.COM" % (T, n.upper()), n + ".asm"],
                           cwd=os.path.join(T, "src"), capture_output=True, text=True)
        if r.returncode or r.stderr.strip():
            sys.exit("z80asm %s:\n%s" % (n, r.stderr))
    import zipfile                                  # RunCPM's EXIT.COM ends a run
    with zipfile.ZipFile(os.path.join(SRC, "DISK", "A0.zip")) as z:
        for n in z.namelist():
            if n.upper().endswith("/EXIT.COM") or n.upper() == "EXIT.COM":
                with open(os.path.join(T, "A/0/EXIT.COM"), "wb") as f:
                    f.write(z.read(n))
    for f in os.listdir(os.path.dirname(exe) + "/../CCP"):
        if f.startswith("CCP-DR"):
            shutil.copy(os.path.join(os.path.dirname(exe), "..", "CCP", f), T)

    rnd = random.Random(64)
    pc = os.path.join(T, "pc")
    files = {"BIG.COM": bytes(rnd.randrange(256) for _ in range(9000)),
             "ONEK.BIN": bytes(rnd.randrange(256) for _ in range(1024)),
             "EMPTY.DAT": b"",
             "notes.txt": b"Hello from the PC\r\n" * 3,
             "skip.html": b"not 8.3"}
    for n, d in files.items():
        with open(os.path.join(pc, n), "wb") as f:
            f.write(d)
    with open(os.path.join(T, "B/0/OLD.TXT"), "wb") as f:
        f.write(b"old text\r\n" + b"\x1a" * 118)
    with open(os.path.join(T, "B/0/PROG.COM"), "wb") as f:
        prog = bytes(rnd.randrange(256) for _ in range(5 * 1024 + 384))
        f.write(prog)
    with open(os.path.join(T, "A/0/BIG.COM"), "wb") as f:
        f.write(b"to be replaced" * 100)

    fails = []

    def check(what, ok):
        print("%-50s %s" % (what, "ok" if ok else "FAILED"))
        if not ok:
            fails.append(what)

    def cpm(name, drive="A"):
        path = os.path.join(T, drive, "0", name)
        return open(path, "rb").read() if os.path.exists(path) else None

    def pad(d):
        return d + b"\x1a" * (-len(d) % 128)

    t0 = time.monotonic()
    out, m = run_cpm(exe, ["PCGET *.COM", "PCGET B:*.*", "PCGET NOPE.COM", "PCGET"], pc)
    dt = time.monotonic() - t0
    print(out[-1500:])
    check("PCGET *.COM replaced A:BIG.COM", cpm("BIG.COM") == pad(files["BIG.COM"]))
    check("PCGET B:*.* copied 4 files", all(
        cpm(n.upper(), "B") == pad(files[n])
        for n in ("BIG.COM", "ONEK.BIN", "EMPTY.DAT", "notes.txt")))
    check("no .$$$ left", not any(f.endswith("$$$") for d in ("A/0", "B/0")
                                  for f in os.listdir(os.path.join(T, d))))
    check("missing file reported", "No matching file in the PC folder" in out)
    check("usage shown", "PCGET name.ext" in out)
    check("1 + 4 files copied", "1 file(s) copied" in out and "4 file(s) copied" in out)

    out, m = run_cpm(exe, ["PCPUT B:*.TXT", "PCPUT B:PROG.COM", "PCPUT NOPE.COM"], pc)
    print(out[-1000:])
    with open(os.path.join(pc, "notes.txt"), "rb") as f:
        notes = f.read()
    check("PCPUT text cut at ^Z, same PC file replaced",
          notes == files["notes.txt"] and "NOTES.TXT" not in os.listdir(pc))
    with open(os.path.join(pc, "OLD.TXT"), "rb") as f:
        check("PCPUT OLD.TXT", f.read() == b"old text\r\n")
    with open(os.path.join(pc, "PROG.COM"), "rb") as f:
        check("PCPUT PROG.COM (binary, whole records)", f.read() == prog)
    check("no .part left", not any(f.endswith(".part") for f in os.listdir(pc)))
    check("missing CP/M file reported", "No matching file" in out)

    # a damaged answer: byte 3000 of what goes to CP/M (inside BIG.COM's data)
    os.remove(os.path.join(T, "A/0/BIG.COM"))
    out, m = run_cpm(exe, ["PCGET BIG.COM"], pc, damage_at=3000)
    print(out[-400:])
    check("damaged block asked again", m.link.damage_at is None
          and cpm("BIG.COM") == pad(files["BIG.COM"]))
    print("first run %.1f s" % dt)
    if fails:
        sys.exit("%d check(s) failed" % len(fails))
    print("all checks passed")


if __name__ == "__main__":
    main()
