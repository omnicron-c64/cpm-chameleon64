#!/bin/bash
# Build XMAS.COM with SIM = 1, run it under RunCPM for N frames and render
# the resulting VRAM (chars + attributes) like rtl/text80.v does.
# usage: tools/xmastest.sh frames out.png
set -e
C=/root/chameleon/cpm
T=/tmp/xmt
N=${1:-600}
rm -rf $T; mkdir -p $T/A/0 $T/src
cp $C/util/xmasdata.inc $T/src/
sed -e 's/^SIM:\tequ\t0/SIM:\tequ\t1/' -e "s/^SIMFR:\tequ\t.*/SIMFR:\tequ\t$N/" $C/util/xmas.asm > $T/src/xmas.asm
grep -q '^SIM:.equ.1' $T/src/xmas.asm
(cd $T/src && z80asm -o $T/A/0/XMAS.COM xmas.asm)
ls -l $T/A/0/XMAS.COM
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM /root/cpm3dl/RunCPM/CCP/CCP-DR.* $T/
( cd $T && { printf 'XMAS\r'; sleep 8; } | timeout 30 ./RunCPM > run.out 2>&1 || true )
ls -l $T/A/0/XMAS.VRM
python3 - $T/A/0/XMAS.VRM ${2:-/tmp/xmas.png} <<'PY'
import sys
from PIL import Image
v = open(sys.argv[1], 'rb').read()
img = Image.new('RGB', (640, 400))
p = img.load()
for r in range(25):
    for c in range(80):
        ch, at = v[r * 80 + c], v[0x800 + r * 80 + c]
        for fl in range(16):
            if ch & 0x80:
                n = fl >> 2
                bl, br = [((ch >> 1) & 1, ch & 1), ((ch >> 3) & 1, (ch >> 2) & 1),
                          ((ch >> 5) & 1, (ch >> 4) & 1), (0, (ch >> 6) & 1)][n]
                bits = [bl] * 4 + [br] * 4
            else:
                bits = [1 if (ch > 32 and 4 <= fl < 12 and 2 <= k < 6) else 0 for k in range(8)]
            if at & 1:
                bits = [1 - b for b in bits]
            col = (40, 150, 40) if at & 8 else (90, 255, 90)
            for k in range(8):
                if bits[k]:
                    p[c * 8 + k, r * 16 + fl] = col
img.save(sys.argv[2])
print('row 24:', bytes(b if 32 <= b < 127 else 46 for b in v[1920:2000]).decode())
PY
