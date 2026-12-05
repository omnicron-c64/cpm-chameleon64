#!/usr/bin/env python3
"""Build a CP/M 3 page-relocatable .SPR from a z80asm source.

mkspr.py <source.asm> <out.SPR> [--common | --split SYMBOL | --prl]

The source must use the symbols ORIGIN (code origin) and SCBBASE (SCB base).
It is assembled twice:  A: ORIGIN=0,    SCBBASE=0FE00h
                        B: ORIGIN=100h, SCBBASE=0FF00h
Every byte that differs between A and B must differ by exactly +1; those bytes
get a relocation bit. GENCPM then adds the load page, and turns marked 0FEh
bytes (the SCB references) into the real SCB page.

Header layout (from DRI GENCPM.PLM get$file$info):
  byte 1-2 program size, byte 4-5 data/buffer size, byte 10-11 common code size.
--common sets the common size to the whole program (a BIOS that lives entirely
in common memory).
"""
import os, subprocess, sys, tempfile

src, out = sys.argv[1], sys.argv[2]
common = '--common' in sys.argv
# --prl: MP/M-style page relocatable file (GSX-80 drivers, GSX.SYS): the same header,
# code and bitmap, but the code is the ORIGIN=100h build; the loader adds (page - 1)
# to every marked byte.
prl = '--prl' in sys.argv
# --split SYMBOL: banked BIOS.  Everything before SYMBOL (page aligned) is the
# common part (header byte 10-11); the rest goes to bank 0.  GENCPM relocates
# by page value: pages below the common length get the BIOS page added, pages
# at or above it are moved to the banked BIOS area (LDRLWR.ASM RelFix test7).
split = sys.argv[sys.argv.index('--split') + 1] if '--split' in sys.argv else None
text = open(src).read()
labels = {}

def assemble(origin, scb):
    with tempfile.TemporaryDirectory() as d:
        a = os.path.join(d, 'src.asm')
        with open(a, 'w') as f:
            f.write(f"ORIGIN:\tequ\t{origin}\nSCBBASE:\tequ\t{scb}\n" + text)
        b = os.path.join(d, 'out.bin')
        lab = os.path.join(d, 'out.lab')
        r = subprocess.run(['z80asm', '-o', b, '-L' + lab, a], capture_output=True, text=True)
        if r.returncode != 0 or r.stderr.strip():
            sys.exit(f"assembly failed (ORIGIN={origin}):\n{r.stderr}")
        if origin == '0':
            for line in open(lab):
                p = line.split()
                if len(p) == 3 and p[1] == 'equ' and p[2].startswith('$'):
                    labels[p[0].rstrip(':')] = int(p[2][1:], 16)
        return open(b, 'rb').read()

A = assemble('0', '0FE00h')
B = assemble('100h', '0FF00h')
csize = None
if split:
    if split not in labels:
        sys.exit(f"split symbol {split} not found")
    csize = labels[split]
    if csize & 0xFF:
        sys.exit(f"split symbol {split} = {csize:#06x} is not page aligned")
if len(A) != len(B):
    sys.exit(f"length differs: {len(A)} vs {len(B)}")
n = len(A)
bits = bytearray((n + 7) // 8)
rel = 0
for i, (x, y) in enumerate(zip(A, B)):
    if x != y:
        if (x + 1) & 0xFF != y:
            sys.exit(f"offset {i:#06x}: {x:#04x} vs {y:#04x} is not a page relocation")
        bits[i >> 3] |= 0x80 >> (i & 7)
        rel += 1

def pad(b):
    return bytes(b) + bytes((-len(b)) % 128)

hdr = bytearray(256)
hdr[1], hdr[2] = n & 0xFF, n >> 8
if common:
    hdr[10], hdr[11] = n & 0xFF, n >> 8
if csize is not None:
    hdr[10], hdr[11] = csize & 0xFF, csize >> 8
    print(f"split at {split}: common {csize:#06x} bytes, banked {n - csize:#06x} bytes")
# The bitmap follows the code directly (GENCPM's RelFix starts reading it at
# offset prgsiz mod 128 of the last code record); only the whole file is padded.
data = pad(bytes(hdr) + (B if prl else A) + bits)
open(out, 'wb').write(data)
scb = sum(1 for i in range(n) if A[i] == 0xFE and (bits[i >> 3] & (0x80 >> (i & 7))))
print(f"{out}: {n} bytes ({n:#06x}), {rel} relocations ({scb} SCB), file {len(data)} bytes")
