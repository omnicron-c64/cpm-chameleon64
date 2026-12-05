; GDCTEST - uPD7220 graphics controller test for the Chameleon CP/M core (core v0.6+)
; Replays the drawing scene of tools/gdcmodel.py (word fills, dots, lines in all
; octants, rectangles, circles, graphic characters, area fill, complement and erase,
; RDAT and CURD) through the GDC ports, checks every byte read back, then reads all
; four planes back with RDAT and compares their checksums with the reference model.
; Keys afterwards: G graphics on/off, T text on/off, O text background opaque,
;       P graphics over text, S scroll 8 lines, X scroll home, Q or Esc quit.

GSTAT:	equ	0D0h			; read: status
GPARM:	equ	0D0h			; write: parameter
GDATA:	equ	0D1h			; read: data (RDAT, CURD)
GCMD:	equ	0D1h			; write: command
GCOL:	equ	0D2h			; drawing colour (through the GDC FIFO)
GWEN:	equ	0D3h			; plane write enable (through the GDC FIFO)
GPIDX:	equ	0D4h			; palette index
GPDAT:	equ	0D5h			; palette data: 0000RRRR, then GGGGBBBB
GLCTL:	equ	0D6h			; layer control
GRPL:	equ	0D7h			; read plane (through the GDC FIFO)
TICK:	equ	0A2h			; 70 Hz frame counter

	org	100h
	ld	sp,stack
	in	a,(GSTAT)		; status bit 7 is always 0; older cores read FFh
	rla
	jr	nc,ok1
	ld	de,s_old
	jp	quit
ok1:	ld	a,07h			; graphics on, text on, text background transparent
	ld	(lctl),a
	out	(GLCTL),a
	call	palres
	ld	de,s_run
	call	print

	; ---- replay the stream
	in	a,(TICK)
	ld	(t0),a
	ld	hl,gstream
rp:	ld	a,(hl)
	or	a
	jr	z,rpend
	inc	hl
	ld	b,a			; op
	ld	c,(hl)			; value
	inc	hl
	cp	6
	jr	z,rpread
	xor	a
	ld	(prevr),a
rpw:	in	a,(GSTAT)		; wait while the FIFO is full
	and	2
	jr	nz,rpw
	ld	a,c
	dec	b
	jr	z,rpcmd
	dec	b
	jr	z,rppar
	dec	b
	jr	z,rpcol
	dec	b
	jr	z,rpwen
	out	(GRPL),a		; 5: read plane
	jr	rp
rpcmd:	out	(GCMD),a
	jr	rp
rppar:	out	(GPARM),a
	jr	rp
rpcol:	out	(GCOL),a
	jr	rp
rpwen:	out	(GWEN),a
	jr	rp
rpread:	ld	a,(prevr)		; first read after a command: wait until the FIFO
	or	a			; is empty, so the command has run (and dropped
	jr	nz,rr2			; any older unread bytes)
	inc	a
	ld	(prevr),a
rr1:	in	a,(GSTAT)
	and	4
	jr	z,rr1
rr2:	in	a,(GSTAT)		; wait for data
	rrca
	jr	nc,rr2
	in	a,(GDATA)
	cp	c
	jr	z,rp
	push	hl
	ld	hl,(nerr)
	inc	hl
	ld	(nerr),hl
	pop	hl
	jr	rp
rpend:	in	a,(GSTAT)		; wait until the FIFO is empty and nothing is drawing
	and	0Ch
	cp	4
	jr	nz,rpend
	in	a,(TICK)
	ld	hl,t0
	sub	(hl)
	ld	(tdraw),a

	; ---- report the replay
	ld	de,s_ops
	call	print
	ld	hl,(gnops)
	call	pdec
	ld	de,s_rd
	call	print
	ld	hl,(gnrd)
	call	pdec
	ld	de,s_err
	call	print
	ld	hl,(nerr)
	call	pdec
	ld	de,s_time
	call	print
	ld	a,(tdraw)
	ld	l,a
	ld	h,0
	call	pdec
	ld	de,s_time2
	call	print

	; ---- read back the four planes: CURS 0, FIGS dir 2 DC 15999, RDAT words
	xor	a
	ld	(plane),a
ck:	ld	de,s_plane
	call	print
	ld	a,(plane)
	add	a,'0'
	call	pchar
	ld	a,':'
	call	pchar
	ld	a,' '
	call	pchar
	ld	a,(plane)
	out	(GRPL),a
	ld	a,49h			; CURS 0
	out	(GCMD),a
	xor	a
	out	(GPARM),a
	out	(GPARM),a
	ld	a,4Ch			; FIGS: dir 2, DC = 15999 (3E7Fh)
	out	(GCMD),a
	ld	a,02h
	out	(GPARM),a
	ld	a,7Fh
	out	(GPARM),a
	ld	a,3Eh
	out	(GPARM),a
	ld	a,0A0h			; RDAT, words
	out	(GCMD),a
ckw:	in	a,(GSTAT)		; the commands have been taken
	and	4
	jr	z,ckw
	ld	hl,0			; s1 = sum of the bytes
	ld	de,0			; s2 = sum of the s1 values
	ld	c,125			; 125 x 256 = 32000 bytes
	ld	b,0
ckl:	in	a,(GSTAT)
	rrca
	jr	nc,ckl
	in	a,(GDATA)
	add	a,l
	ld	l,a
	jr	nc,ck1
	inc	h
ck1:	ex	de,hl
	add	hl,de
	ex	de,hl
	djnz	ckl
	dec	c
	jr	nz,ckl
	; print s1 s2 and compare with the model
	push	de
	push	hl
	call	phex16
	ld	a,' '
	call	pchar
	ex	de,hl
	call	phex16
	ld	a,(plane)		; IX = gsums + 4 * plane
	add	a,a
	add	a,a
	ld	e,a
	ld	d,0
	ld	ix,gsums
	add	ix,de
	pop	hl			; s1
	pop	de			; s2
	ld	a,l
	cp	(ix+0)
	jr	nz,ckbad
	ld	a,h
	cp	(ix+1)
	jr	nz,ckbad
	ld	a,e
	cp	(ix+2)
	jr	nz,ckbad
	ld	a,d
	cp	(ix+3)
	jr	nz,ckbad
	ld	de,s_ok
	call	print
	jr	cknext
ckbad:	ld	hl,nbad
	inc	(hl)
	ld	de,s_bad
	call	print
	ld	l,(ix+0)
	ld	h,(ix+1)
	call	phex16
	ld	a,' '
	call	pchar
	ld	l,(ix+2)
	ld	h,(ix+3)
	call	phex16
	ld	a,')'
	call	pchar
cknext:	ld	a,(plane)
	inc	a
	ld	(plane),a
	cp	4
	jp	nz,ck

	; ---- verdict
	ld	hl,(nerr)
	ld	a,h
	or	l
	ld	hl,nbad
	or	(hl)
	ld	de,s_pass
	jr	z,vd1
	ld	de,s_fail
vd1:	call	print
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
	cp	'X'
	jr	z,khome
	cp	'S'
	jr	nz,key
	ld	hl,(sad)		; 8 lines = 320 words further, within 16K words
	ld	de,320
	add	hl,de
	ld	a,h
	and	3Fh
	ld	h,a
	jr	ksad
khome:	ld	hl,0
ksad:	ld	(sad),hl
	call	setsad
	jr	key
tog:	ld	a,(lctl)
	xor	b
	ld	(lctl),a
	out	(GLCTL),a
	jr	key

done:	ld	hl,0
	call	setsad
	ld	a,06h			; graphics off, text as usual
	out	(GLCTL),a
	call	palres
	ld	de,s_bye
quit:	call	print
	rst	0

; ---- PRAM 0: SAD = HL (display start word)
setsad:	in	a,(GSTAT)
	and	2
	jr	nz,setsad
	ld	a,70h
	out	(GCMD),a
	ld	a,l
	out	(GPARM),a
	ld	a,h
	out	(GPARM),a
	ret

; ---- default palette
palres:	xor	a
	out	(GPIDX),a
	ld	hl,pal
	ld	b,32
pr1:	ld	a,(hl)
	out	(GPDAT),a
	inc	hl
	djnz	pr1
	ret

; ---- output
print:	ld	c,9
	jp	5

pchar:	push	bc			; A to the console, keeps BC DE HL
	push	de
	push	hl
	ld	e,a
	ld	c,2
	call	5
	pop	hl
	pop	de
	pop	bc
	ret

phex16:	ld	a,h
	call	phex8
	ld	a,l
phex8:	push	af
	rrca
	rrca
	rrca
	rrca
	call	phex4
	pop	af
phex4:	and	0Fh
	add	a,90h
	daa
	adc	a,40h
	daa
	jp	pchar

pdec:	ld	b,0			; HL in decimal, no leading zeros
	ld	de,-10000
	call	pd1
	ld	de,-1000
	call	pd1
	ld	de,-100
	call	pd1
	ld	de,-10
	call	pd1
	ld	a,l
	add	a,'0'
	jp	pchar
pd1:	ld	a,'0'-1
pd2:	inc	a
	add	hl,de
	jr	c,pd2
	sbc	hl,de			; carry is clear: adds the step back
	cp	'0'
	jr	nz,pd3
	bit	0,b
	ret	z
pd3:	ld	b,1
	jp	pchar

; default palette, 0000RRRR GGGGBBBB
pal:	defb	0,00h, 0Ah,00h, 0,0A0h, 0,0Ah, 0,0AAh, 0Ah,0A0h, 0Ah,0Ah, 0Ah,0AAh
	defb	5,55h, 0Fh,55h, 5,0F5h, 5,5Fh, 5,0FFh, 0Fh,0F5h, 0Fh,5Fh, 0Fh,0FFh

s_old:	defb	"GDCTEST needs core v0.6 or later (uPD7220 GDC at ports D0-D1).",0Dh,0Ah,"$"
s_run:	defb	1Ah,"GDCTEST - uPD7220 graphics controller test",0Dh,0Ah,0Dh,0Ah,"$"
s_ops:	defb	"  Operations replayed: $"
s_rd:	defb	", read back: $"
s_err:	defb	", wrong: $"
s_time:	defb	0Dh,0Ah,"  Drawing time: $"
s_time2: defb	"/70 s",0Dh,0Ah,0Dh,0Ah,"  Reading back the planes (about 3 s each) ...",0Dh,0Ah,"$"
s_plane: defb	"  Plane $"
s_ok:	defb	"  ok",0Dh,0Ah,"$"
s_bad:	defb	"  WRONG (model: $"
s_pass:	defb	0Dh,0Ah,0Dh,0Ah,"  RESULT: PASS",0Dh,0Ah,"$"
s_fail:	defb	0Dh,0Ah,0Dh,0Ah,"  RESULT: FAIL",0Dh,0Ah,"$"
s_help:	defb	0Dh,0Ah,"  G graphics  T text  O text background  P graphics over text",0Dh,0Ah
	defb	"  S scroll 8 lines  X scroll home  Q or Esc quit",0Dh,0Ah,"$"
s_bye:	defb	1Ah,"GDCTEST done.",0Dh,0Ah,"$"

t0:	defb	0
tdraw:	defb	0
prevr:	defb	0
nerr:	defw	0
nbad:	defb	0
plane:	defb	0
lctl:	defb	0
sad:	defw	0

	include	"gdcdata.inc"

	defs	64
stack:
