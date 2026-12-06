; pcxfer.inc - packets to and from ChamModem's file service over the serial port,
; shared by PCGET and PCPUT. The protocol is described in pc/chammodem/filesvc.py:
;   SOH type seq len-lo len-hi payload crc-hi crc-lo   (CRC-16/XMODEM, type..payload)
; CP/M asks, the PC answers with the same seq; a lost or damaged answer is asked again.
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

SIOD:	equ	04h			; SIO channel A data
SIOC:	equ	06h			; SIO channel A control / status
SLINE:	equ	0E8h			; bit 4: PC attached (ChamModem running)
BDOS:	equ	5
SOH:	equ	1
TRIES:	equ	4			; tries per request
TMO:	equ	3			; timeout in 65536 polls of the port (2.3 s at 4.2 MHz)

CRCHI:	equ	4000h			; CRC table, high bytes (page aligned)
CRCLO:	equ	4100h			; low bytes
TXBUF:	equ	4200h			; payload to send (2 + 1024 bytes at most)
RXBUF:	equ	4700h			; payload received
NAMES:	equ	4C00h			; PCPUT's list of names, 11 bytes each
STACK:	equ	4000h

; ----- check the port and the PC, make the CRC table, empty the receive side
xinit:	in	a,(SLINE)		; older cores read FFh: no serial port
	and	0E0h
	ld	de,s_noser
	jp	nz,fail
	in	a,(SLINE)
	and	10h
	ld	de,s_nopc
	jp	z,fail
	ld	c,45			; BDOS errors come back to us (CP/M 3)
	ld	e,0FEh
	call	BDOS
	ld	c,0			; table entry c = crc of byte c
xi1:	ld	h,c
	ld	l,0
	ld	b,8
xi2:	add	hl,hl
	jr	nc,xi3
	ld	a,h
	xor	10h
	ld	h,a
	ld	a,l
	xor	21h
	ld	l,a
xi3:	djnz	xi2
	ld	d,40h			; CRCHI
	ld	e,c
	ld	a,h
	ld	(de),a
	inc	d			; CRCLO
	ld	a,l
	ld	(de),a
	inc	c
	jr	nz,xi1
xflush:	in	a,(SIOC)		; drop whatever waits
	rrca
	ret	nc
	in	a,(SIOD)
	jr	xflush

; ----- add A to the CRC in DE (uses HL)
crcb:	xor	d
	ld	l,a
	ld	h,40h			; CRCHI
	ld	a,(hl)
	xor	e
	ld	d,a
	inc	h			; CRCLO
	ld	e,(hl)
	ret

; ----- send A (waits while the PC's ring is full)
sput:	push	af
	push	bc
	push	hl
	ld	b,TMO
	ld	hl,0
sp1:	in	a,(SIOC)
	and	4
	jr	nz,sp2
	dec	hl
	ld	a,h
	or	l
	jr	nz,sp1
	djnz	sp1
	ld	de,s_stuck
	jp	fail
sp2:	pop	hl
	pop	bc
	pop	af
	out	(SIOD),a
	ret

sputc:	push	af			; send A and add it to the CRC
	call	sput
	pop	af
	jr	crcb

; ----- receive a byte into A; CY: nothing came in time
sget:	push	bc
	push	hl
	ld	b,TMO
	ld	hl,0
sg1:	in	a,(SIOC)
	rrca
	jr	c,sg2
	dec	hl
	ld	a,h
	or	l
	jr	nz,sg1
	djnz	sg1
	pop	hl
	pop	bc
	scf
	ret
sg2:	in	a,(SIOD)
	pop	hl
	pop	bc
	or	a
	ret

; ----- send the packet (ttype), (tseq), (tlen) bytes at TXBUF
sendpkt:
	ld	a,SOH
	call	sput
	ld	de,0
	ld	a,(ttype)
	call	sputc
	ld	a,(tseq)
	call	sputc
	ld	bc,(tlen)
	ld	a,c
	call	sputc
	ld	a,b
	call	sputc
	ld	ix,TXBUF
sk1:	ld	a,b
	or	c
	jr	z,sk2
	ld	a,(ix+0)
	inc	ix
	call	sputc
	dec	bc
	jr	sk1
sk2:	ld	a,d
	call	sput
	ld	a,e
	jp	sput

; ----- receive a packet into (rtype), (rseq), (rlen), RXBUF; CY: none or damaged
getpkt:	call	sget
	ret	c
	cp	SOH
	jr	nz,getpkt
	ld	de,0
	call	sget
	ret	c
	ld	(rtype),a
	call	crcb
	call	sget
	ret	c
	ld	(rseq),a
	call	crcb
	call	sget
	ret	c
	ld	(rlen),a
	call	crcb
	call	sget
	ret	c
	ld	(rlen+1),a
	call	crcb
	ld	bc,(rlen)
	ld	a,b			; at most 1024
	cp	4
	jr	c,gp1
	jr	nz,gpbad
	ld	a,c
	or	a
	jr	nz,gpbad
gp1:	ld	ix,RXBUF
gp2:	ld	a,b
	or	c
	jr	z,gp3
	call	sget
	ret	c
	ld	(ix+0),a
	inc	ix
	call	crcb
	dec	bc
	jr	gp2
gp3:	call	sget
	ret	c
	cp	d
	jr	nz,gpbad
	call	sget
	ret	c
	cp	e
	jr	nz,gpbad
	ld	a,(rtype)
	or	a
	ret
gpbad:	scf
	ret

; ----- ask: A = type, (tlen) bytes at TXBUF. Returns A = answer type.
; An E answer (the PC could not do it) prints the PC's message and stops.
request:
	ld	(ttype),a
	ld	hl,tseq
	inc	(hl)
	ld	a,TRIES
	ld	(tries),a
rq1:	call	sendpkt
rq2:	call	getpkt
	jr	c,rq3
	ld	a,(rseq)
	ld	hl,tseq
	cp	(hl)
	jr	nz,rq2			; the answer to an earlier try
	ld	a,(rtype)
	cp	'E'
	ret	nz
	call	crlf
	ld	hl,RXBUF
	ld	bc,(rlen)
rq4:	ld	a,b
	or	c
	jp	z,failq
	ld	a,(hl)
	call	pchar
	inc	hl
	dec	bc
	jr	rq4
rq3:	call	xflush
	ld	hl,tries
	dec	(hl)
	jr	nz,rq1
	ld	de,s_noans
	jp	fail

; ----- TXBUF+2 = the name at fname, (tlen) = HL
txname:	ld	(tlen),hl
	ld	hl,fname
	ld	de,TXBUF+2
	ld	bc,11
	ldir
	ret

; ----- FCB at HL: drive (ddrv), the 11-byte name at DE, the rest 0
setfcb:	push	hl
	ld	a,(ddrv)
	ld	(hl),a
	inc	hl
	ex	de,hl
	ld	bc,11
	ldir
	ex	de,hl
	ld	b,24
sf1:	ld	(hl),0
	inc	hl
	djnz	sf1
	pop	hl
	ret

; ----- stop: DE = message; (onfail) cleans up first
fail:	ld	sp,STACK
	push	de
	call	crlf
	pop	de
	ld	c,9
	call	BDOS
failq:	ld	sp,STACK
	ld	hl,(onfail)
	ld	a,h
	or	l
	ld	de,0
	ld	(onfail),de
	call	nz,jphl
	call	crlf
	jp	0
jphl:	jp	(hl)

; ----- console
pchar:	push	af
	push	bc
	push	de
	push	hl
	ld	e,a
	ld	c,2
	call	BDOS
	pop	hl
	pop	de
	pop	bc
	pop	af
	ret

crlf:	ld	a,13
	call	pchar
	ld	a,10
	jr	pchar

pstr:	ld	c,9
	jp	BDOS

pname:	ld	b,8			; the 11-byte name at HL as NAME.EXT
pn1:	ld	a,(hl)
	and	7Fh
	cp	' '
	call	nz,pchar
	inc	hl
	djnz	pn1
	ld	a,(hl)
	and	7Fh
	cp	' '
	ret	z
	ld	a,'.'
	call	pchar
	ld	b,3
pn2:	ld	a,(hl)
	and	7Fh
	cp	' '
	call	nz,pchar
	inc	hl
	djnz	pn2
	ret

pdec:	ld	c,0			; HL in decimal
	ld	de,0D8F0h		; -10000
	call	pd1
	ld	de,0FC18h		; -1000
	call	pd1
	ld	de,0FF9Ch		; -100
	call	pd1
	ld	de,0FFF6h		; -10
	call	pd1
	ld	a,l
	add	a,'0'
	jp	pchar
pd1:	ld	a,'0'-1
pd2:	inc	a
	add	hl,de
	jr	c,pd2
	sbc	hl,de
	cp	'0'
	jr	nz,pd3
	bit	0,c
	ret	z
pd3:	ld	c,1
	jp	pchar

; every 4 KB a dot
pdot:	ld	a,(blk)
	and	3
	ret	nz
	ld	a,'.'
	jp	pchar

s_noser: defm	'No serial port in this core (needs v0.6p5 or later)$'
s_nopc:	defm	'The PC link is down: start ChamModem on the PC$'
s_noans: defm	'No answer from ChamModem (it must be in command mode, not on a call)$'
s_stuck: defm	'The serial link stopped$'
s_bad:	defm	'Unexpected answer from the PC$'

ttype:	defb	0
tseq:	defb	0
tlen:	defw	0
rtype:	defb	0
rseq:	defb	0
rlen:	defw	0
tries:	defb	0
onfail:	defw	0
ddrv:	defb	0
blk:	defw	0
idx:	defw	0
fname:	defs	11
ofcb:	defs	36
tfcb:	defs	36
rfcb:	defs	36
