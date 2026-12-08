#!/bin/bash
# Build the CP/M core (firmware + Quartus), 64-bit Quartus.
# Usage: tools/build.sh [chameleon64|chameleon64v2]   (default chameleon64 = V1)
. "$(dirname "$0")/env.sh"
export QUARTUS_64BIT=1
B=${1:-chameleon64}
cd $C || exit 1
make BOARDS=$B firmware > fw.log 2>&1; echo "FW_EXIT=$?"
grep -iE 'error|overflow' fw.log | head -5; ls -l firmware/controller.bin 2>/dev/null
make BOARDS=$B BOARD=$B init > init.log 2>&1; echo "INIT_EXIT=$?"; tail -3 init.log
# Smart recompile does not notice changed $readmemh files (ROM, font): always start clean.
rm -rf $B/db $B/incremental_db $B/output_files
START=$(date +%s)
make BOARDS=$B BOARD=$B compile > compile.log 2>&1; echo "COMPILE_EXIT=$?"
echo "COMPILE_TIME=$(( $(date +%s) - START ))s"
grep -hE '^Error|Error \(' compile.log $B/*.log 2>/dev/null | head -15
for s in $B/output_files/*.fit.summary; do [ -f "$s" ] && grep -E 'Status|Device|logic elements|registers|memory bits|PLLs' "$s"; done
grep -E 'Worst-case (setup|hold) slack' $B/output_files/*.sta.rpt 2>/dev/null
ls -l $B/output_files/*.rbf 2>/dev/null
