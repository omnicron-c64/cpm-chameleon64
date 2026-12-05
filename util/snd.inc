; snd.inc - SN76489 helpers for the Chameleon CP/M core (core v0.5+)
; Port E0h: the SN76489 (3.579545 MHz; tone frequency = 3579545 / (32 * period))
; Port E1h: terminal bell (any write)

SNPORT:	equ	0E0h
TICKP:	equ	0A2h			; 70 Hz frame counter

; tone channel A (0-2), period HL (10 bit)
sntone:	push	af
	rrca
	rrca
	rrca
	and	60h			; channel bits 6-5
	or	80h			; latch, tone
	ld	b,a
	ld	a,l
	and	0Fh
	or	b
	out	(SNPORT),a
	ld	a,l			; high 6 bits: period >> 4
	srl	h
	rra
	srl	h
	rra
	srl	h
	rra
	srl	h
	rra
	and	3Fh
	out	(SNPORT),a
	pop	af
	ret

; volume of channel A (0-3, 3 = noise): attenuation B (0 loudest, 15 off)
snvol:	push	af
	rrca
	rrca
	rrca
	and	60h
	or	90h			; latch, volume
	ld	c,a
	ld	a,b
	and	0Fh
	or	c
	out	(SNPORT),a
	pop	af
	ret

; noise control A: bit 2 white (1) / periodic (0), bits 1-0 rate
; (0 N/512, 1 N/1024, 2 N/2048, 3 = tone channel 2's frequency)
snnoise: and	07h
	or	0E0h
	out	(SNPORT),a
	ret

; all four channels off
snoff:	ld	a,9Fh
	out	(SNPORT),a
	ld	a,0BFh
	out	(SNPORT),a
	ld	a,0DFh
	out	(SNPORT),a
	ld	a,0FFh
	out	(SNPORT),a
	ret

; wait B frames (70 Hz); returns early with CY if a key was pressed
wait:	in	a,(TICKP)
	ld	c,a
wt1:	push	bc
	ld	c,11			; console status
	call	5
	pop	bc
	or	a
	jr	nz,wt3
	in	a,(TICKP)
	cp	c
	jr	z,wt1
	ld	c,a
	djnz	wt1
	or	a
	ret
wt3:	push	bc
	ld	c,1			; take the key
	call	5
	pop	bc
	scf
	ret
