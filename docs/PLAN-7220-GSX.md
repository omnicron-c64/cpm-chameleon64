# Plan: µPD7220 colour graphics and GSX

**Goal:** a 640×400, 16-colour graphics layer driven by a µPD7220-compatible graphics
display controller (GDC), shown together with the 80×25 text, and a GSX-80 screen
driver so GSX programs draw in colour. Target: core v0.6.

## Design choices

| Choice | Decision | Why |
|---|---|---|
| Resolution / colours | 640×400, 4 planes = 16 colours from a 4096-colour palette | matches the text screen and the 70 Hz VGA timing; Rainbow-style colour |
| Command set | the real 7220 commands (RESET, SYNC, PITCH, CURS, MASK, WDAT/RDAT, FIGS/FIGD, GCHRD, PRAM, ZOOM, CCHAR, START/BCTRL) | existing 7220 code and drivers can be adapted |
| Colour hardware | one 7220 plus a colour/plane register: each drawn pixel writes the current colour into all 4 planes | the GSX driver draws any colour with one 7220 command |
| Display timing | SYNC parameters accepted, scan-out fixed at 640×400, 70 Hz | the monitor timing stays the same |
| Video memory | 4 planes × 32 KB in SDRAM bank 255, plane words interleaved | RAM disk shrinks by 64 KB; one SDRAM row per pixel RMW and per line fetch |
| Ports | own port pair for the 7220 plus colour, plane mask, palette and layer registers | fixed in phase 0 (QX-10 compatibility considered) |
| Text and graphics | text drawn over graphics, black transparent; each layer switchable | existing software looks the same |

## Phases

### 0. Research and specification
- GSX-80 structure (`GSX.SYS`, `ASSIGN.SYS`, `DDxxxx.PRL`), BDOS function 115, the
  workstation opcodes and tables (Seasip, DRI documentation).
- µPD7220 command set, drawing parameters and status bits.
- GSX-80 kit and, if available, the MML Systems QX-10 CP/M Plus GSX driver (each
  download confirmed first).
- GSX-80 under CP/M 3 / ZPM3.
- Output: `docs/GDC7220.md`, the hardware specification.

### 1. Shared SDRAM controller
- Time-slot controller: Z80, scan-out bursts into line buffers, GDC read-modify-write.
- 50.4 MHz timing closure.
- Hardware regression with no graphics: boot, RAM disk, IEC, sound, XMAS.

### 2. Graphics display
- Planes → palette → VGA, mixed with `text80`; layer-control and palette registers.
- Temporary Z80 debug path to plane memory; `GFXTEST.COM` (colour bars, grid).

### 3. µPD7220 core
- FIFO and status, display/pitch parameters, cursor, WDAT/RDAT with MASK, logical
  operations, PRAM pattern.
- FIGS/FIGD: dots, lines, rectangles, arcs/circles, graphic characters, area patterns.
- Colour and plane registers applied to every drawn pixel.
- Python 7220 model as reference; Icarus/Verilator simulation against it; then
  `GDCTEST.COM` on hardware.

### 4. GSX driver `DDCHAM.PRL`
- Z80 assembly, PRL built with the two-ORG relocation method of `mkspr.py`.
- NDC 0–32767 → 640×400.
- Opcodes: open/close/clear/update workstation, polyline (types, colour), polymarker,
  text (8×16 font through GCHRD), filled area (driver-side span fill), GDP (bar, arc,
  pie, circle), set colour representation, writing modes, locator input (cursor keys /
  joystick), inquiries, escapes.
- SIM build: the driver's GDC command stream under RunCPM, rendered by the Python model.
- `ASSIGN.SYS`, `GSXTEST.COM`, a colour demo.

### 4b. Open GSX runtime (so the disk image can ship complete)
- Our own `GSX.SYS`: BDOS 115 trap, ASSIGN.SYS table, PRL loader, NDC ↔ pixel
  conversion, written from the published specification (Seasip, GSX-80 programmer's guide).
  It keeps the layout the GENGRAF leech of existing GSX programs pokes (jump to the trap,
  jump to the real BDOS, current device, 55-byte assignment table), so GSXTEST and other
  GENGRAF'd programs run with it. Note: the DRI source has been read for this project, so
  this is an independent implementation, not a strict clean-room one.
- Our own loader for our own GSX programs: a CP/M 3 RSX that hooks BDOS 115 (attached with
  GENCOM), or a GENGRAF-style leech.
- Drawing algorithms (Bresenham lines and circles, scan-line polygon fill, clipping) are
  written for the driver in Z80 assembly, porting from EmuTOS's VDI where useful. Its
  `vdi/` files are "GPL, version 2 or at your option any later version" (checked in
  `vdi/vdi_line.c`; DRI 1982 / Caldera 1999 / EmuTOS team), so adapted code can go into
  this GPL-3.0 repository. Ported routines keep the original copyright lines and name the
  source file.

### 5. Integration and release
- `mksys.sh` always adds our `GSX.SYS`, `DDCHAM.PRL`, `ASSIGN.SYS` and `GSXDEMO.COM`; `GSXTEST.COM` only with `WITH_GSX=1` and a local `extern/gsx`; docs; core v0.6 + BIOS v1.4 (v1.5 after the serial port and
clock of `PLAN-SERIAL.md`, which were added before this release).

## Risks
- The SDRAM rewrite touches everything: done first and regression-tested alone.
- Timing at 50.4 MHz: the drawing engine is pipelined.
- Machine-specific 7220 software runs only if ports and plane layout match exactly.
- GSX-80 and DR Graph/Draw for CP/M-80 may be hard to find.
- Space: about 3,000–4,500 more logic elements (37% → about 55% of the EP3C25).

## Status
| Phase | State |
|---|---|
| 0 | done: `docs/GDC7220.md`; GSX-80 source and GSXTEST in `/root/gsx` on the build host |
| 1 | done: `rtl/sdram_ctl.v`, `rtl/gfx_fetch.v`, `tb/tb_sdram.v`; on hardware (v0.6p1, slot 9) boot, M: with PIP [V], 1571, sound and XMAS pass; fetch checksum matches a USB-written pattern |
| 2 | done: `rtl/gfx_video.v` (fetch, line buffers, palette), layer mixing, ports $D2–$DB, BIOS v1.4 (M: to bank 254), `GFXTEST.COM`; verified on hardware (v0.6p2, slot 9) |
| 3 | done in simulation: `rtl/gdc7220.v` (FIFO, all drawing commands, RDAT/CURD, SAD scroll), reference model `tools/gdcmodel.py`, `tb/tb_gdc.v` (all scenes and 3 random streams equal to the model), `GDCTEST.COM`; verified on hardware (v0.6p3, slot 9): GDCTEST PASS, 21 read-backs and all 4 plane checksums equal to the model, drawing 4/70 s |
| 4 | done in simulation: `gsx/ddcham.asm` (DDCHAM.PRL), `ASSIGN.SYS`, `GSX.SYS` built from the DRI source, `tools/gsxtest.sh` + `tools/gsxsim.py` (GSXTEST line, marker, text, fill, GDP, colour and cell array screens rendered by the model); verified on hardware (core v0.6p3, slot 9): GSXTEST read cell array (A2) and locator with crosshair (I1) work |
| 4b | done in simulation: our `GSX.SYS` (`gsx/gsx.asm`), loader `gsx/gsxldr.asm` + `tools/gengraf.py`, `GSXDEMO.COM`; GSXTEST draws the same GDC log with our GSX.SYS as with DRI's; verified on hardware (core v0.6p3, slot 9): GSXDEMO works |
| 4c | done in simulation: PS/2 mouse (controller firmware `PS2_MOUSE`, `rtl/mouse_port.v` on ports $DC–$DF, `tb/tb_mouse.v`), DDCHAM locator and escape 16 use it; verified on hardware (core v0.6p4, slot 9): GSXTEST I1 and I2 follow the mouse, left and right buttons end input with 32 and 33, E3 reports 1 |
| 5 | done: README, ARCHITECTURE and guides updated for v0.6; the release core is the v0.6p6 build (no core source changed since; byte-identical `.rbf`), BIOS v1.5; the release `CPM3A.IMG` is built without `WITH_GSX`, so it has our `GSX.SYS`, `DDCHAM.PRL`, `ASSIGN.SYS` and `GSXDEMO.COM` but no GSXTEST and nothing of DRI's GSX |
