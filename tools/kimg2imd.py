#!/usr/bin/env python3
"""Raw Kaypro II/4 image (logical order) -> ImageDisk .IMD with the real
Kaypro track layout (sector order 0 8 3 6 1 9 4 7 2 5, side 2 ids 10-19).
usage: kimg2imd.py in.img out.imd ["comment"]"""
import sys
d = open(sys.argv[1], 'rb').read()
ds = len(d) == 409600
assert len(d) in (204800, 409600), 'not a Kaypro II/4 image'
skew = [0, 8, 3, 6, 1, 9, 4, 7, 2, 5]
note = sys.argv[3] if len(sys.argv) > 3 else 'converted from ' + sys.argv[1].split('/')[-1]
out = bytearray(b'IMD 1.18: 04/12/2026 00:00:00\r\n' + note.encode() + b'\r\n\x1a')
for cyl in range(40):
    for h in ((0, 1) if ds else (0,)):
        t = cyl * 2 + h if ds else cyl
        out += bytes([5, cyl, h, 10, 2])                 # 250 kbit/s MFM, 10 x 512
        out += bytes(s + (10 if h else 0) for s in skew)
        for s in skew:
            sec = d[(t * 10 + s) * 512:(t * 10 + s) * 512 + 512]
            if len(set(sec)) == 1:
                out += bytes([2, sec[0]])                # compressed
            else:
                out += b'\x01' + sec
open(sys.argv[2], 'wb').write(out)
print(sys.argv[2], len(out), 'bytes,', 'double' if ds else 'single', 'sided')
