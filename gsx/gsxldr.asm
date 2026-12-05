; GSXLDR - loader in front of a GSX program (the job of DRI's GENGRAF "leech")
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.
;
; tools/gengraf.py puts this loader in front of a program assembled for 100h: the
; program follows at the next 128-byte boundary, and gengraf.py stores its length and
; address at 103h/105h. At run time the loader:
;   1. reads ASSIGN.SYS (default drive, else A:) into a table of up to five devices,
;      lines "nn d:NAME ; comment" (the drive is optional, @ = default drive),
;   2. loads the first device's driver (NAME.PRL) at the highest page below the BDOS,
;   3. loads GSX.SYS at the highest page below the driver and fills in its real BDOS
;      address, current device and device table, then shows its sign-on,
;   4. points the BDOS vector at GSX, moves the program down to 100h and runs it with
;      the stack below GSX (a RET from the program warm boots).
; The command tail at 80h and the FCBs at 5Ch/6Ch are left as the CCP set them.

BDOS:	equ	5
NDEV:	equ	5

	org	100h
	jp	start
applen:	defw	0			; 103h: program length (gengraf.py)
appsrc:	defw	0			; 105h: program address in this file
	defb	"GSXLDR"

sysbd:	equ	BDOS

start:	ld	sp,stack
	ld	hl,(applen)
	ld	a,h
	or	l
	jp	z,0
	ld	de,(appsrc)
	add	hl,de
	ld	(srcend),hl		; nothing may be loaded below this

; ----- ASSIGN.SYS
	ld	de,afcb
	ld	c,15
	call	BDOS
	inc	a
	jr	nz,as_open
	ld	a,1			; not on the default drive: try A:
	ld	(afcb),a
	ld	de,afcb
	ld	c,15
	call	BDOS
	inc	a
	jr	nz,as_open
	ld	de,m_noas
	jp	fatal
as_open:
	xor	a
	ld	(afcb+32),a
	ld	de,abuf
as_read:
	push	de
	ld	c,26
	call	BDOS
	ld	de,afcb
	ld	c,20
	call	BDOS
	pop	de
	or	a
	jr	nz,as_eof
	ld	hl,128
	add	hl,de
	ex	de,hl
	ld	hl,abufe
	or	a
	sbc	hl,de
	jr	nz,as_read
as_eof:	ex	de,hl
	ld	(hl),1Ah		; end marker after the data

	ld	hl,abuf
	ld	ix,table
	ld	b,NDEV
as_line:
	call	skipws
	ld	a,(hl)
	cp	1Ah
	jr	z,as_done
	call	getnum			; DE = device number, CY if no digit
	jr	c,as_skip
	ld	(ix+0),e
	ld	(ix+1),d
	call	skipsp
	ld	c,0			; drive: default
	inc	hl
	ld	a,(hl)
	dec	hl
	cp	':'
	jr	nz,as_name
	ld	a,(hl)
	call	upper
	sub	'@'
	ld	c,a
	inc	hl
	inc	hl
as_name:
	ld	(ix+2),c
	push	ix
	pop	de
	inc	de
	inc	de
	inc	de			; DE -> name (8)
	ld	c,8
as_nch:	ld	a,(hl)
	call	isend
	jr	z,as_pad
	call	upper
	ld	(de),a
	inc	de
	inc	hl
	dec	c
	jr	nz,as_nch
	jr	as_ok
as_pad:	ld	a,' '
as_pl:	ld	(de),a
	inc	de
	dec	c
	jr	nz,as_pl
as_ok:	ld	de,11
	add	ix,de
	dec	b
as_skip:
	call	skipln
	ld	a,b
	or	a
	jr	nz,as_line
as_done:
	ld	hl,(table)
	inc	hl
	ld	a,h
	or	l
	jr	nz,ld_drv
	ld	de,m_nodev
	jp	fatal

; ----- default driver, then GSX.SYS
ld_drv:	ld	hl,table+2
	ld	de,prlfcb
	ld	bc,9
	ldir
	ld	hl,t_prl
	ld	bc,3
	ldir
	ld	hl,(6)			; top of the TPA
	call	loadhi
	ld	(drvb),hl
	ld	hl,t_gsx
	ld	de,prlfcb
	ld	bc,12
	ldir
	ld	hl,(drvb)
	call	loadhi
	ld	(gsxb),hl
	ld	de,-MVLEN		; the mover goes just below GSX
	add	hl,de
	ld	de,(srcend)
	or	a
	sbc	hl,de
	jr	c,nomem

; ----- fill in GSX: real BDOS, current device, table
	ld	hl,(gsxb)
	ld	de,4
	add	hl,de
	ex	de,hl
	ld	hl,6
	ldi
	ldi				; +4: real BDOS address
	ld	hl,table
	ldi
	ldi				; +6: current device
	ld	hl,table
	ld	bc,NDEV*11
	ldir				; +8: device table
	ld	hl,(gsxb)
	ld	de,65
	add	hl,de
	ex	de,hl
	ld	c,9
	call	BDOS			; GSX sign-on
	ld	de,80h
	ld	c,26
	call	BDOS
	ld	hl,(gsxb)
	ld	(6),hl			; BDOS calls now go through GSX

; ----- move the program down and run it
	ld	de,-MVLEN
	add	hl,de
	ld	(mover+3),hl		; LD SP operand: the stack starts below the mover
	push	hl
	ex	de,hl
	ld	hl,mover
	ld	bc,MVLEN
	ldir
	ld	hl,(appsrc)
	ld	de,100h
	ld	bc,(applen)
	ret				; to the mover

mover:	ldir
	ld	sp,0
	ld	hl,0
	push	hl			; RET from the program: warm boot
	jp	100h
mvend:
MVLEN:	equ	mvend - mover		; after the labels: z80asm gives 0 for an equ of later labels

nomem:	ld	de,m_mem
fatal:	ld	c,9
	call	BDOS
	jp	0

; loadhi: open the PRL in prlfcb and load it at the highest page below HL.
; Returns HL = load address.
loadhi:	push	hl
	call	prlopena
	ld	de,m_nf
	jp	nz,prlfail
	ex	de,hl			; DE = length
	pop	hl
	or	a
	sbc	hl,de
	jr	c,nomem
	ld	l,0			; page aligned
	push	hl
	push	de
	ld	de,(srcend)
	or	a
	sbc	hl,de
	pop	de
	pop	hl
	jr	c,nomem
	push	hl
	call	prlread
	pop	hl
	ret

; ----- ASSIGN.SYS parsing helpers (HL = text)
skipws:	ld	a,(hl)			; skip spaces, tabs and line ends
	cp	' '
	jr	z,sw_n
	cp	9
	jr	z,sw_n
	cp	13
	jr	z,sw_n
	cp	10
	ret	nz
sw_n:	inc	hl
	jr	skipws
skipsp:	ld	a,(hl)			; skip spaces and tabs
	cp	' '
	jr	z,ss_n
	cp	9
	ret	nz
ss_n:	inc	hl
	jr	skipsp
skipln:	ld	a,(hl)			; to the end of the line (stops at ^Z)
	cp	1Ah
	ret	z
	inc	hl
	cp	10
	ret	z
	jr	skipln
isend:	cp	' '			; Z at the end of a name
	ret	z
	cp	9
	ret	z
	cp	';'
	ret	z
	cp	13
	ret	z
	cp	10
	ret	z
	cp	1Ah
	ret	z
	cp	'.'
	ret
upper:	cp	'a'
	ret	c
	cp	'z'+1
	ret	nc
	sub	20h
	ret
; getnum: DE = decimal number at HL; CY if there is no digit
getnum:	ld	de,0
	ld	a,(hl)
	sub	'0'
	cp	10
	ccf
	ret	c
gn_loop:
	ld	a,(hl)
	sub	'0'
	cp	10
	jr	nc,gn_done
	push	hl
	ld	h,d
	ld	l,e
	add	hl,hl
	add	hl,hl
	add	hl,de
	add	hl,hl			; DE * 10
	ld	e,a
	ld	d,0
	add	hl,de
	ex	de,hl
	pop	hl
	inc	hl
	jr	gn_loop
gn_done:
	or	a
	ret

	include	"prl.inc"

m_noas:	defb	"ASSIGN.SYS not found",13,10,"$"
m_nodev:
	defb	"No device in ASSIGN.SYS",13,10,"$"
m_mem:	defb	"Not enough memory for GSX",13,10,"$"
m_nf:	defb	" not found",13,10,"$"
t_prl:	defb	"PRL"
t_gsx:	defb	0,"GSX     SYS"

afcb:	defb	0,"ASSIGN  SYS"
	defs	24
table:	defw	-1
	defb	0,"        "
	defw	-1
	defb	0,"        "
	defw	-1
	defb	0,"        "
	defw	-1
	defb	0,"        "
	defw	-1
	defb	0,"        "
srcend:	defw	0
drvb:	defw	0
gsxb:	defw	0
prlptr:	defb	0
prltmp:	defb	0
prlfcb:	defs	36
prlbuf:	defs	128
abuf:	defs	1024
abufe:
	defs	64
stack:
