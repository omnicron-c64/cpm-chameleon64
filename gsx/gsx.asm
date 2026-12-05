; GSX.SYS - GSX-80 compatible graphics runtime (GDOS) for the Chameleon CP/M core
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.
;
; Written for this project from the published GSX-80 interface, so that the disk image
; can ship a complete GSX without Digital Research's GSX.SYS. It keeps the layout that
; the loader in front of every GSX program (DRI's GENGRAF "leech", or our gsxldr.asm)
; fills in, so existing GENGRAF'd programs such as GSXTEST run with it unchanged:
;
;   +0   JP trap        the loader points the BDOS vector (0006h) here
;   +3   JP bdos        the loader stores the real BDOS address at +4
;   +6   DW device      the loaded driver's device number
;   +8   55 bytes       five ASSIGN.SYS entries: DW device, DB drive, DB name(8)
;   +63  DW -1          end of the table
;   +65  sign-on        $-terminated; the loader prints it
;
; GSX programs call BDOS function 115 with DE -> five pointers (CONTRL, INTIN, PTSIN,
; INTOUT, PTSOUT). Everything else goes to the real BDOS. Points arrive in normalized
; device coordinates (0-32767, y up); GSX converts them to device pixels (at most 75
; points) and calls the driver with DE -> the same five pointers. Points the driver
; returns are converted back. The driver is the PRL at the page after GSX.SYS; Open
; Workstation with another device number loads that device's driver there.
;
; Build: python3 tools/mkspr.py gsx/gsx.asm GSX.SYS --prl   (tools/gsxbuild.sh)

MAXPTS:	equ	75

	org	ORIGIN

gsx:	jp	trap			; +0
realbd:	jp	0			; +3, address filled in by the loader
curdev:	defw	-1			; +6
assign:	defs	55			; +8
	defw	-1			; +63
signon:	defb	"GSX-80 compatible runtime 1.0 for the Chameleon CP/M core",13,10
	defb	"(C) 2026 omnicron-c64, GPL-3.0",13,10,"$"	; +65

sysbd:	equ	realbd

; ===================================================================== trap
trap:	ld	a,c
	cp	115
	jp	nz,realbd
	ex	de,hl			; copy the caller's five pointers
	ld	de,blk
	ld	bc,10
	ldir
	ld	hl,(blk)		; CONTRL(1) = opcode
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	dec	hl
	ld	a,h
	or	l
	jr	z,opnwk
	call	cvtin
	call	drvgo
	jp	cvtout

; Open Workstation: load the driver for INTIN(1) if it is not the current one, call
; it, then take the device size from INTOUT(1), INTOUT(2) (largest x and y).
opnwk:	ld	hl,(blk+2)
	ld	e,(hl)
	inc	hl
	ld	d,(hl)			; DE = device number
	ld	hl,(curdev)
	or	a
	sbc	hl,de
	call	nz,switch
	call	drvgo
	ld	hl,(blk+6)
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	inc	de
	ld	(xpix),de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	de
	ld	(ypix),de
	jp	cvtout

drvgo:	ld	de,blk
	jp	driver

; ===================================================================== driver switch
; DE = device number. Look it up in the table and load its driver. A device that is not
; in the table, or whose driver is missing or too big, keeps the current driver.
switch:	ld	hl,assign
sw_find:
	ld	a,(hl)
	inc	hl
	and	(hl)
	dec	hl
	inc	a
	ret	z			; end of table (-1)
	ld	a,(hl)
	cp	e
	jr	nz,sw_next
	inc	hl
	ld	a,(hl)
	dec	hl
	cp	d
	jr	z,sw_found
sw_next:
	ld	bc,11
	add	hl,bc
	jr	sw_find
sw_found:
	push	de
	inc	hl
	inc	hl
	ld	de,prlfcb		; drive and name
	ld	bc,9
	ldir
	ld	hl,prlfcb+9
	ld	(hl),'P'
	inc	hl
	ld	(hl),'R'
	inc	hl
	ld	(hl),'L'
	call	savedma
	call	prlopena
	jr	nz,sw_nf
	ex	de,hl			; DE = driver length
	ld	hl,(realbd+1)		; room = real BDOS - driver
	ld	bc,driver
	or	a
	sbc	hl,bc
	or	a
	sbc	hl,de
	jr	c,sw_big
	ld	hl,driver
	call	prlread
	call	rstdma
	pop	de
	ld	(curdev),de
	ret
sw_nf:	ld	de,m_nf
	jr	sw_err
sw_big:	ld	de,m_big
sw_err:	call	prlshow
	call	rstdma
	pop	de
	ret

; The program's DMA address survives a driver load on CP/M 3 (read from the SCB).
savedma:
	xor	a
	ld	(hasdma),a
	ld	c,12			; version
	call	realbd
	ld	a,l
	cp	30h
	ret	c
	ld	de,scbpb
	ld	c,49			; get SCB word: DMA address
	call	realbd
	ld	(olddma),hl
	ld	a,1
	ld	(hasdma),a
	ret
rstdma:	ld	a,(hasdma)
	or	a
	ret	z
	ld	de,(olddma)
	ld	c,26
	jp	realbd

scbpb:	defb	3Ch,0
m_nf:	defb	" not found",13,10,"$"
m_big:	defb	" too big",13,10,"$"

; ===================================================================== coordinates
; cvtin: convert CONTRL(2) points (at most MAXPTS) from NDC to pixels into tempxy and
; point the driver's PTSIN there. pixel = ndc * pixels / 32768 (signed, so points off
; the NDC square give off-screen pixels that the driver clips).
cvtin:	ld	hl,(blk)
	inc	hl
	inc	hl
	ld	c,(hl)
	inc	hl
	ld	b,(hl)			; BC = number of points
	ld	a,b
	or	c
	ret	z
	ld	hl,MAXPTS
	or	a
	sbc	hl,bc
	jr	nc,ci_n
	ld	c,MAXPTS
ci_n:	ld	b,c
	ld	hl,(blk+4)		; HL = caller's PTSIN
	ld	de,tempxy
	ld	(blk+4),de
ci_loop:
	push	bc
	push	de
	ld	de,(xpix)
	call	ndc2px
	ex	(sp),hl			; HL = destination
	ld	(hl),c
	inc	hl
	ld	(hl),b
	inc	hl
	ex	(sp),hl
	ld	de,(ypix)
	call	ndc2px
	pop	de
	ex	de,hl
	ld	(hl),c
	inc	hl
	ld	(hl),b
	inc	hl
	ex	de,hl
	pop	bc
	djnz	ci_loop
	ret

; ndc2px: HL -> NDC word, DE = pixels on that axis. BC = pixel, HL advanced.
; Rounds down, so a point just below 0 stays off the screen (-1, not 0).
ndc2px:	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	inc	hl
	push	hl
	ld	a,b
	ld	(nsign),a
	bit	7,b
	jr	z,np_pos
	xor	a
	sub	c
	ld	c,a
	sbc	a,a
	sub	b
	ld	b,a
np_pos:	call	mul16			; DE:HL = |ndc| * pixels
	ld	a,(nsign)
	bit	7,a
	jr	z,np_shift
	ld	bc,7FFFh		; negative: round the magnitude up
	add	hl,bc
	jr	nc,np_shift
	inc	de
np_shift:
	add	hl,hl
	rl	e
	rl	d			; DE = product / 32768
	ld	a,(nsign)
	bit	7,a
	jr	z,np_done
	xor	a
	sub	e
	ld	e,a
	sbc	a,a
	sub	d
	ld	d,a
np_done:
	ld	b,d
	ld	c,e
	pop	hl
	ret

; cvtout: convert CONTRL(3) points in the caller's PTSOUT from pixels to NDC, in place.
; ndc = (pixel * 32768 + pixels / 2) / pixels, at most 32767.
cvtout:	ld	hl,(blk)
	ld	de,4
	add	hl,de
	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	ld	hl,(blk+8)
co_loop:
	ld	a,b
	or	c
	ret	z
	push	bc
	ld	de,(xpix)
	call	px2ndc
	ld	de,(ypix)
	call	px2ndc
	pop	bc
	dec	bc
	jr	co_loop

; px2ndc: HL -> pixel word (converted in place), DE = pixels on that axis; HL advanced.
px2ndc:	push	hl
	ld	c,(hl)
	inc	hl
	ld	b,(hl)			; BC = pixel
	ld	(npix),de
	bit	7,b
	jr	nz,pn_zero		; negative: 0
	ld	h,b
	ld	l,c
	or	a
	sbc	hl,de
	jr	nc,pn_max		; pixel >= pixels: 32767
	ld	de,32768
	call	mul16			; DE:HL = pixel * 32768
	ld	bc,(npix)
	push	bc
	srl	b
	rr	c
	add	hl,bc			; + pixels / 2
	jr	nc,pn_div
	inc	de
pn_div:	pop	bc
	call	div32			; HL = DE:HL / BC
	bit	7,h
	jr	z,pn_store
pn_max:	ld	hl,32767
	jr	pn_store
pn_zero:
	ld	hl,0
pn_store:
	ex	de,hl
	pop	hl
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ret

; mul16: DE:HL = DE * BC (unsigned)
mul16:	ld	hl,0
	ld	a,16
mu_loop:
	add	hl,hl
	rl	e
	rl	d
	jr	nc,mu_next
	add	hl,bc
	jr	nc,mu_next
	inc	de
mu_next:
	dec	a
	jr	nz,mu_loop
	ret

; div32: HL = DE:HL / BC (unsigned; DE < BC so the quotient fits in 16 bits)
div32:	ld	a,16
dv_loop:
	add	hl,hl			; quotient/dividend low word left
	ex	de,hl
	adc	hl,hl			; remainder left, plus the bit shifted out
	jr	c,dv_sub		; 17-bit remainder: certainly >= BC
	or	a
	sbc	hl,bc
	jr	nc,dv_set
	add	hl,bc
	jr	dv_next
dv_sub:	or	a
	sbc	hl,bc
dv_set:	inc	e			; quotient bit
dv_next:
	ex	de,hl
	dec	a
	jr	nz,dv_loop
	ret

	include	"prl.inc"

; ===================================================================== data
blk:	defs	10			; CONTRL, INTIN, PTSIN, INTOUT, PTSOUT
xpix:	defw	640			; device size from Open Workstation
ypix:	defw	400
npix:	defw	0
nsign:	defb	0
olddma:	defw	80h
hasdma:	defb	0
prlptr:	defb	0
prltmp:	defb	0
prlfcb:	defs	36
tempxy:	defs	4*MAXPTS		; converted points
prlbuf:	equ	tempxy			; driver loads happen before any points are converted
gend:

driver:	equ	(gend + 0FFh) & 0FF00h	; the driver is loaded at the next page
