#!/usr/bin/env python3
"""Render the GDC log of the SIM build of the GSX driver (GDCLOG.BIN).

gsxsim.py <GDCLOG.BIN> <out-prefix> [--sheet sheet.png]

The log is a sequence of (kind, value) byte pairs written by gsx/ddcham.asm with
SIM = 1: 1 command, 2 parameter, 3 colour, 4 plane enable, 5 read plane, 6 layer
control, 7 palette index, 8 palette data, 9 marker (1 open, 2 close, 3 clear
workstation); 0 = padding. The commands run through the reference model
tools/gdcmodel.py; every Close Workstation (and the end of the log) writes
<out-prefix>NN.png with the palette in effect.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gdcmodel import GDC, PALETTE
from PIL import Image

log, prefix = sys.argv[1], sys.argv[2]
sheet = sys.argv[sys.argv.index('--sheet') + 1] if '--sheet' in sys.argv else None
data = open(log, 'rb').read()

g = GDC()
pal = [((v >> 8) & 15, (v >> 4) & 15, v & 15) for v in PALETTE]
pidx, phase = 0, 0
frames, ops, dirty = [], 0, False


def snapshot():
    img = Image.new('RGB', (640, 400))
    px = img.load()
    sad = g.sad()
    for y in range(400):
        for x in range(640):
            ead = (sad + y * 40 + (x >> 4)) & 0x3FFF
            c = 0
            for p in range(4):
                c |= ((g.mem[4 * ead + p] >> (x & 15)) & 1) << p
            r, gg, b = pal[c]
            px[x, y] = (r * 17, gg * 17, b * 17)
    name = '%s%02d.png' % (prefix, len(frames))
    img.save(name)
    frames.append(name)


for i in range(0, len(data) - 1, 2):
    k, v = data[i], data[i + 1]
    if k == 0:
        continue
    ops += 1
    if k == 1:
        g.command(v); dirty = True
    elif k == 2:
        g.param(v); dirty = True
    elif k == 3:
        g.color = v & 15
    elif k == 4:
        g.wen = v & 15
    elif k == 5:
        g.rplane = v & 3
    elif k == 7:
        pidx, phase = v & 15, 0
    elif k == 8:
        r, gg, b = pal[pidx]
        if phase == 0:
            pal[pidx] = (v & 15, gg, b); phase = 1
        else:
            pal[pidx] = (r, v >> 4, v & 15); phase = 0; pidx = (pidx + 1) & 15
    elif k == 9 and v == 2:
        snapshot(); dirty = False
if dirty:
    snapshot()
print('%d operations, %d pixel writes, %d frames' % (ops, g.pixels, len(frames)))
if sheet and frames:
    cols = 4
    rows = (len(frames) + cols - 1) // cols
    s = Image.new('RGB', (cols * 324, rows * 204), (60, 60, 60))
    for n, f in enumerate(frames):
        s.paste(Image.open(f).resize((320, 200)), ((n % cols) * 324 + 2, (n // cols) * 204 + 2))
    s.save(sheet)
