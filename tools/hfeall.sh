#!/bin/bash
# Convert all Kaypro 4 HFE images to raw Kaypro .IMG (8.3 names) and list them
mkdir -p /root/kaypro/k4img
cd /root/kaypro/hfe
for f in *.hfe; do
  b=$(basename "$f" .hfe)
  n=$(echo "$b" | tr -d ' -' | tr a-z A-Z | cut -c1-8)
  out=/root/kaypro/k4img/K4$(echo $n | cut -c1-6).IMG
  r=$(python3 /root/chameleon/cpm/tools/hfe2img.py "$f" "$out")
  fmt=kpiv
  case "$r" in *"Kaypro II"*) fmt=kpii ;; esac
  files=$(cpmls -f $fmt "$out" 2>&1 | grep -v '^0:$' | wc -l)
  printf '%-28s -> %-14s %s, %s files\n' "$f" "$(basename $out)" "$(echo "$r" | cut -d: -f2-)" "$files"
done
ls /root/kaypro/k4img | wc -l
