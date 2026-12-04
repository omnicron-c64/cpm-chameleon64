#!/bin/bash
set -e
cd /root/chameleon/cpm
cp /root/cpm_src/tools/*.py /root/cpm_src/tools/*.sh tools/ 2>/dev/null || true
cp /root/cpm_src/rtl/cpm_mist_top.sv /root/cpm_src/rtl/text80.v rtl/
cat >> .gitignore <<'EOF'
disk/*.img
disk/boot.bin
disk/*.SYS
disk/*.SPR
EOF
sort -u .gitignore -o .gitignore
git add -A
git -c user.name=omnicron-c64 -c user.email=omnicron-c64@users.noreply.github.com commit -q -m "CP/M core phase 2: CP/M Plus 3.0 boots from an SD disk image

- bios/bios3.asm: banked CP/M 3 BIOS, all in common memory
  ADM-31/ADM-3A terminal on the 80x25 display, PS/2 + C64 keyboards
  (C64 auto-repeat), four 8 MB drives on the 512-byte block interface,
  SELMEM/SETBNK/XMOVE, CCP cached in bank 4 for warm boot
- tools/mkspr.py: page-relocatable .SPR from two z80asm builds; SCB
  references marked so GENCPM points them at the real SCB; bitmap
  directly after the code (as GENCPM's RelFix reads it)
- tools/mksys.sh: GENCPM under RunCPM with DRI's BDOS, CPM3.SYS in the
  reserved tracks, CCP + DRI utilities on an 8 MB image (cpmtools)
- monitor: B command loads CPM3.SYS top-down (bank 15 staging) and starts it
- OSD overlay added to the video path (the menu was invisible)
- build.sh always starts clean: smart recompile misses \$readmemh changes
Verified on hardware: boots to A>."
git log --oneline -3
