#!/usr/bin/env python3
"""Convert a Teledisk image to ImageDisk (.IMD), track for track, to test
IMGWRITE's IMD reader against the same data.  usage: td0toimd.py in.td0 out.imd"""
import sys
src = open(__import__('os').path.join(__import__('os').path.dirname(__file__), 'td0ref.py')).read().replace('\nmain()\n', '\n')
g = {}
exec(compile(src, 'td0ref', 'exec'), g)
raw = open(sys.argv[1], 'rb').read()
body = g['LZHUF'](raw[12:]).expand() if raw[:2] == b'td' else raw[12:]
p = 10 + (body[2] | body[3] << 8) if raw[7] & 0x80 else 0
out = bytearray(b'IMD 1.18: converted from %s by td0toimd.py\r\n\x1a' % sys.argv[1].encode())
while True:
    nsec, cyl, head = body[p], body[p + 1], body[p + 2]
    p += 4
    if nsec == 0xFF:
        break
    secs = []
    for _ in range(nsec):
        c, h, sid, sz, fl, scrc = body[p:p + 6]
        p += 6
        size = 128 << sz
        data = None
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
        secs.append((c, h, sid, sz, fl, data))
    mode = 2 if head & 0x80 else 5
    sz = secs[0][3] if secs else 2
    cmap = any(s[0] != cyl for s in secs)
    hmap = any(s[1] != (head & 1) for s in secs)
    out += bytes([mode, cyl, (head & 1) | (0x80 if cmap else 0) | (0x40 if hmap else 0), nsec, sz])
    out += bytes(s[2] for s in secs)
    if cmap:
        out += bytes(s[0] for s in secs)
    if hmap:
        out += bytes(s[1] for s in secs)
    for c, h, sid, ssz, fl, data in secs:
        if data is None:
            out.append(0)
        elif len(set(data)) == 1:
            out += bytes([6 if fl & 2 else 2, data[0]])
        else:
            out.append(5 if fl & 2 else 1)
            out += data
open(sys.argv[2], 'wb').write(out)
print(sys.argv[2], len(out), 'bytes')
