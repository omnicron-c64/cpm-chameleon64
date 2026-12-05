#!/bin/bash
# Run the BIOS's own linear-image address code (idlin: skew, C64 track skip,
# GCR layout, block / offset) under RunCPM for every track and sector of each
# format, and compare with a Python model.
set -e
C=/root/chameleon/cpm
T=/tmp/lint
rm -rf $T; mkdir -p $T/A/0
python3 - $C/disk/bios3_gen.asm > $T/h.asm <<'PY'
import re, sys
src = open(sys.argv[1]).read().splitlines()
def block(start, end):
    i = next(k for k, l in enumerate(src) if re.match(start, l))
    j = next(k for k in range(i + 1, len(src)) if re.match(end, src[k]))
    return src[i:j]
addr = block(r'^idl3:', r'^idl8:')
tabs = block(r'^lintab:', r'^; READ / WRITE one physical sector')
mul = block(r'^mul16:', r'^; HL = linear 256-byte sector')
gcr = block(r'^gcrlin:', r'^; read / write block')
print('\torg\t100h')
print('''start:\tld\tsp,stk
\tld\tix,lintab
\tld\ta,5
\tld\t(nfmt),a
f0:\tld\ta,(ix+3)
\tld\t(spt),a
\tld\thl,0
\tld\t(curtrk),hl
t0:\tld\thl,0
\tld\t(cursec),hl
s0:\tpush\tix
\tcall\taddr
\tpop\tix
\tld\t(ofs),de
\tld\ta,h
\tcall\tphex
\tld\ta,l
\tcall\tphex
\tld\te,32
\tcall\tpc
\tld\ta,(ofs+1)
\tcall\tphex
\tld\ta,(ofs)
\tcall\tphex
\tld\te,13
\tcall\tpc
\tld\te,10
\tcall\tpc
\tld\thl,(cursec)
\tinc\thl
\tld\t(cursec),hl
\tld\ta,(spt)
\tcp\tl
\tjr\tnz,s0
\tld\thl,(curtrk)
\tinc\thl
\tld\t(curtrk),hl
\tld\ta,l
\tcp\t77
\tjr\tnz,t0
\tld\tde,7
\tadd\tix,de
\tld\ta,(nfmt)
\tdec\ta
\tld\t(nfmt),a
\tjr\tnz,f0
\tjp\t0
addr:''')
print('\n'.join(addr))
print('idl8:\tret')
print('''pc:\tpush\thl
\tld\tc,2
\tcall\t5
\tpop\thl
\tret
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
\tjp\tpc''')
print('\n'.join(tabs))
print('\n'.join(mul))
print('\n'.join(gcr))
print('''mfmtab:\tdefs\t64,0
curtrk:\tdefw\t0
cursec:\tdefw\t0
spt:\tdefb\t0
nfmt:\tdefb\t0
ofs:\tdefw\t0
\tdefs\t128,0
stk:''')
PY
z80asm -o $T/A/0/LINT.COM $T/h.asm
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM /root/cpm3dl/RunCPM/CCP/CCP-DR.* $T/
( cd $T && { printf 'LINT\r'; sleep 6; } | timeout 30 ./RunCPM > run.out 2>&1 || true )
tr -d '\r' < $T/run.out | grep -a -E '^[0-9A-F]{4} [0-9A-F]{4}$' > $T/z80.txt
python3 - $T/z80.txt <<'PY'
import sys
skado = [0,6,12,3,9,15,14,5,11,2,8,7,13,4,10,1]
skapo = [0,9,3,12,6,15,1,10,4,13,7,8,2,11,5,14]
skibm = [0,6,12,18,24,4,10,16,22,2,8,14,20,1,7,13,19,25,5,11,17,23,3,9,15,21]
def spt64(t):
    return 21 if t <= 17 else 19 if t <= 24 else 18 if t <= 30 else 17
exp = []
for name, spt, f in (
    ('qx10', 20, lambda t, s: (t * 20 + s, 0)),
    ('c64', 17, lambda t, s: ((lambda L: (L >> 1, (L & 1) * 256))(sum(spt64(x) for x in range(1, t + (1 if t >= 18 else 0))) + s))),
    ('apple-do', 16, lambda t, s: ((t * 16 + skado[s]) >> 1, ((t * 16 + skado[s]) & 1) * 256)),
    ('apple-po', 16, lambda t, s: ((t * 16 + skapo[s]) >> 1, ((t * 16 + skapo[s]) & 1) * 256)),
    ('ibm-3740', 26, lambda t, s: ((t * 26 + skibm[s]) >> 2, ((t * 26 + skibm[s]) & 3) * 128))):
    for t in range(77):
        for s in range(spt):
            exp.append((name, t, s, f(t, s)))
z = [tuple(int(x, 16) for x in l.split()) for l in open(sys.argv[1])]
print(len(z), 'results from the Z80,', len(exp), 'expected')
bad = {}
for (name, t, s, e), got in zip(exp, z):
    if name == 'c64' and (t < 3 or t > 33):
        continue                 # C64 CP/M uses tracks 3..33 only
    if got != e:
        bad.setdefault(name, []).append((t, s, got, e))
for name in ('qx10', 'c64', 'apple-do', 'apple-po', 'ibm-3740'):
    print(f'{name:9}', 'mismatches:', len(bad.get(name, [])), bad.get(name, [])[:3])
PY
