#!/bin/bash
# Build the GSX-80 files for the Chameleon core into disk/gsx:
#   DDCHAM.PRL   screen driver (gsx/ddcham.asm), DDCHAMS.PRL = SIM build (logs to GDCLOG.BIN)
#   GSX.SYS      our GSX-80 compatible runtime (gsx/gsx.asm)
#   ASSIGN.SYS   device 1 = DDCHAM on the default drive
#   GSXDEMO.COM  colour demo (gsx/gsxdemo.asm) with our loader (gsx/gsxldr.asm) in front
#   GSXDRI.SYS   only if the DRI GSX-80 source is in $GSX (extern/gsx, not part of the
#                repository): DRI's GSX.SYS translated by tools/i80z80.py, for comparison
#                tests only; it never goes on the disk image
. "$(dirname "$0")/env.sh"
set -e
OUT=$C/disk/gsx
mkdir -p $OUT
# splice <source> <output> [SIM]: replace include "x" lines by the file (from gsx/ or
# disk/gsx/), so the source can be assembled in any directory; SIM sets SIM to 1
splice() {
  python3 - "$1" "$2" "${3:-0}" $C/gsx $OUT <<'PY'
import os, re, sys
src, out, sim, dirs = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
def inc(m):
    for d in dirs:
        p = os.path.join(d, m.group(1))
        if os.path.exists(p):
            return open(p).read()
    sys.exit('include not found: ' + m.group(1))
s = re.sub(r'^[ \t]*include[ \t]+"([^"]+)"[ \t]*$', inc, open(src).read(), flags=re.M)
if sim == '1':
    assert 'SIM:\tequ\t0' in s
    s = s.replace('SIM:\tequ\t0', 'SIM:\tequ\t1', 1)
open(out, 'w').write(s)
PY
}
python3 $C/tools/mkgsxinc.py $C/rtl/font8x16.hex $OUT/ddcham.inc
splice $C/gsx/ddcham.asm $OUT/ddcham_gen.asm 0
python3 $C/tools/mkspr.py $OUT/ddcham_gen.asm $OUT/DDCHAM.PRL --prl
splice $C/gsx/ddcham.asm $OUT/ddcham_gen.asm 1
python3 $C/tools/mkspr.py $OUT/ddcham_gen.asm $OUT/DDCHAMS.PRL --prl
printf '01 @:DDCHAM\r\n\032' > $OUT/ASSIGN.SYS

splice $C/gsx/gsx.asm $OUT/gsx_gen.asm
python3 $C/tools/mkspr.py $OUT/gsx_gen.asm $OUT/GSX.SYS --prl
python3 - $OUT/GSX.SYS <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()[256:]
# the layout the loaders fill in: JP, JP, device, 55-byte table, stopper, sign-on
assert d[0] == 0xC3 and d[3] == 0xC3 and d[63:65] == b'\xff\xff', 'GSX.SYS layout'
assert b'$' in d[65:200], 'GSX.SYS sign-on'
PY

splice $C/gsx/gsxldr.asm $OUT/gsxldr_gen.asm
z80asm -o $OUT/gsxldr.bin $OUT/gsxldr_gen.asm
python3 $C/tools/mkgsxdemo.py $OUT/gsxdemo.inc
splice $C/gsx/gsxdemo.asm $OUT/gsxdemo_gen.asm
z80asm -o $OUT/gsxdemo.bin $OUT/gsxdemo_gen.asm
python3 $C/tools/gengraf.py $OUT/gsxldr.bin $OUT/gsxdemo.bin $OUT/GSXDEMO.COM

S=$GSX/src/gsx80_86/gsx/gsx80/s/sgsx.asm
if [ -f $S ]; then
  python3 $C/tools/i80z80.py $S $OUT/gsxdri_gen.asm
  python3 $C/tools/mkspr.py $OUT/gsxdri_gen.asm $OUT/GSXDRI.SYS --prl
fi
ls -l $OUT/*.PRL $OUT/*.SYS $OUT/*.COM
