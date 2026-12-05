#!/usr/bin/env python3
"""List / extract a C128 CP/M .d81 with the BIOS phase A mapping:
1 KB sector (track t, sector s) at (t' * 5 + s) KB, t' = t + (t >= 78);
DPB 1024,5,159,2048,128,0 (2 KB blocks, 16-bit block numbers, 128 entries).
usage: d81ext.py image.d81 [outdir]"""
import os, sys
img = open(sys.argv[1], 'rb').read()

def ksec(k):
    t, s = divmod(k, 5)
    tp = t + (1 if t >= 78 else 0)
    o = (tp * 5 + s) * 1024
    return img[o:o + 1024]

def block(b):
    return ksec(2 * b) + ksec(2 * b + 1)

d = block(0) + block(1)
files = {}
for i in range(128):
    e = d[i * 32:(i + 1) * 32]
    if e[0] > 15:
        continue
    name = bytes(c & 0x7F for c in e[1:9]).decode().strip() + '.' + bytes(c & 0x7F for c in e[9:12]).decode().strip()
    ext = e[12] + 32 * e[14]
    ptrs = [e[16 + 2 * j] | e[17 + 2 * j] << 8 for j in range(8)]
    files.setdefault((e[0], name), []).append((ext, e[15], [p for p in ptrs if p]))
for (u, name), exts in sorted(files.items()):
    data = b''
    last = max(x[0] for x in exts)
    for ext, rc, blocks in sorted(exts):
        chunk = b''.join(block(b) for b in blocks)
        data += chunk[:rc * 128] if ext == last else chunk
    print(f'{u:2} {name:13} {len(data):7}  {data[:4].hex()}')
    if len(sys.argv) > 2:
        os.makedirs(sys.argv[2], exist_ok=True)
        open(os.path.join(sys.argv[2], name), 'wb').write(data)
