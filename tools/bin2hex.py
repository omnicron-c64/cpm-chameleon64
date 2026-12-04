#!/usr/bin/env python3
"""binary -> one byte per line hex for $readmemh, padded to a size.
bin2hex.py <in.bin> <out.hex> <size>"""
import sys
data = open(sys.argv[1], 'rb').read()
size = int(sys.argv[3], 0)
assert len(data) <= size, f"{len(data)} bytes > {size}"
data += b'\xff' * (size - len(data))
with open(sys.argv[2], 'w') as f:
    for b in data:
        f.write('%02x\n' % b)
print(f"{sys.argv[2]}: {len(data.rstrip(bytes([255])))} bytes used of {size}")
