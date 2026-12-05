#!/bin/bash
# Convert all Kaypro 4 HFE images to raw Kaypro .IMG (8.3 names) and list them
. "$(dirname "$0")/env.sh"
mkdir -p $KAYPRO/k4img
cd $KAYPRO/hfe
for f in *.hfe; do
  b=$(basename "$f" .hfe)
  n=$(echo "$b" | tr -d ' -' | tr a-z A-Z | cut -c1-8)
  out=$KAYPRO/k4img/K4$(echo $n | cut -c1-6).IMG
  r=$(python3 $C/tools/hfe2img.py "$f" "$out")
  fmt=kpiv
  case "$r" in *"Kaypro II"*) fmt=kpii ;; esac
  files=$(cpmls -f $fmt "$out" 2>&1 | grep -v '^0:$' | wc -l)
  printf '%-28s -> %-14s %s, %s files\n' "$f" "$(basename $out)" "$(echo "$r" | cut -d: -f2-)" "$files"
done
ls $KAYPRO/k4img | wc -l
