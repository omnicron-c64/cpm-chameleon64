# ChamModem

The PC end of the serial port of the Chameleon CP/M core (v0.6 and later): a Hayes
modem that connects CP/M to telnet, raw TCP and SSH hosts and takes incoming calls,
over the Chameleon's USB cable.

## Install

- Python 3.8 or later.
- `pip install hidapi` (USB). Optional: `pip install paramiko` (SSH).
- Windows: nothing else; the Chameleon needs no driver.
- Linux: `python3-tk` for the window (Debian/Ubuntu: `apt install python3-tk`) and
  access to the Chameleon's hidraw device, `/etc/udev/rules.d/60-chameleon.rules`:

      KERNEL=="hidraw*", ATTRS{idVendor}=="18d8", ATTRS{idProduct}=="201d", MODE="0666"

  then `udevadm control --reload` and replug the Chameleon.

## Run

    python chammodem.py            the window
    python chammodem.py --nogui    console only
    python chammodem.py --demo     try the window without a Chameleon

In CP/M: `STERM` (or a Kaypro terminal program), then `AT`, `ATDT host[:port]`,
`ATDT ssh:user@host`, `ATA` when it rings. Settings and the phonebook are kept in
`~/.chammodem.json`. `PCGET name` and `PCPUT name` in CP/M copy files from and to the
folder `~/ChamFiles` (Settings or `--folder DIR` change it) while ChamModem is in
command mode. ChamModem owns the USB link while it runs: press Release USB (or
quit) before using `chacocmd` or flashing.

Full description: `docs/USER_GUIDE.md` (Serial port) and `docs/SERIAL.md` in the
cpm-chameleon64 repository.

Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.
