# Chameleon CP/M Plus core: architecture

A dedicated Turbo Chameleon 64 V1 core that runs CP/M Plus 3.0: genuine Digital Research BDOS/CCP with a BIOS for this hardware. It sits in its own flash slot next to the C64 core and reuses the same DeMiSTify board support: the 832 controller and OSD, the SD card, SDRAM, the USB debug bridge, and the C64 keyboard or PS/2 keyboard.

## Clocks
| Clock | Frequency | Use |
|---|---|---|
| `clk_sys` | 50.4 MHz (27 × 28 / 15) | everything: Z80 bus, SDRAM controller, video (pixel enable every 2nd clock) |
| `SDRAM_CLK` | 50.4 MHz | SDRAM chip |
| pixel | 25.2 MHz enable | 640×400 at 70 Hz (VGA text timing), 80×25 cells of 8×16 |

## Memory
- Z80 (T80s) with a clock enable of about 4.2 MHz (`clk_sys` / 12). The clock enable stalls while an SDRAM access is in flight, so any CPU speed is safe.
- RAM is in SDRAM: one Z80 byte per 16-bit word (low byte). The word address is `{bank, A15..A0}`.
- Banking (CP/M 3): `$0000–$BFFF` comes from the selected bank (port `$A1`); `$C000–$FFFF` is common, always bank 0.
- Boot ROM: 4 KB of block RAM overlaid at `$0000–$0FFF` after reset. Reads come from the ROM and writes go to the RAM underneath. Writing bit 0 = 1 to port `$A0` removes the overlay.

## I/O ports
| Port | R/W | Function |
|---|---|---|
| `$80`/`$81` | W | video address low/high (12 bits: chars `$000–$7CF`, attributes `$800–$FCF`) |
| `$82` | R/W | video data; the address auto-increments |
| `$83`/`$84` | W | cursor position (0–1999) |
| `$85` | R/W | video control: bit0 cursor on, bit1 block cursor, bit2 blink, bit3 screen off |
| `$86`/`$87` | W | block source address (copy) |
| `$88`/`$89` | W | block count |
| `$8A` | W | block command: 1 = fill from the video address with `$8B`; 2 = copy source → video address. Read: bit0 busy |
| `$8B` | W | fill byte |
| `$90` | R | PS/2 key queue: bit0 = key available |
| `$91` | R | key code (reading pops the entry) |
| `$92` | R | flags of the head entry: bit7 pressed, bit6 extended |
| `$98–$9F` | R | C64 keyboard matrix, row PB0–PB7 (bit = PA column, 0 = pressed) |
| `$A0` | W | bit0: boot ROM off |
| `$A1` | R/W | bank for `$0000–$BFFF` (0–15) |
| `$A2` | R | 50 Hz tick counter (wraps) |
| `$B0` | W | disk: drive select 0–3 |
| `$B1–$B4` | W | disk: LBA (512-byte blocks), LSB first |
| `$B5` | W | disk command: 1 = read block into buffer, 2 = write buffer to block |
| `$B5` | R | disk status: bit0 busy, bit1 error (no image), bits 7..4 mounted drives |
| `$B6` | W | disk buffer pointer reset |
| `$B7` | R/W | disk buffer data (0–511, auto-increment) |
| `$B8–$BA` | R | selected drive's image size in 512-byte blocks |
| `$F0` | W | bit0: LED |

The disks are the OSD's mountable images (`S0`–`S3`, `.IMG`/`.DSK`), served by the 832 firmware's standard block protocol.

## Phases
1. **Bring-up:** Z80 + SDRAM + boot ROM monitor, 80-column screen, keyboards, the disk block interface (monitor commands to read and dump blocks).
2. **CP/M Plus:** BIOS3 + loader, GENCPM build, boot from an SD image. Banked CP/M 3 on the bank register.
3. **Terminal:** ADM-31/VT52-compatible escape handling in the BIOS, using the fill and copy engine for fast scrolling.
4. **Real drives:** IEC host controller with SRQ fast serial and burst mode, for a real 1571, and the 1581 (also burst-capable).
