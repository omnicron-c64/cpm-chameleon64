# cpm-chameleon64

A **CP/M Plus 3.0 machine** for the **Turbo Chameleon 64 V1** (Cyclone III EP3C25)
— with an untested **V2 beta** (Cyclone 10 LP), see below —
built with [DeMiSTify](https://github.com/robinsonb5/DeMiSTify). A Z80 with
16 MB of banked RAM, an 80×25 screen, a 640×400 16-colour graphics screen with a
µPD7220-compatible drawing engine and GSX, SD-card disk images, an 11 MB RAM disk, an
SN76489 sound chip, a serial port over USB with a Hayes modem on the PC side, the
Chameleon's real-time clock — and **real Commodore 1571 / 1581 drives on the IEC
bus**, which read and write C128 CP/M disks and MFM disks from other CP/M machines
such as the Kaypro, just as C128 CP/M does.

It runs in its own flash slot next to your other Chameleon cores and needs no C64
to work: use a PS/2 keyboard and the docking station, or plug the Chameleon into a
C64 and use the C64 keyboard.

```
Chameleon CP/M Plus BIOS v1.6 (banked; ZPM3; M: RAM disk; sound; serial; RTC; A-D images, E:/F: 1571/1581 on IEC 8/9)
A>
```

## Features

- **Z80** (T80) at about 4.2 MHz, **banked CP/M Plus 3.0** with the ZPM3 BDOS (or the
  original DRI BDOS), about 60 KB TPA.
- **80×25 text** on VGA (640×400 at 70 Hz) in white, green or amber, with reverse,
  dim, blink and underline attributes and a hardware fill/copy engine for fast scrolling.
- **Terminal emulation**: ADM-31 (as C128 CP/M) or **Kaypro '84**, including the
  Kaypro block graphics (160×100), pixel set/clear and line drawing, so Kaypro
  software such as *Ladder* and *Aliens* looks right.
- **Drives**
  - **A:–D:** disk images on the SD card, mounted from the OSD. A: is the 8 MB
    system disk; B:–D: also take **Kaypro II/4, C128 CP/M `.d64`/`.d71`/`.d81`,
    C64 CP/M, Apple II CP/M (DOS and ProDOS order), IBM 3740 8"** and Epson QX-10
    images, recognised by size or chosen with `SETFMT`.
  - **E:/F:** a **real 1571 or 1581** on IEC device 8 / 9, with C128 fast serial
    and burst mode. C128 CP/M GCR disks (single and double sided) and the MFM
    formats C128 CP/M supports: Kaypro II/IV, Osborne DD, Epson QX-10 and Euro,
    IBM-8 SS/DS and Slicer.
  - **M:** an 11 MB **RAM disk** in SDRAM that survives a reset, and can be saved to
    and loaded from an image on the SD card (`MSAVE` / `MLOAD`, loaded
    automatically at power-on).
- **Write disk images to real floppies**: `IMGWRITE` writes Teledisk `.TD0`,
  ImageDisk `.IMD` and raw Kaypro `.IMG` images to disks in the 1571, and
  `FORMAT71` formats C128 CP/M disks.
- **Sound**: an SN76489 (3 tone channels + noise) on port `E0h` and a terminal
  bell for `^G`. `SNTEST`, `TUNE`, `SNBASIC.BAS` and the `XMAS` demo show it off.
- **A Christmas demo for everyone**: type `XMAS` for a snowy night scene in block
  graphics, with falling snow that settles into drifts, a twinkling tree, a snowman,
  chimney smoke, Santa's sleigh flying past the moon, greetings and a scroller, while
  the SN76489 plays *Jingle Bells* (with sleigh bells), *We Wish You a Merry Christmas*
  and *Deck the Halls*. Merry Christmas!
- **NOEL, a Christmas demo in colour** (v0.6 core): type `NOEL` for a night scene in
  640×400 and 16 colours, with snow that settles on the ground, the roof and the tree,
  chasing tree lights, a fire flickering in the windows, chimney smoke, twinkling stars,
  Santa's sleigh crossing the moon and changing greetings, while the SN76489 plays
  *Hark! The Herald Angels Sing*, *Good King Wenceslas*, *Joy to the World* and
  *Silent Night*.
- **Graphics** (new in v0.6): 640×400 in 16 colours from 4096, behind or over the
  text, drawn by a **µPD7220-compatible GDC** (lines, arcs, rectangles, area fill,
  characters, read-back, scrolling) at the 7220's ports. **GSX-80** programs draw on it
  through our own GSX-compatible `GSX.SYS` and the `DDCHAM` screen driver: lines,
  markers, scalable text, fills, circles and arcs, cell arrays, palette and input.
  `GSXDEMO` shows it off.
- **PS/2 mouse** in the Chameleon's mouse port, used by the GSX locator.
- **Serial port over USB** (new in v0.6): the Chameleon's USB cable carries a serial
  port that CP/M sees as a Kaypro's Z80 SIO channel A, so Kaypro terminal and transfer
  programs work; CP/M 3's `AUX:` device and `DEVICE` redirection use it too. About
  9.5 KB/s to the PC and 6 KB/s back.
- **ChamModem**, the PC end (Python, Windows and Linux, `pc/chammodem`): a **Hayes
  modem** that dials telnet, raw TCP and **SSH** hosts (`ATDT bbs.example.com`), answers
  incoming TCP calls with `RING` / `ATA` so CP/M BBS programs can take calls, keeps a
  phonebook, and has a window with line lights, a traffic monitor and a USB debug panel.
- **File copying over USB**: `PCGET *.COM` and `PCPUT *.TXT` in CP/M copy files to
  and from a folder on the PC through ChamModem (checked blocks, wildcards, any drive),
  so the SD card can stay in the Chameleon.
- **Real-time clock** (new in v0.6): `DATE` and file date stamps use the Chameleon's
  clock chip.
- **Joystick** (either DB9 port) mapped to keys from the OSD, so games can be
  played with a joystick.
- **USB debugging** with `chacocmd` or ChamModem while the core runs (CPU address
  samples, memory).

Hardware status: everything above is tested on real hardware except the **1581**,
which follows C128 CP/M's driver but has not been tried on a drive yet. Kaypro serial
programs: Kermit-80 3.9A (Kaypro II build) transfers files both ways through ChamModem;
QTERM and IMP are expected to work but have not been tried yet. DR Draw runs with
our GSX from BIOS v1.6 on (which gives the TPA 2.5 KB more).

## Quick start

Download `cpm_chameleon64.rbf`, `CPM3A.IMG` and (optional) `RAMDISK.zip` and
`chammodem.zip` from
[Releases](https://github.com/omnicron-c64/cpm-chameleon64/releases), or build them yourself.

1. Flash the core into a free slot (here slot 8), with the SD card **removed**:
   ```
   chacocmd --start 0
   chacocmd --flashrbf 8 cpm_chameleon64.rbf
   ```
   (`--start 0` first, then wait about 12 seconds.)
2. Put the system disk image `CPM3A.IMG` on the SD card. Optionally add `RAMDISK.IMG`
   (unzipped) for saving the RAM disk, and any disk images you want to use.
3. Start the core from the Chameleon menu. Open the OSD (left button or F12), mount
   `CPM3A.IMG` as **Drive A:**, and type **`B`** at the boot monitor.

### Chameleon V2 (beta)

`cpm_chameleon64v2_beta.rbf` is the same core built for the Chameleon V2. It has
**not been tested on V2 hardware yet**. Flash it the same way and use the same
`CPM3A.IMG`; the disk images do not depend on the board. Booting, SD images, keyboard
and video should work as on V1. The parts most likely to need fixes are the IEC drives
(1571/1581), the PS/2 mouse and the USB debug link (`chacocmd --dumpmem`). Please
report what works and what doesn't in the
[issues](https://github.com/omnicron-c64/cpm-chameleon64/issues).

See the **[user guide](docs/USER_GUIDE.md)** for drives, formats, the utilities, the
terminal, graphics, the serial port and the OSD options.

For the serial port, run ChamModem on the PC the Chameleon's USB cable goes to
(Python 3 with `pip install hidapi`; `pip install paramiko` for SSH; Linux also needs
`python3-tk` and the udev rule in [docs/SERIAL.md](docs/SERIAL.md)):
```
python chammodem.py
```
Then, in CP/M, `STERM` and `ATDT host` (or any Kaypro terminal program). To copy
files, put them in the PC folder `ChamFiles` (in your home folder; changeable in
Settings) and type `PCGET name` in CP/M; `PCPUT name` copies the other way.

## Repository layout

| Path | Contents |
|---|---|
| `rtl/` | the machine: `cpm_mist_top.sv` (Z80 bus, banking, I/O, IEC, disks), `text80.v` (display), `sdram_ctl.v`, `gfx_video.v` and `gdc7220.v` (graphics), `sound.v` (SN76489), `serial_port.v`, `mouse_port.v`, T80 |
| `tb/` | Verilog testbenches (SDRAM, graphics, GDC against a Python model, mouse, serial) |
| `gsx/` | GSX: `GSX.SYS` runtime, `DDCHAM` screen driver, program loader, `GSXDEMO` |
| `pc/chammodem/` | ChamModem, the PC side of the serial port (Python), with its tests |
| `chameleon64/` | Chameleon V1 board glue (from [c64-chameleon64](https://github.com/omnicron-c64/c64-chameleon64)) |
| `chameleon64v2/` | Chameleon V2 board glue (beta): the V1 top-level ported to the V2 I/O blocks |
| `firmware/` | DeMiSTify controller configuration |
| `rom/monitor.asm` | boot monitor (8 KB ROM: boot, disk and IEC diagnostics) |
| `bios/bios3.asm` | the banked CP/M 3 BIOS: console/terminal, all drive types, RAM disk |
| `util/` | CP/M utilities (`*.COM`) and BASIC examples, all z80asm source |
| `tools/` | build scripts, generators and test harnesses (many run the real Z80 code under RunCPM) |
| `patches/` | the DeMiSTify patch this core is built with |
| `docs/` | [user guide](docs/USER_GUIDE.md), [building](docs/BUILDING.md), [graphics controller](docs/GDC7220.md), [serial port](docs/SERIAL.md), development plans |
| `ARCHITECTURE.md` | hardware design, memory map and I/O ports |

## Building

In short: Quartus II 13.1, DeMiSTify at a pinned commit plus `patches/`, then
`tools/build.sh` for the core and `tools/mksys.sh` for the CP/M system disk, which
needs the DRI CP/M 3 binaries, RunCPM, z80asm and cpmtools.
Details: **[docs/BUILDING.md](docs/BUILDING.md)**.

## Credits

- **CP/M Plus 3.0** by Digital Research (BDOS, CCP, GENCPM and utilities; not part of
  this repository). **ZPM3** and **ZCCP** by Simeon Cran.
- **T80** Z80 core by Daniel Wallner and others.
- **DeMiSTify** by Alastair M. Robinson; MiST `osd.v` and `user_io.v` by Till Harbaum;
  `sdram.v` by Sorgelig; `chameleon_usb.vhd` by Peter Wendrich.
- C128 CP/M (28 May 1987) by Commodore / Digital Research was the reference for the
  1571 GCR layout, fast serial/burst protocol and the MFM format table.
- 8×16 font from the Linux console font Lat15-VGA16 by Dmitry Bolkhovityanov
  (see `rtl/FONT_LICENSE.txt`).
- GSX-80 by Digital Research: our `GSX.SYS` and driver follow its published interface
  (John Elliott's documentation at seasip.info); DRI's GSX binaries are not included.
  GSXTEST by John Elliott was used for testing.
- ChamModem uses hidapi (cython-hidapi) and, for SSH, paramiko.
- Tested with RunCPM by Marcelo Dantas, z80asm by Bas Wijnen and cpmtools by
  Michael Haardt.

## License

GPL-3.0 (see `LICENSE`), as DeMiSTify and the MiST modules it is built from.
`rtl/T80` keeps its own BSD-style license, `chameleon64/chameleon_usb.vhd` is LGPL,
and the font has its own license in `rtl/FONT_LICENSE.txt`.

CP/M and ZPM3 are not part of this repository, but the system disk `CPM3A.IMG` on the
[Releases](https://github.com/omnicron-c64/cpm-chameleon64/releases) page contains them:

- **CP/M 3** (BDOS, CCP, GENCPM output and the utilities) © Digital Research / DRDOS, Inc.,
  distributed under the July 2022 grant by Bryan Sparks: *"a right to use, distribute,
  modify, enhance, and otherwise make available in a nonexclusive manner CP/M and its
  derivatives."*
- **ZPM3** and **ZCCP** © Simeon Cran, released as freeware with published source.
