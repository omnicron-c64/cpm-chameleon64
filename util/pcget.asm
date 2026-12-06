; PCGET - copy files from the PC to CP/M over the USB serial link (core v0.6p5+).
; ChamModem on the PC serves its folder (default ~/ChamFiles) while it is in command
; mode. Wildcards work; a drive on the name, or a second argument, says where the
; files go:   PCGET NOEL.COM    PCGET *.COM B:    PCGET B:*.TXT
; A file is received as NAME.$$$ and renamed when it is complete, replacing the old one.
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

	org	100h
	ld	sp,STACK
	ld	a,(5Dh)
	cp	' '
	ld	de,s_use
	jp	z,fail
	call	xinit
	ld	a,(5Ch)			; destination drive
	or	a
	jr	nz,pg0
	ld	a,(6Ch)
pg0:	ld	(ddrv),a
	ld	hl,5Dh			; the pattern, "*" already made "?" by the CCP
	ld	de,pat
	ld	bc,11
	ldir
	ld	hl,0
	ld	(idx),hl

next:	ld	hl,(idx)		; ask for the idx-th matching name
	ld	(TXBUF),hl
	ld	hl,pat
	ld	de,TXBUF+2
	ld	bc,11
	ldir
	ld	hl,13
	ld	(tlen),hl
	ld	a,'L'
	call	request
	cp	'N'
	ld	de,s_bad
	jp	nz,fail
	ld	hl,(rlen)
	ld	a,h
	or	l
	jr	z,done
	ld	hl,RXBUF
	ld	de,fname
	ld	bc,11
	ldir
	ld	hl,(idx)
	inc	hl
	ld	(idx),hl
	call	getfile
	jr	next

done:	ld	hl,(idx)
	ld	a,h
	or	l
	ld	de,s_none
	jp	z,fail
	call	crlf
	ld	hl,(idx)
	call	pdec
	ld	de,s_done
	call	pstr
	jp	0

; ----- one file: fname to (ddrv)
getfile:
	call	crlf
	ld	hl,fname
	call	pname
	ld	a,' '
	call	pchar
	ld	hl,ofcb
	ld	de,fname
	call	setfcb
	ld	hl,tfcb
	ld	de,fname
	call	setfcb
	ld	a,'$'
	ld	(tfcb+9),a
	ld	(tfcb+10),a
	ld	(tfcb+11),a
	ld	de,tfcb
	ld	c,19			; delete an old NAME.$$$
	call	BDOS
	ld	de,tfcb
	ld	c,22			; make
	call	BDOS
	inc	a
	ld	de,s_mkerr
	jp	z,fail
	ld	hl,deltmp
	ld	(onfail),hl
	ld	hl,0
	ld	(blk),hl

gf1:	ld	hl,(blk)		; read 1 KB block blk
	ld	(TXBUF),hl
	ld	hl,13
	call	txname
	ld	a,'R'
	call	request
	cp	'D'
	ld	de,s_bad
	jp	nz,fail
	ld	hl,(rlen)		; whole records (rlen / 128)
	add	hl,hl
	ld	b,h
	ld	hl,RXBUF
gf2:	ld	a,b
	or	a
	jr	z,gf3
	push	bc
	push	hl
	ex	de,hl
	ld	c,26			; DMA
	call	BDOS
	ld	de,tfcb
	ld	c,21			; write sequential
	call	BDOS
	pop	hl
	pop	bc
	or	a
	ld	de,s_full
	jp	nz,fail
	ld	de,128
	add	hl,de
	dec	b
	jr	gf2
gf3:	ld	hl,(rlen)
	ld	a,h
	or	l
	jr	z,gf4			; nothing in this block: the end
	ld	hl,(blk)
	inc	hl
	ld	(blk),hl
	call	pdot
	ld	a,(rlen+1)		; a full block (1024): more may follow
	cp	4
	jr	z,gf1

gf4:	ld	de,tfcb
	ld	c,16			; close
	call	BDOS
	inc	a
	ld	de,s_clerr
	jp	z,fail
	ld	de,ofcb
	ld	c,19			; delete the old file
	call	BDOS
	inc	a
	jr	nz,gf5
	ld	a,h			; not there is fine; read-only is not
	or	a
	ld	de,s_ro
	jp	nz,fail
gf5:	ld	hl,tfcb			; rename NAME.$$$ to NAME
	ld	de,rfcb
	ld	bc,12
	ldir
	ld	hl,ofcb
	ld	de,rfcb+16
	ld	bc,12
	ldir
	ld	de,rfcb
	ld	c,23
	call	BDOS
	inc	a
	ld	de,s_renerr
	jp	z,fail
	ld	hl,0
	ld	(onfail),hl
	ld	a,' '
	call	pchar
	ld	hl,(blk)
	call	pdec
	ld	a,'K'
	jp	pchar

deltmp:	ld	de,tfcb			; after a failure: drop NAME.$$$
	ld	c,19
	jp	BDOS

	include	"pcxfer.inc"

s_use:	defm	'PCGET name.ext [d:] - copy files from the PC (ChamModem) to CP/M',13,10
	defm	'  PCGET NOEL.COM   PCGET *.COM B:   PCGET B:*.TXT$'
s_none:	defm	'No matching file in the PC folder$'
s_done:	defm	' file(s) copied$'
s_mkerr: defm	'Cannot create the file (directory full?)$'
s_full:	defm	'Disk full$'
s_clerr: defm	'Cannot close the file$'
s_ro:	defm	'Cannot replace the old file (read-only?)$'
s_renerr: defm	'Cannot rename the received file$'
pat:	defs	11
