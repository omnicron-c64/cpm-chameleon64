; iec.inc - IEC bus host primitives for the Chameleon CP/M core utilities
; (KERNAL-style serial plus C128 fast-serial burst support; same code as the
; BIOS and FORMAT71, which are verified on a real 1571).
;
; Uses: IECO/IECI/USL/USH/FSST/FSDAT ports.  Variables at the end.
;   (iecdev)  device number (default 8)
;   (fastreq) 1 = announce fast serial before ATN commands sent by bsend
;   (wlmax)   waitlong limit in 50 ms steps (default 200 = 10 s)

IECO:	equ	0C0h
IECI:	equ	0C1h
USL:	equ	0C2h
USH:	equ	0C3h
FSST:	equ	0C4h
FSDAT:	equ	0C5h
IECATN:	equ	1
IECCLK:	equ	2
IECDAT:	equ	4

; send HL = bytes, B = count to channel 15 of (iecdev); last byte with EOI.
; CY on error.
bsend:	ld	(bptr),hl
	ld	a,b
	ld	(blen),a
	ld	a,(fastreq)
	ld	(fastm),a
	ld	a,(iecdev)		; LISTEN
	or	20h
	call	atncmd
	jr	c,bs9
	ld	a,6Fh			; channel 15
	call	sendb
	jr	c,bs9
	call	atnoff
bs1:	ld	hl,(bptr)
	ld	a,(hl)
	inc	hl
	ld	(bptr),hl
	ld	(btmp),a
	ld	a,(blen)
	dec	a
	ld	(blen),a
	jr	nz,bs2
	ld	a,1
	ld	(eoif),a
bs2:	ld	a,(btmp)
	call	sendb
	jr	c,bs9
	ld	a,(blen)
	or	a
	jr	nz,bs1
	ld	a,3Fh			; UNLISTEN
	call	atncmd
	ld	de,50
	call	delay
	call	busfree
	xor	a
	ld	(fastm),a
	ld	a,2
	out	(FSST),a
	or	a
	ret
bs9:	xor	a
	ld	(fastm),a
	call	busfree
	scf
	ret

; read the drive's error channel into sbuf ("$" terminated); CY on failure
rdstat:	ld	a,(iecdev)		; TALK
	or	40h
	call	atncmd
	jr	c,rs9
	ld	a,6Fh			; secondary 15
	call	sendb
	jr	c,rs9
	call	turn
	jr	c,rs9
	ld	hl,sbuf
	ld	b,60
rs1:	push	hl
	push	bc
	call	recvb
	pop	bc
	pop	hl
	jr	c,rs9
	cp	0Dh
	jr	z,rs2
	ld	(hl),a
	inc	hl
rs2:	ld	a,(eoif)
	or	a
	jr	nz,rs3
	djnz	rs1
rs3:	ld	(hl),0Dh
	inc	hl
	ld	(hl),0Ah
	inc	hl
	ld	(hl),'$'
	ld	a,5Fh			; UNTALK
	call	atncmd
	ld	de,50
	call	delay
	call	busfree
	or	a
	ret
rs9:	call	busfree
	scf
	ret

ctog:	push	hl
	ld	hl,iecsh
	ld	a,(hl)
	xor	IECCLK
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret

; wait for a fast-serial byte, up to ~4 s; A = byte, CY on timeout
fsget:	push	hl
	push	de
	push	bc
	ld	b,200
fg0:	call	usnow
	ld	(tstart),hl
fg1:	in	a,(FSST)
	rrca
	jr	c,fg2
	call	usnow
	ld	de,(tstart)
	or	a
	sbc	hl,de
	ld	de,20000
	or	a
	sbc	hl,de
	jr	c,fg1
	djnz	fg0
	pop	bc
	pop	de
	pop	hl
	scf
	ret
fg2:	in	a,(FSDAT)
	pop	bc
	pop	de
	pop	hl
	or	a
	ret

setb:	push	hl
	ld	hl,iecsh
	or	(hl)
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret
clrb:	push	hl
	cpl
	ld	hl,iecsh
	and	(hl)
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret
busfree: xor	a
	ld	(iecsh),a
	out	(IECO),a
	ret

usnow:	in	a,(USL)
	ld	l,a
	in	a,(USH)
	ld	h,a
	ret

; wait DE microseconds
delay:	push	bc
	push	hl
	call	usnow
	ld	(tstart),hl
dy1:	call	usnow
	ld	bc,(tstart)
	or	a
	sbc	hl,bc
	or	a
	sbc	hl,de
	jr	c,dy1
	pop	hl
	pop	bc
	ret

; wait until (IECI and B) = C, at most DE microseconds; CY on timeout
waitl:	push	hl
	call	usnow
	ld	(tstart),hl
wl1:	in	a,(IECI)
	and	b
	cp	c
	jr	z,wl2
	call	usnow
	push	bc
	ld	bc,(tstart)
	or	a
	sbc	hl,bc
	or	a
	sbc	hl,de
	pop	bc
	jr	c,wl1
	pop	hl
	scf
	ret
wl2:	pop	hl
	or	a
	ret

; same, up to (wlmax) x 50 ms
waitlong: push	hl
	push	de
	ld	hl,(wlmax)
wg1:	ld	de,50000
	call	waitl
	jr	nc,wg2
	dec	hl
	ld	a,h
	or	l
	jr	nz,wg1
	pop	de
	pop	hl
	scf
	ret
wg2:	pop	de
	pop	hl
	or	a
	ret

; A = command under ATN; with (fastm) set announce a fast host first
atncmd:	push	af
	ld	a,(fastm)
	or	a
	jr	z,ac0
	ld	a,(iecsh)
	and	IECATN
	jr	nz,ac0
	ld	a,0FFh
	out	(FSDAT),a
	ld	de,0
acw:	in	a,(FSST)
	and	2
	jr	z,acw2
	inc	de
	ld	a,d
	cp	40h
	jr	c,acw
acw2:	ld	de,100
	call	delay
	ld	a,2
	out	(FSST),a
ac0:	xor	a
	ld	(eoif),a
	ld	a,IECDAT
	call	clrb
	ld	a,IECATN+IECCLK
	call	setb
	ld	b,IECDAT
	ld	c,IECDAT
	ld	de,2000
	call	waitl
	jr	c,ac9
	pop	af
	jp	sendb
ac9:	pop	af
	call	busfree
	scf
	ret

atnoff:	ld	a,IECATN
	jp	clrb

; send byte A (EOI if (eoif) <> 0); CY on error. Leaves CLK asserted.
sendb:	ld	(txb),a
	ld	a,IECCLK
	call	clrb
	ld	b,IECDAT
	ld	c,0
	call	waitlong
	ret	c
	ld	a,(eoif)
	or	a
	jr	z,sb2
	ld	b,IECDAT
	ld	c,IECDAT
	ld	de,2000
	call	waitl
	ret	c
	ld	c,0
	call	waitl
	ret	c
sb2:	ld	a,IECCLK
	call	setb
	ld	a,8
	ld	(bitn),a
sb3:	ld	a,(txb)
	rrca
	ld	(txb),a
	ld	a,IECDAT
	jr	c,sb4
	call	setb
	jr	sb5
sb4:	call	clrb
sb5:	ld	de,40
	call	delay
	ld	a,IECCLK
	call	clrb
	ld	de,40
	call	delay
	ld	a,IECCLK
	call	setb
	ld	a,IECDAT
	call	clrb
	ld	hl,bitn
	dec	(hl)
	jr	nz,sb3
	ld	b,IECDAT
	ld	c,IECDAT
	ld	de,2000
	jp	waitl

; after TALK + secondary: become listener, the device becomes talker
turn:	ld	a,IECDAT
	call	setb
	ld	a,IECATN
	call	clrb
	ld	a,IECCLK
	call	clrb
	ld	b,IECCLK
	ld	c,IECCLK
	ld	de,5000
	jp	waitl

; receive a byte into A; (eoif) = 1 if it was the last one; CY on error
recvb:	xor	a
	ld	(eoif),a
	ld	b,IECCLK
	ld	c,0
	call	waitlong
	ret	c
	ld	a,IECDAT
	call	clrb
	ld	b,IECCLK
	ld	c,IECCLK
	ld	de,250
	call	waitl
	jr	nc,rb2
	ld	a,1
	ld	(eoif),a
	ld	a,IECDAT
	call	setb
	ld	de,70
	call	delay
	ld	a,IECDAT
	call	clrb
	ld	b,IECCLK
	ld	c,IECCLK
	call	waitlong
	ret	c
rb2:	ld	a,8
	ld	(bitn),a
rb3:	ld	b,IECCLK
	ld	c,0
	ld	de,2000
	call	waitl
	ret	c
	in	a,(IECI)
	and	IECDAT
	sub	1
	ld	a,(rxb)
	rra
	ld	(rxb),a
	ld	b,IECCLK
	ld	c,IECCLK
	ld	de,2000
	call	waitl
	ret	c
	ld	hl,bitn
	dec	(hl)
	jr	nz,rb3
	ld	a,IECDAT
	call	setb
	ld	a,(rxb)
	or	a
	ret

; ---- variables
iecdev:	defb	8
fastreq: defb	1
wlmax:	defw	200
iecsh:	defb	0
eoif:	defb	0
txb:	defb	0
rxb:	defb	0
bitn:	defb	0
tstart:	defw	0
fastm:	defb	0
bptr:	defw	0
blen:	defb	0
btmp:	defb	0
sbuf:	defs	64,0
