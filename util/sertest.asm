; SERTEST - serial port speed test (core v0.6p5+, docs/SERIAL.md)
;   SERTEST T [n]   send n KB (default 32) of the pattern 0,1,2..255,0,1..
;   SERTEST R       receive the same pattern until 2 s pass without data;
;                   counts bytes and pattern errors
; The PC side: python serlink.py --sink (for T) or --source n (for R), which also
; measures the speed. Uses the ports directly, not the BIOS.
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

SIOD:	equ	04h
SIOC:	equ	06h
SLINE:	equ	0E8h
TICK:	equ	0A2h			; 70 Hz frame counter

	org	100h
	ld	sp,stack
	in	a,(SLINE)
	and	0E0h
	jr	z,ok
	ld	de,s_none
	jp	print
ok:	ld	a,5			; DTR + RTS on
	out	(SIOC),a
	ld	a,0EAh
	out	(SIOC),a
	ld	hl,81h			; command tail: first letter, then a number
skip:	ld	a,(hl)
	inc	hl
	cp	' '
	jr	z,skip
	cp	'T'
	jr	z,send
	cp	'R'
	jp	z,recv
	ld	de,s_use
	jp	print

; ---- send n KB
send:	call	getnum
	ld	a,d
	or	e
	jr	nz,sd0
	ld	e,32
sd0:	ld	a,e			; KB -> 256-byte pages
	add	a,a
	add	a,a
	ld	b,a			; up to 63 KB
	ld	de,s_send
	push	bc
	call	print
	pop	bc
	in	a,(TICK)
	ld	(t0),a
	ld	c,0			; pattern byte
sd1:	in	a,(SLINE)		; PC gone: stop
	and	10h
	jr	z,sdgone
	in	a,(SIOC)
	and	04h
	jr	z,sd1
	ld	a,c
	out	(SIOD),a
	inc	c
	jr	nz,sd1
	djnz	sd1
sd2:	ld	a,1			; wait until the PC has taken everything
	out	(SIOC),a
	in	a,(SIOC)		; RR1 bit 0: all sent
	rrca
	jr	nc,sd2
	ld	de,s_done
	jp	print
sdgone:	ld	de,s_gone
	jp	print

; ---- receive until 2 s of silence
recv:	ld	de,s_recv
	call	print
	ld	hl,0
	ld	(count),hl
	ld	(count+2),hl
	ld	(errs),hl
	xor	a
	ld	(expect),a
	ld	(quiet),a
rv0:	in	a,(SIOC)		; wait for the first byte (any key gives up)
	rrca
	jr	c,rv1
	ld	e,0FFh
	ld	c,6
	call	5
	or	a
	jr	z,rv0
	ret
rv1:	in	a,(TICK)
	ld	(t0),a
	ld	(last),a
rvl:	in	a,(SIOC)
	rrca
	jr	nc,rvq
	in	a,(SIOD)
	ld	hl,expect
	cp	(hl)
	jr	z,rv2
	ld	hl,(errs)		; out of step: count it, follow the stream
	inc	hl
	ld	(errs),hl
	ld	hl,expect
rv2:	inc	a
	ld	(hl),a
	ld	hl,(count)
	inc	hl
	ld	(count),hl
	ld	a,h
	or	l
	jr	nz,rv3
	ld	hl,(count+2)
	inc	hl
	ld	(count+2),hl
rv3:	in	a,(TICK)
	ld	(last),a
	jr	rvl
rvq:	in	a,(TICK)		; 140 frames (2 s) without data: done
	ld	hl,last
	sub	(hl)
	cp	140
	jr	c,rvl
	ld	de,s_got
	call	print
	ld	hl,(count+2)
	ld	a,h
	or	l
	jr	z,rv4
	call	pdec			; high word (in units of 65536)
	ld	de,s_x64k
	call	print
rv4:	ld	hl,(count)
	call	pdec
	ld	de,s_bytes
	call	print
	ld	hl,(errs)
	call	pdec
	ld	de,s_errs
	jp	print

; HL = decimal number at (HL) in the command tail -> DE
getnum:	ld	de,0
gn1:	ld	a,(hl)
	cp	' '
	jr	nz,gn2
	inc	hl
	jr	gn1
gn2:	sub	'0'
	ret	c
	cp	10
	ret	nc
	push	hl
	ld	h,d
	ld	l,e
	add	hl,hl
	add	hl,hl
	add	hl,de
	add	hl,hl
	ld	e,a
	ld	d,0
	add	hl,de
	ex	de,hl
	pop	hl
	inc	hl
	jr	gn1

; print HL in decimal
pdec:	ld	bc,-10000
	call	pd1
	ld	bc,-1000
	call	pd1
	ld	bc,-100
	call	pd1
	ld	bc,-10
	call	pd1
	ld	bc,-1
pd1:	ld	a,'0'-1
pd2:	inc	a
	add	hl,bc
	jr	c,pd2
	sbc	hl,bc
	push	hl
	ld	e,a
	ld	c,2
	call	5
	pop	hl
	ret

print:	ld	c,9
	jp	5

s_none:	db	'No serial port: needs core v0.6p5 or later.',13,10,'$'
s_use:	db	'SERTEST T [kb]  send   |  SERTEST R  receive',13,10,'$'
s_send:	db	'Sending...',13,10,'$'
s_done:	db	'Sent.',13,10,'$'
s_gone:	db	'The PC program went away.',13,10,'$'
s_recv:	db	'Receiving (any key gives up before the first byte)...',13,10,'$'
s_got:	db	'Received $'
s_x64k:	db	' x 65536 + $'
s_bytes: db	' bytes, $'
s_errs:	db	' pattern errors.',13,10,'$'
t0:	db	0
last:	db	0
quiet:	db	0
expect:	db	0
count:	dw	0,0
errs:	dw	0
	ds	64
stack:
