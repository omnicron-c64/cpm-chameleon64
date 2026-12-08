# Building

Two things are built: the **FPGA core** (`.rbf` for the Chameleon flash) and the **CP/M
system disk** (`CPM3A.IMG` for the SD card). Both are built on Linux; the project was
developed on Debian.

## Tools

| Tool | For | Notes |
|---|---|---|
| Quartus II 13.1 (Web Edition, Cyclone III) | V1 core | the 64-bit fitter: `QUARTUS_64BIT=1` (set by `tools/build.sh`) |
| Quartus Prime Lite 18.1 (Cyclone 10 LP) | V2 core | `QUARTUS_CYCLONE10LP` in DeMiSTify's `site.mk` |
| DeMiSTify + its toolchain (vbcc, EightThirtyTwo) | core | see below |
| `z80asm` (Bas Wijnen, Debian package `z80asm`) | BIOS, ROM, utilities | |
| `cpmtools` (`mkfs.cpm`, `cpmcp`, `cpmls`) | system disk | |
| Python 3 (+ Pillow for the screenshot tests) | generators, tests | |
| RunCPM | system disk, tests | runs GENCPM and the Z80 test harnesses |

## External inputs (`extern/`)

These are not in the repository. Put them (or symlinks) under `extern/`, or point the
variables in `tools/env.sh` elsewhere:

| Directory | Variable | Contents |
|---|---|---|
| `extern/RunCPM` | `RUNCPM` | a [RunCPM](https://github.com/MockbaTheBorg/RunCPM) checkout, built (`RunCPM/RunCPM` binary, `CCP/CCP-DR.*`) |
| `extern/cpm3bin` | `DRI` | the Digital Research CP/M 3 binary distribution: `GENCPM.COM`, `RESBDOS3.SPR`, `BNKBDOS3.SPR`, `CCP.COM` and the utilities |
| `extern/zpm3n10` | `ZPM` | ZPM3 (Simeon Cran): `RESBDOS3.SPR`, `BNKBDOS3.SPR`, utilities. Optional: build with `BDOS=dri` to use the DRI BDOS instead |
| `extern/zccp0293` | `ZCCP` | ZCCP, optional (copied to A: as `ZCCP.COM` when present) |
| `extern/kaypro` | `KAYPRO` | Kaypro `.td0` / `.IMG` images, optional: only for `WITH_TD0=1` and the IMGWRITE tests |
| `extern/gsx` | `GSX` | the DRI GSX-80 source (`src/gsx80_86/...`, from `gsx80_86_src.zip`) and `test/gsxtest.com` (Seasip GSXTEST), optional: DRI's GSX.SYS is built from it as `GSXDRI.SYS` for comparison tests only (never on the image); `GSXTEST.COM` goes on A: with `WITH_GSX=1` |

## The core

```
git clone https://github.com/omnicron-c64/cpm-chameleon64.git
git clone https://github.com/robinsonb5/DeMiSTify.git
cd DeMiSTify
git checkout 4a073448b16446d642b887b9276852259f5efddf
git submodule update --init --recursive
git apply ../cpm-chameleon64/patches/demistify-chameleon-c64.patch
cp site.template site.mk        # then set the Quartus paths in site.mk
cd ../cpm-chameleon64
ln -s ../DeMiSTify DeMiSTify
tools/build.sh
```

The result is `chameleon64/output_files/cpm_chameleon64.rbf`. `build.sh` prints the
fitter summary and timing slack; it deletes Quartus's database first, because smart
recompilation misses changes to the `$readmemh` files (boot ROM and font).

The DeMiSTify patch is the same one the
[C64 core](https://github.com/omnicron-c64/c64-chameleon64) uses (firmware SD protocol
and MiST preset items).

After editing `rom/monitor.asm`, run `tools/mkrom.sh` to regenerate `rtl/bootrom.hex`
before building. `FONT=/usr/share/consolefonts/Lat15-VGA16.psf.gz tools/mkrom.sh` also
regenerates the font.

Flash with the SD card removed: `chacocmd --start 0`, wait about 12 seconds, then
`chacocmd --flashrbf <slot> cpm_chameleon64.rbf`.

### Chameleon V2 (beta)

```
tools/build.sh chameleon64v2
```

builds `chameleon64v2/output_files/cpm_chameleon64v2.rbf` with the Quartus set for
Cyclone 10 LP in `site.mk`. `chameleon64v2/chameleon64v2_top.vhd` follows the V1
top-level feature for feature, with DeMiSTify's V2 I/O blocks in place of the V1 CPLD
mux: `chameleon2_io` (cartridge port, C64 keyboard and joysticks),
`chameleon2_io_ps2iec` (PS/2 and IEC inputs) and `chameleon2_io_shiftreg` (PS/2
outputs, LEDs). SPI, RTC and the IEC outputs are FPGA pins on V2; the IEC outputs are
inverted (high pulls the line low) and the sync outputs are not. Timing: setup is met;
hold on the SDRAM pins is about 0.6 ns short at the fast corner (V1: 0.27 ns, works on
hardware). The V2 build has not been tested on hardware yet.

## The system disk

```
tools/mksys.sh                  # ZPM3 BDOS (default)
BDOS=dri tools/mksys.sh         # original DRI BDOS
WITH_TD0=1 tools/mksys.sh       # also copy extern/kaypro/*.td0 onto A:
WITH_GSX=1 tools/mksys.sh       # also copy GSXTEST.COM onto A:
```

`mksys.sh`:

1. checks all assembler sources for z80asm's register-name pitfall (`tools/reglint.py`);
2. splices the MFM format table (`tools/mkmfm.py`) into the BIOS and assembles it twice
   into a relocatable, banked `BNKBIOS3.SPR` (`tools/mkspr.py --split bnkbase`);
3. runs **GENCPM** under RunCPM, answering its dialogue automatically, to make `CPM3.SYS`;
4. makes the 8 MB image `disk/cpm3a.img` (cpmtools disk definition `chameleon8m`),
   with `CPM3.SYS` in the reserved tracks and the DRI utilities, our utilities
   (`util/*.asm`), ZPM3/ZCCP extras and the BASIC examples on A:;
5. builds GSX (`tools/gsxbuild.sh`, see `docs/GDC7220.md`) and copies `GSX.SYS`,
   `DDCHAM.PRL`, `ASSIGN.SYS` and `GSXDEMO.COM` onto A:;
6. creates a blank `disk/RAMDISK.IMG` for MSAVE / MLOAD if there is none.

Copy `disk/cpm3a.img` to the SD card as `CPM3A.IMG`, and `disk/RAMDISK.IMG` if you want
to save the RAM disk.

`util/xmasdata.inc` is generated by `tools/mkxmas.py util/xmasdata.inc [preview.png]`
(the demo's scene, sprite, font and music) and is committed, so it only needs
regenerating after editing the generator. In the same way `util/noeldata.inc` (NOEL's
scene runs, dither overlays, sleigh difference tables, titles and music) comes from
`tools/mknoel.py rtl/font8x16.hex util/noeldata.inc [preview.png]`.

## Tests

Most tests assemble the **real BIOS or utility code** with a small driver and run it
under RunCPM, then compare the result with a Python model:

| Script | Checks |
|---|---|
| `tools/lintest.sh` | image addressing for QX-10, C64, Apple DO/PO and IBM 3740 (every track and sector) |
| `tools/gcrtest.sh` | C128 `.d64` / `.d71` GCR addressing |
| `tools/imgtest.sh` | IMGWRITE's Teledisk, ImageDisk and raw-image decoders against `tools/td0ref.py` (needs `extern/kaypro`) |
| `tools/imdtest.sh` | IMD decoding of Kaypro 4 images |
| `tools/blinetest.sh` | the Kaypro line-drawing code (`bline`) |
| `tools/xmastest.sh N out.png` | runs `XMAS` for N frames with VRAM in RAM and renders the screen as `text80.v` would |
| `tools/pctest.py` | `PCGET` / `PCPUT` end to end: builds a RunCPM whose SIO ports go over 127.0.0.1 to the real `modem.py` + `filesvc.py`, copies files both ways (wildcards, drives, replace, empty and text files) and damages one byte to check the retry |
| `tools/noeltest.sh [N] [prefix]` | runs `NOEL` for N frames with the GDC writes logged and renders snapshots through `gdcmodel.py` (`SW0=n` starts the sleigh early, `SNAPS=a,b` picks the frames; slow, about 2 s a frame) |

Other helpers: `tools/checksys.py` / `checkbank.py` (CPM3.SYS layout and banked-code
placement), `tools/addr2sym.py` (map USB CPU samples to BIOS symbols),
`tools/c64ext.py` / `d81ext.py` (list and extract C64 CP/M and `.d81` images),
`tools/hfe2img.py` / `hfeall.sh` (convert Gotek HFE images), `tools/td0toimd.py` and
`kimg2imd.py` (make IMD test images).

## Versions

The core version is the `V,v…` entry of `CONF_STR` in `rtl/cpm_mist_top.sv` (shown in
the OSD); the BIOS version is in its sign-on string (`signon:` in `bios/bios3.asm`).
