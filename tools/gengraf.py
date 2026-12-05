#!/usr/bin/env python3
"""Make a GSX program: gengraf.py <gsxldr.bin> <program.bin> <OUT.COM>

Puts the GSX loader (gsx/gsxldr.asm, assembled for 100h) in front of a program
assembled for 100h. The program goes at the next 128-byte boundary after the loader;
its length and address are stored at 103h and 105h, where the loader reads them.
This does at build time what DRI's GENGRAF.COM does on CP/M.
"""
import sys

ldr = bytearray(open(sys.argv[1], 'rb').read())
app = open(sys.argv[2], 'rb').read()
if ldr[0] != 0xC3 or ldr[7:13] != b'GSXLDR':
    sys.exit('%s is not the GSX loader' % sys.argv[1])
if not app:
    sys.exit('empty program')
off = (len(ldr) + 127) & ~127
ldr += bytes(off - len(ldr))
ldr[3:5] = len(app).to_bytes(2, 'little')
ldr[5:7] = (0x100 + off).to_bytes(2, 'little')
data = bytes(ldr) + app
data += bytes((-len(data)) % 128)
open(sys.argv[3], 'wb').write(data)
print('%s: loader %d + program %d bytes' % (sys.argv[3], off, len(app)))
