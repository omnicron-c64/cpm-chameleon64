#!/bin/bash
# Build the CP/M Plus system disk image for the Chameleon CP/M core.
#   bios/bios3.asm --mkspr--> BNKBIOS3.SPR --GENCPM (RunCPM)--> CPM3.SYS
#   8 MB image: CPM3.SYS in the 2 reserved tracks, CCP.COM + DRI utilities on A:
. "$(dirname "$0")/env.sh"
set -e
# BDOS: ZPM3 (Simeon Cran, Z80 CP/M 3 BDOS replacement) unless BDOS=dri
if [ "${BDOS:-zpm3}" = dri ]; then BD=$DRI; else BD=$ZPM; fi
R=$WORK/cpmrun
OUT=$C/disk
mkdir -p $OUT

python3 $C/tools/reglint.py $C/bios/bios3.asm $C/util/*.asm $C/util/*.inc
# splice the generated MFM format table (tools/mkmfm.py) into the BIOS
python3 $C/tools/mkmfm.py > $OUT/mfmtab.inc
python3 - $C/bios/bios3.asm $OUT/mfmtab.inc $OUT/bios3_gen.asm <<'PY'
import sys
src, tab, out = sys.argv[1:4]
s = open(src).read()
assert ';@MFMTAB@' in s
open(out, 'w').write(s.replace(';@MFMTAB@', open(tab).read()))
PY
python3 $C/tools/mkspr.py $OUT/bios3_gen.asm $OUT/BNKBIOS3.SPR --split bnkbase

# GENCPM under RunCPM: every answer is the default (see tools/gencpm_probe.sh for the dialogue)
rm -rf $R; mkdir -p $R/A/0
cp $RUNCPM/RunCPM/RunCPM $RUNCPM/CCP/CCP-DR.* $R/
cp $DRI/GENCPM.COM $OUT/BNKBIOS3.SPR $R/A/0/
cp $BD/[Rr][Ee][Ss][Bb][Dd][Oo][Ss]3.[Ss][Pp][Rr] $R/A/0/RESBDOS3.SPR
cp $BD/[Bb][Nn][Kk][Bb][Dd][Oo][Ss]3.[Ss][Pp][Rr] $R/A/0/BNKBDOS3.SPR
echo "BDOS: $BD"
# Answers: all defaults, except data buffers outside common memory (bank 0)
# for every drive: the BIOS moves data through dmabnk, so this is safe and it
# gives the TPA the space.  A first all-default run counts the prompts before
# the per-drive buffer questions (that count varies, e.g. with a trimmed memory
# segment); each drive then asks directory buffers, data buffers, outside common.
( cd $R && { printf 'GENCPM\r'; for i in $(seq 1 120); do printf '\r'; done; } | timeout 20 ./RunCPM > gen0.out 2>&1 || true )
# replay the default run's prompts: Y for "outside of Common", Enter for the rest
python3 - $R/gen0.out > $R/answers <<'PY'
import re, sys
t = open(sys.argv[1], 'rb').read().decode('latin-1').replace('\r', '')
out = []
for m in re.finditer(r'\? ', t):
    line = t[t.rfind('\n', 0, m.start()) + 1:m.start()]
    out.append('Y' if 'outside of Common' in line else '')
sys.stdout.write(''.join(a + '\r' for a in out) + '\r' * 40)
PY
want=$(tr -d '\r' < $R/gen0.out | grep -a -c 'outside of Common')
rm -f $R/A/0/CPM3.SYS $R/A/0/GENCPM.DAT
( cd $R && { printf 'GENCPM\r'; cat answers; } | timeout 20 ./RunCPM > gen.out 2>&1 || true )
n=$(tr -d '\r' < $R/gen.out | grep -a -c 'outside of Common (N) ? Y')
if [ "$n" != "$want" ] || [ "$n" = 0 ]; then echo "GENCPM dialogue changed: $n of $want buffer answers taken"; exit 1; fi
grep -a -E 'SPR  |GENERATION DONE|ERROR' $R/gen.out | tr -d '\r' | sed 's/^/  /'
cp $R/A/0/CPM3.SYS $OUT/CPM3.SYS
ls -l $OUT/CPM3.SYS

# cpmtools disk definition (matches the DPB in bios3.asm)
cat > $OUT/diskdefs <<'EOF'
diskdef chameleon8m
  seclen 512
  tracks 512
  sectrk 32
  blocksize 4096
  maxdir 1024
  skew 0
  boottrk 2
  os 3
end
EOF
IMG=$OUT/cpm3a.img
rm -f $IMG
# boot tracks: CPM3.SYS padded to 32 KB
head -c 32768 /dev/zero > $OUT/boot.bin
dd if=$OUT/CPM3.SYS of=$OUT/boot.bin conv=notrunc status=none
cd $OUT
DISKDEFS=$OUT/diskdefs mkfs.cpm -f chameleon8m -b boot.bin -L CPM3 $IMG 2>/dev/null || \
  mkfs.cpm -f chameleon8m -b boot.bin $IMG
truncate -s 8M $IMG
for f in CCP.COM DATE.COM DEVICE.COM DIR.COM DUMP.COM ED.COM ERASE.COM GENCOM.COM GET.COM HELP.COM \
         HELP.HLP PATCH.COM PIP.COM PUT.COM RENAME.COM SAVE.COM SET.COM SETDEF.COM SHOW.COM SUBMIT.COM TYPE.COM; do
  cpmcp -f chameleon8m $IMG $DRI/$f 0:$f
done
# our own utilities (util/*.asm -> .COM)
for a in $C/util/*.asm; do
  n=$(basename $a .asm | tr a-z A-Z)
  out=$(cd $C/util && z80asm -o $OUT/$n.COM $(basename $a) 2>&1)
  if [ -n "$out" ]; then echo "$out"; exit 1; fi
  cpmcp -f chameleon8m $IMG $OUT/$n.COM 0:$n.COM
done
# ZPM3 extras on A: ZCCP (opt-in: REN DRICCP.COM=CCP.COM, REN CCP.COM=ZCCP.COM),
# its environment segment and loader, ZPM3 utilities and documentation
if [ -d $ZCCP ]; then
  cpmcp -f chameleon8m $IMG $ZCCP/ccp.com 0:ZCCP.COM
  for f in zinstal.zpm loadseg.com rsxdir.com diskinfo.com zccp.txt; do cpmcp -f chameleon8m $IMG $ZCCP/$f 0:$(echo $f | tr a-z A-Z); done
  for f in autotog.com clrhist.com setz3.com zpm3.txt; do cpmcp -f chameleon8m $IMG $ZPM/$f 0:$(echo $f | tr a-z A-Z); done
fi
# BASIC examples (util/*.bas)
for b in $C/util/*.bas; do
  [ -f "$b" ] || continue
  cpmcp -f chameleon8m $IMG $b 0:$(basename $b | tr a-z A-Z)
done
# GSX: our GSX.SYS runtime, the DDCHAM screen driver, ASSIGN.SYS and the GSXDEMO colour
# demo (tools/gsxbuild.sh). GSXTEST.COM (John Elliott, zlib licence) comes from a local
# $GSX (extern/gsx) only with WITH_GSX=1. DRI's GSX.SYS is never put on the image.
$C/tools/gsxbuild.sh > /dev/null
for f in GSX.SYS DDCHAM.PRL ASSIGN.SYS GSXDEMO.COM; do cpmcp -f chameleon8m $IMG $C/disk/gsx/$f 0:$f; done
if [ "${WITH_GSX:-0}" = 1 ]; then
  cpmcp -f chameleon8m $IMG $GSX/test/gsxtest.com 0:GSXTEST.COM
fi
# blank RAM-disk image for MSAVE / MLOAD (12 MB, header signature, nothing saved)
if [ ! -f $OUT/RAMDISK.IMG ]; then
  python3 -c "
f = open('$OUT/RAMDISK.IMG', 'wb')
f.write(b'CHAMRAMIMG01'.ljust(512, b'\\0'))
f.truncate(12 * 1024 * 1024)
"
fi
# Teledisk images for IMGWRITE (kept outside the repo: $KAYPRO). Off by
# default: mount the .TD0 in an OSD slot and run IMGWRITE B: instead.
# WITH_TD0=1 tools/mksys.sh copies them onto drive A.
if [ "${WITH_TD0:-0}" = 1 ]; then for f in $KAYPRO/*.td0; do
  [ -f "$f" ] || continue
  n=$(basename $f .td0 | tr -d '-' | tr a-z A-Z | cut -c1-8)
  cpmcp -f chameleon8m $IMG $f 0:$n.TD0
done; fi
cpmls -f chameleon8m -D $IMG | head -30
ls -l $IMG
cmp -n $(stat -c %s $OUT/CPM3.SYS) $IMG $OUT/CPM3.SYS && echo "boot tracks hold CPM3.SYS"
