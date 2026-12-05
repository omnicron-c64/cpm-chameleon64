; GSXDEMO - colour demo for GSX on the Chameleon CP/M core
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.
;
; Draws string art, a sunburst of pie slices and a row of bars in palette colours 1-14,
; then cycles those 14 palette entries until a key is pressed. Uses only GSX calls
; (BDOS 115), so it runs with any GSX screen driver that has a settable palette.
; Built by tools/gsxbuild.sh: assembled for 100h, then tools/gengraf.py puts the GSX
; loader (gsx/gsxldr.asm) in front. The data include comes from tools/mkgsxdemo.py.

BDOS:	equ	5
NCOL:	equ	14			; cycled colours 1-14; 15 stays white
SUNX:	equ	24600			; sunburst centre and radius (NDC)
SUNY:	equ	18500
SUNR:	equ	6800

	org	100h
	ld	sp,stack

; ----- open workstation 1 with default attributes
	ld	hl,owin
	ld	de,intin
	ld	bc,20
	ldir
	ld	a,1
	ld	bc,0*256+10
	call	gsxc

; ----- palette: rainbow in 1-14, white in 15
	xor	a
	ld	(phase),a
	call	setpal
	ld	hl,15
	ld	(intin),hl
	ld	hl,1000
	ld	(intin+2),hl
	ld	(intin+4),hl
	ld	(intin+6),hl
	ld	a,14
	ld	bc,0*256+4
	call	gsxc

; ----- string art
	ld	ix,art
	ld	b,ARTN
art_l:	push	bc
	ld	e,(ix+8)
	ld	a,17			; line colour
	call	set1
	push	ix
	pop	hl
	ld	de,ptsin
	ld	bc,8
	ldir
	ld	a,6			; polyline, 2 points
	ld	bc,2*256+0
	call	gsxc
	ld	de,9
	add	ix,de
	pop	bc
	djnz	art_l

; ----- sunburst: NCOL solid pie slices
	ld	e,1
	ld	a,23			; fill interior: solid
	call	set1
	ld	hl,SUNX
	ld	(ptsin),hl
	ld	hl,SUNY
	ld	(ptsin+2),hl
	ld	hl,SUNR
	ld	(ptsin+12),hl
	ld	hl,0
	ld	(ang),hl
	ld	a,1
pie_l:	ld	(col),a
	ld	e,a
	ld	a,25			; fill colour
	call	set1
	ld	hl,(ang)
	ld	(intin),hl		; start angle (0.1 degree)
	ld	de,3600/NCOL
	add	hl,de
	ld	a,(col)
	cp	NCOL
	jr	nz,pie_e
	ld	hl,3600			; close the circle exactly
pie_e:	ld	(intin+2),hl
	ld	(ang),hl
	ld	hl,3			; GDP 3: pie slice
	ld	(contrl+10),hl
	ld	a,11
	ld	bc,4*256+2
	call	gsxc
	ld	a,(col)
	inc	a
	cp	NCOL+1
	jr	nz,pie_l

; ----- bars along the bottom
	ld	hl,1200
	ld	(ptsin+2),hl
	ld	hl,3600
	ld	(ptsin+6),hl
	ld	hl,1000
	ld	(xpos),hl
	ld	a,1
bar_l:	ld	(col),a
	ld	e,a
	ld	a,25
	call	set1
	ld	hl,(xpos)
	ld	(ptsin),hl
	ld	de,2150
	add	hl,de
	ld	(xpos),hl
	ld	de,-150
	add	hl,de
	ld	(ptsin+4),hl
	ld	hl,1			; GDP 1: bar
	ld	(contrl+10),hl
	ld	a,11
	ld	bc,2*256+0
	call	gsxc
	ld	a,(col)
	inc	a
	cp	NCOL+1
	jr	nz,bar_l

; ----- text in white
	ld	e,15
	ld	a,22			; text colour
	call	set1
	ld	hl,2621			; 32 pixels high
	ld	de,29400
	ld	bc,title
	call	text
	ld	hl,1311			; 16 pixels high
	ld	de,4900
	ld	bc,hint
	call	text

; ----- cycle the palette until a key is pressed
cycle:	call	setpal
	ld	a,(phase)
	inc	a
	cp	NCOL
	jr	nz,cy_p
	xor	a
cy_p:	ld	(phase),a
	ld	bc,5000			; about 30 ms at 4 MHz
cy_w:	dec	bc
	ld	a,b
	or	c
	jr	nz,cy_w
	ld	c,6
	ld	e,0FFh
	call	BDOS			; direct console input, 0 if no key
	or	a
	jr	z,cycle

	ld	a,2			; close workstation
	ld	bc,0
	call	gsxc
	jp	0

; setpal: colours 1-14 = rainbow, shifted by phase
setpal:	ld	a,1
sp_l:	ld	(col),a
	ld	l,a
	ld	h,0
	ld	(intin),hl
	ld	b,a
	ld	a,(phase)
	add	a,b
	dec	a
sp_m:	cp	NCOL
	jr	c,sp_i
	sub	NCOL
	jr	sp_m
sp_i:	ld	l,a			; rainbow + 6 * index
	ld	h,0
	add	hl,hl
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,de
	ld	de,rainbow
	add	hl,de
	ld	de,intin+2
	ld	bc,6
	ldir
	ld	a,14			; set colour representation
	ld	bc,0*256+4
	call	gsxc
	ld	a,(col)
	inc	a
	cp	NCOL+1
	jr	nz,sp_l
	ret

; text: HL = height, DE = y, BC = $-terminated string at x = 2000
text:	push	bc
	push	de
	ld	(ptsin+2),hl
	ld	hl,0
	ld	(ptsin),hl
	ld	a,12			; character height
	ld	bc,1*256+0
	call	gsxc
	pop	de
	ld	(ptsin+2),de
	ld	hl,2000
	ld	(ptsin),hl
	pop	hl
	ld	de,intin
	ld	c,0
tx_c:	ld	a,(hl)
	cp	'$'
	jr	z,tx_go
	ld	(de),a
	inc	de
	xor	a
	ld	(de),a
	inc	de
	inc	hl
	inc	c
	jr	tx_c
tx_go:	ld	a,8			; text, C characters
	ld	b,1
	jp	gsxc

; set1: GSX call A with one integer E
set1:	ld	l,e
	ld	h,0
	ld	(intin),hl
	ld	bc,0*256+1
; gsxc: GSX call: A = opcode, B = points in, C = integers in
gsxc:	ld	l,a
	ld	h,0
	ld	(contrl),hl
	ld	l,b
	ld	(contrl+2),hl
	ld	l,c
	ld	(contrl+6),hl
	ld	de,pblk
	ld	c,115
	jp	BDOS

title:	defb	"GSX-80 on the Chameleon$"
hint:	defb	"Press any key$"

owin:	defw	1,1,1,1,1,1,15,1,1,1	; device 1, then default attributes

	include	"gsxdemo.inc"

pblk:	defw	contrl,intin,ptsin,intout,ptsout
contrl:	defs	24
intin:	defs	160
ptsin:	defs	32
intout:	defs	100
ptsout:	defs	24
phase:	defb	0
col:	defb	0
ang:	defw	0
xpos:	defw	0
	defs	128
stack:
