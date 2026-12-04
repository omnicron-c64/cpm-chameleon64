#!/bin/bash
# Set up a RunCPM work dir with the DRI CP/M 3 files on A:, then try piping commands in.
R=/root/cpmrun
rm -rf $R; mkdir -p $R/A/0
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM $R/
cp /root/cpm3dl/RunCPM/CCP/CCP-DR.* $R/
cp /root/cpm3dl/cpm3bin/* $R/A/0/
ls /root/cpm3dl/RunCPM/DISK 2>/dev/null
cd $R
printf 'DIR GENCPM.COM\rEXIT\r' | timeout 10 ./RunCPM > run.out 2>&1
echo "exit=$?"
tr -d '\033' < run.out | sed 's/\[[0-9;]*[A-Za-z]//g' | tail -15
