#!/bin/bash
# List the GENCPM.DAT question keys from DRI's source.
cd /root/cpm3dl/cpm3src
for f in GENCPM.PLM CRDEF.PLM SETBUF.PLM; do
  echo "== $f"
  tr -d '\r' < $f | grep -n -E "'[A-Z]{5,8}" | head -60
done
