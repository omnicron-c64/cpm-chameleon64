; DDCHAM - GSX-80 screen driver for the Chameleon CP/M core (core v0.6+)
;
; 640 x 400 pixels, 16 colours from 4096, drawn by the uPD7220-compatible graphics
; controller at ports D0-D7 (docs/GDC7220.md). Built as a page relocatable file:
;     python3 tools/mkspr.py gsx/ddcham.asm DDCHAM.PRL --prl
; (gsx/ddcham.inc comes from tools/mkgsxinc.py; tools/gsxbuild.sh does both).
;
; GSX.SYS calls the first byte of the driver with DE -> five pointers (CONTRL, INTIN,
; PTSIN, INTOUT, PTSOUT). Points arrive in device units: x 0..639, y 0..399 with y = 0
; at the bottom. Internally the driver works in GDC coordinates: x, row r = 399 - y.
;
; SIM = 1 builds a test version for RunCPM: every GDC port write is logged as a byte
; pair to GDCLOG.BIN (tools/gsxsim.py renders it), status reads return "idle".

SIM:	equ	0

GSTAT:	equ	0D0h			; R status
GPARM:	equ	0D0h			; W parameter
GDATA:	equ	0D1h			; R read data
GCMD:	equ	0D1h			; W command
GCOL:	equ	0D2h			; drawing colour (FIFO)
GWEN:	equ	0D3h			; plane write enable (FIFO)
GPIDX:	equ	0D4h			; palette index
GPDAT:	equ	0D5h			; palette data
GLCTL:	equ	0D6h			; layer control
GRPL:	equ	0D7h			; read plane (FIFO)
MSTAT:	equ	0DCh			; R mouse: bit 7 seen, bits 2-0 buttons; latches DDh-DFh
MDX:	equ	0DDh			; R x movement bits 7-0
MDY:	equ	0DEh			; R y movement bits 7-0 (up)
MHI:	equ	0DFh			; R y bits 11-8, x bits 11-8

BDOS:	equ	5
XMAX:	equ	639
YMAX:	equ	399
NPMAX:	equ	80			; points in pbuf

LC_GFX:	equ	07h			; layers: graphics on, text on and transparent
LC_TXT:	equ	06h			; layers: text only

	org	ORIGIN
	jp	entry			; the entry point is the first byte

	defb	"DDCHAM 1.0 Chameleon 7220 640x400x16",0

; ===================================================================== entry
entry:	ld	(savesp),sp
	ld	sp,dstack
	push	ix
	push	iy
	ex	de,hl			; copy the parameter block
	ld	de,contrl
	ld	bc,10
	ldir
	ld	hl,(contrl)
	ld	c,(hl)
	inc	hl
	ld	b,(hl)			; BC = opcode
	inc	hl
	inc	hl
	inc	hl
	xor	a
	ld	(hl),a			; CONTRL(3) = 0 points out
	inc	hl
	ld	(hl),a
	inc	hl
	inc	hl
	inc	hl
	ld	(hl),a			; CONTRL(5) = 0 integers out
	inc	hl
	ld	(hl),a
	ld	a,b
	or	a
	jr	nz,exit
	ld	a,c
	cp	34
	jr	nc,exit
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,optab
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	hl,done
	push	hl
	ex	de,hl
	jp	(hl)
done:
	if	SIM
	call	simflush
	endif
exit:	pop	iy
	pop	ix
	ld	sp,(savesp)
	ret

optab:	defw	noop,opnwk,clswk,clrwk,noop,escape,pline,pmark	; 0-7
	defw	text,farea,cella,gdp,chhgt,chup,colrep,lntype	; 8-15
	defw	lnwid,lncol,mktype,mkhgt,mkcol,txfont,txcol,fistyl	; 16-23
	defw	fiindx,ficol,inqcol,inqcel,locat,valut,choice,string	; 24-31
	defw	wrmode,inmode					; 32-33
noop:	ret

; ===================================================================== helpers
; word A of CONTRL / INTIN -> HL
getctl:	ld	hl,(contrl)
	jr	getwx
getin:	ld	hl,(intin)
getwx:	ld	e,a
	ld	d,0
	add	hl,de
	add	hl,de
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ret

; INTOUT(A) = DE / PTSOUT word A = DE
outi:	ld	hl,(intout)
	jr	outwx
outp:	ld	hl,(ptsout)
outwx:	ld	c,a
	ld	b,0
	add	hl,bc
	add	hl,bc
	ld	(hl),e
	inc	hl
	ld	(hl),d
	ret

; CONTRL(3) = B points out, CONTRL(5) = DE integers out
setret:	ld	hl,(contrl)
	ld	a,4
	call	addha
	ld	(hl),b
	inc	hl
	ld	(hl),0
	inc	hl
	inc	hl
	inc	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	ret
ret01:	ld	de,1			; one integer out
	ld	b,0
	jr	setret

addha:	add	a,l
	ld	l,a
	ret	nc
	inc	h
	ret

; point A of PTSIN -> BC = x, DE = row (399 - y)
getpt:	ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	ld	de,(ptsin)
	add	hl,de
	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	inc	hl
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	hl,YMAX
	or	a
	sbc	hl,de
	ex	de,hl
	ret

; number of input points -> A (at most NPMAX)
nptsin:	ld	a,1
	call	getctl
	ld	a,h
	or	a
	ld	a,NPMAX
	ret	nz
	ld	a,l
	cp	NPMAX
	ret	c
	ld	a,NPMAX
	ret

; PTSIN -> pbuf in GDC coordinates, npts = count
loadpts: call	nptsin
	ld	(npts),a
	or	a
	ret	z
	ld	b,a
	ld	c,0
	ld	hl,pbuf
lp1:	push	bc
	push	hl
	ld	a,c
	call	getpt
	pop	hl
	ld	(hl),c
	inc	hl
	ld	(hl),b
	inc	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	pop	bc
	inc	c
	djnz	lp1
	ret

; colour index HL -> A (0..15, invalid -> 1)
vcol:	ld	a,h
	or	a
	jr	nz,vc1
	ld	a,l
	cp	16
	ret	c
vc1:	ld	a,1
	ret

; HL in 1..B -> A, else A = C
vrange:	ld	a,h
	or	a
	jr	nz,vr1
	ld	a,l
	or	a
	jr	z,vr1
	cp	b
	jr	z,vr2
	ret	c
vr1:	ld	a,c
vr2:	ret

; signed compare: carry if HL < DE (A destroyed)
cmps:	ld	a,h
	xor	d
	jp	p,cms1
	ld	a,h
	rla
	ret
cms1:	push	hl
	or	a
	sbc	hl,de
	pop	hl
	ret

absh:	bit	7,h
	ret	z
negh:	xor	a
	sub	l
	ld	l,a
	sbc	a,a
	sub	h
	ld	h,a
	ret

; DE:HL = HL * DE, unsigned (BC destroyed)
mulu:	ld	b,h
	ld	c,l
	ld	hl,0
	ld	a,16
mu1:	add	hl,hl
	rl	e
	rl	d
	jr	nc,mu2
	add	hl,bc
	jr	nc,mu2
	inc	de
mu2:	dec	a
	jr	nz,mu1
	ret

; DE = HL:DE / BC, HL = remainder (unsigned, HL < BC)
d3216:	ld	a,16
d32a:	ex	de,hl
	add	hl,hl
	ex	de,hl
	adc	hl,hl
	jr	c,d32b
	sbc	hl,bc
	jr	nc,d32c
	add	hl,bc
	dec	a
	jr	nz,d32a
	ret
d32b:	or	a
	sbc	hl,bc
d32c:	inc	e
	dec	a
	jr	nz,d32a
	ret

; DE = HL / BC, HL = remainder (unsigned)
udiv:	ex	de,hl
	ld	hl,0
	jr	d3216

; HL = HL * DE / BC, signed, truncated (the result must fit in 16 bits)
muldiv:	ld	a,h
	xor	d
	xor	b
	push	af
	call	absh
	ex	de,hl
	call	absh
	ex	de,hl
	push	hl
	ld	h,b
	ld	l,c
	call	absh
	ld	b,h
	ld	c,l
	pop	hl
	push	bc
	call	mulu
	pop	bc
	ex	de,hl
	call	d3216
	ex	de,hl
	pop	af
	ret	p
	jr	negh

; DE = (HL * DE) >> 15, signed, rounded (sine scaling)
mulsin:	ld	a,h
	xor	d
	push	af
	call	absh
	ex	de,hl
	call	absh
	call	mulu
	ld	bc,4000h
	add	hl,bc
	jr	nc,ms1
	inc	de
ms1:	rl	h
	rl	e
	rl	d
	ex	de,hl
	pop	af
	call	m,negh
	ex	de,hl
	ret

; ===================================================================== GDC ports
	if	SIM
gcmd:	push	bc
	ld	b,1
	jr	glog
gpar:	push	bc
	ld	b,2
	jr	glog
gcolr:	push	bc
	ld	b,3
	jr	glog
gwen:	push	bc
	ld	b,4
	jr	glog
grpl:	push	bc
	ld	b,5
	jr	glog
glctl:	push	bc
	ld	b,6
	jr	glog
gpidx:	push	bc
	ld	b,7
	jr	glog
gpdat:	push	bc
	ld	b,8
	jr	glog
gmark:	push	bc
	ld	b,9
glog:	push	hl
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
gstat:	ld	a,05h			; FIFO empty, data ready
	ret
gdata:	xor	a
	ret
; write the log record, start a new one
simwr:	ld	a,(simopn)
	or	a
	jr	nz,sm1
	inc	a
	ld	(simopn),a
	ld	de,simfcb
	ld	c,19
	call	BDOS
	ld	de,simfcb
	ld	c,22
	call	BDOS
sm1:	ld	de,simbuf
	ld	c,26
	call	BDOS
	ld	de,simfcb
	ld	c,21
	call	BDOS
	ld	de,80h
	ld	c,26
	call	BDOS
	ld	hl,simbuf
	ld	(simptr),hl
	ld	b,128
sm2:	ld	(hl),0
	inc	hl
	djnz	sm2
	ret
simflush: ld	hl,(simptr)
	ld	de,simbuf
	or	a
	sbc	hl,de
	ret	z
	jr	simwr
simfcb:	defb	0,'GDCLOG  BIN',0,0,0,0
	defs	20
simopn:	defb	0
simptr:	defw	simbuf
simbuf:	defs	128
	else
gfifo:	push	af
gf1:	in	a,(GSTAT)
	and	2
	jr	nz,gf1
	pop	af
	ret
gcmd:	call	gfifo
	out	(GCMD),a
	ret
gpar:	call	gfifo
	out	(GPARM),a
	ret
gcolr:	call	gfifo
	out	(GCOL),a
	ret
gwen:	call	gfifo
	out	(GWEN),a
	ret
grpl:	call	gfifo
	out	(GRPL),a
	ret
glctl:	out	(GLCTL),a
	ret
gpidx:	out	(GPIDX),a
	ret
gpdat:	out	(GPDAT),a
	ret
gmark:	ret
gstat:	in	a,(GSTAT)
	ret
gdata:	in	a,(GDATA)
	ret
	endif

; parameter word HL (14 bits)
gpw14:	ld	a,l
	call	gpar
	ld	a,h
	and	3Fh
	jp	gpar

; CURS to x = BC, row = DE (EAD and dot)
gcurs:	ld	a,49h
	call	gcmd
	ld	h,d
	ld	l,e
	add	hl,hl
	add	hl,hl
	add	hl,de
	add	hl,hl
	add	hl,hl
	add	hl,hl			; row * 40
	push	bc
	srl	b
	rr	c
	srl	b
	rr	c
	srl	b
	rr	c
	srl	b
	rr	c
	add	hl,bc
	pop	bc
	ld	a,l
	call	gpar
	ld	a,h
	call	gpar
	ld	a,c
	and	0Fh
	rlca
	rlca
	rlca
	rlca
	jp	gpar

; GCHR zoom A (sent only when it changes)
gzoom:	ld	hl,curzm
	cp	(hl)
	ret	z
	ld	(hl),a
	push	af
	ld	a,46h
	call	gcmd
	pop	af
	jp	gpar

; ===================================================================== passes
; Run the drawing routine (passfn) for the writing mode, colour pcol; psolid = 1 when
; the pattern has no 0 bits (transparent mode then needs only one pass).
dopass:	ld	a,(wmode)
	cp	3
	jr	z,dp_x
	cp	4
	jr	z,dp_e
	cp	2
	jr	nz,dp_r
	ld	a,(psolid)
	or	a
	jr	nz,dp_r
	ld	a,15			; transparent: clear the pattern pixels, then set
	ld	b,2
	call	dprun
	ld	a,(pcol)
	ld	b,3
	jr	dprun
dp_r:	ld	a,(pcol)		; replace
	ld	b,0
	jr	dprun
dp_x:	ld	a,(pcol)		; XOR
	ld	b,1
	jr	dprun
dp_e:	ld	a,15			; erase
	ld	b,2
dprun:	call	gcolr
	ld	a,b
	or	20h			; WDAT command without data: sets the logic op
	call	gcmd
	ld	hl,(passfn)
	jp	(hl)

; ===================================================================== lines
; clip (lx1,lr1)-(lx2,lr2) to the screen; carry = nothing left. p2clip = 1 if the
; second point moved.
clipln:	xor	a
	ld	(p2clip),a
	ld	a,8
	ld	(clipn),a
cl1:	ld	hl,clipn
	dec	(hl)
	scf
	ret	z
	ld	hl,(lx1)
	ld	de,(lr1)
	call	outcode
	ld	(oc1),a
	ld	hl,(lx2)
	ld	de,(lr2)
	call	outcode
	ld	(oc2),a
	ld	b,a
	ld	a,(oc1)
	or	b
	ret	z			; both inside (carry clear)
	ld	a,(oc1)
	and	b
	scf
	ret	nz			; both outside on one side
	ld	a,(oc1)
	ld	hl,lx1
	or	a
	jr	nz,cl2
	ld	a,1
	ld	(p2clip),a
	ld	a,(oc2)
	ld	hl,lx2
cl2:	ld	(clipp),hl		; the point to move
	rra
	jr	c,cl_l
	rra
	jr	c,cl_r
	rra
	jr	c,cl_t
	ld	hl,YMAX			; below: row = 399
	jr	cl_tb
cl_t:	ld	hl,0
cl_tb:	ld	(clipv),hl		; x = x1 + (x2-x1)*(v-r1)/(r2-r1)
	ld	de,(lr1)
	or	a
	sbc	hl,de
	ex	de,hl
	ld	hl,(lr2)
	ld	bc,(lr1)
	or	a
	sbc	hl,bc
	ld	b,h
	ld	c,l
	ld	hl,(lx2)
	push	de
	ld	de,(lx1)
	or	a
	sbc	hl,de
	pop	de
	call	muldiv
	ld	de,(lx1)
	add	hl,de
	ex	de,hl			; DE = x
	ld	hl,(clipp)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	inc	hl
	inc	hl			; -> lr of the same point (lx1,lx2,lr1,lr2 layout)
	jr	cl_sv
cl_l:	ld	hl,0
	jr	cl_lr
cl_r:	ld	hl,XMAX
cl_lr:	ld	(clipv),hl		; r = r1 + (r2-r1)*(v-x1)/(x2-x1)
	ld	de,(lx1)
	or	a
	sbc	hl,de
	ex	de,hl
	ld	hl,(lx2)
	ld	bc,(lx1)
	or	a
	sbc	hl,bc
	ld	b,h
	ld	c,l
	ld	hl,(lr2)
	push	de
	ld	de,(lr1)
	or	a
	sbc	hl,de
	pop	de
	call	muldiv
	ld	de,(lr1)
	add	hl,de			; HL = r
	ex	de,hl
	ld	hl,(clipp)
	push	hl
	inc	hl
	inc	hl
	inc	hl
	inc	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	pop	hl
	ld	de,(clipv)		; x = v
	ld	(hl),e
	inc	hl
	ld	(hl),d
	jp	cl1
cl_sv:	ld	de,(clipv)		; row = v
	ld	(hl),e
	inc	hl
	ld	(hl),d
	jp	cl1

; outcode of x = HL, row = DE -> A
outcode: ld	c,0
	bit	7,h
	jr	z,oc_a
	set	0,c
oc_a:	push	de
	ld	de,XMAX+1
	call	cmps
	pop	de
	jr	c,oc_b
	set	1,c
oc_b:	bit	7,d
	jr	z,oc_c
	set	2,c
oc_c:	ex	de,hl
	ld	de,YMAX+1
	call	cmps
	jr	c,oc_d
	set	3,c
oc_d:	ld	a,c
	ret

; clip and draw the line (lx1,lr1)-(lx2,lr2); lskip = leave out the last pixel
clipdraw: call	clipln
	ret	c
	ld	a,(p2clip)
	or	a
	jr	z,dline
	xor	a
	ld	(lskip),a
; draw a line inside the screen with the GDC (pattern and logic op already set)
dline:	ld	hl,(lx2)
	ld	de,(lx1)
	or	a
	sbc	hl,de
	ld	b,0
	bit	7,h
	jr	z,dl1
	ld	b,4			; dx < 0
	call	negh
dl1:	ld	(ldx),hl		; |dx|
	ld	hl,(lr2)
	ld	de,(lr1)
	or	a
	sbc	hl,de
	bit	7,h
	jr	z,dl2
	set	1,b			; dy < 0
	call	negh
dl2:	ld	(ldy),hl		; |dy|
	ex	de,hl
	ld	hl,(ldx)
	call	cmps			; |dx| < |dy| ?
	jr	c,dl3
	inc	b			; x major
	ld	(dmaj),hl
	ld	(dmin),de
	jr	dl4
dl3:	ld	(dmaj),de
	ld	(dmin),hl
dl4:	ld	hl,octtab
	ld	a,b
	call	addha
	ld	a,(hl)
	ld	(loct),a
	ld	hl,(dmaj)		; DC = dmaj (- 1 without the last pixel)
	ld	a,(lskip)
	or	a
	jr	z,dl5
	ld	a,h
	or	l
	ret	z			; a point that is left out
	dec	hl
dl5:	ld	(ldc),hl
	ld	bc,(lx1)
	ld	de,(lr1)
	call	gcurs
	ld	a,4Ch			; FIGS line
	call	gcmd
	ld	a,(loct)
	or	08h
	call	gpar
	ld	hl,(ldc)
	call	gpw14
	ld	hl,(dmin)		; D = 2 dmin - dmaj
	add	hl,hl
	ld	de,(dmaj)
	or	a
	sbc	hl,de
	call	gpw14
	ld	hl,(dmin)		; D2 = 2 (dmin - dmaj)
	ld	de,(dmaj)
	or	a
	sbc	hl,de
	add	hl,hl
	call	gpw14
	ld	hl,(dmin)		; D1 = 2 dmin
	add	hl,hl
	call	gpw14
	ld	a,6Ch			; FIGD
	jp	gcmd

; octant by (dx<0)*4 + (dy<0)*2 + x major
octtab:	defb	0,1,3,2,7,6,4,5

; line pattern RA 8-9 = lpat
setlpat: ld	a,78h
	call	gcmd
	ld	hl,(lpat)
	ld	a,l
	call	gpar
	ld	a,h
	jp	gpar

; ===================================================================== polyline
pline:	call	loadpts
	ld	a,(npts)
	cp	2
	ret	c
	ld	a,(ltype)
	dec	a
	add	a,a
	ld	hl,lstyles
	call	addha
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	(lpat),hl
	ld	a,(lcolor)
plgo:	ld	(pcol),a
	ld	hl,(lpat)		; solid if the pattern is FFFF
	ld	a,h
	and	l
	inc	a
	jr	z,pl0
	xor	a
	jr	pl00
pl0:	inc	a
pl00:	ld	(psolid),a
	xor	a
	ld	(closed),a
	ld	hl,plpass
	ld	(passfn),hl
	jp	dopass

; segments of pbuf (npts points); XOR mode leaves out the shared vertices
plpass:	call	setlpat
	ld	a,(npts)
	dec	a
	ret	z
	ld	b,a
	ld	iy,pbuf
pp1:	push	bc
	ld	l,(iy+0)
	ld	h,(iy+1)
	ld	(lx1),hl
	ld	l,(iy+2)
	ld	h,(iy+3)
	ld	(lr1),hl
	ld	l,(iy+4)
	ld	h,(iy+5)
	ld	(lx2),hl
	ld	l,(iy+6)
	ld	h,(iy+7)
	ld	(lr2),hl
	ld	c,0
	ld	a,(wmode)
	cp	3
	jr	nz,pp2
	ld	a,(closed)		; closed outline: every segment without its end
	ld	c,a
	or	a
	jr	nz,pp2
	ld	a,b			; open: all but the last segment
	dec	a
	jr	z,pp2
	ld	c,1
pp2:	ld	a,c
	ld	(lskip),a
	push	iy
	call	clipdraw
	pop	iy
	ld	de,4
	add	iy,de
	pop	bc
	djnz	pp1
	ret

; GEM line styles, bit 0 first
lstyles: defw	0FFFFh,00FFFh,00303h,018FFh,000FFh,0198Fh

; ===================================================================== markers
pmark:	call	loadpts
	ld	a,(npts)
	or	a
	ret	z
	ld	hl,0FFFFh
	ld	(lpat),hl
	ld	a,1
	ld	(psolid),a
	ld	a,(mcolor)
	ld	(pcol),a
	ld	hl,mkpass
	ld	(passfn),hl
	jp	dopass

mkpass:	call	setlpat
	xor	a
	ld	(lskip),a
	ld	a,(npts)
	ld	b,a
	ld	iy,pbuf
mp1:	push	bc
	push	iy
	ld	a,(mtype)		; segment list of the marker type
	dec	a
	add	a,a
	ld	hl,mktab
	call	addha
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	b,(hl)			; number of segments
	inc	hl
mp2:	push	bc
	ld	a,(hl)
	inc	hl
	ld	de,lx1
	call	mkx
	ld	a,(hl)
	inc	hl
	ld	de,lr1
	call	mky
	ld	a,(hl)
	inc	hl
	ld	de,lx2
	call	mkx
	ld	a,(hl)
	inc	hl
	ld	de,lr2
	call	mky
	push	hl
	call	clipdraw
	pop	hl
	pop	bc
	djnz	mp2
	pop	iy
	ld	de,4
	add	iy,de
	pop	bc
	djnz	mp1
	ret
; (DE) = marker x + A * size / (DE) = marker row - A * size
mkx:	push	hl
	ld	l,(iy+0)
	ld	h,(iy+1)
	jr	mk1
mky:	push	hl
	neg
	ld	l,(iy+2)
	ld	h,(iy+3)
mk1:	push	de
	ld	e,a			; sign-extend A into DE, add it msize times
	add	a,a
	sbc	a,a
	ld	d,a
	ld	a,(msize)
	ld	b,a
mk2:	add	hl,de
	djnz	mk2
	pop	de
	ex	de,hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	pop	hl
	ret

mktab:	defw	mk_dot,mk_plus,mk_star,mk_sq,mk_x,mk_dia
mk_dot:	defb	1, 0,0,0,0
mk_plus: defb	2, -4,0,4,0, 0,-4,0,4
mk_star: defb	4, -4,0,4,0, 0,-4,0,4, -3,-3,3,3, -3,3,3,-3
mk_sq:	defb	4, -4,-4,4,-4, 4,-4,4,4, 4,4,-4,4, -4,4,-4,-4
mk_x:	defb	2, -4,-4,4,4, -4,4,4,-4
mk_dia:	defb	4, 0,-4,4,0, 4,0,0,4, 0,4,-4,0, -4,0,0,-4

; ===================================================================== text
text:	ld	a,3			; number of characters
	call	getctl
	ld	a,h
	or	a
	ret	nz
	ld	a,l
	or	a
	ret	z
	ld	(tcount),a
	xor	a
	call	getpt
	ld	(tx0),bc
	ld	(tr0),de
	xor	a
	ld	(psolid),a
	ld	a,(tcolor)
	ld	(pcol),a
	ld	hl,txpass
	ld	(passfn),hl
	jp	dopass

txpass:	ld	a,(tzoom)
	call	gzoom
	ld	hl,(tx0)
	ld	(tx),hl
	ld	hl,(tr0)
	ld	(tr),hl
	ld	hl,(intin)
	ld	(tptr),hl
	ld	a,(tcount)
	ld	b,a
tp1:	push	bc
	ld	hl,(tptr)
	ld	a,(hl)
	inc	hl
	inc	hl
	ld	(tptr),hl
	cp	20h
	jr	c,tp2
	cp	7Fh
	jr	c,tp3
tp2:	ld	a,20h
tp3:	sub	20h			; glyph address = font + 16 * (ch - 20h)
	ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	ld	de,font
	add	hl,de
	ld	(tglyph),hl
	call	tcell			; whole cell on the screen?
	jr	c,tp4
	ld	hl,(tx)			; lower half at the cursor
	ld	(tcx),hl
	ld	hl,(tr)
	ld	(tcr),hl
	ld	hl,(tglyph)
	ld	de,8
	add	hl,de
	call	thalf
	ld	hl,(tx)			; upper half 8 * zoom further up
	ld	a,(tux)
	ld	de,(thalfh)
	call	addv
	ld	(tcx),hl
	ld	hl,(tr)
	ld	a,(tuy)
	call	addv
	ld	(tcr),hl
	ld	hl,(tglyph)
	call	thalf
tp4:	ld	hl,(tx)			; advance along the base line
	ld	a,(tbx)
	ld	de,(tcw)
	call	addv
	ld	(tx),hl
	ld	hl,(tr)
	ld	a,(tby)
	call	addv
	ld	(tr),hl
	pop	bc
	djnz	tp1
	ret

; HL += A * DE, A = -1, 0, 1
addv:	or	a
	ret	z
	jp	m,av1
	add	hl,de
	ret
av1:	or	a
	sbc	hl,de
	ret

; draw 8 glyph rows at HL (top row first) with GCHRD at (tcx, tcr)
thalf:	push	hl
	ld	a,78h			; RA8..RA15 = rows, RA15 (drawn first) at the bottom
	call	gcmd
	pop	hl
	ld	b,8
th1:	ld	a,(hl)
	call	gpar
	inc	hl
	djnz	th1
	ld	bc,(tcx)
	ld	de,(tcr)
	call	gcurs
	ld	a,4Ch
	call	gcmd
	ld	a,(tdir)
	or	10h			; GC
	call	gpar
	ld	a,7			; DC = 7 rows
	call	gpar
	xor	a
	call	gpar
	ld	a,8			; D = 8 dots
	call	gpar
	xor	a
	call	gpar
	ld	a,68h			; GCHRD
	jp	gcmd

; carry if the character cell at (tx, tr) is not entirely on the screen
tcell:	ld	hl,(tx)
	ld	de,(tr)
	call	outcode
	or	a
	scf
	ret	nz
	ld	hl,(tcw)		; far corner: + base * (cw - 1) + up * (ch - 1)
	dec	hl
	ex	de,hl
	ld	hl,(tx)
	ld	a,(tbx)
	call	addv
	push	hl
	ld	hl,(tr)
	ld	a,(tby)
	call	addv
	push	hl
	ld	hl,(tch)
	dec	hl
	ex	de,hl
	pop	bc			; row so far
	pop	hl			; x so far
	ld	a,(tux)
	call	addv
	push	hl
	ld	h,b
	ld	l,c
	ld	a,(tuy)
	call	addv
	ex	de,hl
	pop	hl
	call	outcode
	or	a
	scf
	ret	nz
	or	a
	ret

; set the text geometry from tzoom and trot
tgeom:	ld	a,(tzoom)
	inc	a
	ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	add	hl,hl
	ld	(tcw),hl		; 8 * (z + 1)
	ld	(thalfh),hl
	add	hl,hl
	ld	(tch),hl		; 16 * (z + 1)
	ld	a,(trot)		; 5 bytes per rotation
	ld	b,a
	add	a,a
	add	a,a
	add	a,b
	ld	hl,rottab
	call	addha
	ld	de,tbx
	ld	bc,5
	ldir
	ret

; base direction (x, row), up direction (x, row), GCHRD direction for 0, 90, 180, 270
rottab:	defb	1,0,0,-1,2
	defb	0,-1,-1,0,4
	defb	-1,0,0,1,6
	defb	0,1,1,0,0

; 12: character height
chhgt:	ld	hl,(ptsin)		; PTSIN(1).y = height in pixels
	inc	hl
	inc	hl
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	b,4			; / 16
ch1:	srl	h
	rr	l
	djnz	ch1
	ld	a,h
	or	a
	jr	nz,ch2
	ld	a,l
	or	a
	jr	z,ch3
	dec	a
	cp	8
	jr	c,ch4
ch2:	ld	a,7
	jr	ch4
ch3:	xor	a
ch4:	ld	(tzoom),a
	call	tgeom
	ld	de,(tcw)		; character and cell size
	xor	a
	call	outp
	ld	de,(tch)
	ld	a,1
	call	outp
	ld	de,(tcw)
	ld	a,2
	call	outp
	ld	de,(tch)
	ld	a,3
	call	outp
	ld	b,2
	ld	de,0
	jp	setret

; 13: character up vector (rotation in 90 degree steps)
chup:	xor	a
	call	getin
	call	absh
	ld	de,450
	add	hl,de
	ld	bc,900
	call	udiv
	ld	a,e
	and	3
	ld	(trot),a
	call	tgeom
	ld	a,(trot)
	ld	l,a
	ld	h,0
	ld	de,900
	call	mulu
	ex	de,hl
	xor	a
	call	outi
	jp	ret01

; ===================================================================== attributes
; intin(1) -> (HL): B = highest value (C = default), B = 0: colour index
attr:	push	hl
	push	bc
	xor	a
	call	getin
	pop	bc
	ld	a,b
	or	a
	jr	nz,at1
	call	vcol
	jr	at2
at1:	call	vrange
at2:	pop	hl
	ld	(hl),a
	ld	e,a
	ld	d,0
	xor	a
	call	outi
	jp	ret01

lntype:	ld	hl,ltype
	ld	bc,0601h
	jr	attr
lncol:	ld	hl,lcolor
	ld	b,0
	jr	attr
mktype:	ld	hl,mtype
	ld	bc,0603h
	jr	attr
mkcol:	ld	hl,mcolor
	ld	b,0
	jr	attr
txfont:	ld	hl,tfont
	ld	bc,0101h
	jr	attr
txcol:	ld	hl,tcolor
	ld	b,0
	jr	attr
fiindx:	ld	hl,fstyle
	ld	bc,0601h
	jr	attr
ficol:	ld	hl,fcolor
	ld	b,0
	jr	attr
wrmode:	ld	hl,wmode
	ld	bc,0401h
	jr	attr

fistyl:	xor	a
	call	getin
	ld	a,h
	or	a
	jr	nz,fs1
	ld	a,l
	cp	4
	jr	c,fs2
fs1:	xor	a
fs2:	ld	(finter),a
	ld	e,a
	ld	d,0
	xor	a
	call	outi
	jp	ret01

; 16: line width (1 pixel only)
lnwid:	ld	de,1
	xor	a
	call	outp
	ld	de,0
	ld	a,1
	call	outp
	ld	b,1
	jp	setret

; 19: marker height: 8 * n pixels, n = 1..8
mkhgt:	ld	hl,(ptsin)
	inc	hl
	inc	hl
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	b,3
mh1:	srl	h
	rr	l
	djnz	mh1
	ld	a,h
	or	a
	jr	nz,mh2
	ld	a,l
	or	a
	jr	nz,mh3
	inc	a
mh3:	cp	9
	jr	c,mh4
mh2:	ld	a,8
mh4:	ld	(msize),a
	add	a,a
	add	a,a
	add	a,a
	ld	e,a
	ld	d,0
	push	de
	xor	a
	call	outp
	pop	de
	ld	a,1
	call	outp
	ld	b,1
	ld	de,0
	jp	setret

; ===================================================================== workstation
opnwk:	ld	a,1
	call	getin
	ld	bc,0601h
	call	vrange
	ld	(ltype),a
	ld	a,2
	call	getin
	call	vcol
	ld	(lcolor),a
	ld	a,3
	call	getin
	ld	bc,0603h
	call	vrange
	ld	(mtype),a
	ld	a,4
	call	getin
	call	vcol
	ld	(mcolor),a
	ld	a,6
	call	getin
	call	vcol
	ld	(tcolor),a
	ld	a,7
	call	getin
	ld	a,h
	or	a
	jr	nz,ow1
	ld	a,l
	cp	4
	jr	c,ow2
ow1:	xor	a
ow2:	ld	(finter),a
	ld	a,8
	call	getin
	ld	bc,0601h
	call	vrange
	ld	(fstyle),a
	ld	a,9
	call	getin
	call	vcol
	ld	(fcolor),a
	ld	a,1
	ld	(wmode),a
	ld	(msize),a
	ld	(tfont),a
	ld	hl,imodes
	ld	(hl),a
	inc	hl
	ld	(hl),a
	inc	hl
	ld	(hl),a
	inc	hl
	ld	(hl),a
	xor	a
	ld	(tzoom),a
	ld	(trot),a
	ld	(gcvis),a
	call	tgeom
	ld	a,1
	call	gmark
	ld	hl,ginitt		; GDC set-up (as GDCTEST)
	call	gtab
	xor	a
	ld	(curzm),a
	ld	a,15
	call	gwen
	call	palinit
	call	gclear
	ld	a,LC_GFX
	call	glctl
	ld	e,1Ah			; clear the text layer
	call	conout
	ld	hl,owout
	ld	de,(intout)
	ld	bc,90
	ldir
	ld	hl,owpts
	ld	de,(ptsout)
	ld	bc,24
	ldir
	ld	b,6
	ld	de,45
	jp	setret

; (1 command | 2 parameter, byte) pairs, 0 ends
ginitt:	defb	1,0Eh, 2,02h, 2,26h, 2,0, 2,0, 2,0, 2,0, 2,90h, 2,01h	; SYNC, AW 40
	defb	1,47h, 2,28h			; PITCH 40
	defb	1,4Ah, 2,0FFh, 2,0FFh		; MASK
	defb	1,6Bh				; START
	defb	1,70h, 2,0, 2,0, 2,0, 2,0	; SAD 0
	defb	1,46h, 2,0			; zoom 0
	defb	0

owout:	defw	XMAX,YMAX,0,375,480,8,6,1,6,8,1,6,6,16,4
	defw	1,2,3,4,-1,-1,-1,-1,-1,-1		; bar, arc, pie, circle
	defw	3,0,3,3,-1,-1,-1,-1,-1,-1		; their attributes: fill, line
	defw	1,1,1,1,4096,1,1,1,1,2
owpts:	defw	0,16,0,128,1,0,1,0,0,8,0,64

clswk:	ld	a,2
	call	gmark
	xor	a
	ld	(gcvis),a
	ld	a,LC_TXT
	jp	glctl

clrwk:	ld	a,3
	call	gmark
	xor	a
	ld	(gcvis),a
; clear all four planes: CURS 0, MASK FFFF, WDAT replace 0000 x 16384 words
gclear:	ld	hl,gclrt
; send a table of (1 command | 2 parameter, byte) pairs ending with 0
gtab:	ld	a,(hl)
	or	a
	ret	z
	inc	hl
	ld	b,a
	ld	a,(hl)
	inc	hl
	djnz	gt2
	call	gcmd
	jr	gtab
gt2:	call	gpar
	jr	gtab
gclrt:	defb	1,49h, 2,0, 2,0			; CURS 0 (EAD only)
	defb	1,4Ah, 2,0FFh, 2,0FFh		; MASK
	defb	1,4Ch, 2,02h, 2,0FFh, 2,3Fh	; FIGS dir 2, DC = 16383
	defb	1,20h, 2,0, 2,0			; WDAT replace 0000
	defb	0

conout:	ld	c,2
	jp	BDOS

; ===================================================================== palette
palinit: ld	hl,pdef
	ld	de,palsh
	ld	bc,32
	ldir
	xor	a
	call	gpidx
	ld	hl,palsh
	ld	b,32
pi1:	ld	a,(hl)
	call	gpdat
	inc	hl
	djnz	pi1
	ld	c,0			; requested values = realised values
pi2:	push	bc
	call	getreal
	ld	a,c
	call	reqptr
	ex	de,hl
	ld	hl,temp3
	ld	bc,6
	ldir
	pop	bc
	inc	c
	ld	a,c
	cp	16
	jr	nz,pi2
	ret

; HL -> reqtab entry A
reqptr:	ld	l,a
	ld	h,0
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,de
	add	hl,hl
	ld	de,reqtab
	add	hl,de
	ret

; temp3 = realised R, G, B (0..1000) of palette entry C
getreal: ld	l,c
	ld	h,0
	add	hl,hl
	ld	de,palsh
	add	hl,de
	ld	a,(hl)			; 0000RRRR
	inc	hl
	ld	b,(hl)			; GGGGBBBB
	ld	hl,temp3
	call	gr1
	ld	a,b
	rrca
	rrca
	rrca
	rrca
	call	gr1
	ld	a,b
gr1:	and	0Fh
	push	hl
	add	a,a
	ld	hl,realtab
	call	addha
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	pop	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ret

; 14: set colour representation
colrep:	xor	a
	call	getin
	ld	a,h
	or	a
	ret	nz
	ld	a,l
	cp	16
	ret	nc
	ld	(cidx),a
	call	reqptr
	ld	(cptr),hl
	ld	c,1			; R, G, B -> requested table and nibbles
cr1:	push	bc
	ld	a,c
	call	getin
	bit	7,h
	jr	z,cr2
	ld	hl,0
cr2:	ld	de,1001
	call	cmps
	jr	c,cr3
	ld	hl,1000
cr3:	ex	de,hl
	ld	hl,(cptr)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	(cptr),hl
	ex	de,hl
	ld	b,0			; nibble = number of thresholds below the value
	push	hl
	ld	hl,thrtab
cr4:	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ex	(sp),hl
	call	cmps			; value < threshold?
	ex	(sp),hl
	jr	c,cr5
	inc	b
	ld	a,b
	cp	15
	jr	nz,cr4
cr5:	pop	hl
	pop	de			; old BC: E = component number
	push	de
	ld	a,e
	ld	hl,temp3
	call	addha
	ld	(hl),b
	pop	bc
	inc	c
	ld	a,c
	cp	4
	jr	nz,cr1
	ld	a,(cidx)		; write the palette entry
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,palsh
	add	hl,de
	ld	a,(temp3+1)
	ld	(hl),a
	ld	c,a
	inc	hl
	ld	a,(temp3+2)
	rlca
	rlca
	rlca
	rlca
	ld	b,a
	ld	a,(temp3+3)
	or	b
	ld	(hl),a
	ld	b,a
	ld	a,(cidx)
	call	gpidx
	ld	a,c
	call	gpdat
	ld	a,b
	jp	gpdat

; 26: inquire colour representation
inqcol:	xor	a
	call	getin
	ld	a,h
	or	a
	jr	nz,iq9
	ld	a,l
	cp	16
	jr	nc,iq9
	ld	(cidx),a
	ld	e,a
	ld	d,0
	xor	a
	call	outi
	ld	a,1
	call	getin
	ld	a,l
	or	a
	jr	nz,iq1
	ld	a,(cidx)		; requested values
	call	reqptr
	jr	iq2
iq1:	ld	a,(cidx)		; realised values
	ld	c,a
	call	getreal
	ld	hl,temp3
iq2:	ld	de,(intout)
	inc	de
	inc	de
	ld	bc,6
	ldir
	ld	b,0
	ld	de,4
	jp	setret
iq9:	ld	de,-1
	xor	a
	call	outi
	jp	ret01

pdef:	defb	0,00h, 0Ah,00h, 0,0A0h, 0,0Ah, 0,0AAh, 0Ah,0A0h, 0Ah,0Ah, 0Ah,0AAh
	defb	5,55h, 0Fh,55h, 5,0F5h, 5,5Fh, 5,0FFh, 0Fh,0F5h, 0Fh,5Fh, 0Fh,0FFh
realtab: defw	0,67,133,200,267,333,400,467,533,600,667,733,800,867,933,1000
thrtab:	defw	34,101,167,234,301,367,434,501,567,634,701,767,834,901,967

; ===================================================================== fill area
farea:	call	loadpts
	ld	a,(npts)
	or	a
	ret	z
	ld	a,(fcolor)
	ld	(pcol),a
; fill the polygon in pbuf (npts points) with the fill attributes, colour pcol
polyfill: ld	a,(npts)
	cp	3
	jr	c,pf_out
	ld	a,(finter)
	or	a
	jr	nz,pf1
	ld	a,(wmode)		; hollow: background in replace mode, then outline
	dec	a
	jr	nz,pf_out
	ld	hl,patzero
	ld	(curpat),hl
	ld	a,1
	ld	(psolid),a
	jr	pf2
pf1:	call	selpat
pf2:	xor	a
	call	gzoom
	ld	hl,fillpass
	ld	(passfn),hl
	call	dopass
	ld	a,(finter)
	or	a
	ret	nz
pf_out:	ld	a,(npts)		; closed outline, solid, colour pcol
	or	a
	ret	z
	ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	ld	de,pbuf
	add	hl,de
	ld	de,(pbuf)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	de,(pbuf+2)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	ld	hl,npts
	inc	(hl)
	ld	hl,0FFFFh
	ld	(lpat),hl
	ld	a,1
	ld	(psolid),a
	ld	(closed),a
	ld	hl,plpass
	ld	(passfn),hl
	call	dopass
	ld	hl,npts
	dec	(hl)
	ret

; curpat / psolid from the fill style (interior 1 solid, 2 pattern, 3 hatch)
selpat:	ld	a,(finter)
	cp	2
	jr	nc,sp1
	ld	hl,patsolid
	ld	a,1
	jr	sp2
sp1:	sub	2			; (interior - 2) * 6 + index - 1
	ld	b,a
	add	a,a
	add	a,b
	add	a,a
	ld	b,a
	ld	a,(fstyle)
	dec	a
	add	a,b
	add	a,a
	add	a,a
	add	a,a
	ld	hl,pattab
	call	addha
	xor	a
sp2:	ld	(curpat),hl
	ld	(psolid),a
	ret

; 8 x 8 fill patterns: one byte per screen row (row & 7), bit 0 = left
patsolid: defb	0FFh,0FFh,0FFh,0FFh,0FFh,0FFh,0FFh,0FFh
patzero: defb	0,0,0,0,0,0,0,0
pattab:	defb	01h,00h,00h,00h,10h,00h,00h,00h		; 1 sparse dots
	defb	11h,00h,44h,00h,11h,00h,44h,00h		; 2 25 %
	defb	55h,0AAh,55h,0AAh,55h,0AAh,55h,0AAh	; 3 50 %
	defb	0EEh,0FFh,0BBh,0FFh,0EEh,0FFh,0BBh,0FFh	; 4 75 %
	defb	0FFh,01h,01h,01h,0FFh,10h,10h,10h	; 5 bricks
	defb	0Fh,0Fh,0Fh,0Fh,0F0h,0F0h,0F0h,0F0h	; 6 checks
	defb	11h,11h,11h,11h,11h,11h,11h,11h		; hatch 1 vertical
	defb	0FFh,00h,00h,00h,0FFh,00h,00h,00h	; 2 horizontal
	defb	80h,40h,20h,10h,08h,04h,02h,01h		; 3 /
	defb	01h,02h,04h,08h,10h,20h,40h,80h		; 4 \
	defb	0FFh,11h,11h,11h,0FFh,11h,11h,11h	; 5 cross
	defb	81h,42h,24h,18h,18h,24h,42h,81h		; 6 diagonal cross

fillpass: call	mkedges
	jp	scanfill

; edges of the polygon in pbuf: etab records of 12 bytes
;   +0 top row, +2 end row (exclusive), +4 x (16.16, from x + 0.5), +8 slope (16.16)
mkedges: ld	hl,7FFFh
	ld	(rmin),hl
	xor	a
	ld	(nedge),a
	ld	ix,etab
	ld	iy,pbuf
	ld	a,(npts)
	ld	b,a
me1:	push	bc
	ld	a,b
	dec	a
	jr	nz,me2
	ld	hl,pbuf			; last point: the edge back to the first
	jr	me3
me2:	push	iy
	pop	hl
	ld	de,4
	add	hl,de
me3:	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	inc	hl
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	(qx),bc
	ld	(qr),de
	ld	l,(iy+0)
	ld	h,(iy+1)
	ld	(px),hl
	ld	l,(iy+2)
	ld	h,(iy+3)
	ld	(pr),hl
	ld	de,(rmin)
	call	cmps
	jr	nc,me4
	ld	(rmin),hl
me4:	ld	hl,(pr)
	ld	de,(qr)
	or	a
	sbc	hl,de
	jp	z,menext		; horizontal edge
	ld	hl,(pr)
	call	cmps			; top point first
	jr	c,me5
	ld	hl,(px)
	ld	de,(qx)
	ld	(px),de
	ld	(qx),hl
	ld	hl,(pr)
	ld	de,(qr)
	ld	(pr),de
	ld	(qr),hl
me5:	ld	hl,(pr)
	ld	(ix+0),l
	ld	(ix+1),h
	ld	hl,(qr)
	ld	(ix+2),l
	ld	(ix+3),h
	ld	(ix+4),0
	ld	(ix+5),80h
	ld	hl,(px)
	ld	(ix+6),l
	ld	(ix+7),h
	ld	hl,(qr)			; slope = (qx - px) * 65536 / (qr - pr)
	ld	de,(pr)
	or	a
	sbc	hl,de
	ld	b,h
	ld	c,l
	ld	hl,(qx)
	ld	de,(px)
	or	a
	sbc	hl,de
	ld	a,h
	push	af
	call	absh
	push	bc
	call	udiv			; DE = whole part, HL = remainder
	ld	(ix+10),e
	ld	(ix+11),d
	ld	de,0
	pop	bc
	call	d3216			; DE = fraction
	ld	(ix+8),e
	ld	(ix+9),d
	pop	af
	jp	p,me6
	xor	a
	sub	(ix+8)
	ld	(ix+8),a
	ld	a,0
	sbc	a,(ix+9)
	ld	(ix+9),a
	ld	a,0
	sbc	a,(ix+10)
	ld	(ix+10),a
	ld	a,0
	sbc	a,(ix+11)
	ld	(ix+11),a
me6:	ld	de,12
	add	ix,de
	ld	hl,nedge
	inc	(hl)
menext:	ld	de,4
	add	iy,de
	pop	bc
	dec	b
	jp	nz,me1
	ret

; scan-line fill of the edge table (even-odd rule), spans drawn with abar
scanfill: ld	a,(nedge)
	or	a
	ret	z
	ld	b,a			; eptr = record addresses, sorted by top row
	ld	hl,etab
	ld	de,eptr
sf0:	ld	a,l
	ld	(de),a
	inc	de
	ld	a,h
	ld	(de),a
	inc	de
	push	bc
	ld	bc,12
	add	hl,bc
	pop	bc
	djnz	sf0
	ld	hl,eptr
	ld	(sbase),hl
	ld	a,1
	ld	(sindir),a
	ld	a,(nedge)
	call	sortw
	xor	a
	ld	(enext),a
	ld	(nact),a
	ld	hl,(rmin)
	ld	(scr),hl
sfrow:	ld	hl,(scr)
	ld	de,YMAX+1
	call	cmps
	ret	nc			; below the screen
sfadd:	ld	a,(enext)		; activate the edges that start here
	ld	b,a
	ld	a,(nedge)
	cp	b
	jr	z,sfrem
	ld	l,b
	ld	h,0
	add	hl,hl
	ld	de,eptr
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	push	de
	ex	de,hl
	ld	e,(hl)
	inc	hl
	ld	d,(hl)			; DE = top row
	ld	hl,(scr)
	call	cmps			; scr < top?
	pop	de
	jr	c,sfrem
	ld	a,(nact)
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	bc,act
	add	hl,bc
	ld	(hl),e
	inc	hl
	ld	(hl),d
	ld	hl,nact
	inc	(hl)
	ld	hl,enext
	inc	(hl)
	jr	sfadd
sfrem:	ld	hl,act			; drop finished edges, collect and step x
	ld	(sfdst),hl
	ld	hl,xs
	ld	(sfxp),hl
	ld	iy,act
	ld	c,0
	ld	a,(nact)
	or	a
	jr	z,sfr3
	ld	b,a
sfr1:	ld	l,(iy+0)
	ld	h,(iy+1)
	push	hl
	pop	ix
	ld	hl,(scr)
	ld	e,(ix+2)
	ld	d,(ix+3)
	call	cmps			; scr < end row?
	jr	nc,sfr2
	ld	hl,(sfdst)
	push	ix
	pop	de
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	(sfdst),hl
	inc	c
	ld	hl,(sfxp)
	ld	a,(ix+6)
	ld	(hl),a
	inc	hl
	ld	a,(ix+7)
	ld	(hl),a
	inc	hl
	ld	(sfxp),hl
	ld	a,(ix+4)
	add	a,(ix+8)
	ld	(ix+4),a
	ld	a,(ix+5)
	adc	a,(ix+9)
	ld	(ix+5),a
	ld	a,(ix+6)
	adc	a,(ix+10)
	ld	(ix+6),a
	ld	a,(ix+7)
	adc	a,(ix+11)
	ld	(ix+7),a
sfr2:	inc	iy
	inc	iy
	djnz	sfr1
sfr3:	ld	a,c
	ld	(nact),a
	ld	(nxs),a
	or	a
	jr	nz,sfr4
	ld	a,(enext)		; nothing active and nothing left: done
	ld	b,a
	ld	a,(nedge)
	cp	b
	ret	z
sfr4:	ld	hl,(scr)
	bit	7,h
	jr	nz,sfnext		; above the screen
	ld	hl,xs
	ld	(sbase),hl
	xor	a
	ld	(sindir),a
	ld	a,(nxs)
	call	sortw
	ld	a,(nxs)
	srl	a
	jr	z,sfnext
	ld	b,a
	ld	iy,xs
sf4:	push	bc
	ld	l,(iy+0)
	ld	h,(iy+1)
	ld	(bx1),hl
	ld	l,(iy+2)
	ld	h,(iy+3)
	ld	(bx2),hl
	ld	hl,(scr)
	ld	(br1),hl
	ld	(br2),hl
	push	iy
	call	clipbar
	call	nc,abar
	pop	iy
	ld	de,4
	add	iy,de
	pop	bc
	djnz	sf4
sfnext:	ld	hl,(scr)
	inc	hl
	ld	(scr),hl
	jp	sfrow

; sort A words at (sbase), signed ascending; sindir = 1: by the word they point to
sortw:	cp	2
	ret	c
	ld	(scnt),a
	ld	c,1
sw1:	ld	l,c
	ld	h,0
	add	hl,hl
	ld	de,(sbase)
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	dec	hl
	ld	(skey),de
	ex	de,hl
	call	sval
	ld	(skv),hl
	ex	de,hl
	ld	b,c
sw2:	dec	hl
	ld	d,(hl)
	dec	hl
	ld	e,(hl)
	push	hl
	push	de
	ex	de,hl
	call	sval
	ex	de,hl
	ld	hl,(skv)
	call	cmps
	pop	de
	pop	hl
	jr	nc,sw3
	inc	hl
	inc	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	dec	hl
	dec	hl
	dec	hl
	djnz	sw2
	jr	sw4
sw3:	inc	hl
	inc	hl
sw4:	ld	de,(skey)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	c
	ld	a,(scnt)
	cp	c
	jr	nz,sw1
	ret
sval:	ld	a,(sindir)
	or	a
	ret	z
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ret

; ===================================================================== area (GCHRD)
; clip bx1..bx2, br1..br2 (ordered) to the screen; carry = empty
clipbar: ld	hl,(bx2)
	bit	7,h
	scf
	ret	nz
	ld	de,XMAX+1
	call	cmps
	jr	c,cb1
	ld	hl,XMAX
	ld	(bx2),hl
cb1:	ld	hl,(bx1)
	ld	de,XMAX+1
	call	cmps
	ccf
	ret	c
	bit	7,h
	jr	z,cb2
	ld	hl,0
	ld	(bx1),hl
cb2:	ld	hl,(br2)
	bit	7,h
	scf
	ret	nz
	ld	de,YMAX+1
	call	cmps
	jr	c,cb3
	ld	hl,YMAX
	ld	(br2),hl
cb3:	ld	hl,(br1)
	ld	de,YMAX+1
	call	cmps
	ccf
	ret	c
	bit	7,h
	jr	z,cb4
	ld	hl,0
	ld	(br1),hl
cb4:	ld	hl,(bx2)		; empty if x2 < x1 or r2 < r1
	ld	de,(bx1)
	call	cmps
	ret	c
	ld	hl,(br2)
	ld	de,(br1)
	jp	cmps

; fill bx1..bx2 x br1..br2 (on the screen) with the 8 x 8 pattern curpat:
; GCHRD area fill from the bottom left corner, growing up, rows alternate direction
abar:	ld	hl,(br2)
	ld	de,(br1)
	or	a
	sbc	hl,de
	ld	(bh),hl			; height - 1
	ld	hl,(bx2)
	ld	de,(bx1)
	or	a
	sbc	hl,de
	inc	hl
	ld	(bw),hl			; width
	ld	hl,(bh)
	ld	a,h
	or	l
	jr	nz,ab1
	ld	a,7Fh			; one row: RA15 only
	call	gcmd
	ld	c,0
	call	abrow
	call	gpar
	jr	ab3
ab1:	ld	a,78h			; RA8..RA15 = rows j = 7..0 above the bottom
	call	gcmd
	ld	c,7
ab2:	push	bc
	call	abrow
	call	gpar
	pop	bc
	dec	c
	jp	p,ab2
ab3:	ld	bc,(bx1)
	ld	de,(br2)
	call	gcurs
	ld	a,4Ch
	call	gcmd
	ld	a,12h			; GC, direction +x
	call	gpar
	ld	hl,(bh)
	call	gpw14
	ld	hl,(bw)
	call	gpw14
	ld	a,68h
	jp	gcmd
; pattern byte for row j (C) above the bottom: pattern row (br2 - j) & 7, rotated
; right by x1 & 7 (by (x1 + width) & 7 for odd rows, which are drawn right to left)
abrow:	ld	a,(br2)
	sub	c
	and	7
	ld	hl,(curpat)
	call	addha
	ld	d,(hl)
	ld	a,(bx1)
	bit	0,c
	jr	z,ar1
	ld	hl,bw
	add	a,(hl)
ar1:	and	7
	ld	b,a
	ld	a,d
	ret	z
ar2:	rrca
	djnz	ar2
	ret

; ===================================================================== GDP
gdp:	ld	a,5
	call	getctl
	ld	a,h
	or	a
	ret	nz
	ld	a,l
	cp	1
	jr	z,gbar
	cp	2
	jp	z,garc
	cp	3
	jp	z,gpie
	cp	4
	jp	z,gcirc
	ret

gbar:	xor	a
	call	getpt
	ld	(bx1),bc
	ld	(br2),de
	ld	a,1
	call	getpt
	ld	(bx2),bc
	ld	(br1),de
	ld	hl,(bx1)		; order the corners
	ld	de,(bx2)
	call	cmps
	jr	c,gb1
	ld	(bx1),de
	ld	(bx2),hl
gb1:	ld	hl,(br1)
	ld	de,(br2)
	call	cmps
	jr	c,gb2
	ld	(br1),de
	ld	(br2),hl
gb2:	ld	hl,(bx1)		; outline polygon for the hollow style
	ld	(pbuf),hl
	ld	(pbuf+12),hl
	ld	hl,(bx2)
	ld	(pbuf+4),hl
	ld	(pbuf+8),hl
	ld	hl,(br1)
	ld	(pbuf+2),hl
	ld	(pbuf+6),hl
	ld	hl,(br2)
	ld	(pbuf+10),hl
	ld	(pbuf+14),hl
	ld	a,4
	ld	(npts),a
	ld	a,(fcolor)
	ld	(pcol),a
	ld	a,(finter)
	or	a
	jr	nz,gb3
	ld	a,(wmode)
	dec	a
	jp	nz,pf_out
	ld	hl,patzero
	ld	(curpat),hl
	ld	a,1
	ld	(psolid),a
	jr	gb4
gb3:	call	selpat
gb4:	call	clipbar
	jr	c,gb5
	xor	a
	call	gzoom
	ld	hl,abar
	ld	(passfn),hl
	call	dopass
gb5:	ld	a,(finter)
	or	a
	ret	nz
	jp	pf_out

; arc: centre, radius = PTSIN word 6, angles INTIN(1), INTIN(2) in 0.1 degrees
garc:	ld	a,6
	call	arcin
	xor	a
	ld	(npts),a
	call	arcpts
	jp	plsty

gpie:	ld	a,6
	call	arcin
	ld	hl,(acx)		; centre first
	ld	(pbuf),hl
	ld	hl,(acr)
	ld	(pbuf+2),hl
	ld	a,1
	ld	(npts),a
	call	arcpts
	jr	gfill
gcirc:	ld	a,4
	call	arcin
	ld	hl,0
	ld	(aa0),hl
	ld	hl,3600
	ld	(asp),hl
	ld	a,(afull)
	ld	(aseg),a
	xor	a
	ld	(npts),a
	call	arcpts
gfill:	ld	a,(fcolor)
	ld	(pcol),a
	jp	polyfill

; centre and radius (PTSIN word A); angles from INTIN for arcs and pies
arcin:	ld	hl,(ptsin)
	ld	e,a
	ld	d,0
	add	hl,de
	add	hl,de
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	call	absh
	ld	(arx),hl
	ld	de,25			; y radius: pixels are 375 x 480 um
	ld	bc,32
	call	muldiv
	ld	(ary),hl
	ld	hl,(arx)		; segments for a full circle: r / 2, 16..64
	srl	h
	rr	l
	ld	a,h
	or	a
	jr	nz,ai1
	ld	a,l
	cp	64
	jr	nc,ai1
	cp	16
	jr	nc,ai2
	ld	a,16
	jr	ai2
ai1:	ld	a,64
ai2:	ld	(afull),a
	xor	a
	call	getpt
	ld	(acx),bc
	ld	(acr),de
	xor	a			; start angle, 0..3599
	call	getin
	call	modang
	ld	(aa0),hl
	ex	de,hl
	ld	a,1
	push	de
	call	getin
	call	modang
	pop	de
	or	a
	sbc	hl,de			; span = end - start, 1..3600
	jr	z,ai3
	jr	nc,ai4
ai3:	ld	de,3600
	add	hl,de
ai4:	ld	(asp),hl
	ld	a,(afull)		; segments = full * span / 3600, at least 2
	ld	l,a
	ld	h,0
	ld	de,(asp)
	ld	bc,3600
	call	muldiv
	ld	a,h
	or	a
	jr	nz,ai5
	ld	a,l
	cp	2
	jr	nc,ai6
ai5:	ld	a,2
ai6:	ld	(aseg),a
	ret
; HL = angle mod 3600 (0..3599)
modang:	bit	7,h
	jr	z,ma2
ma1:	ld	de,3600
	add	hl,de
	bit	7,h
	jr	nz,ma1
	ret
ma2:	ld	de,3600
	or	a
	sbc	hl,de
	jr	nc,ma2
	add	hl,de
	ret

; append aseg + 1 points of the arc to pbuf
arcpts:	xor	a
	ld	(ak),a
ap1:	ld	a,(ak)			; angle = a0 + span * k / aseg
	ld	l,a
	ld	h,0
	ld	de,(asp)
	ld	a,(aseg)
	ld	c,a
	ld	b,0
	call	muldiv
	ld	de,(aa0)
	add	hl,de
	ld	(aang),hl
	call	cosa
	ld	hl,(arx)
	call	mulsin
	ld	hl,(acx)
	add	hl,de
	push	hl
	ld	hl,(aang)
	call	sina
	ld	hl,(ary)
	call	mulsin
	ld	hl,(acr)
	or	a
	sbc	hl,de
	ex	de,hl
	pop	bc
	ld	a,(npts)
	ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	push	de
	ld	de,pbuf
	add	hl,de
	pop	de
	ld	(hl),c
	inc	hl
	ld	(hl),b
	inc	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	ld	hl,npts
	inc	(hl)
	ld	hl,ak
	inc	(hl)
	ld	a,(aseg)
	cp	(hl)
	jr	nc,ap1
	ret

; DE = 32767 * cos / sin of HL (0.1 degrees, 0..7199)
cosa:	ld	de,900
	add	hl,de
sina:	ld	de,3600
	or	a
	sbc	hl,de
	jr	nc,sina
	add	hl,de
	ld	b,0			; quadrant
sa1:	ld	de,900
	or	a
	sbc	hl,de
	jr	c,sa2
	inc	b
	jr	sa1
sa2:	add	hl,de
	bit	0,b
	jr	z,sa3
	ex	de,hl
	ld	hl,900
	or	a
	sbc	hl,de
sa3:	push	bc
	ld	bc,10			; table entry and tenths
	call	udiv
	push	hl
	ex	de,hl
	add	hl,hl
	ld	de,sintab
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	ld	h,b
	ld	l,c
	or	a
	sbc	hl,de			; difference to the next degree
	ex	(sp),hl			; HL = tenths
	ex	de,hl
	ex	(sp),hl			; HL = difference, DE = tenths, (SP) = sin(d)
	call	mulu
	ld	bc,10
	call	udiv
	pop	hl
	add	hl,de
	ex	de,hl
	pop	bc
	bit	1,b
	ret	z
	ex	de,hl
	call	negh
	ex	de,hl
	ret

; line attributes for the points in pbuf, then draw them
plsty:	ld	a,(ltype)
	dec	a
	add	a,a
	ld	hl,lstyles
	call	addha
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	(lpat),hl
	ld	a,(lcolor)
	jp	plgo

; ===================================================================== cell array
cella:	call	cacorn
	ld	a,5
	call	getctl
	ld	(carl),hl		; row length
	ld	a,6
	call	getctl
	ld	(canc),hl		; elements used per row
	ld	a,7
	call	getctl
	ld	(canr),hl		; rows
	ld	a,(canc+1)
	ld	b,a
	ld	a,(canr+1)
	or	b
	ret	nz
	ld	a,(canc)
	or	a
	ret	z
	ld	a,(canr)
	or	a
	ret	z
	ld	a,8			; writing mode
	call	getctl
	ld	bc,0401h
	call	vrange
	ld	hl,wmode
	ld	b,(hl)
	ld	(hl),a
	push	bc
	ld	hl,patsolid
	ld	(curpat),hl
	ld	a,1
	ld	(psolid),a
	xor	a
	call	gzoom
	ld	hl,abar
	ld	(passfn),hl
	ld	hl,(intin)
	ld	(cptr),hl
	xor	a
	ld	(cai),a
ca1:	ld	hl,(cptr)		; row start in INTIN
	ld	(cptr2),hl
	ld	a,(cai)			; rows: top = r1 + H * i / n
	ld	hl,canr
	call	casplit
	ld	(br1),hl
	ld	(br2),de
	xor	a
	ld	(caj),a
ca2:	ld	a,(caj)
	ld	hl,canc
	call	casplx
	ld	(bx1),hl
	ld	(bx2),de
	ld	hl,(cptr2)
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	call	vcol
	ld	(pcol),a
	ld	hl,(br1)
	ld	(cbr1),hl
	ld	hl,(br2)
	ld	(cbr2),hl
	call	clipbar
	call	nc,dopass
	ld	hl,(cbr1)
	ld	(br1),hl
	ld	hl,(cbr2)
	ld	(br2),hl
	ld	hl,(cptr2)
	inc	hl
	inc	hl
	ld	(cptr2),hl
	ld	hl,caj
	inc	(hl)
	ld	a,(canc)
	cp	(hl)
	jr	nz,ca2
	ld	hl,(carl)		; next row of INTIN
	add	hl,hl
	ld	de,(cptr)
	add	hl,de
	ld	(cptr),hl
	ld	hl,cai
	inc	(hl)
	ld	a,(canr)
	cp	(hl)
	jr	nz,ca1
	pop	bc
	ld	a,b
	ld	(wmode),a
	ret

; corners: PTSIN(1) lower left, PTSIN(2) upper right -> cax1, cax2, car1 (top), car2
cacorn:	xor	a
	call	getpt
	ld	(cax1),bc
	ld	(car2),de
	ld	a,1
	call	getpt
	ld	(cax2),bc
	ld	(car1),de
	ret

; rows: cell A of (HL) cells over car1..car2 -> HL = first row, DE = last row
casplit: ld	de,(car1)
	ld	bc,(car2)
	jr	cs1
; columns: over cax1..cax2
casplx:	ld	de,(cax1)
	ld	bc,(cax2)
cs1:	ld	(csk),a
	ld	(csa),de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	(csn),de
	ld	h,b			; size = last - first + 1
	ld	l,c
	ld	de,(csa)
	or	a
	sbc	hl,de
	inc	hl
	ld	(csz),hl
	ld	a,(csk)
	ld	l,a
	ld	h,0
	push	hl
	inc	hl			; end = start + size * (k + 1) / n - 1
	ld	de,(csz)
	ld	bc,(csn)
	call	muldiv
	ld	de,(csa)
	add	hl,de
	dec	hl
	ex	(sp),hl
	ld	de,(csz)		; start = first + size * k / n
	ld	bc,(csn)
	call	muldiv
	ld	de,(csa)
	add	hl,de
	pop	de
	ret

; 27: inquire cell array: colour at the centre of every cell
inqcel:	call	cacorn
	ld	a,5
	call	getctl
	ld	(carl),hl		; row length
	ld	(canc),hl
	ld	a,6
	call	getctl
	ld	(canr),hl		; rows
	ld	a,(carl+1)
	ld	b,a
	ld	a,(canr+1)
	or	b
	ret	nz
	ld	a,(carl)
	or	a
	ret	z
	ld	a,(canr)
	or	a
	ret	z
	ld	hl,(intout)
	ld	(cptr),hl
	xor	a
	ld	(cai),a
ic1:	ld	a,(cai)
	ld	hl,canr
	call	casplit
	add	hl,de			; centre row
	sra	h
	rr	l
	ld	(cbr1),hl
	xor	a
	ld	(caj),a
ic2:	ld	a,(caj)
	ld	hl,canc
	call	casplx
	add	hl,de
	sra	h
	rr	l
	ld	b,h
	ld	c,l
	ld	de,(cbr1)
	call	rdpix
	ld	hl,(cptr)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	(cptr),hl
	ld	hl,caj
	inc	(hl)
	ld	a,(canc)
	cp	(hl)
	jr	nz,ic2
	ld	hl,cai
	inc	(hl)
	ld	a,(canr)
	cp	(hl)
	jr	nz,ic1
	ld	hl,(carl)		; integers out = row length * rows
	ld	de,(canr)
	call	mulu
	ex	de,hl
	ld	b,0
	jp	setret

; colour of the pixel x = BC, row = DE -> DE (-1 off the screen)
rdpix:	ld	(rpx),bc
	ld	(rpr),de
	ld	h,b
	ld	l,c
	call	outcode
	or	a
	jr	z,rp0
	ld	de,-1
	ret
rp0:	xor	a
	ld	(rpv),a
	ld	a,3
rp1:	ld	(rpp),a
	call	grpl			; read plane
	ld	a,49h			; CURS (EAD only)
	call	gcmd
	ld	hl,(rpr)
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl
	add	hl,de
	add	hl,hl
	add	hl,hl
	add	hl,hl
	ld	de,(rpx)
	srl	d
	rr	e
	srl	d
	rr	e
	srl	d
	rr	e
	srl	d
	rr	e
	add	hl,de
	ld	a,l
	call	gpar
	ld	a,h
	call	gpar
	ld	a,4Ch			; FIGS dir 2, DC 0
	call	gcmd
	ld	a,2
	call	gpar
	xor	a
	call	gpar
	xor	a
	call	gpar
	ld	a,0A0h			; RDAT word
	call	gcmd
rp2:	call	gstat			; wait until the FIFO is empty
	and	4
	jr	z,rp2
	call	rdbyte
	ld	l,a
	call	rdbyte
	ld	h,a
	ld	a,(rpx)			; pixel bit -> carry
	and	0Fh
	jr	z,rp4
	ld	b,a
rp3:	srl	h
	rr	l
	djnz	rp3
rp4:	rr	l
	ld	a,(rpv)
	rla
	ld	(rpv),a
	ld	a,(rpp)
	dec	a
	jp	p,rp1
	ld	a,(rpv)
	ld	e,a
	ld	d,0
	ret
rdbyte:	call	gstat
	rrca
	jr	nc,rdbyte
	jp	gdata

; ===================================================================== escapes
escape:	ld	a,5
	call	getctl
	ld	a,h
	or	a
	ret	nz
	ld	a,l
	cp	20
	ret	nc
	add	a,a
	ld	hl,esctab
	call	addha
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	jp	(hl)
esctab:	defw	noop,esc1,esc2,esc3,esc4,esc5,esc6,esc7,esc8,esc9
	defw	esc10,esc11,esc12,esc13,esc14,noop,esc16,noop,esc18,esc19

esc1:	ld	de,25			; text rows and columns
	xor	a
	call	outi
	ld	de,80
	ld	a,1
	call	outi
	ld	b,0
	ld	de,2
	jp	setret
esc2:	ld	a,LC_GFX		; exit alpha mode: graphics shown
	jp	glctl
esc3:	ld	a,LC_TXT		; enter alpha mode: text only
	jp	glctl
esc4:	ld	e,0Bh
	jp	conout
esc5:	ld	e,0Ah
	jp	conout
esc6:	ld	e,0Ch
	jp	conout
esc7:	ld	e,08h
	jp	conout
esc8:	ld	e,1Eh
	jp	conout
esc9:	ld	e,'Y'
	jr	escseq
esc10:	ld	e,'T'
escseq:	push	de
	ld	e,1Bh
	call	conout
	pop	de
	jp	conout
esc11:	ld	e,1Bh			; ESC = row col
	call	conout
	ld	e,'='
	call	conout
	xor	a
	call	getin
	ld	a,l
	add	a,31
	ld	e,a
	call	conout
	ld	a,1
	call	getin
	ld	a,l
	add	a,31
	ld	e,a
	jp	conout
esc12:	ld	a,3			; INTIN characters to the console
	call	getctl
	ld	a,h
	or	a
	ret	nz
	ld	b,l
	ld	hl,(intin)
e12a:	ld	a,b
	or	a
	ret	z
	push	bc
	push	hl
	ld	e,(hl)
	call	conout
	pop	hl
	inc	hl
	inc	hl
	pop	bc
	dec	b
	jr	e12a
esc13:	ld	e,'4'			; reverse video on / off
	jr	escg
esc14:	ld	e,'0'
escg:	push	de
	ld	e,1Bh
	call	conout
	ld	e,'G'
	call	conout
	pop	de
	jp	conout
esc16:	call	mhave			; 1 = a mouse is connected
	ld	e,a
	ld	d,0
	xor	a
	call	outi
	jp	ret01
esc18:	call	esc19			; graphic cursor at PTSIN(1)
	xor	a
	call	getpt
	ld	(gcx),bc
	ld	(gcr),de
	call	drawcur
	ld	a,1
	ld	(gcvis),a
	ret
esc19:	ld	a,(gcvis)
	or	a
	ret	z
	xor	a
	ld	(gcvis),a
	ld	bc,(gcx)
	ld	de,(gcr)
; crosshair at x = BC, row = DE in XOR mode, colour 15 (drawn twice = removed)
drawcur: ld	(gccx),bc
	ld	(gccr),de
	ld	a,(wmode)
	push	af
	ld	a,3
	ld	(wmode),a
	ld	a,15
	ld	(pcol),a
	ld	a,1
	ld	(psolid),a
	ld	hl,0FFFFh
	ld	(lpat),hl
	ld	hl,crpass
	ld	(passfn),hl
	call	dopass
	pop	af
	ld	(wmode),a
	ret
crpass:	call	setlpat
	xor	a
	ld	(lskip),a
	ld	hl,(gccx)
	ld	de,-8
	add	hl,de
	ld	(lx1),hl
	ld	de,16
	add	hl,de
	ld	(lx2),hl
	ld	hl,(gccr)
	ld	(lr1),hl
	ld	(lr2),hl
	call	clipdraw
	ld	hl,(gccx)
	ld	(lx1),hl
	ld	(lx2),hl
	ld	hl,(gccr)
	ld	de,-8
	add	hl,de
	ld	(lr1),hl
	ld	de,7
	add	hl,de
	ld	(lr2),hl
	call	clipdraw
	ld	hl,(gccx)
	ld	(lx1),hl
	ld	(lx2),hl
	ld	hl,(gccr)
	inc	hl
	ld	(lr1),hl
	ld	de,7
	add	hl,de
	ld	(lr2),hl
	jp	clipdraw

; ===================================================================== input
getkey:	call	pollkey
	or	a
	jr	z,getkey
	ret
pollkey: ld	e,0FFh
	ld	c,6
	jp	BDOS

; 28: locator: the mouse or the cursor keys ^E ^X ^S ^D move the crosshair; a mouse
; button (terminator 20h left, 21h right, 22h middle) or any other key ends
locat:	ld	a,1
	call	getctl
	ld	a,h
	or	l
	jr	z,lc0
	xor	a
	call	getpt
	ld	(locx),bc
	ld	(locr),de
lc0:	ld	a,(imodes)
	cp	2
	jp	z,lcs
	call	mpoll			; request: forget old movement, note held buttons
lc1:	ld	bc,(locx)
	ld	de,(locr)
	call	drawcur
lc_wait:
	call	pollkey
	or	a
	jr	nz,lc_key
	call	mpoll
	ld	(mpress),a
	or	a
	jr	nz,lc_btn
	ld	a,b
	or	c
	or	d
	or	e
	jr	z,lc_wait
	push	bc			; moved: erase, move, draw again
	push	de
	call	lc_erase
	pop	de
	pop	bc
	call	mmove
	jr	lc1
lc_btn:	push	bc			; button: erase, take the last movement, end
	push	de
	call	lc_erase
	pop	de
	pop	bc
	call	mmove
	call	mbcode
	jr	lc2
lc_key:	push	af
	call	lc_erase
	pop	af
	call	locmove
	jr	nc,lc1
	jr	lc2
lc_erase:
	ld	bc,(locx)
	ld	de,(locr)
	jp	drawcur
lc2:	ld	e,a			; the key or button that ended the input
	ld	a,(imodes)
	cp	2
	jr	nz,lc2r
	push	de
	call	lcmoved
	pop	de
	ld	a,b
	or	a
	jr	z,lc2r
	ld	a,e			; sample mode and it moved: report the move
	ld	(lpend),a		; now and the key at the next call
	jp	lcs1
lc2r:	ld	d,0
	xor	a
	call	outi
	call	locout
	call	lcmoved
	ld	de,1
	jp	setret
; sample mode: CONTRL(3) = 1 only if the position moved, CONTRL(5) = 1 if a key or
; button ended it, never both (DR Draw looks at the movement first and would miss
; the key: its DONE)
lcs:	ld	hl,(locx)
	ld	(lsx),hl
	ld	hl,(locr)
	ld	(lsr),hl
	ld	a,(lpend)		; a key held back by the last call
	or	a
	jr	z,lcs_m
	ld	e,a
	xor	a
	ld	(lpend),a
	jr	lc2r
lcs_m:	call	mpoll			; follow the mouse...
	ld	(mpress),a
	call	mmove
	ld	a,(mpress)
	or	a
	jr	z,lcs0
	call	mbcode			; ... a button ends like a key
	jr	lc2
lcs0:	call	pollkey
	or	a
	jr	z,lcs1
	call	locmove
	jr	c,lc2
lcs1:	call	locout
	call	lcmoved
	ld	de,0
	jp	setret
; B = number of points out: 1 in request mode, in sample mode 1 if it moved
lcmoved: ld	b,1
	ld	a,(imodes)
	cp	2
	ret	nz
	ld	hl,(locx)
	ld	de,(lsx)
	or	a
	sbc	hl,de
	ret	nz
	ld	hl,(locr)
	ld	de,(lsr)
	sbc	hl,de
	ret	nz
	dec	b
	ret
locout:	ld	de,(locx)
	xor	a
	call	outp
	ld	hl,YMAX
	ld	de,(locr)
	or	a
	sbc	hl,de
	ex	de,hl
	ld	a,1
	jp	outp
; move by key A (carry = not a cursor key)
locmove: ld	hl,(locr)
	ld	de,-8
	cp	05h
	jr	z,lmr
	ld	de,8
	cp	18h
	jr	z,lmr
	ld	hl,(locx)
	ld	de,-8
	cp	13h
	jr	z,lmx
	ld	de,8
	cp	04h
	jr	z,lmx
	scf
	ret
lmr:	add	hl,de
	ld	de,YMAX
	call	clamp
	ld	(locr),hl
	or	a
	ret
lmx:	add	hl,de
	ld	de,XMAX
	call	clamp
	ld	(locx),hl
	or	a
	ret
; ----- PS/2 mouse (core v0.6p4+, ports DCh-DFh; docs/GDC7220.md)
; mpoll: BC = x movement, DE = y movement (up) since the last poll, A = buttons pressed
; since the last poll (bit 0 left, 1 right, 2 middle). Without a mouse port (older core:
; DCh reads FFh) or in the SIM build: no movement, no buttons.
mpoll:
	if	SIM
	xor	a
	ld	b,a
	ld	c,a
	ld	d,a
	ld	e,a
	ret
	else
	in	a,(MSTAT)		; latches the movement for DDh-DFh
	ld	h,a
	and	78h			; always 0 on a core with the mouse port
	jr	nz,mp_none
	in	a,(MDX)
	ld	c,a
	in	a,(MDY)
	ld	e,a
	in	a,(MHI)
	ld	l,a
	call	mp_ext			; B = x bits 15-8
	ld	b,a
	ld	a,l
	rrca
	rrca
	rrca
	rrca
	call	mp_ext			; D = y bits 15-8
	ld	d,a
	ld	a,(mprev)		; newly pressed buttons
	cpl
	and	h
	and	07h
	ld	l,a
	ld	a,h
	and	07h
	ld	(mprev),a
	ld	a,l
	ret
mp_none:
	xor	a
	ld	b,a
	ld	c,a
	ld	d,a
	ld	e,a
	ret
mp_ext:	and	0Fh			; 4 high bits of a 12-bit value, sign extended
	bit	3,a
	ret	z
	or	0F0h
	ret
	endif

; mhave: A = 1 if a mouse has sent a packet since power-on, else 0
mhave:
	if	SIM
	xor	a
	ret
	else
	in	a,(MSTAT)
	ld	b,a
	and	78h
	ld	a,0
	ret	nz
	ld	a,b
	rlca
	and	1
	ret
	endif

; mmove: move the locator by BC (x) and DE (y, up), held on the screen
mmove:	ld	hl,(locx)
	add	hl,bc
	push	de
	ld	de,XMAX
	call	clamp
	ld	(locx),hl
	pop	de
	ld	hl,(locr)
	or	a
	sbc	hl,de
	ld	de,YMAX
	call	clamp
	ld	(locr),hl
	ret

; mbcode: A = terminator for the lowest button in (mpress): 20h left, 21h right, 22h middle
mbcode:	ld	a,(mpress)
	ld	b,20h
mb_l:	rrca
	jr	c,mb_d
	inc	b
	jr	mb_l
mb_d:	ld	a,b
	ret

; HL = HL limited to 0..DE
clamp:	bit	7,h
	jr	z,cl9
	ld	hl,0
	ret
cl9:	call	cmps
	ret	c
	ex	de,hl
	ret

; 29: valuator: ^E/^X +-1, ^D/^S +-10, Return ends
valut:	ld	a,3
	call	getctl
	ld	a,l
	cp	2
	jr	c,vl0
	ld	a,1
	call	getin
	ld	(valv),hl
vl0:	ld	a,(imodes+1)
	cp	2
	jr	z,vls
vl1:	call	getkey
	cp	0Dh
	jr	z,vle
	call	valmove
	jr	vl1
vls:	call	pollkey
	or	a
	call	nz,valmove
vle:	ld	de,(valv)
	xor	a
	call	outi
	jp	ret01
valmove: ld	de,1
	cp	05h
	jr	z,vm1
	ld	de,-1
	cp	18h
	jr	z,vm1
	ld	de,10
	cp	04h
	jr	z,vm1
	ld	de,-10
	cp	13h
	ret	nz
vm1:	ld	hl,(valv)
	add	hl,de
	ld	(valv),hl
	ret

; 30: choice: keys 1..9
choice:	ld	a,(imodes+2)
	cp	2
	jr	z,chs
ch5:	call	getkey
	sub	'1'
	jr	c,ch5
	cp	9
	jr	nc,ch5
ch6:	inc	a
	ld	e,a
	ld	d,0
	xor	a
	call	outi
	jp	ret01
chs:	call	pollkey
	sub	'1'
	ret	c
	cp	9
	ret	nc
	jr	ch6

; 31: string: INTIN(2) = maximum length, INTIN(3) = echo
string:	ld	a,1
	call	getin
	ld	a,h
	or	a
	jr	nz,st0
	ld	a,l
	or	a
	jr	z,st0
	cp	81
	jr	c,st00
st0:	ld	a,80
st00:	ld	(smax),a
	xor	a
	ld	(sech),a
	ld	a,3
	call	getctl
	ld	a,l
	cp	3
	jr	c,st01
	ld	a,2
	call	getin
	ld	a,l
	ld	(sech),a
st01:	xor	a
	ld	(scnt),a
	ld	hl,(intout)
	ld	(sptr),hl
st1:	ld	a,(imodes+3)
	cp	2
	jr	z,st2
	call	getkey
	jr	st3
st2:	call	pollkey
	or	a
	jr	z,stend
st3:	cp	0Dh
	jr	z,stend
	cp	08h
	jr	z,stbs
	cp	7Fh
	jr	z,stbs
	cp	20h
	jr	c,st1
	ld	b,a
	ld	a,(smax)
	ld	c,a
	ld	a,(scnt)
	cp	c
	jr	nc,st1
	inc	a
	ld	(scnt),a
	ld	hl,(sptr)
	ld	(hl),b
	inc	hl
	ld	(hl),0
	inc	hl
	ld	(sptr),hl
	ld	e,b
	call	stecho
	jr	st1
stbs:	ld	a,(scnt)
	or	a
	jr	z,st1
	dec	a
	ld	(scnt),a
	ld	hl,(sptr)
	dec	hl
	dec	hl
	ld	(sptr),hl
	ld	e,08h
	call	stecho
	ld	e,' '
	call	stecho
	ld	e,08h
	call	stecho
	jr	st1
stend:	ld	a,(scnt)
	ld	e,a
	ld	d,0
	ld	b,0
	jp	setret
stecho:	ld	a,(sech)
	or	a
	ret	z
	jp	conout

; 33: input mode: INTIN(1) device class 1..4, INTIN(2) 1 request / 2 sample
inmode:	xor	a
	ld	(lpend),a
	call	getin
	ld	bc,0400h
	call	vrange
	or	a
	ret	z
	dec	a
	ld	hl,imodes
	call	addha
	push	hl
	ld	a,1
	call	getin
	ld	bc,0201h
	call	vrange
	pop	hl
	ld	(hl),a
	ld	e,a
	ld	d,0
	xor	a
	call	outi
	jp	ret01

; ===================================================================== tables
	include	"ddcham.inc"

; ===================================================================== variables
savesp:	defw	0
contrl:	defw	0			; the five pointers (copied together)
intin:	defw	0
ptsin:	defw	0
intout:	defw	0
ptsout:	defw	0

wmode:	defb	1
ltype:	defb	1
lcolor:	defb	1
mtype:	defb	3
mcolor:	defb	1
msize:	defb	1
tcolor:	defb	1
tfont:	defb	1
tzoom:	defb	0
trot:	defb	0
finter:	defb	0
fstyle:	defb	1
fcolor:	defb	1
imodes:	defb	1,1,1,1			; locator, valuator, choice, string
lsx:	defw	0			; sample-mode locator: position at the call
lsr:	defw	0
lpend:	defb	0			; sample-mode key waiting to be reported

pcol:	defb	0
psolid:	defb	0
closed:	defb	0
lskip:	defb	0
p2clip:	defb	0
clipn:	defb	0
oc1:	defb	0
oc2:	defb	0
loct:	defb	0
curzm:	defb	0
gcvis:	defb	0
npts:	defb	0
nedge:	defb	0
enext:	defb	0
nact:	defb	0
nxs:	defb	0
tcount:	defb	0
sindir:	defb	0
scnt:	defb	0
aseg:	defb	0
afull:	defb	0
ak:	defb	0
cai:	defb	0
csk:	defb	0
caj:	defb	0
cidx:	defb	0
rpp:	defb	0
rpv:	defb	0
smax:	defb	0
sech:	defb	0
tbx:	defb	0			; text directions (5 bytes, rottab order)
tby:	defb	0
tux:	defb	0
tuy:	defb	0
tdir:	defb	0

passfn:	defw	0
lpat:	defw	0
curpat:	defw	0
lx1:	defw	0			; lx1, lx2, lr1, lr2 in this order (clipln)
lx2:	defw	0
lr1:	defw	0
lr2:	defw	0
clipp:	defw	0
clipv:	defw	0
ldx:	defw	0
ldy:	defw	0
dmaj:	defw	0
dmin:	defw	0
ldc:	defw	0
tx0:	defw	0
tr0:	defw	0
tx:	defw	0
tr:	defw	0
tcx:	defw	0
tcr:	defw	0
tptr:	defw	0
tglyph:	defw	0
tcw:	defw	0
tch:	defw	0
thalfh:	defw	0
bx1:	defw	0
bx2:	defw	0
br1:	defw	0
br2:	defw	0
bh:	defw	0
bw:	defw	0
rmin:	defw	0
scr:	defw	0
skey:	defw	0
skv:	defw	0
sbase:	defw	0
sfdst:	defw	0
sfxp:	defw	0
px:	defw	0
pr:	defw	0
qx:	defw	0
qr:	defw	0
acx:	defw	0
acr:	defw	0
arx:	defw	0
ary:	defw	0
aa0:	defw	0
asp:	defw	0
aang:	defw	0
cax1:	defw	0
cax2:	defw	0
car1:	defw	0
car2:	defw	0
carl:	defw	0
canc:	defw	0
canr:	defw	0
cbr1:	defw	0
cbr2:	defw	0
csa:	defw	0
csz:	defw	0
csn:	defw	0
cptr:	defw	0
cptr2:	defw	0
rpx:	defw	0
rpr:	defw	0
locx:	defw	320
locr:	defw	200
mpress:	defb	0			; buttons pressed in the last mpoll
mprev:	defb	0			; buttons held at the last mpoll
gcx:	defw	0
gcr:	defw	0
gccx:	defw	0
gccr:	defw	0
valv:	defw	0
sptr:	defw	0
temp3:	defw	0,0,0
palsh:	defs	32
reqtab:	defs	96
pbuf:	defs	4 * (NPMAX + 2)
etab:	defs	12 * (NPMAX + 2)
eptr:	defs	2 * (NPMAX + 2)
act:	defs	2 * (NPMAX + 2)
xs:	defs	2 * (NPMAX + 2)
	defs	128
dstack:
