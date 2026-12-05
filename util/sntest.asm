; SNTEST - SN76489 sound test for the Chameleon CP/M core (core v0.5+)
; bell, scales on each tone channel, a chord, a volume fade, noise.
; Any key skips to the next part.

	org	100h
	ld	sp,stack
	call	snoff
	ld	de,s_title
	call	print
	ld	e,07h			; terminal bell (port E1h)
	ld	c,2
	call	5
	ld	b,70
	call	wait

	; 1-3: C major scale on each tone channel (ch 1, 2 an octave lower / higher)
	xor	a
	ld	(chan),a
t1:	ld	de,s_scale
	call	print
	ld	a,(chan)
	add	a,'0'
	ld	e,a
	ld	c,2
	call	5
	ld	de,s_crlf
	call	print
	ld	hl,scale
t2:	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	a,d
	or	e
	jr	z,t3
	push	hl
	ex	de,hl
	ld	a,(chan)		; channel 1: an octave lower, 2: higher
	cp	1
	jr	nz,t2b
	add	hl,hl
t2b:	cp	2
	jr	nz,t2c
	srl	h
	rr	l
t2c:	ld	a,(chan)
	call	sntone
	ld	b,0
	call	snvol
	ld	b,18
	call	wait
	ld	a,(chan)
	ld	b,15
	call	snvol
	ld	b,3
	call	wait
	pop	hl
	jr	nc,t2
t3:	call	snoff
	ld	a,(chan)
	inc	a
	ld	(chan),a
	cp	3
	jr	nz,t1

	; 4: C major chord on all three
	ld	de,s_chord
	call	print
	ld	hl,NC4
	xor	a
	call	sntone
	ld	hl,NE4
	ld	a,1
	call	sntone
	ld	hl,NG4
	ld	a,2
	call	sntone
	xor	a
	ld	b,2
	call	snvol
	ld	a,1
	call	snvol
	ld	a,2
	call	snvol
	ld	b,105
	call	wait
	call	snoff

	; 5: volume fade on A4, all 16 levels
	ld	de,s_fade
	call	print
	ld	hl,NA4
	xor	a
	call	sntone
	ld	b,0
t5:	push	bc
	xor	a
	call	snvol
	ld	b,7
	call	wait
	pop	bc
	jr	c,t5b
	inc	b
	ld	a,b
	cp	16
	jr	nz,t5
t5b:	call	snoff

	; 6: noise, white and periodic at the three rates, then tied to tone 2
	ld	de,s_noise
	call	print
	ld	a,4			; white noise, rates 0..2
t6:	push	af
	call	snnoise
	ld	a,3
	ld	b,1
	call	snvol
	ld	b,50
	call	wait
	pop	af
	jr	c,t6b
	inc	a
	cp	7
	jr	nz,t6
t6b:	ld	de,s_per
	call	print
	xor	a			; periodic, rates 0..2
t7:	push	af
	call	snnoise
	ld	a,3
	ld	b,1
	call	snvol
	ld	b,50
	call	wait
	pop	af
	jr	c,t7b
	inc	a
	cp	3
	jr	nz,t7
t7b:	ld	de,s_sweep
	call	print
	ld	a,7			; white noise at tone 2's rate, sweep it
	call	snnoise
	ld	a,3
	ld	b,1
	call	snvol
	ld	a,2			; tone 2 itself silent
	ld	b,15
	call	snvol
	ld	hl,20
t8:	push	hl
	ld	a,2
	call	sntone
	ld	b,2
	call	wait
	pop	hl
	jr	c,t9
	ld	de,12
	add	hl,de
	ld	a,h
	cp	3
	jr	c,t8
t9:	call	snoff
	ld	de,s_done
	call	print
	jp	0

print:	ld	c,9
	jp	5

	include	"snd.inc"
	include	"notes.inc"

scale:	defw	NC4, ND4, NE4, NF4, NG4, NA4, NB4, NC5, 0
chan:	defb	0
s_title: defb	"SNTEST - SN76489 sound test (port E0h). Any key skips a part.",0Dh,0Ah
	defb	"Bell (port E1h)",0Dh,0Ah,"$"
s_scale: defb	"Scale on tone channel $"
s_chord: defb	"Chord C-E-G on channels 0-2",0Dh,0Ah,"$"
s_fade:	defb	"Volume fade, 16 levels",0Dh,0Ah,"$"
s_noise: defb	"White noise, three rates",0Dh,0Ah,"$"
s_per:	defb	"Periodic noise, three rates",0Dh,0Ah,"$"
s_sweep: defb	"Noise tied to tone channel 2, sweeping",0Dh,0Ah,"$"
s_done:	defb	"Done.",0Dh,0Ah,"$"
s_crlf:	defb	0Dh,0Ah,"$"
	defs	64,0
stack:
