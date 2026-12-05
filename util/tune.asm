; TUNE - plays "Ode to Joy" (Beethoven) on the SN76489: melody on channel 0,
; bass on channel 1.  Any key stops it.  (core v0.5+)

EIGHTH:	equ	14			; frames (70 Hz) per eighth note

	org	100h
	ld	sp,stack
	call	snoff
	ld	de,s_title
	ld	c,9
	call	5
	ld	ix,song
	ld	a,1			; bass: softer
	ld	b,5
	call	snvol
nt1:	ld	l,(ix+0)		; melody period, 0 = end
	ld	h,(ix+1)
	ld	a,h
	or	l
	jr	z,nt9
	xor	a
	call	sntone
	ld	l,(ix+3)		; bass period (0 = keep)
	ld	h,(ix+4)
	ld	a,h
	or	l
	ld	a,1
	call	nz,sntone
	xor	a			; melody on
	ld	b,0
	call	snvol
	ld	a,(ix+2)		; length in eighths
	ld	b,a
	xor	a
nt2:	add	a,EIGHTH
	djnz	nt2
	sub	3
	ld	b,a
	call	wait
	jr	c,nt9
	xor	a			; short gap between notes
	ld	b,15
	call	snvol
	ld	b,3
	call	wait
	jr	c,nt9
	ld	de,5
	add	ix,de
	jr	nt1
nt9:	call	snoff
	jp	0

	include	"snd.inc"
	include	"notes.inc"

; melody period, length (eighths), bass period (0 = keep the bass note)
song:	defw	NE4
	defb	2
	defw	NC3
	defw	NE4
	defb	2
	defw	0
	defw	NF4
	defb	2
	defw	0
	defw	NG4
	defb	2
	defw	0
	defw	NG4
	defb	2
	defw	NG3
	defw	NF4
	defb	2
	defw	0
	defw	NE4
	defb	2
	defw	0
	defw	ND4
	defb	2
	defw	0
	defw	NC4
	defb	2
	defw	NC3
	defw	NC4
	defb	2
	defw	0
	defw	ND4
	defb	2
	defw	0
	defw	NE4
	defb	2
	defw	0
	defw	NE4
	defb	3
	defw	NG3
	defw	ND4
	defb	1
	defw	0
	defw	ND4
	defb	4
	defw	0
	defw	NE4
	defb	2
	defw	NC3
	defw	NE4
	defb	2
	defw	0
	defw	NF4
	defb	2
	defw	0
	defw	NG4
	defb	2
	defw	0
	defw	NG4
	defb	2
	defw	NG3
	defw	NF4
	defb	2
	defw	0
	defw	NE4
	defb	2
	defw	0
	defw	ND4
	defb	2
	defw	0
	defw	NC4
	defb	2
	defw	NC3
	defw	NC4
	defb	2
	defw	0
	defw	ND4
	defb	2
	defw	0
	defw	NE4
	defb	2
	defw	0
	defw	ND4
	defb	3
	defw	NG3
	defw	NC4
	defb	1
	defw	0
	defw	NC4
	defb	4
	defw	NC3
	defw	0
s_title: defb	"TUNE - Ode to Joy on the SN76489 (any key stops)",0Dh,0Ah,"$"
	defs	64,0
stack:
