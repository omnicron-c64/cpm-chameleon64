"""Minimal telnet client/server option handling for a serial byte stream.

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

Removes telnet commands from received data and answers option requests: the remote
may echo and suppress go-ahead (what BBSes ask for); everything else is refused.
Outgoing data has IAC doubled and a bare CR sent as CR NUL (RFC 854) unless the
remote agreed to binary mode.
"""

IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
OPT_BINARY, OPT_ECHO, OPT_SGA = 0, 1, 3


class Telnet:
    def __init__(self, server=False):
        self.server = server
        self.state = 0          # 0 data, 1 after IAC, 2 after WILL/WONT/DO/DONT, 3 in SB, 4 SB+IAC
        self.verb = 0
        self.binary = False
        self.last_cr = False
        self.replied = set()

    def greeting(self):
        """Bytes to send when a call starts (as server: we echo, no go-ahead)."""
        if self.server:
            return bytes([IAC, WILL, OPT_ECHO, IAC, WILL, OPT_SGA, IAC, DO, OPT_SGA])
        return b""

    def _answer(self, verb, opt):
        if verb in (WILL, WONT):
            ok = verb == WILL and opt in (OPT_ECHO, OPT_SGA, OPT_BINARY)
            if verb == WILL and opt == OPT_BINARY:
                self.binary = True
            reply = DO if ok else DONT
        else:
            ok = verb == DO and opt in (OPT_SGA, OPT_BINARY) or (
                self.server and verb == DO and opt == OPT_ECHO)
            reply = WILL if ok else WONT
        key = (reply, opt)
        if key in self.replied:            # answer each option once (no loops)
            return b""
        self.replied.add(key)
        return bytes([IAC, reply, opt])

    def receive(self, data):
        """Network bytes -> (bytes for the serial port, bytes to send back)."""
        out = bytearray()
        back = bytearray()
        for b in data:
            st = self.state
            if st == 0:
                if b == IAC:
                    self.state = 1
                elif self.last_cr and b == 0 and not self.binary:
                    pass                       # CR NUL -> CR
                else:
                    out.append(b)
                self.last_cr = b == 13
            elif st == 1:
                if b == IAC:
                    out.append(IAC)
                    self.state = 0
                elif b in (WILL, WONT, DO, DONT):
                    self.verb = b
                    self.state = 2
                elif b == SB:
                    self.state = 3
                else:
                    self.state = 0             # NOP, GA, AYT, ...: ignored
            elif st == 2:
                back += self._answer(self.verb, b)
                self.state = 0
            elif st == 3:
                if b == IAC:
                    self.state = 4
            elif st == 4:
                self.state = 0 if b == SE else 3
        return bytes(out), bytes(back)

    def send(self, data):
        """Serial bytes -> network bytes."""
        out = bytearray()
        for b in data:
            if b == IAC:
                out += b"\xff\xff"
            else:
                out.append(b)
                if b == 13 and not self.binary:
                    out.append(0)
        if not self.binary:
            # CR LF from the serial side must stay CR LF, not CR NUL LF
            out = out.replace(b"\r\0\n", b"\r\n")
        return bytes(out)
