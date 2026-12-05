# Plan: serial port over USB, with a PC-side modem (ChamModem)

Goal: CP/M on the Chameleon gets a serial port that terminal, BBS and file-transfer
programs can use. A PC program on the other end of the Chameleon's USB cable acts as a
Hayes-style modem: dial out to telnet/raw TCP or SSH hosts, answer incoming TCP
connections, and keep the USB debug functions (memory dump, CPU samples) available.

Comes before phase 5 of `PLAN-7220-GSX.md`, so the v0.6 release includes it.

## Transport: the Chameleon USB link

The Chameleon's USB port is a HID device (VID 18D8, PID 201D; no driver needed on
Windows, `hidraw` on Linux). Its protocol (Chameleon_USB.pdf, Beta 9h) has 34-byte
packets with memory read (90h) and write (92h + 93h data) commands that reach the
core through `chameleon_usb.vhd`, the same path `chacocmd --dumpmem` uses today.

The serial channel uses two ring buffers inside the core's debug address window
(`DBG_ADDR[30] = 1`, next to the existing CPU-sample window):

| Debug address | Contents |
|---|---|
| 4000_0100h | magic `"SER1"`, version |
| 4000_0104h | TX ring (CP/M → PC): write index (core), read index (PC writes it) |
| 4000_0108h | RX ring (PC → CP/M): write index (PC writes it), read index (core) |
| 4000_010Ch | modem lines: PC → core DCD, RI, CTS, DSR; core → PC DTR, RTS, baud setting |
| 4000_0200h | TX ring data, 256 bytes |
| 4000_0300h | RX ring data, 256 bytes |

Reads never remove anything; the PC reads indexes and data, then writes its own index
back. A repeated or over-long USB read is therefore harmless, and each side writes only
its own index, so no locking is needed. The PC polls (target every 5–10 ms, faster
while data is flowing). Expected throughput is a few KB/s each way, enough for
9600 baud and more; phase 1 measures it.

## Z80 side

- **Ports 00h, 04h, 06h: a Kaypro-style Z80 SIO channel A** (data at 04h, control /
  status at 06h, baud rate register at 00h). Read register 0 gives RX available,
  TX empty, DCD and CTS; read register 1 the error bits; write register 5 sets DTR and
  RTS. Kaypro builds of IMP, MEX, QTERM, Kermit and BYE then work without new overlays.
  The register subset is checked against Kaypro and Z80 SIO documentation first, and
  only what those programs use is implemented.
- **BIOS v1.5:** AUXIN, AUXOUT, AUXIST and AUXOST use the port; the CP/M 3 character
  device table gets a `SIO` device, so `DEVICE AUX:=SIO`, `PIP` to and from `AUX:` and
  `DEVICE CONOUT:=CRT,SIO` work.
- The baud rate written by programs is passed to the PC (shown in the GUI) but does not
  slow anything down, unless "pace to baud rate" is on in the PC program, for software
  that relies on real timing.

## PC side: ChamModem (Python 3, Windows and Linux)

- Python 3 with `hidapi` (USB) and Tkinter (GUI, part of standard Python). `paramiko`
  only for SSH, optional. A headless mode (`chammodem --nogui`) for servers.
- **Modem emulation (Hayes command set):**
  - `AT`, `ATZ`, `AT&F`, `ATE0/1`, `ATQ0/1`, `ATV0/1` (word or number result codes),
    `ATH0/1`, `ATO`, `ATA`, `ATI`, `ATS0=n` (auto-answer after n rings), `ATS2` /
    `ATS12` (escape `+++` with guard time), `AT&C1` (DCD follows the connection),
    `AT&D2` (DTR drop hangs up), `A/` (repeat).
  - `ATDT host[:port]` or `ATDP`: telnet connection (default port 23) with telnet
    option negotiation handled in the PC program. `ATDT` with a phonebook entry name
    or number (`ATDT 5551234` → an address from the phonebook).
  - `ATDS name` or a phonebook entry marked SSH: SSH session to a host (paramiko),
    with password or key stored in the phonebook, or asked for in the GUI.
  - Result codes `OK`, `CONNECT 9600` (rate from the port setting), `RING`,
    `NO CARRIER`, `ERROR`, `BUSY`, `NO ANSWER`.
- **Incoming:** listens on a TCP port (default 6400, configurable). A caller produces
  `RING` on the CP/M side; `ATA` or auto-answer connects, so CP/M BBS programs
  (BYE, RBBS, etc.) can take calls. A second caller gets a busy message.
- **Direct mode** (no modem): the serial port goes straight to one TCP connection or a
  local terminal window in the GUI, for file transfer tests.
- **GUI:** connection state, modem lines (DCD, RI, DTR, RTS), baud, a phonebook
  editor, listen port, a terminal window that shows (and can type into) the serial
  stream, and the log.
- **USB debug panel:** memory dump and write, CPU address samples (the 4000_0000h
  window), the same things `chacocmd --dumpmem/--readmem/--writemem` do, built into
  the program. While ChamModem runs, it owns the USB link; a "Release USB" button
  stops polling so `chacocmd` (and flashing) can use it, and "Attach" resumes.
  `chacocmd` must not run at the same time, since packets would interleave.

## Phases

| Phase | Work | Check |
|---|---|---|
| S1 | Python USB layer: open the HID device, status, memory read/write; replace `chacocmd --dumpmem` for the existing debug window; measure packets per second | dump matches `chacocmd` output, throughput number |
| S2 | Core: rings in the debug window, SIO channel A subset on ports 00h/04h/06h, `tb/tb_serial.v` | testbench: Z80-side and USB-side traffic both ways, wrap-around, full buffers |
| S3 | PC: serial bridge (direct mode) to a TCP port, loopback test, throughput | `PIP AUX:` text both ways, bytes per second |
| S4 | BIOS v1.5: AUX device, device table; `SERTEST.COM` (echo / count test) | SIM build in RunCPM where possible, then hardware |
| S5 | Modem emulation, telnet, incoming calls, SSH, phonebook | unit tests of the AT parser in Python; dial a public telnet BBS; call in from another PC |
| S6 | Tkinter GUI with debug panel; Linux check (udev rule for the HID device) | runs on Windows and on the Debian build box |
| S7 | Docs (USER_GUIDE serial section, `docs/SERIAL.md` port spec), then v0.6 release (phase 5) | |

## Status

| Phase | State |
|---|---|
| S1 | done: `pc/chammodem/chamusb.py` (status, version, memory read/write, `--dump`, `--speed`). On Windows with firmware 10h: 34-byte HID reports without a report ID; read reply is `80h 20h` + 32 bytes; writes are `92h` address, `93h` with the count in the control byte, `9Fh`. Dumps match `chacocmd --dumpmem`. 500 packets/s (2.0 ms round trip), so 16 KB/s of reads; a serial poll (indexes, data, index write) gives several KB/s each way |
| S2 | done: `rtl/serial_port.v` (two 256-byte rings, Kaypro-style SIO channel A on 00h/04h/06h, status port E8h), `tb/tb_serial.v` (3000 random bytes each way, registers, reset), `pc/chammodem/serlink.py` (PC side and an echo test), `util/sterm.asm` (STERM.COM), spec `docs/SERIAL.md`. Verified on hardware (core v0.6p5, slot 9): STERM's keys reach the PC, the PC's echo, DCD and link state reach STERM; 3952 bytes PC → STERM in 2.0 s (about 2 KB/s, including STERM's screen output) |
| S3 | done: `pc/chammodem/bridge.py` (serial ↔ one TCP connection: `--connect host[:port]`, `--listen port` with a busy message for a second caller, DCD follows the call, DTR drop hangs up, `--raw` or telnet), `telnet.py` (option answers, IAC and CR NUL handling), `testserver.py`, `test_bridge.py` (7 offline tests). Verified on hardware: STERM through the bridge to the test server, HELP/TIME/BLAST 8000/BYE; the hang-up shows as carrier off |
| S4 | done: BIOS v1.5 (device `SIO`, CP/M 3 redirection through the SCB vectors, AUX on SIO at boot, output dropped while no PC program), `SERTEST.COM` + `serlink.py --sink/--source`. Added at the user's request: the RTC (core v0.6p6: `spirtc`, `rtc_cs`, `CONFIG_RTC`, a `get_rtc` override that waits for the V1 chip select, ports F0h–F8h; BIOS TIME, `tools/rtctest.py` 407 dates). Verified on hardware (core v0.6p6, slot 9, CPM3A_v15.IMG): DATE shows the right time; SERTEST 32 KB each way with 0 errors, CP/M → PC 9576 bytes/s, PC → CP/M 6374 bytes/s; `PIP AUX:=` and `PIP file=AUX:` transfer text; `DEVICE CONOUT:=CRT,SIO` copies DIR to the PC. TPA is 256 bytes smaller (BDOS at E700h) |
| S5 | modem done: `pc/chammodem/modem.py` (Hayes commands, telnet / raw / SSH / phonebook dialling, `+++` with guard time, RING and RI with `ATA` or S0 auto-answer, busy message for a second caller, &C / &D, settings and phonebook in `~/.chammodem.json`), `sshconn.py` (paramiko, optional; first-use host keys kept in `~/.chammodem_known_hosts`), `bridge.py` takes socket or SSH connections, `test_modem.py` (17 offline tests; 24 with `test_bridge`, pass on Windows and Linux). Verified on hardware with STERM: `ATDT 127.0.0.1:2323` to the test server, `+++` / `ATH`; an incoming call rang, `ATA` answered and text went both ways; `ATDT 5550189` (phonebook, SSH, paramiko 5.1.0, key login) reached a Debian shell, `exit` gave NO CARRIER. SSH sessions use TERM `adm31` and drop bash's bracketed-paste codes. QTERM / IMP / Kermit not yet tried |
| S6 | done: `pc/chammodem/chammodem.py` (Tkinter window: status and line lights, traffic monitor and send line, phonebook and settings editors, USB debug panel with memory read/write, CPU samples, decoded serial registers and firmware version, Release USB / Attach, reconnects after a lost link, SSH password prompt; `--nogui`, `--demo`), `test_gui.py` (3 demo-mode tests; 27 tests in all). Verified on Windows with the Chameleon and STERM. Linux (Debian 13, `python3-tk`): all 27 tests pass, the GUI ones under `xvfb-run`; without hidapi the window shows "USB: not found" and keeps retrying |
| S7 | done: `docs/SERIAL.md` (PC program files, requirements), USER_GUIDE, README, ARCHITECTURE (ports 00h–07h, DCh–DFh, E8h, F0h–F8h, USB debug window), `pc/chammodem/README.md`; release packaging with v0.6 (`chammodem.zip`) |

## Risks

- **USB rate and latency.** Measured in S1: 2 ms per packet, enough for 38400 baud.
  A write costs at least 3 packets (92h, 93h, 9Fh), so PC→CP/M data and its index are
  written in one sequence where the ring allows.
- **Linux access:** needs a udev rule for 18D8:201D (documented, installer script).
- **Kaypro SIO details:** programs may poke registers this subset lacks; QTERM, IMP and
  Kermit are tested in S5, and missing registers are added then.
