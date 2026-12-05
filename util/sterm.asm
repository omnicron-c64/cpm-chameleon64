; STERM - simple terminal on the serial port (core v0.6p5+, docs/SERIAL.md)
; Keys go out of the serial port, received bytes go to the screen. ^] quits.
; Shows changes of carrier (DCD) and of the PC link (ChamModem running or not).
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

SIOD:	equ	04h			; SIO channel A data
SIOC:	equ	06h			; SIO channel A control / status
SLINE:	equ	0E8h			; bit 0 DCD, 1 RI, 2 CTS, 3 DSR, 4 PC attached
QUIT:	equ	1Dh			; ^]

	org	100h
	ld	sp,stack
	ld	de,s_title
	call	print
	in	a,(SLINE)		; older cores read FFh: no serial port
	and	0E0h
	jr	z,go
	ld	de,s_none
	jp	print
go:	ld	a,5			; WR5: DTR, 8 bits, TX on, RTS
	out	(SIOC),a
	ld	a,0EAh
	out	(SIOC),a
	ld	a,0FFh
	ld	(lines),a		; report the state at the start

loop:	in	a,(SIOC)		; received byte?
	rrca
	jr	nc,stkey
	in	a,(SIOD)
	cp	0FEh			; BDOS 6 would take FEh/FFh as commands
	jr	nc,stkey
	ld	e,a
	ld	c,6
	call	5
stkey:	ld	e,0FFh			; key?
	ld	c,6
	call	5
	or	a
	jr	z,stline
	cp	QUIT
	jr	z,done
	ld	b,a
sttx:	in	a,(SIOC)		; wait for room in the transmit buffer
	and	04h
	jr	z,sttx
	ld	a,b
	out	(SIOD),a
stline:	in	a,(SLINE)		; DCD or PC link changed?
	and	11h
	ld	hl,lines
	cp	(hl)
	jr	z,loop
	ld	b,(hl)
	ld	(hl),a
	xor	b			; changed bits
	ld	c,a
	bit	4,c
	jr	z,stdcd
	ld	de,s_pcon
	bit	4,(hl)
	jr	nz,stpc
	ld	de,s_pcoff
stpc:	push	bc
	call	print
	pop	bc
stdcd:	bit	0,c
	jr	z,loop
	ld	hl,lines		; (BDOS changed HL)
	ld	de,s_dcdon
	bit	0,(hl)
	jr	nz,stdc2
	ld	de,s_dcdoff
stdc2:	call	print
	jr	loop

done:	ld	a,5			; drop DTR and RTS
	out	(SIOC),a
	ld	a,68h
	out	(SIOC),a
	ld	de,s_bye
print:	ld	c,9
	jp	5

s_title: db	'STERM - serial terminal, ^] quits',13,10,'$'
s_none:	db	'No serial port: needs core v0.6p5 or later.',13,10,'$'
s_pcon:	db	13,10,'[PC link up]',13,10,'$'
s_pcoff: db	13,10,'[PC link down]',13,10,'$'
s_dcdon: db	13,10,'[carrier on]',13,10,'$'
s_dcdoff: db	13,10,'[carrier off]',13,10,'$'
s_bye:	db	13,10,'DTR off, bye.',13,10,'$'
lines:	db	0
	ds	64
stack:
