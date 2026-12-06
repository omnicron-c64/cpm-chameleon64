# Serial port over USB: specification

Core v0.6 and later. The serial port has no connector of its own: its other end is a
program on the PC connected to the Chameleon's USB port (`pc/chammodem`, ChamModem;
how to use it: `docs/USER_GUIDE.md`). Plan and status: `docs/PLAN-SERIAL.md`.

## Z80 ports

A subset of channel A of a Z80 SIO at the Kaypro's addresses, so Kaypro builds of
terminal and transfer programs work unchanged, plus one status port of our own.

| Port | Dir | Function |
|---|---|---|
| `00h` | W | baud rate code, bits 3–0 (Kaypro COM8116 codes: 5 = 300, 7 = 1200, 0Ah = 2400, 0Ch = 4800, 0Eh = 9600, 0Fh = 19200). Passed to the PC; it does not slow the port down |
| `04h` | R | received byte (the next one is presented after the read) |
| `04h` | W | byte to send; ignored while the transmit buffer is full (RR0 bit 2 = 0) |
| `06h` | R | SIO read register selected by the pointer, then the pointer returns to 0. RR0: bit 0 received byte available, bit 2 transmit buffer has room, bit 3 DCD, bit 5 CTS, bit 6 1. RR1: bit 0 all sent (transmit buffer empty). Other registers read 0 |
| `06h` | W | SIO write register: with pointer 0, bits 2–0 select the next register and bits 5–3 = 011 (channel reset) turn DTR and RTS off; the next write goes to that register. WR5: bit 7 DTR, bit 1 RTS. Other registers are accepted and ignored |
| `01h–03h`, `05h`, `07h` | R | `FFh` (channel B and the Kaypro's other ports are not provided) |
| `E8h` | R | bit 0 DCD, bit 1 RI, bit 2 CTS, bit 3 DSR, bit 4 the PC program is attached (wrote within the last ~1.8 s); bits 7–5 0 |

Older cores read `FFh` on all of these, so software can test `E8h` bits 7–5 for 0.
Both directions have a 255-byte buffer. A Z80 reset empties both and drops DTR and
RTS. No interrupts: programs poll RR0.

## BIOS (v1.5)

CP/M 3 character device 1 is `SIO` (input, output, serial, soft baud rate, 9600 by
default; device 0 is `CRT`). The BIOS follows the SCB redirection vectors, so
`DEVICE` can put CONIN:, CONOUT:, AUXIN:, AUXOUT: and LST: on either or both. At cold
boot: console on CRT, AUX on SIO, LST on nothing. Output to SIO is dropped while
`E8h` bit 4 is 0 (no PC program), so a redirected console cannot hang. DEVINI writes
the baud setting to port `00h` (Kaypro code) for the PC program to see.

## Real-time clock

Not part of the serial port, but added with it: the controller firmware reads the
Chameleon's RTC chip (PCF2123 on the SPI bus, `CONFIG_RTC`, `firmware/overrides.c`)
every few seconds and sends it through user_io.

| Port | Dir | Function |
|---|---|---|
| `F0h–F6h` | R | BCD seconds, minutes, hours, day, month, year, weekday, as the chip holds them (mask seconds with 7Fh, hours and day with 3Fh, month with 1Fh). Reading `F0h` latches `F1h–F8h` |
| `F7h` | R | bit 7: a time has arrived since power-on (older cores: `FFh`) |
| `F8h` | R | seconds since that time arrived (stops at 255) |

The BIOS TIME function adds `F8h` to the time and converts it to the SCB date (days
since 31 Dec 1977) and BCD time; `tools/rtctest.py` checks that conversion under
RunCPM against Python for 407 dates. Setting the time (TIME with C = FFh) is not
kept: the firmware only reads the chip.

## USB side

The PC reaches the buffers through the core's USB debug window (memory read and write
commands of the Chameleon USB protocol, address `4000_0000h` + offset). Offsets
`000h–0FFh` stay the CPU-sample window used for debugging.

| Offset | Dir | Contents |
|---|---|---|
| `100h–103h` | R | `"SER1"` |
| `104h` | R | TX write index (Z80 → PC buffer; the core advances it) |
| `105h` | R/W | TX read index (the PC advances it) |
| `106h` | R/W | RX write index (PC → Z80 buffer; the PC advances it) |
| `107h` | R | RX read index (the core advances it) |
| `108h` | R/W | lines to the Z80: bit 0 DCD, 1 RI, 2 CTS, 3 DSR (CTS on at power-on) |
| `109h` | R | lines from the Z80: bit 0 DTR, 1 RTS |
| `10Ah` | R | baud rate code from port `00h` |
| `10Bh` | R | number of Z80 resets since power-on |
| `200h–2FFh` | R | TX buffer |
| `300h–3FFh` | R/W | RX buffer |

Rules: reads never change anything, so the PC may read more than it needs. Each side
writes only its own index, after the data. A buffer is empty when the indexes are
equal and full when write + 1 = read. Any PC write to `105h`, `106h` or `108h` counts
as "attached" (`E8h` bit 4).

On Linux the PC program needs access to the Chameleon's hidraw device, for example
with `/etc/udev/rules.d/60-chameleon.rules`:

    KERNEL=="hidraw*", ATTRS{idVendor}=="18d8", ATTRS{idProduct}=="201d", MODE="0666"

then `udevadm control --reload` and replug the Chameleon.

## PC program (`pc/chammodem`)

| File | Contents |
|---|---|
| `chamusb.py` | USB layer: HID packets, memory read and write; `--dump`, `--speed` |
| `serlink.py` | the rings and lines above; echo and speed tests for STERM and SERTEST |
| `telnet.py` | telnet option answers, IAC and CR NUL handling |
| `bridge.py` | serial ↔ one connection (TCP socket or SSH channel); `--connect`, `--listen` |
| `sshconn.py` | SSH sessions (paramiko, optional) |
| `modem.py` | Hayes modem: AT commands, dialling, `+++`, RING and answer, phonebook |
| `filesvc.py` | file service for `PCGET` / `PCPUT` (`util/pcget.asm`, `util/pcput.asm`, `util/pcxfer.inc`) in command mode; packet format in its header |
| `chammodem.py` | the window (Tkinter), `--nogui`, `--demo` |
| `testserver.py` | a local telnet server (127.0.0.1:2323) for tests |
| `test_*.py` | offline tests: `python -m unittest discover -p "test_*.py"` |

Requirements: Python 3.8 or later, `hidapi`; `paramiko` for SSH; Tkinter for the
window (part of Python on Windows, `python3-tk` on Debian and Ubuntu).
