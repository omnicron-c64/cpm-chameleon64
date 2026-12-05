# Architecture

A dedicated Turbo Chameleon 64 V1 core that runs CP/M Plus 3.0: the Digital Research
(or ZPM3) BDOS and CCP with a BIOS written for this hardware. It reuses DeMiSTify's
Chameleon board support: the 832 controller CPU and OSD, the SD card, SDRAM, the USB
debug bridge, the C64 keyboard and PS/2 input, the joystick ports and the IEC socket.

## Clocks

| Clock | Frequency | Use |
|---|---|---|
| `clk_sys` | 50.4 MHz (27 × 28 / 15) | everything: Z80 bus, SDRAM controller, video |
| `SDRAM_CLK` | 50.4 MHz | SDRAM chip |
| pixel | 25.2 MHz enable | 640×400 at 70 Hz, 80×25 cells of 8×16 |

## Memory

- **Z80** (T80s) with a clock enable of about 4.2 MHz (`clk_sys` / 12). The enable
  stalls while an SDRAM access is in flight.
- **RAM** is SDRAM, one Z80 byte per 16-bit word. The word address is
  `{bank[7:0], A15..A0}`: 256 banks of 64 KB = 16 MB.
- **Banking**: `$0000–$BFFF` comes from the bank in port `$A1`; `$C000–$FFFF` is common
  (always bank 0).
  - Banks 0–3: CP/M 3 (bank 0 holds the banked BDOS, the banked BIOS segment and the
    directory/data buffers; bank 1 is the TPA). Bank 4: the CCP copy for warm boot.
  - Bank 16: RAM-disk signature; banks 17–254: RAM disk M:.
  - Bank 255: graphics planes (640×400×4, plane words interleaved; see docs/GDC7220.md).
- **Boot ROM**: 8 KB of block RAM overlaid at `$0000–$1FFF` after reset (reads from ROM,
  writes to the RAM below). Port `$A0` bit 0 = 1 removes it.

## Video

`rtl/text80.v`: 80×25 characters in a 4 KB dual-port VRAM (characters `$000–$7CF`,
attributes `$800–$FCF`), 8×16 font in block RAM. Attribute bits: 0 reverse,
1 underline, 2 blink, 3 dim. With the OSD option *Chars 80-FF = Kaypro graphics*,
characters `80h–FFh` are drawn as Kaypro '84 2×4 block graphics: value = code − 80h,
block row n (scanlines 4n..4n+3) has its left block in bit 2n+1 and its right block in
bit 2n; bit 7 (bottom left) can only be shown through reverse video, which the BIOS
does automatically. A fill/copy engine moves VRAM blocks for scrolling.

## Sound

`rtl/sound.v`: an SN76489 compatible (3 tone channels with 10-bit periods, a noise
channel, 4-bit attenuation) clocked at 3.579545 MHz, plus a bell tone generator, mixed
and output through a sigma-delta DAC on both audio channels.

## IEC

The Chameleon's IEC socket drives ATN, CLK, DATA and SRQ. The Z80 bit-bangs the
standard serial protocol and uses a hardware shift register for **C128 fast serial**
(bytes clocked by SRQ), which the BIOS needs for the 1571/1581 burst commands.

## I/O ports

| Port | R/W | Function |
|---|---|---|
| `$80` / `$81` | W | VRAM address low / high (12 bits) |
| `$82` | R/W | VRAM data; the address auto-increments |
| `$83` / `$84` | W | cursor position (0–1999) |
| `$85` | R/W | video control: bit 0 cursor on, bit 1 block cursor, bit 2 cursor blink, bit 3 screen off |
| `$86` / `$87` | W | block engine source address |
| `$88` / `$89` | W | block engine count |
| `$8A` | W | block command: 1 = fill from the VRAM address with `$8B`, 2 = copy source → VRAM address. Read: bit 0 busy |
| `$8B` | W | fill byte |
| `$90` | R | PS/2 key queue: bit 0 = key available |
| `$91` | R | key code (reading pops the entry) |
| `$92` | R | flags of the head entry: bit 7 pressed, bit 6 extended |
| `$93` | R | joysticks, both ports merged: bit 0 right, 1 left, 2 down, 3 up, 4 / 5 fire (1 = active) |
| `$94` | R | OSD options: bits 2–1 colour, 4–3 joystick keys, 5 fire key, 6 Latin-1 instead of graphics, 7 Kaypro terminal |
| `$98–$9F` | R | C64 keyboard matrix rows PB0–PB7 (bit = PA column, 0 = pressed) |
| `$A0` | W | bit 0: boot ROM off |
| `$A1` | R/W | bank for `$0000–$BFFF` (0–255) |
| `$A2` | R | 70 Hz frame counter (wraps) |
| `$B0` | W | SD image: drive select 0–3 |
| `$B1–$B4` | W | SD image: block number (512-byte blocks), LSB first |
| `$B5` | W | command: 1 = read block into the buffer, 2 = write the buffer to the block |
| `$B5` | R | status: bit 0 busy, bit 1 error (no image), bits 7..4 mounted drives |
| `$B6` | W | buffer pointer reset |
| `$B7` | R/W | buffer data (512 bytes, auto-increment) |
| `$B8–$BA` | R | selected drive's image size in 512-byte blocks |
| `$C0` | R/W | IEC outputs: bit 0 ATN, 1 CLK, 2 DATA, 3 SRQ (1 = pull the line low) |
| `$C1` | R | IEC lines, same bits (1 = line is low) |
| `$C2` / `$C3` | R | microsecond timer low / high (reading `$C2` latches both) |
| `$C4` | W | bit 1: clear the fast-serial receiver |
| `$C4` | R | fast serial: bit 0 byte received, bit 1 sending, bit 2 overrun |
| `$C5` | W | send a byte by fast serial (SRQ clock, DATA bits) |
| `$C5` | R | received fast-serial byte |
| `$C6` | W | fast-serial half-bit time in µs |
| `$D0` | R/W | graphics: µPD7220 GDC status (read) / parameter (write) |
| `$D1` | R/W | graphics: GDC read data (read) / command (write) |
| `$D2` | R/W | graphics: drawing colour (bits 3–0) |
| `$D3` | R/W | graphics: plane write enable (bits 3–0) |
| `$D4` | R/W | graphics: palette index (resets the byte phase) |
| `$D5` | R/W | graphics: palette data, `0000RRRR` then `GGGGBBBB`; the index then advances |
| `$D6` | R/W | graphics: layer control, bit 0 graphics on, 1 text on, 2 text background transparent, 3 graphics over text (reset 06h) |
| `$D7` | R/W | graphics: read plane (bits 1–0) |
| `$D8` / `$D9` | W | temporary graphics word pointer (word in bank 255), auto-increment. `$D8` read: bit 0 busy |
| `$DA` / `$DB` | W | temporary graphics word: low byte, then high byte (stores the word) |
| `$E0` | W | SN76489 command byte |
| `$E1` | W | bell (any value) |
| `$F0` | W | bit 0: LED |

The SD images are the OSD's mountable slots `S0`–`S3`, served by the DeMiSTify
firmware's block protocol.

## Software

- **Boot monitor** (`rom/monitor.asm`): boots CP/M (`B`: loads `CPM3.SYS` from drive A
  blocks 0–63), dumps blocks, shows IEC drive status and directories, tests the
  keyboard and burst mode.
- **BIOS** (`bios/bios3.asm`), split by `mkspr.py --split bnkbase` into a common part
  (jump table, console and terminal, keyboard and joystick, drive dispatch, RAM disk,
  bank-call and inter-bank copy helpers) and a banked part in bank 0 (IEC, 1571 / 1581
  GCR and MFM drivers, foreign image formats, RAM-disk save and load, line drawing).
  Data moves between banks through a 128-byte bounce buffer in common memory.
- **CP/M 3** is generated by DRI's GENCPM under RunCPM (`tools/mksys.sh`).

## History

1. Bring-up: Z80, SDRAM, boot monitor, 80-column screen, keyboards, SD block interface.
2. CP/M Plus boots from an SD image.
3. Terminal (ADM-31, then Kaypro '84 with block graphics), joystick.
4. Real drives: IEC, a 1571 with fast serial and burst mode, C128 GCR and MFM disks,
   FORMAT71 and IMGWRITE.
5. Foreign image formats on SD (Kaypro, C128, C64, Apple, IBM 3740, QX-10), banked BIOS.
6. ZPM3 BDOS, RAM disk M: with save and load, SN76489 sound.
