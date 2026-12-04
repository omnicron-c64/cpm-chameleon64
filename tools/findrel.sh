#!/bin/bash
cd /root/cpm3dl/cpm3src
grep -l -i 'relfix' *.ASM *.PLM 2>/dev/null
for f in $(grep -l -i 'relfix' *.ASM 2>/dev/null); do
  echo "== $f"
  tr -d '\r' < "$f" | awk 'tolower($0) ~ /relfix/ {on=1} on {print; n++} n > 90 {exit}'
done
