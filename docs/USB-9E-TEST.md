# Branch usb-9e-test: core-to-PC test core

This branch is a **test build, not a release**. It is the CP/M core (V1) with
two additions used to measure the Chameleon USB chip's undocumented command
`9Eh`, which lets a core send bytes to the PC without being asked:

- `chameleon64/chameleon_usb.vhd` gets `tx_data` / `tx_valid` / `tx_ack`. A byte
  offered there is sent to the USB chip while no PC request is in progress.
  The new ports have defaults, so other top levels build unchanged.
- `chameleon64/chameleon64_top.vhd` adds a counter generator: an
  incrementing byte every `rate × 1024` clocks of 100 MHz. The PC sets `rate`
  by writing one byte to USB address `0x7F000000` (0 = off). The top level
  answers that address itself; every other address goes to the CP/M machine
  as before.

Everything else behaves like the CP/M core on `main`.

Build with `tools/build.sh` as usual and flash to a spare slot. On the PC,
with [open-source-chameleon-tools](https://github.com/omnicron-c64/open-source-chameleon-tools):

```text
python chaco/usb_tx_test.py                  rate table and loss check
python chaco/chaco.py listen --hex           watch the bytes
```

Results and the full description of the USB chip are in
[docs/USB-MICROCONTROLLER.md](https://github.com/omnicron-c64/open-source-chameleon-tools/blob/main/docs/USB-MICROCONTROLLER.md)
in that repository. Measured on a V1 with firmware 10h: 32-byte buffer in the
chip, no loss up to about 10 KB/s, ceiling about 16 KB/s.
