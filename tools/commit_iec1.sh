#!/bin/bash
set -e
cd /root/chameleon/cpm
cp /root/cpm_src/tools/*.py /root/cpm_src/tools/*.sh tools/ 2>/dev/null || true
git add -A
git -c user.name=omnicron-c64 -c user.email=omnicron-c64@users.noreply.github.com commit -q -m "CP/M core: IEC bus to a real 1571 (standard serial)

- board: Chameleon V1 IEC lines (ATN, CLK, DATA, SRQ) wired to the guest
  (tools/patch_iec.py patches the generated board top + component)
- core: IEC line register (\$C0/\$C1), microsecond counter (\$C2/\$C3),
  SRQ fast-serial shift register (\$C4-\$C6, not used yet)
- monitor: host-side IEC protocol (LISTEN/TALK/turnaround/EOI) and
  commands J (lines), E (error channel), @ (DOS command), \$ (directory)
- setup.sh stops on any assembler message: z80asm silently turned
  ld a,I_DAT into ld a,I (constants named after Z80 registers)
Verified on hardware with a real 1571: E and \$ work."
git log --oneline -4
