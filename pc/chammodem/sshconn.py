"""SSH sessions for the modem (optional: needs paramiko, `pip install paramiko`).

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

Host keys: the system's known_hosts is read; a host not in it is accepted the first
time and its key saved to ~/.chammodem_known_hosts. A changed key is refused.
"""

import os
import socket

KNOWN_HOSTS = os.path.join(os.path.expanduser("~"), ".chammodem_known_hosts")


class AuthError(OSError):
    pass


class SSHConn:
    """A paramiko shell channel behind the bridge's connection interface."""

    # bash's readline turns bracketed paste on for every terminal type but "dumb";
    # CP/M terminals would show these as text, so they are taken out.
    DROP = (b"\x1b[?2004h", b"\x1b[?2004l")

    def __init__(self, client, chan):
        self.client = client
        self.chan = chan
        self.held = b""
        chan.settimeout(0.0)

    def readable(self):
        c = self.chan
        return c.recv_ready() or c.eof_received or c.closed

    def _filter(self, data):
        data = self.held + data
        for seq in self.DROP:
            data = data.replace(seq, b"")
        # keep back a tail that could be the start of a sequence split across reads
        self.held = b""
        i = data.rfind(b"\x1b")
        if i >= 0 and len(data) - i < len(self.DROP[0]) and \
                any(s.startswith(data[i:]) for s in self.DROP):
            data, self.held = data[:i], data[i:]
        return data

    def recv(self):
        c = self.chan
        if c.recv_ready():
            try:
                return self._filter(c.recv(4096)) or None
            except socket.timeout:
                return None
        if c.eof_received or c.closed:
            return b""
        return None

    def send(self, data):
        if not self.chan.send_ready():
            return 0
        try:
            return self.chan.send(data)
        except socket.timeout:
            return 0

    def close(self):
        try:
            self.chan.close()
        finally:
            self.client.close()


def available():
    try:
        import paramiko  # noqa: F401
        return True
    except ImportError:
        return False


def connect(host, port=22, user=None, password=None, key=None, timeout=15,
            term="adm31", width=80, height=24, log=print):
    try:
        import paramiko
    except ImportError:
        raise OSError("SSH needs paramiko: pip install paramiko")
    client = paramiko.SSHClient()
    try:
        client.load_system_host_keys()
    except OSError:
        pass
    if os.path.exists(KNOWN_HOSTS):
        client.load_host_keys(KNOWN_HOSTS)
    known = client.get_host_keys()
    name = host if port == 22 else "[%s]:%d" % (host, port)
    first = name not in known and host not in known
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    try:
        client.connect(host, port=port, username=user, password=password,
                       key_filename=key, timeout=timeout, banner_timeout=timeout,
                       auth_timeout=timeout, look_for_keys=key is None and not password,
                       allow_agent=not password)
    except paramiko.BadHostKeyException:
        client.close()
        raise OSError("the host key of %s has changed; refusing (see %s)"
                      % (host, KNOWN_HOSTS))
    except paramiko.AuthenticationException:
        client.close()
        raise AuthError("SSH login to %s failed" % host)
    except paramiko.SSHException as e:
        client.close()
        raise OSError("SSH: %s" % e)
    if first:
        client.save_host_keys(KNOWN_HOSTS)
        log("new SSH host %s: key saved to %s" % (name, KNOWN_HOSTS))
    chan = client.invoke_shell(term=term, width=width, height=height)
    return SSHConn(client, chan)
