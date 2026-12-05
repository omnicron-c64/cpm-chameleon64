; MLOAD [d:] - load the M: RAM disk from the RAM-disk image (RAMDISK.IMG) in a slot
; (also done automatically at power-on when a slot holds a saved RAM disk)
FUNC:	equ	2
	include	"mram.inc"
