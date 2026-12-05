#!/usr/bin/env python3
"""List / extract a C64 CP/M .d64 with the BIOS mapping: 17 x 256-byte sectors
per CP/M track, 3 reserved tracks, physical track = T (+1 from 18 on, the CBM
directory track), GCR .d64 layout; 1 KB blocks, 64 entries (dpb$c64$cpm).
usage: c64ext.py image.d64 [outdir]"""
import os, sys
img = open(sys.argv[1], 'rb').read()

def spt(t):
    return 21 if t <= 17 else 19 if t <= 24 else 18 if t <= 30 else 17

def sector(T, s):
    p = T + (1 if T >= 18 else 0)
    L = sum(spt(x) for x in range(1, p)) + s
    return img[L * 256:L * 256 + 256]

def data(pos, n):                      # bytes of the CP/M data area (after OFF 3)
    out = b''
    while n > 0:
        T = 3 + pos // (17 * 256)
        w = pos % (17 * 256)
        s, o = divmod(w, 256)
        k = min(n, 256 - o)
        out += sector(T, s)[o:o + k]
        pos += k
        n -= k
    return out

d = data(0, 2048)                      # directory: blocks 0-1
files = {}
for i in range(64):
    e = d[i * 32:(i + 1) * 32]
    if e[0] > 15:
        continue
    name = bytes(c & 0x7F for c in e[1:9]).decode('latin-1').strip() + '.' + bytes(c & 0x7F for c in e[9:12]).decode('latin-1').strip()
    ext = e[12] + 32 * e[14]
    files.setdefault((e[0], name), []).append((ext, e[15], [b for b in e[16:32] if b]))
for (u, name), exts in sorted(files.items()):
    last = max(x[0] for x in exts)
    blob = b''
    for ext, rc, blocks in sorted(exts):
        chunk = b''.join(data(b * 1024, 1024) for b in blocks)
        blob += chunk[:rc * 128] if ext == last else chunk
    print(f'{u:2} {name:13} {len(blob):6}  {blob[:4].hex()}')
    if len(sys.argv) > 2:
        os.makedirs(sys.argv[2], exist_ok=True)
        open(os.path.join(sys.argv[2], name), 'wb').write(blob)
