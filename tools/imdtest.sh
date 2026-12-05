#!/bin/bash
# Make Kaypro 4 IMDs and check IMGWRITE decodes them (and the raw IMG) to the
# same track data: logical image in Kaypro sector order, sides alternating.
. "$(dirname "$0")/env.sh"
set -e
R=/tmp/imdrun
mkdir -p $KAYPRO/imd
python3 $C/tools/kimg2imd.py $KAYPRO/k4img/K4ZORK12.IMG $KAYPRO/imd/K4ZORK12.IMD "Zork I, II, III - Kaypro 4 (from the Kaypro-4-83 Gotek set)"
python3 $C/tools/kimg2imd.py $KAYPRO/k4img/K4BOOT.IMG $KAYPRO/imd/K4BOOT.IMD "Kaypro 4 boot disk (from the Kaypro-4-83 Gotek set)"
( cd $C/util && z80asm -o /tmp/IMGWRITE.COM imgwrite.asm )
rm -rf $R; mkdir -p $R/A/0
cp $RUNCPM/RunCPM/RunCPM $RUNCPM/CCP/CCP-DR.* $R/
cp /tmp/IMGWRITE.COM $KAYPRO/imd/K4ZORK12.IMD $KAYPRO/k4img/K4ZORK12.IMG $R/A/0/
python3 - $KAYPRO/k4img/K4ZORK12.IMG /tmp/k4.ref <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
skew = [0, 8, 3, 6, 1, 9, 4, 7, 2, 5]
open(sys.argv[2], 'wb').write(b''.join(d[(t * 10 + s) * 512:(t * 10 + s) * 512 + 512] for t in range(80) for s in skew))
PY
cd $R
{ printf 'IMGWRITE K4ZORK12.IMD Z1.OUT\r'; sleep 3; printf 'IMGWRITE K4ZORK12.IMG Z2.OUT\r'; sleep 3; } | timeout 30 ./RunCPM > run.out 2>&1 || true
tr -d '\r' < run.out | grep -a -E 'ImageDisk|Zork|Raw Kaypro|Done|Unknown' | head
for o in Z1 Z2; do
  if cmp -s A/0/$o.OUT /tmp/k4.ref; then echo "$o: identical ($(stat -c %s A/0/$o.OUT))"; else echo "$o: DIFFERENT"; cmp A/0/$o.OUT /tmp/k4.ref | head -1; fi
done
ls -l $KAYPRO/imd
