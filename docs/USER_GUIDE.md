# User guide

## Starting up

1. Start the core from the Chameleon menu with the SD card inserted.
2. Open the OSD and mount the system disk `CPM3A.IMG` as **Drive A:**.
3. At the boot monitor prompt type **`B`** to load CP/M 3 from drive A. (`?` lists the
   other monitor commands: block dump, IEC status and directory, and so on.)

The sign-on shows the BIOS version, then the `A>` prompt. A keyboard is needed: a
PS/2 keyboard on the docking station, or the C64 keyboard when the Chameleon sits in a
C64's cartridge port.

## OSD options

| Option | Choices | Notes |
|---|---|---|
| Drive A: | `.IMG` `.DSK` `.CPM` | the system disk (8 MB native format) |
| Drive B: – D: | `.IMG` `.DSK` `.CPM` `.TD0` `.IMD` `.D64` `.D71` `.D81` `.PO` | data disks in many formats, see below; `.TD0`/`.IMD` are for `IMGWRITE B:` |
| Screen colour | White, Green, Amber | |
| Joystick keys | Cursor ^E^X^S^D, Numbers 8 2 4 6, I J K L, Off | both DB9 ports, merged |
| Joystick fire | Space, Return | |
| Chars 80-FF | Kaypro graphics, Latin-1 | how characters 80h–FFh are drawn |
| Terminal | ADM-31 (C128), Kaypro | escape sequences, see below |
| Reset | | restarts the Z80; the RAM disk M: is kept |

Programs that detect the terminal at start-up (Aliens, for example) must be restarted
after you change the Terminal option.

## Drives

| Drive | What | Format |
|---|---|---|
| A: | SD image in OSD slot 0 | native 8 MB (system disk) |
| B: – D: | SD images in OSD slots 1–3 | native, or a foreign format (below) |
| E: | real drive, IEC device 8 | 1571 or 1581 |
| F: | real drive, IEC device 9 | 1571 or 1581 |
| M: | RAM disk in SDRAM | about 11 MB, 4 KB blocks, 512 directory entries |

### Image formats on B: – D:

The format is chosen from the image size when the drive is first used:

| Image | Size (512-byte blocks) | Format |
|---|---|---|
| Kaypro II (SSDD) | 400 | 40 tracks × 10 × 512, skewed |
| Kaypro 4 (DSDD) | 800 | as Kaypro II, both sides |
| C128 CP/M `.d64` / `.d71` | 341 / 683 | GCR images with the C128 CP/M boot sector |
| C128 CP/M `.d81` | 1600 | 1581 layout |
| Apple II CP/M (DOS order) | 280 | 35 tracks × 16 × 256 |
| IBM 3740 8" SSSD | 500 | 77 tracks × 26 × 128, skew 6 |
| native | 16384 (8 MB) | like drive A: |

Images whose size is ambiguous need **`SETFMT`**:

```
SETFMT              show the format of every slot
SETFMT B: QX10      Epson QX-10 (same size as a Kaypro 4)
SETFMT C: C64       C64 CP/M .d64 (same size as a plain CBM disk)
SETFMT D: APPLEPO   Apple II CP/M in ProDOS order (.po)
SETFMT B: AUTO      back to automatic
```

Names: `AUTO NATIVE KAYPRO2 KAYPRO4 QX10 C128 C1581 C64 APPLE APPLEPO IBM8`.
The setting lasts until a reset. Unknown sizes and plain (non-CP/M) `.d64` images are
refused instead of being misread.

### Real drives on E: and F:

Connect a 1571 (device 8) or a second drive (device 9) to the Chameleon's IEC socket.
The BIOS talks C128 fast serial and burst mode, and detects the disk on each login:

- **C128 CP/M GCR disks**, single or double sided.
- **MFM disks** in the formats C128 CP/M knows: Kaypro II and IV, Osborne DD,
  Epson QX-10 and Euro, IBM-8 SS and DS, Slicer.
- **1581** disks in the C128 CP/M 1581 format (implemented, not yet tried on a drive).

`FORMAT71` makes a blank double-sided C128 CP/M disk in the 1571 on device 8.

### RAM disk M:

M: is an 11 MB drive in SDRAM (banks 17–254; bank 255 holds the graphics planes). It
is fast and keeps its files across a reset, but it is empty after
the Chameleon is switched off. To keep it across power-off, save it to a RAM-disk
image on the SD card.

**The image.** `RAMDISK.IMG` (12 MB) comes in `RAMDISK.zip` on the Releases page
(`tools/mksys.sh` also makes one). Unzip it onto the SD card and mount it in the OSD
as Drive B:, C: or D:. That slot then only holds the saved copy of M:. It is not a
CP/M drive, so `DIR D:` shows nothing useful.

**Saving.** Copy your files to M: (`PIP M:=E:*.*`, `PCGET *.* M:`, ...), then type
`MSAVE`, or `MSAVE D:` to name the slot (without a drive it uses the first slot
holding a RAM-disk image). It prints `Saving M: to slot D: ... done, n blocks of 4 KB`.
Each `MSAVE` replaces the previous save, so run it again whenever you change M: and
want to keep the change.

**Loading.**

- *Automatically at power-on:* after switching on, mount `RAMDISK.IMG` in the OSD
  **before** you press `B` at the boot monitor. While booting, the BIOS prints
  `Loading M: from the RAM-disk image... done`, and `DIR M:` shows your files.
- *By hand:* if you mounted the image after CP/M started, type `MLOAD` (or `MLOAD D:`).
  `MLOAD` replaces everything on M: with the saved copy; it does not merge.
- After a reset (not a power-off) M: still holds its files, so nothing is loaded and
  M: keeps what it had, including changes you have not saved yet.

A typical session:

```
(OSD: mount RAMDISK.IMG as Drive D:)
A>PIP M:=E:*.*
A>MSAVE
Saving M: to slot D: ... done, 25 blocks of 4 KB.
(switch off; later switch on, mount RAMDISK.IMG as D: in the OSD, press B)
Loading M: from the RAM-disk image... done
A>DIR M:
```

Messages from `MSAVE` and `MLOAD`:

| Message | Meaning |
|---|---|
| `No RAM-disk image mounted` | no slot holds `RAMDISK.IMG`: mount it in B:, C: or D: |
| `no RAM-disk image in that slot` | the slot you named holds another kind of image |
| `the image holds no saved RAM disk yet` | (`MLOAD`) a fresh image: run `MSAVE` first |
| `disk error` | the SD card could not be read or written |
| `no M:` | the core is older than v0.4 and has no RAM disk |

Programs that look for their files on M: first, such as DR Draw, start faster from
it; keep a saved copy so you do not have to copy them again after every power-on.

## Utilities on A:

| Command | What it does |
|---|---|
| `SETFMT` | choose the format of an image slot (above) |
| `FORMAT71` | format a C128 CP/M double-sided disk in the 1571 (device 8) |
| `TEST71` | IEC diagnostic: send DOS commands, show status, read back the drive's command buffer |
| `IMGWRITE` | write a disk image to a real disk in the 1571 (below) |
| `MSAVE` / `MLOAD` | save / load the RAM disk M: |
| `SNTEST` | sound test: bell, scales, chord, fade, noise |
| `TUNE` | plays *Ode to Joy* |
| `GSXDEMO` | GSX colour demo (see Graphics below) |
| `STERM` | simple terminal on the serial port (see Serial port below); ^] quits |
| `SERTEST` | serial speed test: `SERTEST T [kb]` sends, `SERTEST R` receives |
| `PCGET` / `PCPUT` | copy files from / to a folder on the PC through ChamModem (see Copying files below) |
| `XMAS` | Christmas demo: snowy scene, sleigh and carols (needs Chars 80-FF = Kaypro graphics) |
| `NOEL` | Christmas demo in colour on the graphics screen: snowy night, sleigh across the moon, four carols (core v0.6 or later) |
| `SNBASIC.BAS` | sound from MBASIC (`OUT 224,...`); MBASIC is not included |
| `ZCCP.COM` | ZCCP command processor, opt-in: `REN DRICCP.COM=CCP.COM` then `REN CCP.COM=ZCCP.COM` |

Plus the usual CP/M 3 utilities (PIP, DIR, SHOW, SET, DEVICE, ...).

### IMGWRITE: images to real disks

```
IMGWRITE B:              image mounted in OSD slot B: (.TD0, .IMD or raw .IMG)
IMGWRITE NAME.TD0        image stored as a CP/M file
```

It formats each track exactly as the image records it (sector IDs, size, side) and
writes the sectors with burst commands, into the 1571 on device 8. Accepted: Teledisk
`.TD0` (including LZHUF-compressed "advanced" images), ImageDisk `.IMD`, and raw
Kaypro II/4 `.IMG` files. The 1571 writes MFM at 250 kbit/s, 40 tracks. A disk written
this way works in a real Kaypro and on E: here.

## Terminal

### ADM-31 (default, as C128 CP/M)

| Sequence | Action |
|---|---|
| `ESC = r c` | cursor to row r, column c (each + 32) |
| `^Z`, `ESC *`, `ESC :` | clear screen |
| `^^` | home |
| `ESC T` / `ESC t` | clear to end of line |
| `ESC Y` / `ESC y` | clear to end of screen |
| `ESC E` / `ESC R` | insert / delete line |
| `ESC Q` / `ESC W` | insert / delete character |
| `ESC )` / `ESC (` | dim on / off |
| `ESC G n` | attributes: 0 normal, 2 blink, 4 reverse, 8 underline |
| `^H` `^L` `^K` `^J` `^M` | left, right, up, line feed, return |
| `^G` | bell |

### Kaypro '84 (OSD Terminal = Kaypro)

Adds to the above:

| Sequence | Action |
|---|---|
| `^X` / `^W` | clear to end of line / screen |
| `ESC B n` / `ESC C n` | turn on / off: 0 inverse, 1 dim, 2 blink, 3 underline, 4 cursor, 6 save / restore cursor |
| `ESC * r c` | set pixel (r 0–99, c 0–159, each + 32) |
| `ESC space r c` | clear pixel |
| `ESC L r1 c1 r2 c2` | draw a line |
| `ESC D r1 c1 r2 c2` | erase a line |

With **Chars 80-FF = Kaypro graphics**, characters 80h–FFh are the Kaypro '84 2×4 block
graphics (160×100 pixels on the 80×25 screen). With Latin-1 they are ordinary characters.

## Graphics (GSX)

Since core v0.6 the machine has a 640 × 400 graphics screen with 16 colours from a
palette of 4096, drawn by a µPD7220-compatible graphics controller (ports `D0h`–`D7h`,
see `docs/GDC7220.md`). It sits behind the text screen; text stays visible over it.

Programs draw on it through **GSX-80**, Digital Research's graphics system for CP/M.
A: has everything a GSX program needs:

| File | What it is |
|---|---|
| `GSX.SYS` | the GSX runtime (our own, GSX-80 compatible) |
| `DDCHAM.PRL` | the screen driver for this machine |
| `ASSIGN.SYS` | which driver is device 1: `01 @:DDCHAM` (`@` = the current drive) |
| `GSXDEMO.COM` | colour demo: string art, a sunburst and bars with a cycling palette; any key ends it |

A GSX program has a small loader in front of it, which reads `ASSIGN.SYS`, loads the
driver and `GSX.SYS` at the top of memory, and then runs the program. Our loader looks
for each file on the current drive first and then on A:, so `GSXDEMO` runs from any
drive. GSX programs made for other CP/M machines with DRI's GENGRAF (DR Graph,
GSXTEST, ...) run here too, but their loader only looks on the current drive: copy
`GSX.SYS`, `ASSIGN.SYS` and `DDCHAM.PRL` next to them.

DR Draw runs too (BIOS v1.6 or later; with v1.5 it was about 1.25 KB short of memory
and dropped back to the prompt after its licence screen). It looks for its files on
M: first and then on the current drive.

What the driver offers: lines in 6 styles, 6 marker types, text in 8 sizes (16 to
128 pixels high) at 0°, 90°, 180° and 270°, filled areas (solid, 6 patterns, 6 hatches),
bars, arcs, pie slices, circles, cell arrays (also read back), the palette, a crosshair
locator moved with the cursor keys (8 pixels per key, any other key picks the point)
or with a PS/2 mouse in the Chameleon's mouse port (any button picks the point), and
valuator, choice and string input from the keyboard. Open Workstation clears the
graphics screen and turns it on; Close Workstation turns it off again.

## Keyboard and joystick

The PS/2 keyboard and the C64 keyboard both work. The PS/2 cursor keys send the
WordStar keys `^E ^X ^S ^D`. The joystick (either port) sends the keys chosen in the OSD, which
covers most Kaypro games: Ladder, for example, uses *Numbers 8 2 4 6* with fire =
Space.

## Sound

Port `E0h` is an SN76489 (3.579545 MHz clock, as in the BBC Micro or Sega Master
System): write the chip's own command bytes. Any write to port `E1h` sounds the bell.
`util/snd.inc` and `util/notes.inc` have helpers and a note table for assembler
programs; `SNBASIC.BAS` shows the same from BASIC.

## Serial port

The serial port runs over the Chameleon's USB cable: its other end is a Python program
on the PC (`pc/chammodem`, Windows and Linux, needs `pip install hidapi`). CP/M sees
it as channel A of a Kaypro's Z80 SIO (data `04h`, control `06h`, baud rate `00h`), so
Kaypro versions of terminal and transfer programs work; details in `docs/SERIAL.md`.
Measured speed: about 9.5 KB/s from CP/M to the PC and 6 KB/s the other way, whatever
baud rate a program sets.

In CP/M 3 the port is the character device `SIO`; `AUX:` uses it from start-up:

| Command | Effect |
|---|---|
| `PIP AUX:=FILE.TXT` | send a text file (ends at ^Z) |
| `PIP FILE.TXT=AUX:` | receive a text file up to ^Z |
| `DEVICE CONOUT:=CRT,SIO` | console output also to the serial port; `DEVICE CONOUT:=CRT` stops it |
| `DEVICE CONIN:=CRT,SIO` | keys from the keyboard or the serial port |
| `DEVICE LST:=SIO` | printer output to the serial port |

While no PC program is attached, output to `SIO` is dropped instead of waiting, so a
redirected console cannot hang the machine.

On the PC (in `pc/chammodem`):

| Command | Effect |
|---|---|
| `python chammodem.py` | the modem in a window (below): status lights, a monitor of the serial traffic, phonebook and settings editors, a USB debug panel (memory read/write, CPU samples, serial registers) and a Release USB button for `chacocmd`; `--nogui` runs it in a console, `--demo` without a Chameleon, `--folder DIR` serves PCGET / PCPUT from DIR. Linux needs `python3-tk` |
| `python modem.py` | Hayes modem on the serial port (below), console only; takes calls on port 6400 (`--listen PORT`, `--listen 0` for none, `--bind 127.0.0.1` for this PC only) |
| `python bridge.py --connect host[:port]` | connect the serial port to a telnet host (port 23 by default); `--raw` for plain TCP |
| `python bridge.py --listen 6400` | take incoming telnet calls on port 6400; carrier (DCD) is on during a call |
| `python serlink.py --echo 600` | echo test for `STERM` |
| `python serlink.py --sink` / `--source 32768` | the PC side of `SERTEST T` / `SERTEST R` |
| `python chamusb.py --dump 0x100 0x80` | memory dump over USB, like `chacocmd --dumpmem` |

Only one program can use the USB link at a time: stop these (or press Release USB in
the window) before running `chacocmd` or flashing.

### The modem (`modem.py`)

Terminal and BBS programs talk to it with AT commands, as to a Hayes modem:

| Command | Effect |
|---|---|
| `ATDT host[:port]` | telnet call (port 23 by default); `ATDP` and `ATD` are the same |
| `ATDT raw:host:port` | plain TCP call, no telnet handling |
| `ATDT ssh:user@host[:port]` | SSH session (needs `pip install paramiko`; key or agent login, a password in the phonebook, or one typed into the window when asked) |
| `ATDT 5551234`, `ATDS name` | phonebook entry |
| `+++` | back to command mode during a call (1 s pause before and after; S12) |
| `ATO` / `ATH` | back online / hang up |
| `ATA` | answer a call (`RING` appears every 6 s); `ATS0=n` answers after n rings |
| `ATZ`, `AT&F`, `AT&W` | stored settings, factory settings, store the settings |
| `ATE0/1`, `ATQ0/1`, `ATV0/1`, `ATX0-4` | echo, quiet, word or number results, result set |
| `AT&C1` / `AT&C0` | carrier (DCD) follows the call / always on |
| `AT&D0-3` | dropping DTR: ignored / command mode / hang up / hang up and reset |
| `ATSn=v`, `ATSn?`, `AT&V`, `ATI` | S-registers, settings, version |
| `A/` | repeat the last command |

Results are `OK`, `CONNECT 9600` (the baud rate CP/M set), `RING`, `NO CARRIER`,
`ERROR`, `BUSY` (refused) and `NO ANSWER` (timeout, S7 seconds). Any key cancels a
dial. A second caller during a call gets a busy message; an unanswered caller is
sent away after 10 rings.

Settings and the phonebook live in `~/.chammodem.json`:

    {
      "listen": 6400,
      "phonebook": {
        "555-1234": {"host": "bbs.example.com", "port": 23},
        "unix":     {"host": "myserver", "type": "ssh", "user": "me", "key": "~/.ssh/id_ed25519"},
        "raw":      {"host": "10.0.0.5", "port": 5000, "type": "raw"}
      },
      "term": "adm31", "columns": 80, "rows": 24
    }

SSH sessions tell the host the terminal is `adm31` (the console's default
emulation; `kaypro` suits OSD Terminal = Kaypro; a `"term"` in an entry overrides
it). bash's bracketed-paste codes (`ESC [?2004h/l`) are taken out, since a CP/M
screen would show them. SSH host keys not in the system's `known_hosts` are accepted
on the first call and kept in `~/.chammodem_known_hosts`; a changed key is refused.

### Copying files (`PCGET`, `PCPUT`)

While ChamModem runs (and is not on a call), CP/M can copy files to and from one
folder on the PC, so the SD card can stay in the Chameleon. The folder is `ChamFiles`
in your home folder (`C:\Users\name\ChamFiles` on Windows), made when first used;
change it in Settings ("PCGET / PCPUT folder") or with `--folder DIR`.

| Command | Effect |
|---|---|
| `PCGET NOEL.COM` | copy one file from the PC folder to the current drive |
| `PCGET *.COM B:` or `PCGET B:*.COM` | copy matching files to B: |
| `PCPUT NOTES.TXT` | copy a file to the PC folder |
| `PCPUT B:*.*` | copy all files of B: (current user area) to the PC |

- Wildcards work as in CP/M. Only PC files with 8.3 names are seen (others are
  skipped); CP/M has no folders, so subfolders are not copied.
- A received file is written as `NAME.$$$` and replaces the old file only when it is
  complete; on the PC a file is written as `name.part` and renamed at the end.
- PCPUT replaces a PC file of the same name (in any letter case). Text files (`.TXT`,
  `.ASM`, `.BAS`, `.DOC`, `.SUB`, ...) are cut at the CP/M end-of-file mark (^Z);
  other files keep whole 128-byte records. Files from the PC are padded with ^Z to a
  whole record.
- Every 1 KB block has a CRC and is asked again if damaged or late. If ChamModem is
  not running the programs say so at once; if it is on a call they report "No answer
  from ChamModem" after about 10 s.
- Speed is at most the link's (about 6 KB/s to CP/M, 9.5 KB/s to the PC), less when
  the disk is slow; copying to a real drive on E: or F: works at the drive's pace.
- The window's log lists each file; the traffic monitor leaves the packets out.

The packet format is described in `pc/chammodem/filesvc.py`.

### Kermit

Kermit-80 (the Kaypro II build) works through ChamModem: `CONNECT`, dial with
`ATDT host` or `ATDT ssh:user@host`, start Kermit on the host, escape back (Ctrl-\ then
C; on the C64 keyboard Ctrl-£) and `SEND` or `RECEIVE`. Receiving onto a real drive
(E:, F:) needs longer timeouts on the host, because Kermit-80 does not read the line
while it writes to the disk; with C-Kermit:

    kermit -C "set send timeout 20 fixed, set file type binary, send file, exit"

Kermit-80 keeps an existing file and renames the new one (`RAND&.BIN`) unless
`SET WARNING OFF` is given first.

## Clock

`DATE` shows the time from the Chameleon's real-time clock, and files get date stamps
when they are enabled with `INITDIR` (part of DRI's CP/M 3 distribution, not on A:)
and `SET [CREATE=ON,UPDATE=ON]`. Set the clock
outside CP/M (for example from the Chameleon's C64-mode menu): `DATE SET` changes the
time only until the next `DATE` reads the clock again, because the core can read the
clock chip but not write it.

## Debugging over USB

With the Chameleon's USB cable connected, `chacocmd --addr 0x40000000 --len 0x40 --dumpmem`
returns live Z80 address samples (bytes 0/1 address, 2 bank, 3 bus status, 4/5 last OUT
port and data; the pattern repeats every 16 bytes). `tools/addr2sym.py` maps them to
BIOS symbols. ChamModem's USB debug tab shows the same samples, memory and the serial
registers without `chacocmd`; press Release USB there before using `chacocmd`. Flash
only after `chacocmd --start 0`, with the SD card out.
