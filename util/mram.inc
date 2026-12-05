; mram.inc - MSAVE / MLOAD shared code (the .asm sets FUNC): save or load the M: RAM disk to / from the
; RAM-disk image (RAMDISK.IMG) mounted in an OSD slot, through the BIOS
; user function (jump vector entry 30).
;   MSAVE [d:]    save M: to the image in slot d (default: the first slot
;                 holding a RAM-disk image)


	org	100h
	ld	sp,stack
	ld	a,(5Ch)			; drive given on the command line?
	or	a
	jr	z,ms1
	dec	a
	jr	ms2
ms1:	ld	c,3			; find the slot
	call	userf
	cp	0FFh
	jp	z,nofind
ms2:	ld	(slot),a
	add	a,'A'
	ld	(s_slot),a
	ld	de,s_doing
	call	print
	ld	a,(slot)
	ld	e,a
	ld	c,FUNC
	call	userf
	or	a
	jp	nz,fail
	push	hl
	ld	de,s_ok
	call	print
	pop	hl
	call	pdec
	ld	de,s_blocks
	call	print
	if	FUNC = 2
	ld	de,1000h		; M: changed under CP/M: reset that drive
	ld	c,37
	call	5
	endif
	jp	0

nofind:	ld	de,s_nofind
	call	print
	jp	0
fail:	push	af
	ld	de,s_fail
	call	print
	pop	af
	dec	a
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,errtab
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	call	print
	jp	0

; call the BIOS user function: entry = (0001h) + 57h (wboot entry + 29 * 3)
userf:	push	de
	ld	hl,(1)
	ld	de,57h
	add	hl,de
	pop	de
	jp	(hl)

print:	ld	c,9
	jp	5
; HL in decimal
pdec:	ld	de,-10000
	call	pd1
	ld	de,-1000
	call	pd1
	ld	de,-100
	call	pd1
	ld	de,-10
	call	pd1
	ld	a,l
	add	a,'0'
	ld	e,a
	ld	c,2
	jp	5
pd1:	ld	a,'0'-1
pd2:	inc	a
	add	hl,de
	jr	c,pd2
	sbc	hl,de
	ld	c,a
	ld	a,(pdz)
	or	a
	jr	nz,pd3
	ld	a,c
	cp	'0'
	ret	z
pd3:	ld	a,1
	ld	(pdz),a
	push	hl
	ld	e,c
	ld	c,2
	call	5
	pop	hl
	ret
pdz:	defb	0

slot:	defb	0
	if	FUNC = 2
s_doing: defb	"Loading M: from slot "
	else
s_doing: defb	"Saving M: to slot "
	endif
s_slot:	defb	"X: ...$"
s_ok:	defb	" done, $"
s_blocks: defb	" blocks of 4 KB.",0Dh,0Ah,"$"
s_nofind: defb	"No RAM-disk image mounted (mount RAMDISK.IMG in slot B, C or D).",0Dh,0Ah,"$"
s_fail:	defb	" failed: $"
errtab:	defw	e1, e2, e3, e4
e1:	defb	"no M: (core v0.4 or later needed)",0Dh,0Ah,"$"
e2:	defb	"no RAM-disk image in that slot",0Dh,0Ah,"$"
e3:	defb	"the image holds no saved RAM disk yet",0Dh,0Ah,"$"
e4:	defb	"disk error",0Dh,0Ah,"$"
	defs	64,0
stack:
