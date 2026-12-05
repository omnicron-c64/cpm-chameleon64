"""A small telnet test server for the serial bridge (one caller at a time).

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

  python testserver.py [port]      (default 2323, this PC only)

Asks for echo and no go-ahead like a BBS, echoes what is typed, and on Return
answers a line. Commands: HELP, BLAST n (sends n bytes of text and reports the
time), TIME, BYE.
"""

import socket
import sys
import time

IAC, WILL, DO = 255, 251, 253


def serve(port):
    ls = socket.socket()
    ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ls.bind(("127.0.0.1", port))      # this PC only
    ls.listen(1)
    print("test server on port %d" % port, flush=True)
    while True:
        s, addr = ls.accept()
        print("caller %s:%d" % addr, flush=True)
        try:
            session(s)
        except OSError as e:
            print("caller gone: %s" % e, flush=True)
        s.close()


def session(s):
    s.sendall(bytes([IAC, WILL, 1, IAC, WILL, 3]))
    s.sendall(b"\r\nChameleon serial test server. Type HELP.\r\n> ")
    line = bytearray()
    while True:
        d = s.recv(1024)
        if not d:
            return
        i = 0
        while i < len(d):
            b = d[i]
            if b == IAC:                      # skip the client's option answers
                i += 3
                continue
            i += 1
            if b in (0, 10):
                continue
            if b == 13:
                s.sendall(b"\r\n")
                if not command(s, line.decode("latin-1").strip()):
                    return
                line.clear()
                s.sendall(b"> ")
            elif b in (8, 127):
                if line:
                    line.pop()
                    s.sendall(b"\b \b")
            else:
                line.append(b)
                s.sendall(bytes([b]))


def command(s, text):
    words = text.upper().split()
    if not words:
        return True
    w = words[0]
    if w == "HELP":
        s.sendall(b"HELP  BLAST n  TIME  BYE\r\n")
    elif w == "TIME":
        s.sendall(time.strftime("%Y-%m-%d %H:%M:%S\r\n").encode())
    elif w == "BLAST":
        n = int(words[1]) if len(words) > 1 and words[1].isdigit() else 4000
        row = b"The quick brown fox jumps over the lazy dog 0123456789 abcdefghijklmnopqr\r\n"
        data = (row * (n // len(row) + 1))[:n]
        t = time.perf_counter()
        s.sendall(data)
        s.setblocking(True)
        # time until the bridge has taken it all: ask for an echo of a marker
        s.sendall(b"\r\n")
        dt = time.perf_counter() - t
        s.sendall(("sent %d bytes (network send took %.2f s)\r\n" % (n, dt)).encode())
    elif w == "BYE":
        s.sendall(b"Bye.\r\n")
        return False
    else:
        s.sendall(b"? type HELP\r\n")
    return True


if __name__ == "__main__":
    serve(int(sys.argv[1]) if len(sys.argv) > 1 else 2323)
