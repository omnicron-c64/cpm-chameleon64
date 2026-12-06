; NOEL - a colour Christmas demo for the Chameleon CP/M core (core v0.6+).
; A snowy night in 640 x 400 pixels and 16 colours, drawn by the uPD7220-
; compatible graphics controller: falling snow that settles on the ground,
; the tree and the roof, chasing tree lights, twinkling stars, chimney smoke,
; a fire flickering in the windows, a sleigh crossing the moon, titles, a
; scroller on the text layer, and four carols on the SN76489.  Any key
; returns to CP/M.
; Scene, sprite, title and music data: util/noeldata.inc (tools/mknoel.py).
;
; Snowflakes, smoke and settled snow are drawn with XOR colour 8/9: the sky
; colours (0, 1, 3, 7) XOR 8 are whites, and drawing a flake twice restores
; whatever was there, so no background has to be saved.  The sleigh is drawn
; in replace mode from precomputed difference tables; where it uncovers the
; sky, the row's scene runs are drawn again.  Flakes keep out of the
; sleigh's rows while it flies.
;
; SIM = 1 builds a RunCPM test version (tools/noeltest.sh): the port writes
; are logged to GDCLOG.BIN for tools/gsxsim.py, and it stops after SIMFR frames.

SIM:	equ	0
SIMFR:	equ	300

GST:	equ	0D0h			; R GDC status
GPA:	equ	0D0h			; W parameter
GCM:	equ	0D1h			; W command
GCO:	equ	0D2h			; drawing colour (FIFO)
GWE:	equ	0D3h			; plane write enable (FIFO)
GPI:	equ	0D4h			; palette index
GPD:	equ	0D5h			; palette data
GLC:	equ	0D6h			; layer control
VADL:	equ	80h			; text VRAM address low / high, data
VADH:	equ	81h
VDAT:	equ	82h
VCTL:	equ	85h			; bit 0 = cursor on
TICKP:	equ	0A2h			; 70 Hz frame counter
SNP:	equ	0E0h			; SN76489

NFL:	equ	64			; snowflakes
NPF:	equ	4			; smoke puffs
MAXSET:	equ	2400			; snow pieces allowed to settle
SPLIT:	equ	12			; sleigh rows drawn on the first frame of a step
HOLD:	equ	500			; frames a title stays
SW0:	equ	420			; frames before the first sleigh

	org	100h
	ld	sp,stack
	call	sndoff
	in	a,(VCTL)
	ld	(oldvc),a
	and	0Eh
	out	(VCTL),a		; hide the cursor
	ld	c,2
	ld	e,1Ah
	call	5			; clear the text layer
	call	ginit
	call	pblack
	ld	a,07h			; graphics on, text over graphics
	out	(GLC),a
	xor	a
	call	setmod
	ld	hl,sr0			; the scene: 400 rows of runs
	ld	de,0
ds1:	push	de
	call	drow
	pop	de
	inc	de
	ld	a,d
	dec	a
	jr	nz,ds1
	ld	a,e
	cp	144			; 400 = 190h
	jr	nz,ds1
	call	dovl
	call	dstars
	ld	hl,msg0
	call	dmsg
	ld	hl,hgt0
	ld	de,hgt
	ld	bc,320
	ldir
	call	finit
	ld	b,0
fi1:	push	bc			; fade in
	ld	a,b
	call	pfade
	ld	b,2
	call	wtick
	pop	bc
	inc	b
	ld	a,b
	cp	16
	jr	nz,fi1
	call	msinit
	call	gettick
	ld	(lastt),a

; ---- main loop: a frame every 2+ ticks, the music on every tick
mloop:	call	gettick
	ld	b,a
	ld	a,(lastt)
	ld	c,a
	ld	a,b
	sub	c
	cp	2
	jr	c,mlkey
	ld	(nel),a
	ld	a,b
	ld	(lastt),a
	if	SIM
ml1:	call	mtick
	ld	hl,nel
	dec	(hl)
	jr	nz,ml1
	else
	call	mpoll
	endif
	ld	hl,(fcnt)
	inc	hl
	ld	(fcnt),hl
	call	snow
	call	smoke
	call	sleigh
	call	twink
	call	lights
	call	fire
	call	title
	call	scroll
	call	showsn
mlkey:
	if	SIM
	call	simsnap
	jp	mloop
	else
	call	mpoll			; keep the music exact between frames too
	ld	c,6			; direct console input, no wait
	ld	e,0FFh
	call	5
	or	a
	jp	z,mloop
	call	sndoff
	ld	b,15
fo1:	push	bc			; fade out
	ld	a,b
	dec	a
	call	pfade
	ld	b,2
	call	wtick
	pop	bc
	djnz	fo1
	ld	a,06h			; text only
	out	(GLC),a
	xor	a			; default palette
	out	(GPI),a
	ld	hl,pdef
	ld	b,32
fo2:	ld	a,(hl)
	out	(GPD),a
	inc	hl
	djnz	fo2
	ld	a,(oldvc)
	out	(VCTL),a
	ld	de,sbye
	ld	c,9
	call	5
	jp	0
	endif

; ==================================================================== GDC
; set-up: (1 command | 2 parameter, byte) pairs, 0 ends
ginit:	ld	hl,gitab
gi1:	ld	a,(hl)
	or	a
	jr	z,gi3
	inc	hl
	ld	b,a
	ld	a,(hl)
	inc	hl
	call	gwait
	djnz	gi2
	out	(GCM),a
	jr	gi1
gi2:	out	(GPA),a
	jr	gi1
gi3:	call	gwait
	ld	a,15
	out	(GWE),a
	ld	a,0FFh
	ld	(curcol),a
	ld	(curmod),a
	ret

; wait until the GDC FIFO is empty (then 16 entries may be written)
gwait:	push	af
gw1:	in	a,(GST)
	and	4
	jr	z,gw1
	pop	af
	ret

; drawing colour A / logic operation A (0 replace, 1 XOR, 3 set); keep BC, DE, HL
setcol:	push	hl
	ld	hl,curcol
	cp	(hl)
	jr	z,sc9
	ld	(hl),a
	out	(GCO),a
sc9:	pop	hl
	ret
setmod:	push	hl
	ld	hl,curmod
	cp	(hl)
	jr	z,sm9
	ld	(hl),a
	or	20h			; WDAT without data sets the operation
	out	(GCM),a
sm9:	pop	hl
	ret

; HL = x (0-639), DE = y (0-399) -> HL = EAD, A = dot << 4; uses DE
ead:	ld	a,l
	and	0Fh
	rlca
	rlca
	rlca
	rlca
	push	af
	srl	h
	rr	l
	srl	h
	rr	l
	srl	h
	rr	l
	srl	h
	rr	l
	ex	de,hl			; DE = x / 16, HL = y
	add	hl,hl
	push	de
	ld	de,y40
	add	hl,de
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	pop	de
	add	hl,de
	pop	af
	ret

; horizontal line: HL = x, DE = y, BC = length (1-640)
span:	push	bc
	call	ead
	ld	c,a
sp1:	in	a,(GST)
	and	4
	jr	z,sp1
	ld	a,49h			; CURS
	out	(GCM),a
	ld	a,l
	out	(GPA),a
	ld	a,h
	out	(GPA),a
	ld	a,c
	out	(GPA),a
	ld	a,4Ch			; FIGS: dots, +x, DC = length - 1
	out	(GCM),a
	ld	a,2
	out	(GPA),a
	pop	bc
	dec	bc
	ld	a,c
	out	(GPA),a
	ld	a,b
	out	(GPA),a
	ld	a,6Ch			; FIGD
	out	(GCM),a
	ret

; filled block: HL = x, DE = top row, B = width, C = height (area fill
; from the bottom row up, as the GSX driver does)
blk:	ld	(bkwh),bc
	dec	c
	ld	a,c
	add	a,e
	ld	e,a
	jr	nc,bk0
	inc	d
bk0:	call	ead
	ld	c,a
bk1:	in	a,(GST)
	and	4
	jr	z,bk1
	ld	a,49h
	out	(GCM),a
	ld	a,l
	out	(GPA),a
	ld	a,h
	out	(GPA),a
	ld	a,c
	out	(GPA),a
	ld	a,4Ch			; FIGS: graphic character, +x
	out	(GCM),a
	ld	a,12h
	out	(GPA),a
	ld	a,(bkwh)		; DC = height - 1
	dec	a
	out	(GPA),a
	xor	a
	out	(GPA),a
	ld	a,(bkwh+1)		; D = width
	out	(GPA),a
	xor	a
	out	(GPA),a
	ld	a,68h			; GCHRD
	out	(GCM),a
	ret

; one row of runs at HL (colour << 4 | length high, length low) on row DE;
; returns HL after the row
drow:	ld	(dry),de
	ld	de,0
	ld	(drx),de
dr1:	call	mpoll
	ld	a,(hl)
	inc	hl
	ld	c,(hl)
	inc	hl
	push	hl
	ld	b,a
	rrca
	rrca
	rrca
	rrca
	and	0Fh
	call	setcol
	ld	a,b
	and	0Fh
	ld	b,a
	ld	hl,(drx)
	push	hl
	add	hl,bc
	ld	(drx),hl
	pop	hl
	ld	de,(dry)
	call	span
	pop	hl
	ld	de,(drx)
	push	hl
	ld	hl,639
	or	a
	sbc	hl,de
	pop	hl
	jr	nc,dr1
	ret

; title message HL (TH rows from row TY)
dmsg:	ld	de,TY
dm1:	push	de
	call	drow
	pop	de
	inc	de
	ld	a,e
	cp	TY+TH
	jr	nz,dm1
	ret

; dither overlays: set mode, colour bits, the 16-bit line pattern in RA 8-9
dovl:	ld	a,3
	call	setmod
	ld	hl,ovl
ov1:	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	a,d
	and	e
	inc	a
	jr	z,ov9
	ld	(dry),de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	(drx),de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	(ovn),de
	ld	a,(hl)
	inc	hl
	call	gwait
	call	setcol
	ld	a,78h			; PRAM RA8, RA9 = pattern
	out	(GCM),a
	ld	a,(hl)
	inc	hl
	out	(GPA),a
	ld	a,(hl)
	inc	hl
	out	(GPA),a
	push	hl
	ld	hl,(drx)
	ld	de,(dry)
	ld	bc,(ovn)
	call	span
	pop	hl
	jr	ov1
ov9:	call	gwait
	ld	a,78h			; RA8-15 back to solid
	out	(GCM),a
	ld	b,8
	ld	a,0FFh
ov2:	out	(GPA),a
	djnz	ov2
	xor	a
	jp	setmod

; ==================================================================== palette
pblack:	xor	a
	out	(GPI),a
	ld	b,32
pb1:	out	(GPD),a
	djnz	pb1
	ret

; the scene palette at brightness A (0-15)
pfade:	add	a,a
	add	a,a
	add	a,a
	add	a,a
	ld	e,a
	ld	d,0
	ld	hl,fadetab
	add	hl,de
	ld	(fdrow),hl
	xor	a
	out	(GPI),a
	ld	de,pal16
	ld	b,16
pf1:	ld	a,(de)			; 0000RRRR
	call	fscale
	out	(GPD),a
	inc	de
	ld	a,(de)			; GGGGBBBB
	rrca
	rrca
	rrca
	rrca
	and	0Fh
	call	fscale
	rlca
	rlca
	rlca
	rlca
	ld	c,a
	ld	a,(de)
	and	0Fh
	call	fscale
	or	c
	out	(GPD),a
	inc	de
	djnz	pf1
	ret
fscale:	push	hl
	ld	hl,(fdrow)
	add	a,l
	ld	l,a
	jr	nc,fs1
	inc	h
fs1:	ld	a,(hl)
	pop	hl
	ret

; tree and eave lights: the colours of 12-14 chase every 8 frames
lights:	ld	hl,lcnt
	dec	(hl)
	ret	nz
	ld	(hl),8
	ld	a,(lstep)
	inc	a
	cp	6
	jr	c,lt1
	xor	a
lt1:	ld	(lstep),a
	ld	c,a
	ld	a,12
	out	(GPI),a
	ld	b,3
lt2:	ld	a,c
	add	a,a
	ld	e,a
	ld	d,0
	ld	hl,litseq
	add	hl,de
	ld	a,(hl)
	out	(GPD),a
	inc	hl
	ld	a,(hl)
	out	(GPD),a
	ld	a,c
	add	a,2
	cp	6
	jr	c,lt3
	sub	6
lt3:	ld	c,a
	djnz	lt2
	ret

; the fire in the windows: colour 10 flickers
fire:	ld	a,(fcnt)
	and	3
	cp	1
	ret	nz
	call	rand
	and	7
	add	a,a
	ld	e,a
	ld	d,0
	ld	hl,flick
	add	hl,de
	ld	a,10
	out	(GPI),a
	ld	a,(hl)
	out	(GPD),a
	inc	hl
	ld	a,(hl)
	out	(GPD),a
	ret

; ==================================================================== stars
dstars:	xor	a
	call	setmod
	xor	a
dt1:	push	af
	ld	c,4
	call	tstar
	pop	af
	inc	a
	cp	NSTAR
	jr	nz,dt1
	ret

; one star at a time goes dark for a moment
twink:	ld	a,(fcnt)
	and	3
	ret	nz
	xor	a
	call	setmod
	ld	a,(toff)
	cp	0FFh
	jr	z,tw1
	ld	c,4
	call	tstar
tw1:	call	rand
	and	63
	ld	(toff),a
	ld	c,5
; draw star A in its colour at offset C (4 lit, 5 dark)
tstar:	ld	l,a
	ld	h,0
	add	hl,hl
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,de			; * 6
	ld	de,stars
	add	hl,de
	push	hl
	ld	b,0
	add	hl,bc
	ld	a,(hl)
	call	setcol
	pop	hl
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	push	de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	pop	hl
	ld	bc,1
	jp	span

; ==================================================================== snow
; flake: x (word, 0-319), y (0-199) in 2 x 2 "big pixels", drift phase,
; speed (0 every frame, 1 every other frame), drawn
finit:	ld	ix,flakes
	ld	b,NFL
fn1:	push	bc
	call	frespawn
	ld	a,b
	and	1
	ld	(ix+4),a
	call	rand			; start somewhere in the sky
	and	127
	add	a,FTOP
	ld	c,a
	ld	l,(ix+0)
	ld	h,(ix+1)
	ld	de,hgt
	add	hl,de
	ld	a,c
	inc	a
	cp	(hl)
	jr	nc,fn2
	ld	(ix+2),c
fn2:	ld	de,6
	add	ix,de
	pop	bc
	djnz	fn1
	ret

frespawn: call	rand
	ld	e,a
	call	rand
	and	63
	add	a,e
	ld	l,a
	ld	h,0
	jr	nc,fr1
	inc	h
fr1:	ld	(ix+0),l
	ld	(ix+1),h
	ld	(ix+2),FTOP
	call	rand
	ld	(ix+3),a
	ld	(ix+5),0
	ret

; HL = big x, A = big y -> HL = x, DE = y in pixels
fpos:	add	hl,hl
	ld	e,a
	ld	d,0
	ex	de,hl
	add	hl,hl
	ex	de,hl
	ret

; erase the flake at IX if it is drawn
ferase:	ld	a,(ix+5)
	or	a
	ret	z
	ld	(ix+5),0
	ld	l,(ix+0)
	ld	h,(ix+1)
	ld	a,(ix+2)
	call	fpos
	ld	bc,0202h
	jp	blk

snow:	ld	a,1
	call	setmod
	ld	a,8
	call	setcol
	ld	ix,flakes
	ld	b,NFL
sn1:	push	bc
	call	mpoll
	ld	a,(ix+4)
	or	a
	jr	z,sn2
	ld	a,(fcnt)
	and	1
	jp	nz,sn9
sn2:	ld	a,(ix+2)		; sideways drift
	add	a,(ix+3)
	and	15
	ld	e,a
	ld	d,0
	ld	hl,drift
	add	hl,de
	ld	e,(hl)
	ld	l,(ix+0)
	ld	h,(ix+1)
	ld	(fox),hl
	ld	a,e
	or	a
	jr	z,sn3
	ld	d,0
	bit	7,e
	jr	z,sn2a
	dec	d
sn2a:	add	hl,de
	bit	7,h
	jr	z,sn2b
	ld	hl,0
sn2b:	push	hl
	ld	de,320
	or	a
	sbc	hl,de
	pop	hl
	jr	c,sn3
	ld	hl,319
sn3:	ld	(fnx),hl
	ld	a,(ix+2)
	ld	(foy),a
	inc	a
	ld	(fny),a
	ld	de,hgt			; reached the snow or a roof?
	add	hl,de
	cp	(hl)
	jr	c,sn4
	call	ferase
	ld	hl,(fnx)
	call	settle
	call	frespawn
	jr	sn9
sn4:	call	fvis
	ld	(fvn),a
	ld	a,(ix+5)
	or	a
	jr	z,sn6			; was hidden
	ld	a,(fvn)
	or	a
	jr	z,sn5			; becomes hidden
	ld	hl,(fox)
	ld	de,(fnx)
	or	a
	sbc	hl,de
	jr	nz,sn5			; moved sideways: two blocks
	ld	hl,(fox)		; straight down: one 2 x 4 XOR moves it
	ld	a,(foy)
	call	fpos
	ld	bc,0204h
	call	blk
	jr	sn7
sn5:	call	ferase
sn6:	ld	a,(fvn)
	or	a
	jr	z,sn7
	ld	hl,(fnx)
	ld	a,(fny)
	call	fpos
	ld	bc,0202h
	call	blk
sn7:	ld	hl,(fnx)
	ld	(ix+0),l
	ld	(ix+1),h
	ld	a,(fny)
	ld	(ix+2),a
	ld	a,(fvn)
	ld	(ix+5),a
sn9:	ld	de,6
	add	ix,de
	pop	bc
	dec	b
	jp	nz,sn1
	ret

; A = 1 if a flake at (fnx, fny) is shown: not in the sleigh's rows while
; it flies, not behind the moon, a star or the titles
fvis:	ld	a,(sfly)
	or	a
	jr	z,fv1
	ld	a,(fny)
	cp	LANE0
	jr	c,fv1
	cp	LANE1
	jr	nc,fv1
	xor	a
	ret
fv1:	ld	a,(fny)			; mask byte (y / 4) * 10 + x / 32
	and	0FCh
	rrca
	rrca
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl
	add	hl,de
	ld	de,(fnx)
	ld	a,e
	srl	d
	rra
	srl	d
	rra				; A = x / 4 (cell)
	push	af
	rrca
	rrca
	rrca
	and	1Fh
	ld	e,a
	ld	d,0
	add	hl,de
	ld	de,fmask
	add	hl,de
	pop	af
	and	7
	ld	e,a
	ld	d,0
	push	hl
	ld	hl,bittab
	add	hl,de
	ld	a,(hl)
	pop	hl
	and	(hl)
	ld	a,0
	ret	nz
	inc	a
	ret

; a flake lands in column HL: it slides down a steep side, then adds a
; piece of snow on top (XOR, like the flakes)
settle:	ld	(scol),hl
	ld	b,2
st1:	push	bc
	ld	hl,(scol)
	ld	de,hgt
	add	hl,de
	ld	a,(hl)
	inc	a
	ld	c,a			; this height + 1
	ld	de,(scol)
	ld	a,d
	or	e
	jr	z,st2
	dec	hl
	ld	a,(hl)
	inc	hl
	cp	c
	jr	z,st2
	jr	c,st2
	dec	de			; the left one is lower
	ld	(scol),de
	pop	bc
	djnz	st1
	jr	st4
st2:	ld	de,(scol)
	push	hl
	ld	hl,319
	or	a
	sbc	hl,de
	pop	hl
	jr	z,st3
	inc	hl
	ld	a,(hl)
	cp	c
	jr	z,st3
	jr	c,st3
	inc	de			; the right one is lower
	ld	(scol),de
	pop	bc
	djnz	st1
	jr	st4
st3:	pop	bc
st4:	ld	hl,(nset)
	ld	de,MAXSET
	or	a
	sbc	hl,de
	ret	nc
	ld	hl,(scol)
	ld	de,hmin
	add	hl,de
	ld	c,(hl)
	ld	hl,(scol)
	ld	de,hgt
	add	hl,de
	ld	a,(hl)
	cp	c
	ret	z
	ret	c
	dec	a
	ld	(hl),a
	ld	hl,(nset)
	inc	hl
	ld	(nset),hl
	ld	hl,(scol)
	call	fpos
	ld	bc,0202h
	jp	blk

; ==================================================================== smoke
; puff: x (word), y, life; 4 x 4 XOR blocks in colour 9 rising from the chimney
smoke:	ld	a,(fcnt)
	and	1
	ret	nz
	ld	a,1
	call	setmod
	ld	a,9
	call	setcol
	ld	ix,puffs
	ld	b,NPF
sk1:	push	bc
	ld	a,(ix+3)
	or	a
	jr	z,sk4
	call	pblk			; erase
	dec	(ix+3)
	jr	z,sk5
	ld	a,(ix+2)
	sub	2
	ld	(ix+2),a
	call	rand
	and	3
	jr	nz,sk2
	inc	(ix+0)
	inc	(ix+0)
sk2:	call	pblk
	jr	sk5
sk4:	call	rand			; idle: a new puff now and then
	and	15
	jr	nz,sk5
	ld	(ix+0),2Ah		; x = 554
	ld	(ix+1),2
	ld	(ix+2),186
	ld	(ix+3),30
	call	pblk
sk5:	ld	de,4
	add	ix,de
	pop	bc
	djnz	sk1
	ret
pblk:	ld	l,(ix+0)
	ld	h,(ix+1)
	ld	e,(ix+2)
	ld	d,0
	ld	bc,0404h
	jp	blk

; ==================================================================== sleigh
; Every step moves it SDX pixels left; a step takes two frames (rows 0 to
; SPLIT-1, then the rest).  Tables: tr<old><new> per leg frame A/B.
sleigh:	ld	a,(sfly)
	or	a
	jr	nz,sl1
	ld	hl,(swait)
	dec	hl
	ld	(swait),hl
	ld	a,h
	or	l
	ret	nz
	call	lanecl			; take the flakes out of its rows
	ld	a,1
	ld	(sfly),a
	ld	hl,640
	ld	(sx),hl
	xor	a
	ld	(sfrm),a
	ld	(sph),a
	ld	(sstep),a
	ret
sl1:	ld	a,(sph)
	or	a
	jr	nz,sl2
	ld	hl,(sx)			; first frame of a step
	ld	de,-SDX
	add	hl,de
	ld	(snx),hl
	ld	a,(sstep)
	inc	a
	ld	(sstep),a
	rrca
	rrca
	and	1			; legs change every 4 steps
	ld	(snf),a
	ld	b,a
	ld	a,(sfrm)
	add	a,a
	or	b
	add	a,a
	ld	e,a
	ld	d,0
	ld	hl,sprtab
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	(stp),de
	ld	de,SPLIT*256
	ld	(srng),de		; rows 0 .. SPLIT-1
	call	sapply
	ld	a,1
	ld	(sph),a
	ret
sl2:	ld	de,SPLIT+256*SPH	; rows SPLIT .. SPH-1
	ld	(srng),de
	call	sapply
	xor	a
	ld	(sph),a
	ld	hl,(snx)
	ld	(sx),hl
	ld	a,(snf)
	ld	(sfrm),a
	ld	de,SPW-1		; all gone past the left edge?
	add	hl,de
	bit	7,h
	ret	z
	xor	a
	ld	(sfly),a
	call	rand			; 25-40 s until the next flight
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,900
	add	hl,de
	ld	(swait),hl
	ret

; apply the rows in [srng low, srng high) of table (stp) at x (snx)
sapply:	xor	a
	call	setmod
	ld	hl,(stp)
sa1:	ld	a,(hl)
	cp	0FFh
	ret	z
	inc	hl
	ld	c,a			; row
	ld	b,(hl)			; segments
	inc	hl
	ld	de,(srng)
	cp	e
	jr	c,sa8
	cp	d
	jr	nc,sa8
	add	a,SPY
	ld	(sgy),a
sa2:	push	bc
	call	mpoll
	ld	e,(hl)			; x offset
	inc	hl
	ld	c,(hl)			; length
	inc	hl
	ld	a,(hl)			; colour, FFh = the scene
	inc	hl
	push	hl
	ld	(sgc),a
	ld	d,0
	ld	hl,(snx)
	add	hl,de
	ld	b,0
	call	sseg
	pop	hl
	pop	bc
	djnz	sa2
	jr	sa1
sa8:	ld	a,b			; skip the row
	add	a,a
	add	a,b
	ld	e,a
	ld	d,0
	add	hl,de
	jr	sa1

; segment at x HL (signed), length BC, row (sgy), colour (sgc): clip and draw
sseg:	bit	7,h
	jr	z,ss2
	push	hl
	add	hl,bc
	ld	b,h
	ld	c,l
	pop	hl
	bit	7,b
	ret	nz
	ld	a,b
	or	c
	ret	z
	ld	hl,0
ss2:	push	hl
	ld	de,640
	or	a
	sbc	hl,de
	pop	hl
	ret	nc
	push	hl
	add	hl,bc
	ld	de,641
	or	a
	sbc	hl,de
	pop	hl
	jr	c,ss3
	push	hl
	ex	de,hl
	ld	hl,640
	or	a
	sbc	hl,de
	ld	b,h
	ld	c,l
	pop	hl
ss3:	ld	a,(sgy)
	ld	e,a
	ld	d,0
	ld	a,(sgc)
	cp	0FFh
	jr	z,restore
	call	setcol
	jp	span

; draw the scene back: x HL, row DE, length BC
restore: ld	(rsx),hl
	add	hl,bc
	ld	(rse),hl
	ld	(rsy),de
	ex	de,hl
	add	hl,hl
	ld	de,scnrow
	add	hl,de
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	de,0			; DE = start of the run
rs1:	ld	a,(hl)
	inc	hl
	ld	c,(hl)
	inc	hl
	ld	(rsc),a
	and	0Fh
	ld	b,a
	push	hl
	ld	h,d
	ld	l,e
	add	hl,bc
	push	hl			; end of the run
	ld	bc,(rsx)
	or	a
	sbc	hl,bc
	jr	z,rs8			; ends before x
	jr	c,rs8
	ld	h,d			; start = max(run start, x)
	ld	l,e
	or	a
	sbc	hl,bc
	jr	nc,rs2
	ld	d,b
	ld	e,c
rs2:	pop	hl			; end = min(run end, x + length)
	push	hl
	ld	bc,(rse)
	or	a
	sbc	hl,bc
	jr	c,rs3
	ld	h,b
	ld	l,c
	jr	rs4
rs3:	add	hl,bc
rs4:	or	a
	sbc	hl,de
	jr	z,rs8
	ld	b,h
	ld	c,l
	ld	a,(rsc)
	rrca
	rrca
	rrca
	rrca
	and	0Fh
	call	setcol
	ex	de,hl
	ld	de,(rsy)
	call	span
rs8:	pop	de			; next run
	pop	hl
	push	hl
	ld	hl,(rse)
	or	a
	sbc	hl,de
	pop	hl
	jr	z,rs9
	jr	nc,rs1
rs9:	ret

; erase the flakes drawn in the sleigh's rows
lanecl:	ld	a,1
	call	setmod
	ld	a,8
	call	setcol
	ld	ix,flakes
	ld	b,NFL
lc1:	push	bc
	ld	a,(ix+2)
	cp	LANE0
	jr	c,lc2
	cp	LANE1
	call	c,ferase
lc2:	ld	de,6
	add	ix,de
	pop	bc
	djnz	lc1
	ret

; ==================================================================== titles
title:	ld	a,(tph)
	or	a
	jr	nz,ti2
	ld	hl,(tcnt)
	dec	hl
	ld	(tcnt),hl
	ld	a,h
	or	l
	ret	nz
	ld	a,(tmsg)		; the next message wipes in
	inc	a
	cp	NMSG
	jr	c,ti1
	xor	a
ti1:	ld	(tmsg),a
	add	a,a
	ld	l,a
	ld	h,0
	ld	de,msgtab
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	(tptr),de
	xor	a
	ld	(trow),a
	inc	a
	ld	(tph),a
	ret
ti2:	xor	a
	call	setmod
	ld	b,2			; two rows a frame
ti3:	push	bc
	ld	a,(trow)
	add	a,TY
	ld	e,a
	ld	d,0
	ld	hl,(tptr)
	call	drow
	ld	(tptr),hl
	ld	hl,trow
	inc	(hl)
	ld	a,(hl)
	pop	bc
	cp	TH
	jr	z,ti4
	djnz	ti3
	ret
ti4:	xor	a
	ld	(tph),a
	ld	hl,HOLD
	ld	(tcnt),hl
	ret

; ==================================================================== text layer
vaddr:	ld	a,l
	out	(VADL),a
	ld	a,h
	out	(VADH),a
	ret

; scroller on text row 24
scroll:	ld	hl,scd
	dec	(hl)
	ret	nz
	ld	(hl),3
	ld	hl,1920
	call	vaddr
	ld	hl,(scp)
	ld	b,80
scr1:	ld	a,(hl)
	or	a
	jr	nz,scr2
	ld	hl,stext
	ld	a,(hl)
scr2:	inc	hl
	out	(VDAT),a
	djnz	scr1
	ld	hl,(scp)
	inc	hl
	ld	a,(hl)
	or	a
	jr	nz,scr3
	ld	hl,stext
scr3:	ld	(scp),hl
	ret

; the name of a new song on text row 23
showsn:	ld	a,(newsn)
	or	a
	ret	z
	xor	a
	ld	(newsn),a
	ld	hl,1840
	call	vaddr
	ld	b,80
	ld	a,' '
sw1:	out	(VDAT),a
	djnz	sw1
	ld	hl,(songp)
	ld	de,8
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	h,d
	ld	l,e
	ld	b,0
sw2:	ld	a,(hl)
	or	a
	jr	z,sw3
	inc	hl
	inc	b
	jr	sw2
sw3:	ld	a,76
	sub	b
	srl	a
	ld	l,a
	ld	h,0
	ld	bc,1840
	add	hl,bc
	call	vaddr
	ld	a,'*'
	out	(VDAT),a
	ld	a,' '
	out	(VDAT),a
sw4:	ld	a,(de)
	or	a
	jr	z,sw5
	out	(VDAT),a
	inc	de
	jr	sw4
sw5:	ld	a,' '
	out	(VDAT),a
	ld	a,'*'
	out	(VDAT),a
	ret

; ==================================================================== music
; four channels (3 = noise), 3-byte events: period (0 rest, FFFFh end of
; the song), ticks.  Channel block: ptr, count, attenuation, start, floor,
; rate, rate count
mtick:	xor	a
	ld	(mch),a
	ld	ix,chans
mt1:	dec	(ix+2)
	jr	nz,mt5
	ld	l,(ix+0)
	ld	h,(ix+1)
mt2:	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	a,d
	and	e
	inc	a
	jr	nz,mt3
	ld	a,(mch)			; end of the song
	or	a
	jr	nz,mt2b
	call	nextsong
	ld	l,(ix+0)
	ld	h,(ix+1)
	jr	mt2
mt2b:	ld	(ix+2),255		; another channel ran out early: wait
	ld	(ix+3),15
	jr	mt5
mt3:	ld	a,(hl)
	inc	hl
	ld	(ix+2),a
	ld	(ix+0),l
	ld	(ix+1),h
	ld	a,d
	or	e
	jr	nz,mt4
	ld	(ix+3),15		; rest
	jr	mt5
mt4:	ld	a,(mch)
	cp	3
	jr	z,mt4n
	ex	de,hl
	call	tone
	jr	mt4b
mt4n:	ld	a,e
	call	noise
mt4b:	ld	a,(ix+4)
	ld	(ix+3),a
	ld	a,(ix+6)
	ld	(ix+7),a
mt5:	ld	a,(ix+3)		; envelope: fade to the floor
	cp	(ix+5)
	jr	nc,mt6
	dec	(ix+7)
	jr	nz,mt6
	ld	a,(ix+6)
	ld	(ix+7),a
	inc	(ix+3)
mt6:	ld	a,(mch)
	ld	b,(ix+3)
	call	vol
	ld	de,8
	add	ix,de
	ld	a,(mch)
	inc	a
	ld	(mch),a
	cp	4
	jp	nz,mt1
	ret

; run the music for every tick since the last call; called from the long
; drawing loops too, so a slow frame does not swallow short rests
mpoll:
	if	SIM
	ret
	else
	push	af
	ld	a,(mon)
	or	a
	jr	nz,mp0
	pop	af
	ret
mp0:	in	a,(TICKP)
	ld	(mnow),a
	ld	a,(mlast)
	push	hl
	ld	hl,mnow
	cp	(hl)
	pop	hl
	jr	nz,mp1
	pop	af
	ret
mp1:	push	bc
	push	de
	push	hl
	push	ix
mp2:	call	mtick
	ld	hl,mlast
	inc	(hl)
	ld	a,(mnow)
	cp	(hl)
	jr	nz,mp2
	pop	ix
	pop	hl
	pop	de
	pop	bc
	pop	af
	ret
	endif

msinit:	in	a,(TICKP)
	ld	(mlast),a
	ld	a,1
	ld	(mon),a
	ld	hl,songs
	ld	(songp),hl
	jr	ldsong
nextsong: ld	hl,(songp)
	ld	de,10
	add	hl,de
	ld	a,(hl)
	inc	hl
	or	(hl)
	dec	hl
	jr	nz,ns1
	ld	hl,songs
ns1:	ld	(songp),hl
ldsong:	ld	a,1
	ld	(newsn),a
	ld	hl,(songp)
	ld	de,chans
	ld	b,4
ls1:	ld	a,(hl)
	ld	(de),a
	inc	hl
	inc	de
	ld	a,(hl)
	ld	(de),a
	inc	hl
	inc	de
	ld	a,1
	ld	(de),a
	push	hl
	ld	hl,6
	add	hl,de
	ex	de,hl
	pop	hl
	djnz	ls1
	ret

; tone channel A (0-2), period HL
tone:	rrca
	rrca
	rrca
	and	60h
	or	80h
	ld	b,a
	ld	a,l
	and	0Fh
	or	b
	call	sout
	ld	a,l
	srl	h
	rra
	srl	h
	rra
	srl	h
	rra
	srl	h
	rra
	and	3Fh
	jr	sout
; attenuation B (0 loud - 15 off) of channel A (0-3)
vol:	rrca
	rrca
	rrca
	and	60h
	or	90h
	or	b
	jr	sout
; noise control A
noise:	and	07h
	or	0E0h
	jr	sout
sndoff:	ld	a,9Fh
	call	sout
	ld	a,0BFh
	call	sout
	ld	a,0DFh
	call	sout
	ld	a,0FFh
sout:	out	(SNP),a
	ret

; ==================================================================== helpers
gettick:
	if	SIM
	ld	a,(simt)
	inc	a
	ld	(simt),a
	else
	in	a,(TICKP)
	endif
	ret

; wait B ticks
wtick:	push	bc
	call	gettick
	ld	c,a
wt1:	call	gettick
	cp	c
	jr	z,wt1
	pop	bc
	djnz	wtick
	ret

; 16-bit xorshift; A = H = random byte
rand:	ld	hl,(seed)
	ld	a,h
	rra
	ld	a,l
	rra
	xor	h
	ld	h,a
	ld	a,l
	rra
	ld	a,h
	rra
	xor	l
	ld	l,a
	xor	h
	ld	h,a
	ld	(seed),hl
	ret

	if	SIM
; the test build: port writes go to GDCLOG.BIN (gsxsim.py format)
sGCM:	push	bc
	ld	b,1
	jr	slog
sGPA:	push	bc
	ld	b,2
	jr	slog
sGCO:	push	bc
	ld	b,3
	jr	slog
sGWE:	push	bc
	ld	b,4
	jr	slog
sGLC:	push	bc
	ld	b,6
	jr	slog
sGPI:	push	bc
	ld	b,7
	jr	slog
sGPD:	push	bc
	ld	b,8
	jr	slog
smark:	push	bc
	ld	b,9
slog:	push	hl
	push	de
	push	af
	ld	hl,(simptr)
	ld	(hl),b
	inc	hl
	ld	(hl),a
	inc	hl
	ld	(simptr),hl
	ld	de,simbuf+128
	or	a
	sbc	hl,de
	call	z,simwr
	pop	af
	pop	de
	pop	hl
	pop	bc
	ret
sGST:	ld	a,04h
	ret
sVIN:	ld	a,05h
	ret
snop:	ret
simwr:	ld	a,(simopn)
	or	a
	jr	nz,sw6
	inc	a
	ld	(simopn),a
	ld	de,simfcb
	ld	c,19
	call	5
	ld	de,simfcb
	ld	c,22
	call	5
sw6:	ld	de,simbuf
	ld	c,26
	call	5
	ld	de,simfcb
	ld	c,21
	call	5
	ld	de,80h
	ld	c,26
	call	5
	ld	hl,simbuf
	ld	(simptr),hl
	ld	b,128
sw7:	ld	(hl),0
	inc	hl
	djnz	sw7
	ret
; snapshots at some frames, stop after SIMFR
simsnap: ld	hl,(fcnt)
	ld	de,(lsnap)
	or	a
	sbc	hl,de
	ret	z
	ld	hl,(fcnt)
	ld	(lsnap),hl
	ld	de,snaps
sp2:	ld	a,(de)
	inc	de
	ld	c,a
	ld	a,(de)
	inc	de
	ld	b,a
	and	c
	inc	a
	jr	z,sp3
	or	a
	sbc	hl,bc
	add	hl,bc
	jr	nz,sp2
	ld	a,2
	call	smark
sp3:	ld	de,SIMFR
	or	a
	sbc	hl,de
	ret	c
	ld	a,2
	call	smark
	ld	hl,(simptr)
	ld	de,simbuf
	or	a
	sbc	hl,de
	call	nz,simwr
	ld	de,simfcb
	ld	c,16
	call	5
	jp	0
snaps:	defw	1,40,90,160,230,0FFFFh
lsnap:	defw	0
simfcb:	defb	0,"GDCLOG  BIN"
	defs	24,0
simopn:	defb	0
simptr:	defw	simbuf
simbuf:	defs	128,0
simt:	defb	0
	endif

; ==================================================================== tables
gitab:	defb	1,0Eh, 2,02h, 2,26h, 2,0, 2,0, 2,0, 2,0, 2,90h, 2,01h	; SYNC, AW 40
	defb	1,47h, 2,28h			; PITCH 40
	defb	1,4Ah, 2,0FFh, 2,0FFh		; MASK
	defb	1,6Bh				; START
	defb	1,70h, 2,0, 2,0, 2,0, 2,0	; SAD 0
	defb	1,46h, 2,0			; zoom 0
	defb	1,78h, 2,0FFh, 2,0FFh, 2,0FFh, 2,0FFh, 2,0FFh, 2,0FFh, 2,0FFh, 2,0FFh
	defb	0
pdef:	defb	0,00h, 0Ah,00h, 0,0A0h, 0,0Ah, 0,0AAh, 0Ah,0A0h, 0Ah,0Ah, 0Ah,0AAh
	defb	5,55h, 0Fh,55h, 5,0F5h, 5,5Fh, 5,0FFh, 0Fh,0F5h, 0Fh,5Fh, 0Fh,0FFh
drift:	defb	0,0,1,0,0,0,255,0,0,1,0,0,255,0,0,0
bittab:	defb	1,2,4,8,16,32,64,128
sbye:	defb	1Ah,"$"
seed:	defw	0ACE1h
curcol:	defb	0FFh
curmod:	defb	0FFh
bkwh:	defw	0
drx:	defw	0
dry:	defw	0
ovn:	defw	0
fdrow:	defw	0
fcnt:	defw	0
lastt:	defb	0
nel:	defb	0
oldvc:	defb	5
lcnt:	defb	1
lstep:	defb	0
toff:	defb	0FFh
fox:	defw	0
fnx:	defw	0
foy:	defb	0
fny:	defb	0
fvn:	defb	0
scol:	defw	0
nset:	defw	0
sfly:	defb	0
swait:	defw	SW0
sx:	defw	0
snx:	defw	0
sfrm:	defb	0
snf:	defb	0
sph:	defb	0
sstep:	defb	0
stp:	defw	0
srng:	defw	0
sgy:	defb	0
sgc:	defb	0
rsx:	defw	0
rse:	defw	0
rsy:	defw	0
rsc:	defb	0
tph:	defb	0
tcnt:	defw	HOLD
tmsg:	defb	0
tptr:	defw	0
trow:	defb	0
scd:	defb	1
scp:	defw	stext
newsn:	defb	0
mch:	defb	0
mon:	defb	0
mnow:	defb	0
mlast:	defb	0
songp:	defw	0
; ptr, count, attenuation, start, floor, rate, rate count
chans:	defb	0,0,1,15,1,6,5,5		; melody
	defb	0,0,1,15,3,9,4,4		; bass
	defb	0,0,1,15,6,15,2,2		; chords
	defb	0,0,1,15,9,15,1,1		; bells (noise)
flakes:	defs	NFL*6,0
puffs:	defs	NPF*4,0
hgt:	defs	320,0
	defs	200,0
stack:

	include	"noeldata.inc"
pend:
