#!/bin/bash
# Verify IMGWRITE's readers under RunCPM (decode-only mode):
#   .TD0 and the same disk as .IMD  -> must equal tools/td0ref.py output
#   raw Kaypro .IMG                 -> must equal the logical image in Kaypro
#                                      sector order (0 8 3 6 1 9 4 7 2 5)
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
  python3 $C/tools/td0toimd.py $f $R/A/0/$n.IMD > /dev/null
  cp img/$n.IMG $R/A/0/$n.IMG
  python3 - img/$n.IMG /tmp/$n.rref <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
skew = [0, 8, 3, 6, 1, 9, 4, 7, 2, 5]
out = b''.join(d[t * 5120 + s * 512: t * 5120 + s * 512 + 512] for t in range(len(d) // 5120) for s in skew)
open(sys.argv[2], 'wb').write(out)
PY
  names="$names $n"
done
cd $R
{ for n in $names; do
    printf 'IMGWRITE %s.TD0 %s.O1\r' $n $n; sleep 3
    printf 'IMGWRITE %s.IMD %s.O2\r' $n $n; sleep 2
    printf 'IMGWRITE %s.IMG %s.O3\r' $n $n; sleep 2
  done; } | timeout 240 ./RunCPM > run.out 2>&1 || true
tr -d '\r' < run.out | grep -a -E 'Teledisk v|ImageDisk|Raw Kaypro|Unknown|Done|Warning|error' | sort | uniq -c | head -12
for n in $names; do
  for k in O1:ref O2:ref O3:rref; do
    o=${k%%:*}; r=${k##*:}
    if [ ! -f A/0/$n.$o ]; then echo "$n.$o: no output"; continue; fi
    if cmp -s A/0/$n.$o /tmp/$n.$r; then echo "$n.$o: identical ($(stat -c %s A/0/$n.$o))"
    else echo "$n.$o: DIFFERENT ($(stat -c %s A/0/$n.$o) vs $(stat -c %s /tmp/$n.$r))"; cmp A/0/$n.$o /tmp/$n.$r | head -1; fi
  done
done
