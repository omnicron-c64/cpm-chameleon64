#!/bin/bash
# Rebuild the boot monitor ROM image (rtl/bootrom.hex, 8 KB) and, with
# FONT=path/to/Lat15-VGA16.psf.gz, the 8x16 font (rtl/font8x16.hex).
# Run before tools/build.sh after changing rom/monitor.asm.
. "$(dirname "$0")/env.sh"
set -e
out=$(cd $C/rom && z80asm -o monitor.bin monitor.asm 2>&1)
if [ -n "$out" ]; then echo "$out"; echo 'monitor: assembler reported problems'; exit 1; fi
python3 $C/tools/bin2hex.py $C/rom/monitor.bin $C/rtl/bootrom.hex 8192
if [ -n "$FONT" ]; then
  python3 $C/tools/mkfont.py "$FONT" $C/rtl/font8x16.hex
fi
echo "rom ok"
