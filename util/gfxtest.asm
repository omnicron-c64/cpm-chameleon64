; GFXTEST - graphics layer test for the Chameleon CP/M core (core v0.6+)
; Draws colour bars (top), colour bands (bottom), a white 32-pixel grid and a
; border into the 640x400 16-colour graphics layer through the temporary word
; port ($D8-$DB), then shows it under the text.
; Keys: G graphics on/off, T text on/off, O text background opaque/transparent,
;       P graphics over text, C rotate palette, R reset palette, Q or Esc quit.

GCOL:	equ	0D2h			; drawing colour (phase 3)
GPIDX:	equ	0D4h			; palette index
GPDAT:	equ	0D5h			; palette data: 0000RRRR, then GGGGBBBB
GLCTL:	equ	0D6h			; layer control
GWPTR:	equ	0D8h			; word pointer low (read: bit 0 busy)
GWPTH:	equ	0D9h			; word pointer high
GWLO:	equ	0DAh			; data low byte
GWHI:	equ	0DBh			; data high byte, stores the word

	org	100h
	ld	sp,stack
	in	a,(GLCTL)		; core v0.6 reads 06h after reset
	cp	0FFh
	jr	nz,ok1
	ld	de,s_old
	jp	quit
ok1:	ld	de,s_draw
	call	print

	; ---- fill the planes
	xor	a
	out	(GWPTR),a
	out	(GWPTH),a
	ld	hl,0
	ld	(ycur),hl
	xor	a
	ld	(ymod),a
	ld	(bandn),a
	ld	(bandc),a
fy:	ld	a,(ymod)		; horizontal grid line every 40 lines, and line 399
	or	a
	jr	z,fy1
	ld	hl,(ycur)
	ld	de,-399
	add	hl,de
	ld	a,h
	or	l
	jr	z,fy1
	xor	a
	jr	fy2
fy1:	ld	a,1
fy2:	ld	(hflag),a
	xor	a
	ld	(gcur),a
fg:	ld	hl,(ycur)		; colour: bars by x on top, bands by y below
	ld	de,-200
	add	hl,de
	jr	c,fg1			; y >= 200
	ld	a,(gcur)
	srl	a
	and	15
	jr	fg2
fg1:	ld	a,(bandc)
	and	15
fg2:	ld	(colr),a
	ld	b,4			; planes 0..3
	ld	c,1			; plane bit mask
fp:	ld	a,(hflag)
	or	a
	ld	de,0FFFFh
	jr	nz,fp3
	ld	a,(colr)
	and	c
	ld	de,0
	jr	z,fp1
	ld	de,0FFFFh
fp1:	ld	a,(gcur)		; vertical grid: pixel 0 of each even group
	rrca
	jr	c,fp2
	set	0,e
fp2:	ld	a,(gcur)		; right border: pixel 15 of group 39
	cp	39
	jr	nz,fp3
	set	7,d
fp3:	call	wout
	sla	c
	djnz	fp
	ld	a,(gcur)
	inc	a
	ld	(gcur),a
	cp	40
	jr	nz,fg
	; next line
	ld	hl,(ycur)
	inc	hl
	ld	(ycur),hl
	ld	a,(ymod)
	inc	a
	cp	40
	jr	nz,fn1
	xor	a
fn1:	ld	(ymod),a
	ld	de,-201
	add	hl,de
	jr	nc,fn3			; bands start at y = 200
	ld	a,(bandn)
	inc	a
	cp	12
	jr	nz,fn2
	ld	a,(bandc)
	inc	a
	ld	(bandc),a
	xor	a
fn2:	ld	(bandn),a
fn3:	ld	hl,(ycur)
	ld	de,-400
	add	hl,de
	jp	nc,fy

	; ---- show it: graphics on, text on, text background transparent
	ld	a,07h
	ld	(lctl),a
	out	(GLCTL),a
	call	palres
	ld	de,s_help
	call	print

	; ---- keys
key:	ld	e,0FFh
	ld	c,6
	call	5
	or	a
	jr	z,key
	and	5Fh			; upper case (Esc stays 1Bh)
	cp	'Q'
	jr	z,done
	cp	1Bh
	jr	z,done
	ld	b,1
	cp	'G'
	jr	z,tog
	ld	b,2
	cp	'T'
	jr	z,tog
	ld	b,4
	cp	'O'
	jr	z,tog
	ld	b,8
	cp	'P'
	jr	z,tog
	cp	'R'
	jr	z,kres
	cp	'C'
	jr	nz,key
	ld	a,(prot)		; rotate entries 1..15
	inc	a
	cp	15
	jr	nz,kc1
	xor	a
kc1:	ld	(prot),a
	call	palset
	jr	key
kres:	call	palres
	jr	key
tog:	ld	a,(lctl)
	xor	b
	ld	(lctl),a
	out	(GLCTL),a
	jr	key

done:	ld	a,06h			; graphics off, text as usual
	out	(GLCTL),a
	call	palres
	ld	de,s_bye
quit:	call	print
	rst	0

; ---- palette: entry 0 stays black, 1..15 = default entry 1 + (i - 1 + prot) mod 15
palres:	xor	a
	ld	(prot),a
palset:	xor	a
	out	(GPIDX),a
	ld	hl,pal
	ld	a,(hl)			; entry 0
	out	(GPDAT),a
	inc	hl
	ld	a,(hl)
	out	(GPDAT),a
	ld	b,1			; B = entry 1..15
ps1:	ld	a,(prot)		; source = 1 + (B - 1 + prot) mod 15
	add	a,b
	dec	a
ps2:	cp	15
	jr	c,ps3
	sub	15
	jr	ps2
ps3:	inc	a
	add	a,a
	ld	e,a
	ld	d,0
	ld	hl,pal
	add	hl,de
	ld	a,(hl)
	out	(GPDAT),a
	inc	hl
	ld	a,(hl)
	out	(GPDAT),a		; the index advances by itself
	inc	b
	ld	a,b
	cp	16
	jr	nz,ps1
	ret

; ---- store DE at the word pointer (waits while the previous word is pending)
wout:	in	a,(GWPTR)
	rrca
	jr	c,wout
	ld	a,e
	out	(GWLO),a
	ld	a,d
	out	(GWHI),a
	ret

print:	ld	c,9
	jp	5

; default palette, 0000RRRR GGGGBBBB
pal:	defb	0,00h, 0Ah,00h, 0,0A0h, 0,0Ah, 0,0AAh, 0Ah,0A0h, 0Ah,0Ah, 0Ah,0AAh
	defb	5,55h, 0Fh,55h, 5,0F5h, 5,5Fh, 5,0FFh, 0Fh,0F5h, 0Fh,5Fh, 0Fh,0FFh

s_old:	defb	"GFXTEST needs core v0.6 or later (graphics ports D2-DB).",0Dh,0Ah,"$"
s_draw:	defb	1Ah,"GFXTEST - drawing 640x400 x 16 colours ...",0Dh,0Ah,"$"
s_help:	defb	1Ah,0Dh,0Ah,0Dh,0Ah
	defb	"  GFXTEST  graphics layer, 640 x 400, 16 colours",0Dh,0Ah,0Dh,0Ah
	defb	"  Top: colour bars 0-15. Bottom: colour bands. White grid every",0Dh,0Ah
	defb	"  32 pixels / 40 lines, border on all four edges.",0Dh,0Ah,0Dh,0Ah
	defb	"  G graphics on/off   T text on/off   O text background opaque",0Dh,0Ah
	defb	"  P graphics over text   C rotate palette   R reset palette",0Dh,0Ah
	defb	"  Q or Esc: quit",0Dh,0Ah,"$"
s_bye:	defb	1Ah,"GFXTEST done.",0Dh,0Ah,"$"

ycur:	defw	0
ymod:	defb	0
bandn:	defb	0
bandc:	defb	0
hflag:	defb	0
gcur:	defb	0
colr:	defb	0
lctl:	defb	0
prot:	defb	0
	defs	64
stack:
