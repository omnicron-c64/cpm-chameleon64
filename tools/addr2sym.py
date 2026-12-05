#!/usr/bin/env python3
"""Map addresses to the nearest preceding label in a z80asm listing.
usage: addr2sym.py listing.lst ADDR [ADDR ...]   (hex)"""
import re, sys
labels = []
for line in open(sys.argv[1], errors='replace'):
    m = re.match(r'^([0-9A-Fa-f]{4})\s+(?:[0-9A-Fa-f]{2}\s?)*\s*(\w+):', line)
    if m:
        labels.append((int(m.group(1), 16), m.group(2)))
labels.sort()
for a in sys.argv[2:]:
    v = int(a, 16)
    best = None
    for addr, name in labels:
        if addr <= v:
            best = (addr, name)
        else:
            break
    print('%04X  %s+%X' % (v, best[1], v - best[0]) if best else '%04X ?' % v)
