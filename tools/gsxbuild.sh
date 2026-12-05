#!/bin/bash
# Build the GSX-80 files for the Chameleon core into disk/gsx:
#   DDCHAM.PRL   screen driver (gsx/ddcham.asm), DDCHAMS.PRL = SIM build (logs to GDCLOG.BIN)
#   ASSIGN.SYS   device 1 = DDCHAM on the default drive
#   GSX.SYS      only if the DRI GSX-80 source is in $GSX (extern/gsx, not part of the
#                repository): gsx/gsx80/s/sgsx.asm translated by tools/i80z80.py
. "$(dirname "$0")/env.sh"
set -e
OUT=$C/disk/gsx
mkdir -p $OUT
python3 $C/tools/mkgsxinc.py $C/rtl/font8x16.hex $OUT/ddcham.inc
drv() {   # $1 = SIM value, $2 = output file
  python3 - $C/gsx/ddcham.asm $OUT/ddcham.inc $1 $OUT/ddcham_gen.asm <<'PY'
import sys
src, inc, sim, out = sys.argv[1:5]
s = open(src).read()
assert '\tinclude\t"ddcham.inc"' in s and 'SIM:\tequ\t0' in s
s = s.replace('\tinclude\t"ddcham.inc"', open(inc).read()).replace('SIM:\tequ\t0', 'SIM:\tequ\t' + sim, 1)
open(out, 'w').write(s)
PY
  python3 $C/tools/mkspr.py $OUT/ddcham_gen.asm $2 --prl
}
drv 0 $OUT/DDCHAM.PRL
drv 1 $OUT/DDCHAMS.PRL
printf '01 @:DDCHAM\r\n\032' > $OUT/ASSIGN.SYS
S=$GSX/src/gsx80_86/gsx/gsx80/s/sgsx.asm
if [ -f $S ]; then
  python3 $C/tools/i80z80.py $S $OUT/gsx_gen.asm
  python3 $C/tools/mkspr.py $OUT/gsx_gen.asm $OUT/GSX.SYS --prl
else
  echo "no GSX-80 source in $GSX: GSX.SYS not built"
fi
ls -l $OUT/*.PRL $OUT/*.SYS
