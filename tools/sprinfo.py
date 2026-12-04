#!/usr/bin/env python3
"""Print SPR/PRL header facts: code length, data length, and check the bitmap size."""
import sys
for fn in sys.argv[1:]:
    d = open(fn, 'rb').read()
    clen = d[1] | (d[2] << 8)
    dlen = d[4] | (d[5] << 8)
    rest = len(d) - 256 - clen
    print(f"{fn}: file {len(d)}  hdr[0:8]={d[:8].hex()}  code={clen:#06x}  data={dlen:#06x}  "
          f"after code={rest} (bitmap needs {(clen + 7) // 8})  hdr[8:16]={d[8:16].hex()}")
    print(f"   record1[0:8]={d[128:136].hex()}  code[0:8]={d[256:264].hex()}")
