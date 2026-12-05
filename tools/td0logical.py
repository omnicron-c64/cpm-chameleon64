#!/usr/bin/env python3
"""Convert a TD0 to a raw image in logical order (cylinder, head, sector id
ascending), only real tracks (< 40, MFM). usage: td0logical.py in.td0 out.img"""
import sys
src = open(__import__('os').path.join(__import__('os').path.dirname(__file__), 'td0ref.py')).read().replace('\nmain()\n', '\n')
g = {}
exec(compile(src, 'td0ref', 'exec'), g)
raw = open(sys.argv[1], 'rb').read()
body = g['LZHUF'](raw[12:]).expand() if raw[:2] == b'td' else raw[12:]
p = 10 + (body[2] | body[3] << 8) if raw[7] & 0x80 else 0
secs = {}
while True:
    nsec, cyl, head = body[p], body[p + 1], body[p + 2]
    p += 4
    if nsec == 0xFF:
        break
    for _ in range(nsec):
        c, h, sid, sz, fl, scrc = body[p:p + 6]
        p += 6
        size = 128 << sz
        data = b'\xe5' * size
        if not fl & 0x30:
            ln = body[p] | body[p + 1] << 8
            enc = body[p + 2]
            blk = body[p + 3:p + 2 + ln]
            p += 2 + ln
            if enc == 0:
                data = blk[:size]
            elif enc == 1:
                d = bytearray(); q = 0
                while len(d) < size:
                    cnt = blk[q] | blk[q + 1] << 8
                    d += bytes([blk[q + 2], blk[q + 3]]) * cnt; q += 4
                data = bytes(d[:size])
            else:
                d = bytearray(); q = 0
                while len(d) < size:
                    code = blk[q]
                    if code == 0:
                        n = blk[q + 1]; d += blk[q + 2:q + 2 + n]; q += 2 + n
                    else:
                        n = code * 2; d += blk[q + 2:q + 2 + n] * blk[q + 1]; q += 2 + n
                data = bytes(d[:size])
        if cyl < 40 and not head & 0x80 and not fl & 0x40:
            secs[(cyl, head & 1, sid)] = data
out = b''.join(secs[k] for k in sorted(secs))
open(sys.argv[2], 'wb').write(out)
print(len(secs), 'sectors,', len(out), 'bytes')
