#!/bin/bash
# Run the BIOS's own xlat + gcrlin (phase A .d64/.d71 addressing) under RunCPM for
# every 256-byte sector 0..1359 and compare with the Python model (c128ext.py).
set -e
C=/root/chameleon/cpm
T=/tmp/gcrt
rm -rf $T; mkdir -p $T/A/0
python3 - $C/disk/bios3_gen.asm > $T/harness.asm <<'PY'
import re, sys
src = open(sys.argv[1]).read().splitlines()
def block(start, end):
    i = next(k for k, l in enumerate(src) if re.match(start, l))
    j = next(k for k in range(i + 1, len(src)) if re.match(end, src[k]))
    return src[i:j]
code = block(r'^zones:', r'^; SELDSK E:/F:') + block(r'^gcrlin:', r'^; read / write block')
print('\torg\t100h')
print('''start:\tld\thl,0
loop:\tld\t(nr),hl
\tcall\txlat
\tld\ta,(ftrk)
\tld\tb,a
\tld\ta,(fsec)
\tld\tc,a
\tcall\tgcrlin
\tld\ta,h
\tcall\tphex
\tld\ta,l
\tcall\tphex
\tld\te,0Dh
\tld\tc,2
\tcall\t5
\tld\te,0Ah
\tld\tc,2
\tcall\t5
\tld\thl,(nr)
\tinc\thl
\tld\tde,1360
\tor\ta
\tpush\thl
\tsbc\thl,de
\tpop\thl
\tjr\tnz,loop
\tjp\t0
phex:\tpush\taf
\trrca
\trrca
\trrca
\trrca
\tcall\tph1
\tpop\taf
ph1:\tand\t0Fh
\tadd\ta,90h
\tdaa
\tadc\ta,40h
\tdaa
\tld\te,a
\tld\tc,2
\tpush\thl
\tcall\t5
\tpop\thl
\tret
nr:\tdefw\t0
ftrk:\tdefb\t0
fsec:\tdefb\t0
fside:\tdefb\t0
s2add:\tdefb\t35''')
print('\n'.join(code))
PY
z80asm -o $T/A/0/GCRT.COM $T/harness.asm
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM /root/cpm3dl/RunCPM/CCP/CCP-DR.* $T/
( cd $T && { printf 'GCRT\r'; sleep 3; } | timeout 20 ./RunCPM > run.out 2>&1 || true )
tr -d '\r' < $T/run.out | grep -a -E '^[0-9A-F]{4}$' > $T/z80.txt
python3 - $T/z80.txt <<'PY'
import sys
ZONES = [(2, 357, 1, 21), (1, 133, 18, 19), (0, 108, 25, 18), (0, 85, 31, 17)]
def spt(t):
    return 21 if t <= 17 else 19 if t <= 24 else 18 if t <= 30 else 17
def xlat(nr):
    for s, sz, first, bl in ZONES:
        nr += s
        if nr < sz:
            return first + nr // bl, (5 * nr) % bl
        nr -= sz
def lin(nr):
    side = nr >= 680
    t, s = xlat(nr - 680 if side else nr)
    return (683 if side else 0) + sum(spt(x) for x in range(1, t)) + s
z = [int(l, 16) for l in open(sys.argv[1])]
exp = [lin(n) for n in range(1360)]
bad = [n for n in range(min(len(z), 1360)) if z[n] != exp[n]]
print(f'{len(z)} results from the Z80, {len(bad)} mismatches', bad[:5])
print('unique sectors:', len(set(z)), ' max index:', max(z) if z else None, '(d71 has 1366)')
PY
