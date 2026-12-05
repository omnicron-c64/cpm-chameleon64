#!/usr/bin/env python3
"""Check the banked BIOS split in CPM3.SYS: rebuild common memory and bank 0 as
the loader does, then follow the common stubs into the banked driver.
usage: checkbank.py CPM3.SYS bios3_gen.asm"""
import os, subprocess, sys, tempfile
d = open(sys.argv[1], 'rb').read()
rtop, rlen, btop, blen = d[0], d[1], d[2], d[3]
entry = d[4] | d[5] << 8
mem = bytearray(0x10000)          # common (resident) part
bank0 = bytearray(0x10000)        # banked part in bank 0
p, dest = 256, (rtop or 0x100) * 256
for _ in range(rlen * 2):
    dest -= 128; mem[dest:dest + 128] = d[p:p + 128]; p += 128
dest = (btop or 0x100) * 256
for _ in range(blen * 2):
    dest -= 128; bank0[dest:dest + 128] = d[p:p + 128]; p += 128
# BIOS labels at ORIGIN 0
with tempfile.TemporaryDirectory() as t:
    a = os.path.join(t, 'b.asm')
    open(a, 'w').write("ORIGIN:\tequ\t0\nSCBBASE:\tequ\t0FE00h\n" + open(sys.argv[2]).read())
    subprocess.run(['z80asm', '-o', os.path.join(t, 'b.bin'), '-L' + os.path.join(t, 'b.lab'), a], check=True)
    lab = {}
    for line in open(os.path.join(t, 'b.lab')):
        q = line.split()
        if len(q) == 3 and q[1] == 'equ':
            lab[q[0].rstrip(':')] = int(q[2][1:], 16)
base = entry - lab.get('ORIGIN', 0)
split = lab['bnkbase']
bnkoff = None
ok = True
for stub, target in (('sel71', 'bsel71'), ('f71e', 'bf71io')):
    a = base + lab[stub]
    assert mem[a] == 0x21, f'{stub}: not LD HL,nn ({mem[a]:02X})'
    v = mem[a + 1] | mem[a + 2] << 8
    off = lab[target] - split
    if bnkoff is None:
        bnkoff = v - off
    print(f'{stub}: LD HL,{v:04X}  -> {target} (banked offset {off:04X}, banked base {bnkoff:04X})')
# the banked code at that address must be the assembled bsel71 bytes (first 6)
ref = open(os.path.join(sys.argv[2]), 'rb')  # placeholder to keep file open semantics simple
b = bank0[bnkoff + lab['bsel71'] - split: bnkoff + lab['bsel71'] - split + 6]
print('bank 0 bytes at bsel71:', b.hex(' '), '(expect 32 lo hi = LD (curdsk),A)')
cur = b[1] | b[2] << 8
print(f'  LD (curdsk),A -> {cur:04X}; curdsk label in common at {base + lab["curdsk"]:04X}', 'OK' if cur == base + lab['curdsk'] else 'MISMATCH')
