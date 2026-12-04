#!/bin/bash
set -e
cd /root/chameleon/cpm
cp /root/cpm_src/tools/*.py /root/cpm_src/tools/*.sh tools/ 2>/dev/null || true
sed -i 's/Boot ROM: 4 KB of block RAM overlaid at `\$0000–\$0FFF`/Boot ROM: 8 KB of block RAM overlaid at `$0000–$1FFF`/' ARCHITECTURE.md || true
git add -A
git -c user.name=omnicron-c64 -c user.email=omnicron-c64@users.noreply.github.com commit -q -m "CP/M core: 1571 burst mode (fast serial) on the real drive

Following Commodore's C128 sources (KERNAL serial.src, CP/M FAST8502/CXDISK):
- fast host announcement: \$FF on the SRQ fast-serial port (4 us half-bits)
  before each ATN command
- burst commands on channel 15 (U0 + cmd ...): Inquire Disk first (logs the
  disk for burst access), then Read; status and data bytes are clocked out
  by toggling CLK and arrive in the SRQ shift register
- monitor command Q t s [1]: burst-read one sector to \$3000 and dump it
- boot ROM 8 KB (\$0000-\$1FFF); RAM test and CPM3.SYS staging at \$2000
Verified on hardware: Q 12 0 reads the BAM (inquire 01, burst 01)."
git log --oneline -5
