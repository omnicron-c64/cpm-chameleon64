#!/bin/bash
# Show the first words of each memory init image Quartus generated for the guest.
cd /root/chameleon/cpm/chameleon64/db || exit 1
for f in *.mif; do
  echo "== $f"
  grep -m1 -E 'WIDTH|DEPTH' "$f"
  awk '/CONTENT BEGIN/{on=1; next} on && NF {print; n++} n>=4 {exit}' "$f"
done
