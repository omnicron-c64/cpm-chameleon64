; XMAS - a Christmas demo for the Chameleon CP/M core (core v0.5+).
; Snowy night scene in Kaypro '84 block graphics (OSD "Chars 80-FF" on),
; falling and settling snow, twinkling tree lights and stars, a sleigh,
; chimney smoke, title messages, a scroller and three carols on the
; SN76489.  Any key returns to CP/M.
; Scene, font, sprite and music data: util/xmasdata.inc (tools/mkxmas.py).
; SIM = 1 builds a RunCPM test version: VRAM goes to a RAM copy that is
; written to XMAS.VRM after SIMFR frames (tools/xmastest.sh).

SIM:	equ	0
SIMFR:	equ	600

VADL:	equ	80h			; VRAM address low / high, data (auto-increment)
VADH:	equ	81h
VDAT:	equ	82h
VCTL:	equ	85h			; bit 0 = cursor on
TICKP:	equ	0A2h			; 70 Hz frame counter
SNP:	equ	0E0h			; SN76489

NFL:	equ	44			; snowflakes
NSMK:	equ	5			; smoke puffs
MAXSTK:	equ	900			; snow pixels allowed to settle

	org	100h
	ld	sp,stack
	call	sndoff
	if	SIM
	else
	in	a,(VCTL)
	ld	(oldvc),a
	and	0Eh
	out	(VCTL),a		; hide the cursor
	endif
	ld	hl,scnbg		; background layer and attributes
	ld	de,bufbg
	ld	bc,2000
	ldir
	ld	hl,scnca
	ld	de,bufca
	ld	bc,2000
	ldir
	ld	hl,buffg		; snow and sprite layers empty
	ld	de,buffg+1
	ld	bc,3999
	ld	(hl),0
	ldir
	ld	hl,bufdm		; nothing dirty
	ld	de,bufdm+1
	ld	bc,1999
	ld	(hl),0
	ldir
	ld	hl,bufdl
	ld	(dlptr),hl
	ld	de,0			; draw the whole scene once
fd1:	push	de
	call	drawc
	pop	de
	inc	de
	ld	hl,1920
	or	a
	sbc	hl,de
	jr	nz,fd1
	ld	ix,flakes		; scatter the snowflakes
	ld	b,NFL
fl0:	call	rand160
	ld	(ix+0),a
	call	rand
	and	7Fh
	cp	96
	jr	c,fl0a
	sub	64
fl0a:	ld	(ix+1),a
	call	rand
	ld	(ix+2),a
	ld	de,3
	add	ix,de
	djnz	fl0
	call	msinit
	ld	hl,msgs			; first title
	call	tsetup
	call	gettick
	ld	(lastt),a

; ---- main loop: one frame every 2+ ticks, music on every tick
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
ml1:	call	mtick
	ld	hl,nel
	dec	(hl)
	jr	nz,ml1
	ld	hl,(fcnt)
	inc	hl
	ld	(fcnt),hl
	call	snow
	call	lights
	call	twink
	call	smoke
	ld	a,(fcnt)
	and	1
	call	z,sleigh
	call	title
	call	scroll
	call	flush
mlkey:
	if	SIM
	ld	hl,(fcnt)
	ld	de,SIMFR
	or	a
	sbc	hl,de
	jp	nc,simend
	jp	mloop
	else
	ld	c,6			; direct console input, no wait
	ld	e,0FFh
	call	5
	or	a
	jp	z,mloop
	call	sndoff
	ld	a,(oldvc)
	out	(VCTL),a
	ld	de,s_bye
	ld	c,9
	call	5
	jp	0
	endif

; ---- pixel layer primitives.  B = x (0-159), C = y (0-95), (layer) = layer base
; HL = cell index, (pmask) = bit mask of the pixel; keeps BC
pcell:	ld	a,c
	and	3
	add	a,a
	ld	e,a
	ld	a,b
	and	1
	or	e
	ld	e,a
	ld	d,0
	ld	hl,mtab
	add	hl,de
	ld	a,(hl)
	ld	(pmask),a
	ld	a,c
	and	0FCh
	rrca				; (y / 4) * 2
	ld	e,a
	ld	hl,rowtab
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	a,b
	srl	a
	ld	l,a
	ld	h,0
	add	hl,de
	ret

setpx:	ld	a,b
	cp	160
	ret	nc
	ld	a,c
	cp	96
	ret	nc
	call	pcell
	push	hl
	ld	de,(layer)
	add	hl,de
	ld	a,(pmask)
	or	(hl)
	cp	(hl)
	jr	z,px9
	ld	(hl),a
	pop	hl
	jp	mark
px9:	pop	hl
	ret

clrpx:	ld	a,b
	cp	160
	ret	nc
	ld	a,c
	cp	96
	ret	nc
	call	pcell
	push	hl
	ld	de,(layer)
	add	hl,de
	ld	a,(pmask)
	cpl
	and	(hl)
	cp	(hl)
	jr	z,px9
	ld	(hl),a
	pop	hl
	jp	mark

; NZ if the pixel is set in (layer); B, C must be in range
tstpx:	call	pcell
	ld	de,(layer)
	add	hl,de
	ld	a,(pmask)
	and	(hl)
	ret

; queue cell HL for redrawing (once per frame); keeps HL
mark:	push	hl
	ld	de,bufdm
	add	hl,de
	ld	a,(hl)
	or	a
	jr	nz,mk9
	ld	(hl),1
	pop	de			; DE = cell
	push	de
	ld	hl,(dlptr)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	(dlptr),hl
mk9:	pop	hl
	ret

; redraw all queued cells
flush:	ld	hl,bufdl
fs1:	push	hl
	ld	de,(dlptr)
	or	a
	sbc	hl,de
	pop	hl
	jr	z,fs9
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	push	hl
	call	drawc
	pop	hl
	jr	fs1
fs9:	ld	hl,bufdl
	ld	(dlptr),hl
	ret

; draw cell DE: value = background | snow | sprite; a set bottom-left pixel
; (bit 7) is shown as the inverse of the other seven, like the BIOS does
drawc:	ld	hl,bufdm
	add	hl,de
	ld	(hl),0
	ld	hl,bufbg
	add	hl,de
	ld	a,(hl)
	ld	hl,buffg
	add	hl,de
	or	(hl)
	ld	hl,bufsp
	add	hl,de
	or	(hl)
	ld	c,a
	ld	hl,bufca
	add	hl,de
	ld	a,(hl)
	and	0Eh			; dim / underline / blink, never reverse
	ld	b,a
	bit	7,c
	jr	z,dc1
	ld	a,c
	cpl
	ld	c,a
	inc	b			; reverse
dc1:	ld	a,c
	or	80h
	ld	c,a
; write character C with attribute B to cell DE
vput:
	if	SIM
	push	hl
	ld	hl,bufvm
	add	hl,de
	ld	(hl),c
	ld	a,h
	add	a,8
	ld	h,a
	ld	(hl),b
	pop	hl
	ret
	else
	ld	a,e
	out	(VADL),a
	ld	a,d
	out	(VADH),a
	ld	a,c
	out	(VDAT),a
	ld	a,e
	out	(VADL),a
	ld	a,d
	or	08h
	out	(VADH),a
	ld	a,b
	out	(VDAT),a
	ret
	endif

; ---- snow: each flake falls one pixel with a little sideways drift; it
; settles where it lands on ground or roof (cells flagged 80h), otherwise
; it passes behind the scenery
snow:	ld	ix,flakes
	ld	b,NFL
sn1:	push	bc
	ld	hl,buffg
	ld	(layer),hl
	ld	b,(ix+0)
	ld	c,(ix+1)
	call	clrpx
	ld	a,(ix+1)
	add	a,(ix+2)
	and	15
	ld	e,a
	ld	d,0
	ld	hl,drift
	add	hl,de
	ld	a,(hl)
	add	a,(ix+0)
	cp	160
	jr	c,sn2
	cp	200
	ld	a,159
	jr	nc,sn2
	xor	a
sn2:	ld	b,a			; B = new x
	ld	a,(ix+1)
	inc	a
	cp	96
	jr	nc,snre			; off the bottom
	ld	c,a			; C = new y
	ld	hl,bufbg
	ld	(layer),hl
	push	bc
	call	tstpx
	pop	bc
	jr	z,snmv			; free: move there
	ld	hl,(nstk)		; scenery below: settle?
	ld	de,MAXSTK
	or	a
	sbc	hl,de
	jr	nc,snmv
	push	bc
	ld	b,(ix+0)
	ld	c,(ix+1)
	call	pcell
	ld	de,bufca
	add	hl,de
	bit	7,(hl)
	jr	z,snpass
	call	tstpx
	jr	nz,snpass
	pop	de			; D = new x, E = new y
	push	de
	ld	c,e			; slide down-left or down-right if free
	ld	a,(ix+0)
	or	a
	jr	z,sb2
	dec	a
	ld	b,a
	push	bc
	call	tstpx
	pop	bc
	jr	z,sbgo
sb2:	ld	a,(ix+0)
	inc	a
	cp	160
	jr	nc,sb3
	ld	b,a
	push	bc
	call	tstpx
	pop	bc
	jr	z,sbgo
sb3:	ld	b,(ix+0)
	ld	c,(ix+1)
	call	setpx			; settle here (background layer)
	ld	hl,(nstk)
	inc	hl
	ld	(nstk),hl
	pop	bc
	jr	snre
sbgo:	pop	de			; slide: B, C = the free diagonal pixel
	jr	snmv
snpass:	pop	bc
snmv:	ld	(ix+0),b
	ld	(ix+1),c
	ld	hl,buffg
	ld	(layer),hl
	call	setpx
	jr	sn9
snre:	call	rand160
	ld	(ix+0),a
	ld	(ix+1),0
	call	rand
	ld	(ix+2),a
sn9:	ld	de,3
	add	ix,de
	pop	bc
	dec	b
	jp	nz,sn1
	ret

; ---- tree lights: toggle the dim attribute of each light cell
lights:	ld	a,(fcnt)
	and	3
	ret	nz
	ld	hl,(fcnt)
	srl	h
	rr	l
	srl	h
	rr	l
	ld	a,l
	ld	(lstep),a
	ld	hl,lighttab
	ld	b,(hl)
	inc	hl
lt1:	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	a,(hl)			; phase
	inc	hl
	push	hl
	push	bc
	ld	c,a
	ld	a,(lstep)
	add	a,c
	and	7
	cp	5
	ld	c,0			; lit: bright
	jr	c,lt2
	ld	c,8			; dark: dim
lt2:	ld	hl,bufca
	add	hl,de
	ld	a,(hl)
	and	8
	cp	c
	jr	z,lt3
	ld	a,(hl)
	xor	8
	ld	(hl),a
	ex	de,hl
	call	mark
lt3:	pop	bc
	pop	hl
	djnz	lt1
	ret

; ---- stars: one star at a time blinks off
twink:	ld	a,(fcnt)
	and	3
	cp	2
	ret	nz
	ld	hl,bufbg
	ld	(layer),hl
	ld	a,(toff)
	cp	0FFh
	jr	z,tw1
	call	starxy
	call	setpx
tw1:	call	rand
	and	31
	ld	(toff),a
	call	starxy
	jp	clrpx
starxy:	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,startab
	add	hl,de
	ld	b,(hl)
	inc	hl
	ld	c,(hl)
	ret

; ---- chimney smoke: puffs rise and drift right
smoke:	ld	a,(fcnt)
	and	3
	cp	1
	ret	nz
	ld	hl,buffg
	ld	(layer),hl
	ld	ix,puffs
	ld	b,NSMK
sm1:	push	bc
	ld	a,(ix+2)		; life
	or	a
	jr	z,sm4
	ld	b,(ix+0)
	ld	c,(ix+1)
	call	clrpx
	dec	(ix+2)
	jr	z,sm5
	dec	(ix+1)
	call	rand
	and	3
	jr	nz,sm2
	inc	(ix+0)
sm2:	ld	b,(ix+0)
	ld	c,(ix+1)
	call	setpx
	jr	sm5
sm4:	call	rand			; idle: start a new puff now and then
	and	7
	jr	nz,sm5
	ld	(ix+0),131
	ld	(ix+1),46
	ld	(ix+2),16
sm5:	ld	de,3
	add	ix,de
	pop	bc
	djnz	sm1
	ret

; ---- sleigh: flies right to left, then waits
sleigh:	ld	a,(sfly)
	or	a
	jr	nz,sl1
	ld	hl,(swait)
	dec	hl
	ld	(swait),hl
	ld	a,h
	or	l
	ret	nz
	ld	a,1
	ld	(sfly),a
	ld	hl,160
	ld	(spx),hl
	jr	sl3
sl1:	ld	a,1			; erase at the old place
	ld	(sprclr),a
	call	sprdrw
	ld	hl,(spx)
	dec	hl
	ld	(spx),hl
	ld	de,52			; gone past the left edge?
	add	hl,de
	bit	7,h
	jr	z,sl3
	xor	a
	ld	(sfly),a
	ld	hl,900			; about 25 s until the next flight
	ld	(swait),hl
	ret
sl3:	ld	a,(spx)			; height bob and leg frame
	rrca
	rrca
	and	7
	ld	e,a
	ld	d,0
	ld	hl,bob
	add	hl,de
	ld	a,(hl)
	ld	(spy),a
	ld	a,(spx)
	and	4
	ld	hl,spra
	jr	z,sl4
	ld	hl,sprb
sl4:	ld	(scur),hl
	xor	a
	ld	(sprclr),a
; draw / erase sprite (scur) at (spx),(spy)
sprdrw:	ld	hl,bufsp
	ld	(layer),hl
	ld	hl,(scur)
	ld	b,(hl)
	inc	hl
sd1:	push	bc
	ld	e,(hl)
	inc	hl
	ld	d,0
	ld	c,(hl)
	inc	hl
	push	hl
	ld	hl,(spx)
	add	hl,de
	ld	a,h
	or	a
	jr	nz,sd3
	ld	a,l
	cp	160
	jr	nc,sd3
	ld	b,a
	ld	a,(spy)
	add	a,c
	ld	c,a
	ld	a,(sprclr)
	or	a
	jr	nz,sd2
	call	setpx
	jr	sd3
sd2:	call	clrpx
sd3:	pop	hl
	pop	bc
	djnz	sd1
	ret

; ---- title messages: typed letter by letter, held, then cleared
title:	ld	hl,tdel
	dec	(hl)
	ret	nz
	ld	a,(tph)
	or	a
	jr	nz,ti2
	ld	hl,(tptr)
	ld	a,(hl)
	or	a
	jr	z,ti1
	inc	hl
	ld	(tptr),hl
	call	dchar
	ld	a,5
	ld	(tdel),a
	ret
ti1:	ld	a,1			; whole message shown: hold it
	ld	(tph),a
	ld	a,240
	ld	(tdel),a
	ret
ti2:	ld	hl,80			; clear the title cells (rows 1-2, left of the moon)
	call	tclr
	ld	hl,160
	call	tclr
	ld	hl,(tptr)		; next message
	inc	hl
	ld	a,(hl)
	cp	0FFh
	jr	nz,tsetup
	ld	hl,msgs
; HL = message (x position, text, 0)
tsetup:	ld	a,(hl)
	ld	(tx),a
	inc	hl
	ld	(tptr),hl
	xor	a
	ld	(tph),a
	ld	a,30
	ld	(tdel),a
	ret

; clear 69 background cells from HL (columns 0-68)
tclr:	ld	b,69
tc1:	push	hl
	push	bc
	ld	de,bufbg
	add	hl,de
	ld	a,(hl)
	or	a
	jr	z,tc2
	ld	(hl),0
	pop	bc
	pop	hl
	push	hl
	push	bc
	call	mark
tc2:	pop	bc
	pop	hl
	inc	hl
	djnz	tc1
	ret

; draw character A at (tx), y 4 in the background layer
dchar:	sub	32
	jr	c,dch9
	cp	64
	jr	nc,dch9
	ld	l,a
	ld	h,0
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl
	add	hl,hl
	or	a
	sbc	hl,de			; * 7
	ld	de,font
	add	hl,de
	ld	de,bufbg
	ld	(layer),de
	ld	c,4
dch1:	push	hl
	ld	e,(hl)
	ld	a,(tx)
	ld	b,a
	ld	d,5
dch2:	sla	e
	jr	nc,dch3
	push	bc
	push	de
	call	setpx
	pop	de
	pop	bc
dch3:	inc	b
	dec	d
	jr	nz,dch2
	pop	hl
	inc	hl
	inc	c
	ld	a,c
	cp	11
	jr	nz,dch1
dch9:	ld	a,(tx)
	add	a,6
	ld	(tx),a
	ret

; ---- scroller on text row 24 (ordinary characters)
scroll:	ld	hl,scd
	dec	(hl)
	ret	nz
	ld	(hl),3
	ld	hl,(scp)
	ld	de,1920
	ld	b,80
sc1:	ld	a,(hl)
	or	a
	jr	nz,sc2
	ld	hl,stext
	ld	a,(hl)
sc2:	inc	hl
	push	hl
	push	bc
	push	de
	ld	c,a
	ld	b,0
	call	vput
	pop	de
	pop	bc
	pop	hl
	inc	de
	djnz	sc1
	ld	hl,(scp)
	inc	hl
	ld	a,(hl)
	or	a
	jr	nz,sc3
	ld	hl,stext
sc3:	ld	(scp),hl
	ret

; ---- music: four channels (3 = noise), 3-byte events: period (0 rest,
; FFFFh end of song), ticks.  Channel block: ptr, count, attenuation,
; start, floor, rate, rate count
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
mt2b:	ld	(ix+2),255		; other channel ran out early: wait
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

msinit:	ld	hl,songs
	ld	(songp),hl
	jr	ldsong
nextsong: ld	hl,(songp)
	ld	de,8
	add	hl,de
	ld	a,(hl)
	inc	hl
	or	(hl)
	dec	hl
	jr	nz,ns1
	ld	hl,songs
ns1:	ld	(songp),hl
ldsong:	ld	hl,(songp)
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
sout:
	if	SIM
	else
	out	(SNP),a
	endif
	ret

; ---- helpers
gettick:
	if	SIM
	ld	a,(simt)
	inc	a
	ld	(simt),a
	else
	in	a,(TICKP)
	endif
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
rand160: call	rand
	cp	160
	ret	c
	sub	160
	ret

	if	SIM
simend:	ld	de,vfcb
	ld	c,19
	call	5
	ld	de,vfcb
	ld	c,22
	call	5
	ld	hl,bufvm
	ld	b,32
se1:	push	bc
	push	hl
	ex	de,hl
	ld	c,26
	call	5
	ld	de,vfcb
	ld	c,21
	call	5
	pop	hl
	ld	de,128
	add	hl,de
	pop	bc
	djnz	se1
	ld	de,vfcb
	ld	c,16
	call	5
	jp	0
vfcb:	defb	0,"XMAS    VRM"
	defs	24,0
simt:	defb	0
	endif

; ---- tables and variables
mtab:	defb	2,1,8,4,32,16,128,64
rowtab:	defw	0,80,160,240,320,400,480,560,640,720,800,880,960,1040,1120
	defw	1200,1280,1360,1440,1520,1600,1680,1760,1840,1920
drift:	defb	0,0,1,0,0,0,255,0,0,1,0,0,255,0,0,0
bob:	defb	24,24,25,26,26,26,25,24
s_bye:	defb	1Ah,"$"
seed:	defw	0ACE1h
layer:	defw	0
pmask:	defb	0
dlptr:	defw	0
fcnt:	defw	0
lastt:	defb	0
nel:	defb	0
nstk:	defw	0
lstep:	defb	0
toff:	defb	0FFh
oldvc:	defb	5
sfly:	defb	0
swait:	defw	120
spx:	defw	0
spy:	defb	0
scur:	defw	spra
sprclr:	defb	0
tptr:	defw	0
tx:	defb	0
tph:	defb	0
tdel:	defb	1
scd:	defb	1
scp:	defw	stext
mch:	defb	0
songp:	defw	0
; ptr, count, attenuation, start, floor, rate, rate count
chans:	defb	0,0,1,15,1,6,5,5		; melody
	defb	0,0,1,15,3,9,4,4		; bass
	defb	0,0,1,15,6,15,2,2		; chords
	defb	0,0,1,15,9,15,1,1		; sleigh bells (noise)
flakes:	defs	NFL*3,0
puffs:	defs	NSMK*3,0
	defs	200,0
stack:

	include	"xmasdata.inc"

pend:
bufbg:	equ	(pend+255)&0FF00h
buffg:	equ	bufbg+2000
bufsp:	equ	buffg+2000
bufca:	equ	bufsp+2000
bufdm:	equ	bufca+2000
bufdl:	equ	bufdm+2000
bufvm:	equ	bufdl+4000
