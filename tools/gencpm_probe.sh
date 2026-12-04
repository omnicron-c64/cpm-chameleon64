#!/bin/bash
# Run GENCPM under RunCPM accepting every default, to list its questions.
R=/root/cpmrun
rm -rf $R; mkdir -p $R/A/0
cp /root/cpm3dl/RunCPM/RunCPM/RunCPM /root/cpm3dl/RunCPM/CCP/CCP-DR.* $R/
cd /root/cpm3dl/cpm3bin && cp GENCPM.COM RESBDOS3.SPR BNKBDOS3.SPR $R/A/0/
cp /root/chameleon/cpm/bios/BNKBIOS3.SPR $R/A/0/
cd $R
{ printf 'GENCPM\r'; for i in $(seq 1 120); do printf '\r'; done; } | timeout 20 ./RunCPM > gen.out 2>&1
tr -d '\033' < gen.out | sed 's/\[[0-9;]*[A-Za-z]//g' | tr -d '\r' | sed -n '/GENCPM/,$p' | head -150
ls -l $R/A/0/
