#!/bin/bash
# Build the CP/M core for the Chameleon V1 (firmware + Quartus), 64-bit Quartus.
. "$(dirname "$0")/env.sh"
export QUARTUS_64BIT=1
cd $C || exit 1
make BOARDS=chameleon64 firmware > fw.log 2>&1; echo "FW_EXIT=$?"
grep -iE 'error|overflow' fw.log | head -5; ls -l firmware/controller.bin 2>/dev/null
make BOARDS=chameleon64 BOARD=chameleon64 init > init.log 2>&1; echo "INIT_EXIT=$?"; tail -3 init.log
# Smart recompile does not notice changed $readmemh files (ROM, font): always start clean.
rm -rf chameleon64/db chameleon64/incremental_db chameleon64/output_files
START=$(date +%s)
make BOARDS=chameleon64 BOARD=chameleon64 compile > compile.log 2>&1; echo "COMPILE_EXIT=$?"
echo "COMPILE_TIME=$(( $(date +%s) - START ))s"
grep -hE '^Error|Error \(' compile.log chameleon64/*.log 2>/dev/null | head -15
for s in chameleon64/output_files/*.fit.summary; do [ -f "$s" ] && grep -E 'Status|logic elements|registers|memory bits|PLLs' "$s"; done
grep -E 'Worst-case (setup|hold) slack' chameleon64/output_files/*.sta.rpt 2>/dev/null
ls -l chameleon64/output_files/*.rbf 2>/dev/null
