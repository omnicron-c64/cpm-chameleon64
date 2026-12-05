#!/usr/bin/env python3
"""Check a CPM3.SYS: header, and that the BIOS jump vector got relocated.
checksys.py <CPM3.SYS>"""
import sys
d = open(sys.argv[1], 'rb').read()
rtop, rlen, btop, blen = d[0], d[1], d[2], d[3]
entry = d[4] | (d[5] << 8)
print(f"resident top {rtop:02X}00 len {rlen:02X} pages, banked top {btop:02X}00 len {blen:02X} pages, entry {entry:04X}")
# rebuild the resident memory image as CPMLDR would (records stored top-down)
mem = bytearray(0x10000)
p = 256
dest = (rtop or 0x100) * 256        # top page 00 = 10000h, as the loaders wrap
for _ in range(rlen * 2):
    dest -= 128
    mem[dest:dest + 128] = d[p:p + 128]
    p += 128
vec = mem[entry:entry + 12]
print("BIOS jump vector:", vec.hex(' '))
ok = all(vec[i] == 0xC3 for i in range(0, 12, 3)) and all(vec[i + 2] == entry >> 8 for i in range(0, 12, 3))
print("relocated into the BIOS page:", ok)
