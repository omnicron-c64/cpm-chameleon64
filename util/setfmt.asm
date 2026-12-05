; SETFMT - choose the disk format of an SD image slot (A: .. D:)
;   SETFMT              show the format of each slot
;   SETFMT d: NAME      use format NAME for slot d (AUTO = by image size again)
; For images whose size does not tell the format: QX10 (same size as a
; Kaypro 4), C64 (C64 CP/M .d64, same as a plain CBM disk), APPLEPO (ProDOS
; order .po), or to override the automatic choice.  Lasts until a reset.

	org	100h
	ld	sp,stack
	ld	a,(5Ch)			; drive given?
	or	a
	jp	z,showall
	dec	a
	cp	4
	jp	nc,usage
	ld	(slot),a
	ld	a,(6Dh)			; format name given?
	cp	' '
	jp	z,showone
	ld	hl,names		; look it up
	ld	b,0
sf1:	push	hl
	push	bc
	ld	de,6Dh
	ld	b,8
sf2:	ld	a,(de)
	cp	(hl)
	jr	nz,sf3
	inc	hl
	inc	de
	djnz	sf2
sf3:	pop	bc
	pop	hl
	jr	z,sf4
	ld	de,8
	add	hl,de
	inc	b
	ld	a,b
	cp	NFMT
	jr	nz,sf1
	jp	usage
sf4:	ld	a,b			; set it: USERF 4, E = slot, D = format
	ld	(fmt),a
	ld	d,a
	ld	a,(slot)
	ld	e,a
	ld	c,4
	call	userf
	or	a
	jp	nz,nocore
	ld	a,(slot)		; reset that drive: logged in again on next use
	ld	b,a
	ld	hl,1
	inc	b
sf5:	dec	b
	jr	z,sf6
	add	hl,hl
	jr	sf5
sf6:	ex	de,hl
	ld	c,37
	call	5
	ld	a,(slot)
	call	pslot
	ld	de,s_set
	call	print
	ld	a,(fmt)
	call	pdesc
	ld	de,s_crlf
	call	print
	jp	0

showone: ld	a,(slot)
	call	show1
	jp	0
showall: ld	de,s_head
	call	print
	xor	a
sa1:	push	af
	call	show1
	pop	af
	inc	a
	cp	4
	jr	nz,sa1
	ld	de,s_names
	call	print
	jp	0

; one line for slot A: "B:  Kaypro 4  (set: QX-10)"
show1:	ld	(slot),a
	call	pslot
	ld	de,s_sp
	call	print
	ld	a,(slot)
	ld	e,a
	ld	c,5
	call	userf
	or	a
	jr	nz,nocore
	push	hl
	ld	a,l			; format in use (0 = not logged in yet)
	or	a
	jr	nz,sh1
	ld	de,s_notyet
	call	print
	jr	sh2
sh1:	call	pdesc
sh2:	pop	hl
	ld	a,h			; override
	or	a
	jr	z,sh3
	push	af
	ld	de,s_ovr
	call	print
	pop	af
	call	pdesc
	ld	e,')'
	ld	c,2
	call	5
sh3:	ld	de,s_crlf
	jp	print

nocore:	ld	de,s_nocore
	call	print
	jp	0
usage:	ld	de,s_usage
	call	print
	ld	de,s_names
	call	print
	jp	0

; "X:" for slot A
pslot:	add	a,'A'
	ld	e,a
	ld	c,2
	call	5
	ld	e,':'
	ld	c,2
	jp	5
; description of format A
pdesc:	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,desc
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
print:	ld	c,9
	jp	5

; BIOS user function: (0001h) + 57h
userf:	push	de
	ld	hl,(1)
	ld	de,57h
	add	hl,de
	pop	de
	jp	(hl)

NFMT:	equ	11
names:	defb	"AUTO    NATIVE  KAYPRO2 KAYPRO4 QX10    C128    "
	defb	"C1581   C64     APPLE   APPLEPO IBM8    "
desc:	defw	d0, d1, d2, d3, d4, d5, d6, d7, d8, d9, d10
d0:	defb	"auto$"
d1:	defb	"native 8 MB$"
d2:	defb	"Kaypro II$"
d3:	defb	"Kaypro 4$"
d4:	defb	"Epson QX-10$"
d5:	defb	"C128 CP/M .d64/.d71$"
d6:	defb	"C128 CP/M 1581 .d81$"
d7:	defb	"C64 CP/M .d64$"
d8:	defb	"Apple II Softcard (DOS order)$"
d9:	defb	"Apple II Softcard (ProDOS order)$"
d10:	defb	"IBM 3740 8-inch SSSD$"
s_head:	defb	"Slot formats:",0Dh,0Ah,"$"
s_sp:	defb	"  $"
s_notyet: defb	"(not logged in / empty)$"
s_ovr:	defb	"  (set: $"
s_set:	defb	" format set to $"
s_crlf:	defb	0Dh,0Ah,"$"
s_nocore: defb	"The BIOS does not support SETFMT (BIOS v1.2 or later needed).",0Dh,0Ah,"$"
s_usage: defb	"usage: SETFMT            show the formats",0Dh,0Ah
	defb	"       SETFMT d: NAME    use format NAME for slot d (A: .. D:)",0Dh,0Ah,"$"
s_names: defb	"Formats: AUTO NATIVE KAYPRO2 KAYPRO4 QX10 C128 C1581 C64 APPLE APPLEPO IBM8",0Dh,0Ah,"$"
slot:	defb	0
fmt:	defb	0
	defs	64,0
stack:
