#!/bin/bash
# Run GSXTEST under RunCPM with the SIM build of the GSX driver and render every test
# screen with the GDC reference model.
#   tools/gsxtest.sh "<keys>" [out-prefix]
# keys: GSXTEST menu keys, one test screen per key after a test number, e.g.
#   "L1 2 M F2 M" = line test 1, key, line test 2, key, main menu, fill test 2, key, menu
# PROG=GSXDEMO runs the demo instead (keys then go to the demo); GSXSYS=GSXDRI.SYS uses
# DRI's GSX.SYS instead of ours. DELAY = seconds per key. AHEAD = keys typed straight
# after the command (PROG=GSXDEMO AHEAD=x: the demo stops after its first palette cycle;
# left running, its palette writes fill RunCPM's 8 MB file limit within seconds).
# Needs tools/gsxbuild.sh output (DDCHAMS.PRL, GSX.SYS) and $GSX/test/gsxtest.com.
. "$(dirname "$0")/env.sh"
set -e
T=$WORK/gsxt
P=${2:-$WORK/gsx_}
G=$C/disk/gsx
rm -rf $T; mkdir -p $T/A/0
cp $RUNCPM/RunCPM/RunCPM $RUNCPM/CCP/CCP-DR.* $T/
cp $GSX/test/gsxtest.com $T/A/0/GSXTEST.COM
cp $G/GSXDEMO.COM $G/ASSIGN.SYS $T/A/0/
cp $G/${GSXSYS:-GSX.SYS} $T/A/0/GSX.SYS        # GSXSYS=GSXDRI.SYS: DRI's, for comparison
cp $G/DDCHAMS.PRL $T/A/0/DDCHAM.PRL
keys="$1"
D=${DELAY:-2}
# RunCPM does not exit on end of input and CCP-DR has no EXIT: stop it after the last key
TMO=${TMO:-$((5 + (${#keys} + 1) * D))}
( cd $T && { printf '%s\r%s' "${PROG:-GSXTEST}" "${AHEAD:-}"; sleep 2
             for ((i = 0; i < ${#keys}; i++)); do printf '%s' "${keys:i:1}"; sleep $D; done
             printf '\033'; sleep 1; } | timeout $TMO ./RunCPM > run.out 2>&1 || true )
tr -d '\r' < $T/run.out | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | tail -${TAIL:-40}
ls -l $T/A/0/GDCLOG.BIN
python3 $C/tools/gsxsim.py $T/A/0/GDCLOG.BIN $P --sheet ${P}sheet.png
