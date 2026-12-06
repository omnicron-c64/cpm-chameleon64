#!/bin/bash
# Build NOEL.COM with SIM = 1, run it under RunCPM for N frames and render the
# logged GDC port writes with tools/gsxsim.py (snapshots at frames 1, 40, 90,
# 160, 230 and N; SNAPS=a,b,c changes them, SW0=n starts the sleigh after n frames).
# usage: tools/noeltest.sh [frames] [out-prefix]
set -e
C=/root/chameleon/cpm
T=/tmp/noelt
N=${1:-300}
P=${2:-/tmp/noel_}
rm -rf $T; mkdir -p $T/A/0 $T/src
python3 $C/tools/mknoel.py $C/rtl/font8x16.hex $T/src/noeldata.inc
sed -e 's/^SIM:\tequ\t0/SIM:\tequ\t1/' -e "s/^SIMFR:\tequ\t.*/SIMFR:\tequ\t$N/" \
    -e 's/\tout\t(\(G[A-Z][A-Z]\)),a/\tcall\ts\1/' \
    -e 's/\tout\t(\(VADL\|VADH\|VDAT\|VCTL\|SNP\)),a/\tcall\tsnop/' \
    -e "s/^SW0:\tequ\t.*/SW0:\tequ\t${SW0:-420}/" -e "s/^snaps:\tdefw\t.*/snaps:\tdefw\t${SNAPS:-1,40,90,160,230},0FFFFh/" \
    -e 's/\tin\ta,(GST)/\tcall\tsGST/' -e 's/\tin\ta,(VCTL)/\tcall\tsVIN/' \
    $C/util/noel.asm > $T/src/noel.asm
grep -q '^SIM:.equ.1' $T/src/noel.asm
if grep -nP '^\s*(out|in)\s' $T/src/noel.asm | grep -v TICKP; then
  echo "port access left in the SIM build"; exit 1
fi
(cd $T/src && z80asm -o $T/A/0/NOEL.COM noel.asm)
ls -l $T/A/0/NOEL.COM
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM /root/cpm3dl/RunCPM/CCP/CCP-DR.* $T/
( cd $T && { printf 'NOEL\r'; sleep 60; } | timeout 120 ./RunCPM > run.out 2>&1 || true )
ls -l $T/A/0/GDCLOG.BIN
python3 $C/tools/gsxsim.py $T/A/0/GDCLOG.BIN $P --sheet ${P}sheet.png
