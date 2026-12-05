#!/bin/bash
# Run the BIOS's bline under RunCPM with a kpixel stub that prints "col row"
. "$(dirname "$0")/env.sh"
set -e
T=/tmp/blt
rm -rf $T; mkdir -p $T/A/0
python3 - $C/disk/bios3_gen.asm > $T/h.asm <<'PY'
import re, sys
src = open(sys.argv[1]).read().splitlines()
i = next(k for k, l in enumerate(src) if l.startswith('bline:'))
j = next(k for k in range(i + 1, len(src)) if src[k].startswith('; HL = HL * DE'))
print('\torg\t100h')
print('''\tld\tsp,stk
\tld\ta,0
\tld\t(kline+0),a
\tld\t(kline+1),a
\tld\ta,99
\tld\t(kline+2),a
\tld\ta,159
\tld\t(kline+3),a
\tcall\tbline
\tjp\t0
kpixel:\tpush\tbc
\tld\ta,b
\tcall\tpdec
\tld\te,32
\tcall\tpc
\tpop\tbc
\tpush\tbc
\tld\ta,c
\tcall\tpdec
\tld\te,13
\tcall\tpc
\tld\te,10
\tcall\tpc
\tpop\tbc
\tret
pdec:\tld\tl,a
\tld\th,0
\tld\td,100
\tcall\tdg
\tld\td,10
\tcall\tdg
\tld\ta,l
\tadd\ta,48
\tld\te,a
\tjp\tpc
dg:\tld\ta,l
\tld\te,47
dg1:\tinc\te
\tsub\td
\tjr\tnc,dg1
\tadd\ta,d
\tld\tl,a
\tjp\tpc
pc:\tpush\thl
\tpush\tde
\tld\tc,2
\tcall\t5
\tpop\tde
\tpop\thl
\tret''')
print('\n'.join(src[i:j]))
print('''kline:\tdefs\t4,0
lx0:\tdefw\t0
ly0:\tdefw\t0
lx1:\tdefw\t0
ly1:\tdefw\t0
ldx:\tdefw\t0
ldy:\tdefw\t0
lsx:\tdefw\t0
lsy:\tdefw\t0
lerr:\tdefw\t0
le2:\tdefw\t0
\tdefs\t128,0
stk:''')
PY
z80asm -o $T/A/0/BLT.COM $T/h.asm
cp $RUNCPM/RunCPM/RunCPM $RUNCPM/CCP/CCP-DR.* $T/
( cd $T && { printf 'BLT\r'; sleep 3; } | timeout 20 ./RunCPM > run.out 2>&1 || true )
tr -d '\r' < $T/run.out | grep -a -E '^[0-9]{3} [0-9]{3}$' > $T/z.txt
python3 - $T/z.txt <<'PY'
import sys
def bl(r1, c1, r2, c2):
    x0, y0, x1, y1 = c1, r1, c2, r2
    dx = abs(x1 - x0); sx = 1 if x0 < x1 else -1
    dy = -abs(y1 - y0); sy = 1 if y0 < y1 else -1
    err = dx + dy
    out = []
    while True:
        out.append((x0, y0))
        if x0 == x1 and y0 == y1: return out
        e2 = 2 * err
        if e2 >= dy: err += dy; x0 += sx
        if e2 <= dx: err += dx; y0 += sy
z = [tuple(int(v) for v in l.split()) for l in open(sys.argv[1])]
e = bl(0, 0, 99, 159)
print(len(z), 'pixels from the Z80,', len(e), 'expected; first difference:',
      next(((k, z[k], e[k]) for k in range(min(len(z), len(e))) if z[k] != e[k]), None))
PY
