; PCPUT - copy files from CP/M to the PC over the USB serial link (core v0.6p5+).
; ChamModem on the PC keeps them in its folder (default ~/ChamFiles), replacing files
; of the same name; text files (.TXT, .ASM, .BAS, ...) are cut at their ^Z.
;   PCPUT NOTES.TXT    PCPUT *.ASM    PCPUT B:*.*
;
; Copyright (C) 2026 omnicron-c64. GPL-3.0-or-later.

MAXN:	equ	255			; files per run

	org	100h
	ld	sp,STACK
	ld	a,(5Dh)
	cp	' '
	ld	de,s_use
	jp	z,fail
	call	xinit
	ld	a,(5Ch)			; source drive
	ld	(ddrv),a

	ld	de,80h			; collect the names first: other BDOS calls
	ld	c,26			; would end the directory search
	call	BDOS
	xor	a
	ld	(5Ch+12),a
	ld	(5Ch+13),a
	ld	(5Ch+14),a
	ld	hl,NAMES
	ld	(nptr),hl
	ld	hl,0
	ld	(nfiles),hl
	ld	de,5Ch
	ld	c,17			; search first
	call	BDOS
srch:	cp	4
	jr	nc,sdone
	rrca				; entry A at 80h + 32*A, name at +1
	rrca
	rrca
	add	a,81h
	ld	l,a
	ld	h,0
	ld	de,(nptr)
	ld	b,11
cp1:	ld	a,(hl)
	and	7Fh
	ld	(de),a
	inc	hl
	inc	de
	djnz	cp1
	ld	(nptr),de
	ld	hl,(nfiles)
	inc	hl
	ld	(nfiles),hl
	ld	a,l
	cp	MAXN
	jr	z,sdone
	ld	c,18			; search next
	call	BDOS
	jr	srch

sdone:	ld	hl,(nfiles)
	ld	a,h
	or	l
	ld	de,s_none
	jp	z,fail
	ld	hl,NAMES
	ld	(nptr),hl
	ld	hl,0
	ld	(idx),hl
pl:	ld	hl,(nptr)
	ld	de,fname
	ld	bc,11
	ldir
	ld	(nptr),hl
	call	putfile
	ld	hl,(idx)
	inc	hl
	ld	(idx),hl
	ld	de,(nfiles)
	or	a
	sbc	hl,de
	jr	nz,pl
	call	crlf
	ld	hl,(idx)
	call	pdec
	ld	de,s_done
	call	pstr
	jp	0

; ----- one file: fname on (ddrv)
putfile:
	call	crlf
	ld	hl,fname
	call	pname
	ld	a,' '
	call	pchar
	ld	hl,ofcb
	ld	de,fname
	call	setfcb
	ld	de,ofcb
	ld	c,15			; open
	call	BDOS
	inc	a
	ld	de,s_operr
	jp	z,fail
	ld	hl,11			; the PC opens NAME.part
	call	txnam0
	ld	a,'C'
	call	request
	cp	'K'
	ld	de,s_bad
	jp	nz,fail
	ld	hl,abort
	ld	(onfail),hl
	ld	hl,0
	ld	(blk),hl

pf1:	xor	a			; up to 8 records after the block number
	ld	(nrec),a
	ld	(eof),a
	ld	hl,TXBUF+2
	ld	b,8
pf2:	push	bc
	push	hl
	ex	de,hl
	ld	c,26			; DMA
	call	BDOS
	ld	de,ofcb
	ld	c,20			; read sequential
	call	BDOS
	pop	hl
	pop	bc
	or	a
	jr	z,pf3
	cp	1			; 1: end of file
	ld	de,s_rderr
	jp	nz,fail
	ld	(eof),a
	jr	pf4
pf3:	ld	de,128
	add	hl,de
	ld	a,(nrec)
	inc	a
	ld	(nrec),a
	djnz	pf2
pf4:	ld	a,(nrec)
	or	a
	jr	z,pf5
	ld	l,a			; length = 2 + 128 * nrec
	ld	h,0
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	inc	hl
	inc	hl
	ld	(tlen),hl
	ld	hl,(blk)
	ld	(TXBUF),hl
	ld	a,'W'
	call	request
	cp	'K'
	ld	de,s_bad
	jp	nz,fail
	ld	hl,(blk)
	inc	hl
	ld	(blk),hl
	call	pdot
pf5:	ld	a,(eof)
	or	a
	jr	z,pf1

	ld	hl,11			; done: the PC renames NAME.part
	call	txnam0
	ld	a,'F'
	call	request
	cp	'K'
	ld	de,s_bad
	jp	nz,fail
	ld	hl,0
	ld	(onfail),hl
	ld	a,' '
	call	pchar
	ld	hl,(blk)
	call	pdec
	ld	a,'K'
	jp	pchar

; the name alone at TXBUF, (tlen) = HL
txnam0:	ld	(tlen),hl
	ld	hl,fname
	ld	de,TXBUF
	ld	bc,11
	ldir
	ret

abort:	xor	a			; after a failure: the PC drops NAME.part
	ld	h,a
	ld	l,a
	ld	(tlen),hl
	ld	a,'A'
	ld	(ttype),a
	jp	sendpkt

	include	"pcxfer.inc"

s_use:	defm	'PCPUT name.ext - copy files from CP/M to the PC (ChamModem)',13,10
	defm	'  PCPUT NOTES.TXT   PCPUT *.ASM   PCPUT B:*.*$'
s_none:	defm	'No matching file$'
s_done:	defm	' file(s) copied$'
s_operr: defm	'Cannot open the file$'
s_rderr: defm	'Cannot read the file$'
nptr:	defw	0
nfiles:	defw	0
nrec:	defb	0
eof:	defb	0
