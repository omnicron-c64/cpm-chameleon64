#!/bin/bash
# Verify IMGWRITE's Teledisk decoder under RunCPM against tools/td0ref.py
C=/root/chameleon/cpm
R=/tmp/imgrun
set -e
( cd $C/util && z80asm -o /tmp/IMGWRITE.COM imgwrite.asm )
rm -rf $R; mkdir -p $R/A/0
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM /root/cpm3dl/RunCPM/CCP/CCP-DR.* $R/
cp /tmp/IMGWRITE.COM $R/A/0/
cd /root/kaypro
names=""
for f in *.td0; do
  n=$(basename $f .td0 | tr -d '-' | tr a-z A-Z | cut -c1-8)
  cp $f $R/A/0/$n.TD0
  python3 $C/tools/td0ref.py $f /tmp/$n.ref > /dev/null
  names="$names $n"
done
cd $R
{ for n in $names; do printf 'IMGWRITE %s.TD0 %s.RAW\r' $n $n; sleep 4; done; } | timeout 120 ./RunCPM > run.out 2>&1 || true
tr -d '\r' < run.out | grep -a -E 'Teledisk v|Done|Warning|Not a|Track|error' | head -30
for n in $names; do
  if [ ! -f A/0/$n.RAW ]; then echo "$n: no output"; continue; fi
  a=$(stat -c %s A/0/$n.RAW); b=$(stat -c %s /tmp/$n.ref)
  if cmp -s A/0/$n.RAW /tmp/$n.ref; then echo "$n: identical ($a bytes)"; else echo "$n: DIFFERENT (z80 $a, ref $b)"; cmp A/0/$n.RAW /tmp/$n.ref | head -2; fi
done
