#!/usr/bin/env python3
"""PSF1 console font -> 256 x 16 bytes hex for $readmemh, laid out by code point.

mkfont.py <font.psf.gz> <out.hex>
Code points 0x20-0x7E (ASCII) and 0xA0-0xFF (Latin-1) come from the font's
Unicode table; 0x00-0x1F and 0x80-0x9F get box-drawing/block glyphs if present.
"""
import gzip, sys

src, out = sys.argv[1], sys.argv[2]
d = gzip.open(src).read() if src.endswith('.gz') else open(src, 'rb').read()
assert d[0] == 0x36 and d[1] == 0x04, "not PSF1"
mode, h = d[2], d[3]
assert h == 16, "need an 8x16 font"
n = 512 if mode & 1 else 256
glyphs = [d[4 + i * h: 4 + (i + 1) * h] for i in range(n)]

# Unicode table: per glyph, uint16 code points terminated by 0xFFFF (0xFFFE starts sequences)
uni = {}
if mode & 2:
    p = 4 + n * h
    for g in range(n):
        seq = False
        while True:
            u = d[p] | (d[p + 1] << 8); p += 2
            if u == 0xFFFF: break
            if u == 0xFFFE: seq = True; continue
            if not seq and u not in uni: uni[u] = g

# extra glyphs for the control-code slots: CP437-style line drawing / blocks
extra = {0x01: 0x263A, 0x02: 0x263B, 0x03: 0x2665, 0x04: 0x2666, 0x05: 0x2663, 0x06: 0x2660,
         0x07: 0x2022, 0x0F: 0x263C, 0x10: 0x25BA, 0x11: 0x25C4, 0x18: 0x2191, 0x19: 0x2193,
         0x1A: 0x2192, 0x1B: 0x2190,
         0x80: 0x2500, 0x81: 0x2502, 0x82: 0x250C, 0x83: 0x2510, 0x84: 0x2514, 0x85: 0x2518,
         0x86: 0x251C, 0x87: 0x2524, 0x88: 0x252C, 0x89: 0x2534, 0x8A: 0x253C, 0x8B: 0x2550,
         0x8C: 0x2551, 0x8D: 0x2554, 0x8E: 0x2557, 0x8F: 0x255A, 0x90: 0x255D, 0x91: 0x2588,
         0x92: 0x2591, 0x93: 0x2592, 0x94: 0x2593, 0x95: 0x2580, 0x96: 0x2584, 0x97: 0x258C,
         0x98: 0x2590}

blank = bytes(h)
rom = []
missing = []
for cp in range(256):
    u = extra.get(cp, cp)
    if cp < 0x20 and cp not in extra or (0x7F <= cp < 0xA0 and cp not in extra):
        rom.append(blank); continue
    g = uni.get(u)
    if g is None:
        missing.append(cp); rom.append(blank)
    else:
        rom.append(glyphs[g])

with open(out, 'w') as f:
    for gl in rom:
        for b in gl:
            f.write('%02x\n' % b)
print(f"{out}: 256 glyphs, missing {len(missing)}: {' '.join('%02x' % c for c in missing)}")
