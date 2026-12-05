; TEST71 - IEC command-channel diagnostic for the 1571 (device 8).
; Sends DOS commands, shows the drive status, and reads the drive's command
; buffer ($0200, 42 bytes) back with M-R to see what the drive received.
; (routines below are shared with FORMAT71)

BDOS:	equ	5
IECO:	equ	0C0h
IECI:	equ	0C1h
USL:	equ	0C2h
USH:	equ	0C3h
FSST:	equ	0C4h
FSDAT:	equ	0C5h
IECATN:	equ	1
IECCLK:	equ	2
IECDAT:	equ	4

	org	100h
start:	ld	sp,stack
	call	busfree
	ld	de,t_st
	call	print
	call	showst
	; 1: "I0" plain serial
	xor	a
	ld	(fastreq),a
	ld	de,t_i0
	call	print
	ld	hl,cmdi0
	ld	b,2
	call	bsend
	jp	c,tnodrv
	call	showst
	; 2: "U0>M1" plain serial, then dump the buffer
	ld	de,t_m1s
	call	print
	ld	hl,cmdm1
	ld	b,5
	call	bsend
	jp	c,tnodrv
	call	showst
	call	mrdump
	; 3: "U0>M1" with the fast announcement, then dump
	ld	a,1
	ld	(fastreq),a
	ld	de,t_m1f
	call	print
	ld	hl,cmdm1
	ld	b,5
	call	bsend
	jp	c,tnodrv
	xor	a
	ld	(fastreq),a
	call	showst
	call	mrdump
	jp	quit
tnodrv:	ld	de,s_nodrv
	jp	fail

showst:	call	rdstat
	jr	c,ss9
	ld	de,sbuf
	jp	print
ss9:	ld	de,t_nost
	jp	print

; M-R $0200, 42 bytes; print what comes back as hex
mrdump:	ld	de,t_mr
	call	print
	ld	hl,cmdmr
	ld	b,6
	call	bsend
	jr	c,md9
	ld	a,48h			; TALK 8
	call	atncmd
	jr	c,md9
	ld	a,6Fh
	call	sendb
	jr	c,md9
	call	turn
	jr	c,md9
	ld	a,42
	ld	(tries),a
md1:	call	recvb
	jr	c,md9
	call	phex
	ld	e,' '
	call	putc
	ld	a,(eoif)
	or	a
	jr	nz,md2
	ld	hl,tries
	dec	(hl)
	jr	nz,md1
md2:	ld	a,5Fh			; UNTALK
	call	atncmd
	ld	de,50
	call	delay
	call	busfree
	ld	de,s_crlf
	jp	print
md9:	call	busfree
	ld	de,t_nost
	jp	print

cmdi0:	defb	"I0"
cmdmr:	defb	"M-R",00h,02h,42
t_st:	defb	0Dh,0Ah,"Status at start: $"
t_i0:	defb	"I0: $"
t_m1s:	defb	"U0>M1 (plain): $"
t_m1f:	defb	"U0>M1 (fast announce): $"
t_mr:	defb	"Drive command buffer: $"
t_nost:	defb	"(no answer)",0Dh,0Ah,"$"

fail:	call	print
quit:	call	busfree
	ld	c,0
	jp	BDOS

; ---- helpers
print:	ld	c,9
	jp	BDOS
putc:	ld	c,2
	jp	BDOS
phex:	push	af
	rrca
	rrca
	rrca
	rrca
	call	phex1
	pop	af
phex1:	and	0Fh
	add	a,90h
	daa
	adc	a,40h
	daa
	ld	e,a
	jp	putc
fillbuf: ld	hl,f71buf
	ld	b,0
fb1:	ld	(hl),a
	inc	hl
	djnz	fb1
	ret
zero:	ld	(hl),0
	inc	hl
	djnz	zero
	ret

; read the drive's error channel into sbuf ("$" terminated); CY on failure
rdstat:	ld	a,48h			; TALK 8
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

; ---- C128 GCR layout (as in the BIOS): HL = 256-byte sector -> ftrk/fsec/fside
zones:	defb	2
	defw	357
	defb	1,21
	defb	1
	defw	133
	defb	18,19
	defb	0
	defw	108
	defb	25,18
	defb	0
	defw	85
	defb	31,17

xlat:	xor	a
	ld	(fside),a
	ld	de,680
	or	a
	sbc	hl,de
	jr	nc,xl1
	add	hl,de
	jr	xl2
xl1:	ld	a,10h
	ld	(fside),a
xl2:	ld	ix,zones
xl3:	ld	e,(ix+0)
	ld	d,0
	add	hl,de
	ld	e,(ix+1)
	ld	d,(ix+2)
	or	a
	sbc	hl,de
	jr	c,xl4
	ld	de,5
	add	ix,de
	jr	xl3
xl4:	add	hl,de
	ld	a,(ix+3)
	ld	(ftrk),a
	ld	e,(ix+4)
	ld	d,0
xl5:	or	a
	sbc	hl,de
	jr	c,xl6
	ld	a,(ftrk)
	inc	a
	ld	(ftrk),a
	jr	xl5
xl6:	add	hl,de
	ld	a,l
	add	a,a
	add	a,a
	add	a,l
xl7:	sub	e
	jr	nc,xl7
	add	a,e
	ld	(fsec),a
	ret

; ---- burst transfers (C128 FAST8502 / CXDISK)
fcmdsend: ld	hl,fside
	or	(hl)
	ld	(bbuf+2),a
	ld	a,'U'
	ld	(bbuf),a
	ld	a,'0'
	ld	(bbuf+1),a
	ld	a,(ftrk)
	ld	(bbuf+3),a
	ld	a,(fsec)
	ld	(bbuf+4),a
	ld	a,1
	ld	(bbuf+5),a
	ld	hl,bbuf
	ld	b,6
	jp	bsend

fread1:	xor	a
	call	fcmdsend
	jr	c,fto
	call	ctog
	call	fsget
	jr	c,fto
	ld	(fstat),a
	and	0Eh
	jr	nz,ferr
	ld	hl,f71buf
	ld	b,0
fr2:	call	ctog
	call	fsget
	jr	c,fto
	ld	(hl),a
	inc	hl
	djnz	fr2
	call	busfree
	xor	a
	ret
ferr:	call	busfree
	ld	a,(fstat)
	ret
fto:	call	busfree
	ld	a,0FFh
	ld	(fstat),a
	ret

fwrite1: ld	a,2
	call	fcmdsend
	jr	c,fto
	ld	hl,f71buf
	ld	b,0
	ld	c,0
fw1:	ld	a,c
	xor	IECCLK
	ld	c,a
	push	bc
	ld	b,IECCLK
	call	waitlong
	pop	bc
	jr	c,fto
	ld	a,(hl)
	out	(FSDAT),a
	inc	hl
fw2:	in	a,(FSST)
	and	2
	jr	nz,fw2
	djnz	fw1
	ld	a,2
	out	(FSST),a
	ld	a,IECCLK
	call	setb
	call	fsget
	jr	c,fto
	ld	(fstat),a
	call	busfree
	ld	a,(fstat)
	and	0Eh
	ret	z
	ld	a,(fstat)
	ret

finq:	ld	a,'U'
	ld	(bbuf),a
	ld	a,'0'
	ld	(bbuf+1),a
	ld	a,04h
	ld	(bbuf+2),a
	ld	hl,bbuf
	ld	b,3
	call	bsend
	ret	c
	call	ctog
	call	fsget
	push	af
	call	busfree
	pop	af
	ret	c
	ld	(fstat),a
	and	0Eh
	ret	z
	scf
	ret

; ---- IEC host primitives (KERNAL style)
bsend:	ld	(bptr),hl
	ld	a,b
	ld	(blen),a
	ld	a,(fastreq)
	ld	(fastm),a
	ld	a,28h			; LISTEN 8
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

ctog:	push	hl
	ld	hl,iecsh
	ld	a,(hl)
	xor	IECCLK
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret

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

waitlong: push	hl
	push	de
	ld	l,200
wg1:	ld	de,50000
	call	waitl
	jr	nc,wg2
	dec	l
	jr	nz,wg1
	pop	de
	pop	hl
	scf
	ret
wg2:	pop	de
	pop	hl
	or	a
	ret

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

; ---- data
; C128 boot sector (as written by C128 CP/M FORMAT, see ctools cformat.rs)
bootsec: defb	"CBM",0,0,0,0,0,0
	defb	78h,20h,84h,0FFh,0A9h,3Eh,8Dh,00h,0FFh,0A9h,0C3h,8Dh,0EEh,0FFh
	defb	0A9h,08h,8Dh,0EFh,0FFh,0A9h,00h,8Dh,0F0h,0FFh,4Ch,0D0h,0FFh
bootse:

cmdm1:	defb	"U0>M1"
cmdm1e:
cmdn0:	defb	"N0:CPM PLUS,65"
cmdn0e:

s_hello: defb	"FORMAT71 - C128 CP/M double sided disk in the 1571 (drive 8, E:)",0Dh,0Ah
	defb	"ALL DATA ON THE DISK IN THE 1571 WILL BE ERASED.",0Dh,0Ah
	defb	"Format it now (Y/N)? $"
s_st0:	defb	0Dh,0Ah,"Drive status now: $"
s_mode:	defb	"U0>M1 (1571 mode): $"
s_fmt:	defb	"N0:CPM PLUS,65 (format, about 1-2 minutes) $"
s_stat:	defb	0Dh,0Ah,"Format status: $"
s_cpm:	defb	"Writing boot sector, BAM and CP/M directory $"
s_done:	defb	0Dh,0Ah,"Done. Press ^C at the prompt so CP/M logs the new disk in E:.",0Dh,0Ah,"$"
s_bad:	defb	"Format failed (see the drive status above).",0Dh,0Ah,"$"
s_tmo:	defb	0Dh,0Ah,"No answer from the drive after the format.",0Dh,0Ah,"$"
s_io:	defb	0Dh,0Ah,"Burst transfer error, status $"
s_side:	defb	0Dh,0Ah,"The drive ignored the burst side bit (side 1 read back as side 0).",0Dh,0Ah
	defb	"The disk is formatted but not set up for CP/M - please report this.",0Dh,0Ah,"$"
s_nodrv: defb	0Dh,0Ah,"No 1571 answering as device 8.",0Dh,0Ah,"$"
s_crlf:	defb	0Dh,0Ah,"$"

iecsh:	defb	0
eoif:	defb	0
txb:	defb	0
rxb:	defb	0
bitn:	defb	0
tstart:	defw	0
fastm:	defb	0
fastreq: defb	1			; announce fast serial in bsend
bptr:	defw	0
blen:	defb	0
btmp:	defb	0
bbuf:	defs	8,0
ftrk:	defb	0
fsec:	defb	0
fside:	defb	0
fstat:	defb	0
fnr:	defw	0
tries:	defb	0
sbuf:	defs	64,0
f71buf:	defs	256,0
	defs	128,0
stack:
