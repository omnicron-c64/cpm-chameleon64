; Chameleon CP/M core - boot ROM monitor (z80asm)
; Runs from the 4 KB ROM overlay at $0000. Stack and variables in common RAM.

VADDRL:	equ	80h
VADDRH:	equ	81h
VDATA:	equ	82h
CURL:	equ	83h
CURH:	equ	84h
VCTRL:	equ	85h
BSRCL:	equ	86h
BSRCH:	equ	87h
BCNTL:	equ	88h
BCNTH:	equ	89h
BCMD:	equ	8Ah
BFILL:	equ	8Bh
KSTAT:	equ	90h
KCODE:	equ	91h
KFLAG:	equ	92h
KROW0:	equ	98h
ROMCTL:	equ	0A0h
BANK:	equ	0A1h
TICK:	equ	0A2h
DSEL:	equ	0B0h
DLBA0:	equ	0B1h
DCMD:	equ	0B5h
DPTR:	equ	0B6h
DDATA:	equ	0B7h
DSIZE0:	equ	0B8h
LEDP:	equ	0F0h

; variables (common RAM, below the stack)
VARS:	equ	0FE00h
cur:	equ	VARS		; word: cursor position 0..1999
kmods:	equ	VARS+2		; bit0 shift, bit1 ctrl, bit2 caps (PS/2)
kprev:	equ	VARS+3		; 8 bytes: previous C64 matrix
lbuf:	equ	VARS+16		; 80 bytes: input line
argp:	equ	VARS+100	; word: parse pointer
dmpa:	equ	VARS+102	; word: next dump address
tmp:	equ	VARS+104	; scratch
STACK:	equ	0FFF0h

	org	0
	di
	ld	sp,STACK
	jp	start

	defs	38h-$,0FFh
	ei
	reti

	defs	66h-$,0FFh
	retn

start:	ld	a,1
	out	(LEDP),a
	call	cls
	ld	hl,0
	ld	(dmpa),hl
	xor	a
	ld	(kmods),a
	ld	hl,kprev		; nothing pressed yet
	ld	b,8
kpi:	ld	(hl),0FFh
	inc	hl
	djnz	kpi
	ld	hl,banner
	call	puts
	call	memtest
	call	dstat
prompt:	ld	hl,s_prompt
	call	puts
	call	getline
	ld	hl,lbuf
	ld	(argp),hl
	call	skipsp
	ld	a,(hl)
	or	a
	jr	z,prompt
	inc	hl
	ld	(argp),hl
	and	0DFh			; upper case
	cp	'D'
	jp	z,c_dump
	cp	'M'
	jp	z,c_mod
	cp	'G'
	jp	z,c_go
	cp	'R'
	jp	z,c_read
	cp	'W'
	jp	z,c_write
	cp	'S'
	jp	z,c_stat
	cp	'K'
	jp	z,c_keys
	cp	'B'
	jp	z,c_boot
	cp	'H'
	jp	z,c_help
	cp	'?'-20h			; '?' with bit 5 cleared
	jp	z,c_help
	ld	hl,s_what
	call	puts
	jr	prompt

; ------------------------------------------------------------ commands
c_help:	ld	hl,s_help
	call	puts
	jp	prompt

c_dump:	call	gethex			; D [addr]
	jr	c,cd1
	ld	(dmpa),hl
cd1:	ld	hl,(dmpa)
	ld	c,16			; 16 lines of 16 bytes
cd2:	call	crlf
	call	phex16
	ld	a,':'
	call	putc
	push	hl
	ld	b,16
cd3:	ld	a,' '
	call	putc
	ld	a,(hl)
	call	phex8
	inc	hl
	djnz	cd3
	ld	a,' '
	call	putc
	ld	a,' '
	call	putc
	pop	hl
	ld	b,16
cd4:	ld	a,(hl)
	cp	20h
	jr	c,cd5
	cp	7Fh
	jr	c,cd6
cd5:	ld	a,'.'
cd6:	call	putc
	inc	hl
	djnz	cd4
	dec	c
	jr	nz,cd2
	ld	(dmpa),hl
	jp	prompt

c_mod:	call	gethex			; M addr bb bb ...
	jp	c,err
	ex	de,hl
cm1:	push	de
	call	gethex
	pop	de
	jp	c,prompt
	ld	a,l
	ld	(de),a
	inc	de
	jr	cm1

c_go:	call	gethex			; G addr
	jp	c,err
	jp	(hl)

c_stat:	call	dstat
	jp	prompt

; R d lba addr  - read one 512-byte block into memory
c_read:	call	dargs
	jp	c,err
	ld	a,1
	call	dcmd
	jp	c,derr
	call	bufaddr
	ld	a,0
	out	(DPTR),a
	ld	bc,512
cr1:	in	a,(DDATA)
	ld	(hl),a
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,cr1
	ld	hl,s_ok
	call	puts
	jp	prompt

; W d lba addr  - write one 512-byte block from memory
c_write: call	dargs
	jp	c,err
	call	bufaddr
	ld	a,0
	out	(DPTR),a
	ld	bc,512
cw1:	ld	a,(hl)
	out	(DDATA),a
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,cw1
	ld	a,2
	call	dcmd
	jp	c,derr
	ld	hl,s_ok
	call	puts
	jp	prompt

; K - show raw keyboard events until RUN/STOP or ESC
c_keys:	ld	hl,s_keys
	call	puts
ck1:	in	a,(KSTAT)
	rrca
	jr	nc,ck2
	call	crlf
	ld	a,'P'
	call	putc
	in	a,(KFLAG)
	call	phex8
	ld	a,' '
	call	putc
	in	a,(KCODE)
	push	af
	call	phex8
	pop	af
	cp	76h			; PS/2 ESC
	jp	z,prompt
	jr	ck1
ck2:	ld	c,KROW0
	ld	hl,tmp
	ld	b,8
ck3:	in	a,(c)
	ld	(hl),a
	inc	hl
	inc	c
	djnz	ck3
	ld	a,(tmp+7)		; RUN/STOP = PB7, PA7
	bit	7,a
	jp	z,prompt
	ld	hl,tmp			; print matrix if any key down
	ld	b,8
	ld	a,0FFh
ck4:	and	(hl)
	inc	hl
	djnz	ck4
	cp	0FFh
	jr	z,ck1
	call	crlf
	ld	a,'C'
	call	putc
	ld	hl,tmp
	ld	b,8
ck5:	ld	a,' '
	call	putc
	ld	a,(hl)
	call	phex8
	inc	hl
	djnz	ck5
	ld	b,0			; crude delay
ck6:	ex	(sp),hl
	ex	(sp),hl
	djnz	ck6
	jr	ck1

; B - boot CP/M 3: load CPM3.SYS from drive A blocks 0..63 (the reserved tracks)
;   staging: bank 15, $1000-$8FFF (above the ROM overlay)
;   header:  +0 resident top page, +1 resident pages, +2 banked top page,
;            +3 banked pages, +4/5 entry; records start at +256, each part
;            stored top-down (as DRI's CPMLDR loads it)
STAGE:	equ	1000h
BOUNCE:	equ	0C100h			; 128-byte bounce buffer in common RAM
TRAMP:	equ	0C080h			; trampoline: OUT ($A0),A / JP entry
c_boot:	ld	sp,0C200h		; stack low in common RAM, clear of CP/M
	ld	hl,s_boot
	call	puts
	xor	a
	out	(DSEL),a
	ld	a,15
	out	(BANK),a
	ld	hl,STAGE
	ld	de,0			; LBA
cb1:	ld	a,e
	out	(DLBA0),a
	ld	a,d
	out	(DLBA0+1),a
	xor	a
	out	(DLBA0+2),a
	out	(DLBA0+3),a
	ld	a,1
	call	dcmd
	jp	c,cb_err
	xor	a
	out	(DPTR),a
	ld	c,DDATA
	ld	b,0
	inir
	inir
	inc	de
	ld	a,e
	cp	64
	jr	nz,cb1
	ld	a,(STAGE+1)		; sanity: resident length must be non-zero
	or	a
	jp	z,cb_bad
	; resident part -> common memory, top-down
	ld	hl,STAGE+256		; source
	ld	a,(STAGE)
	ld	d,a
	ld	e,0			; DE = top of resident part
	ld	a,(STAGE+1)
	add	a,a
	ld	b,a			; records
cb2:	push	bc
	ex	de,hl
	ld	bc,-128
	add	hl,bc
	ex	de,hl			; DE -= 128
	push	de
	ld	bc,128
	ldir				; bank 15 -> common
	pop	de
	pop	bc
	djnz	cb2
	; banked part -> bank 0, top-down, through the common bounce buffer
	ld	a,(STAGE+3)
	or	a
	jr	z,cb4
	add	a,a
	ld	b,a
	ld	a,(STAGE+2)
	ld	d,a
	ld	e,0
cb3:	push	bc
	ex	de,hl
	ld	bc,-128
	add	hl,bc
	ex	de,hl
	push	de
	ld	a,15
	out	(BANK),a
	ld	de,BOUNCE
	ld	bc,128
	ldir				; bank 15 -> bounce (HL advances)
	pop	de
	push	hl
	push	de
	xor	a
	out	(BANK),a
	ld	hl,BOUNCE
	ld	bc,128
	ldir				; bounce -> bank 0
	pop	de
	pop	hl
	pop	bc
	djnz	cb3
cb4:	ld	a,15
	out	(BANK),a
	ld	hl,(STAGE+4)		; entry
	ld	(TRAMP+3),hl
	xor	a
	out	(BANK),a
	ld	a,0D3h			; OUT (n),A
	ld	(TRAMP),a
	ld	a,ROMCTL
	ld	(TRAMP+1),a
	ld	a,0C3h			; JP nn
	ld	(TRAMP+2),a
	ld	a,1			; ROM off, bank 0 stays selected
	jp	TRAMP
cb_err:	ld	sp,STACK
	xor	a
	out	(BANK),a
	jp	derr
cb_bad:	ld	sp,STACK
	xor	a
	out	(BANK),a
	ld	hl,s_nosys
	call	puts
	jp	prompt

err:	ld	hl,s_err
	call	puts
	jp	prompt

derr:	ld	hl,s_derr
	call	puts
	jp	prompt

; ------------------------------------------------------------ disk helpers
; parse "d lba addr": drive -> DSEL, lba -> LBA regs, addr -> (tmp)
dargs:	call	gethex
	ret	c
	ld	a,l
	and	3
	out	(DSEL),a
	call	gethex
	ret	c
	ld	a,l
	out	(DLBA0),a
	ld	a,h
	out	(DLBA0+1),a
	xor	a
	out	(DLBA0+2),a
	out	(DLBA0+3),a
	call	gethex
	ret	c
	ld	(tmp),hl
	or	a
	ret
bufaddr: ld	hl,(tmp)
	ret

; A = command (1 read, 2 write); returns CY on error
dcmd:	out	(DCMD),a
dc1:	in	a,(DCMD)
	rrca
	jr	c,dc1
	rrca				; bit1 error
	ret

; show mounted drives and sizes
dstat:	ld	hl,s_drv
	call	puts
	ld	b,0
ds1:	ld	a,b
	out	(DSEL),a
	ld	a,' '
	call	putc
	ld	a,b
	add	a,'A'
	call	putc
	ld	a,':'
	call	putc
	in	a,(DCMD)		; mounted drives in bits 7..4
	rrca
	rrca
	rrca
	rrca
	and	0Fh
	ld	c,a
	ld	a,b
	or	a
	jr	z,ds3
ds2:	srl	c
	dec	a
	jr	nz,ds2
ds3:	bit	0,c
	jr	z,ds7
	in	a,(DSIZE0+1)
	ld	h,a
	in	a,(DSIZE0)
	ld	l,a
	call	phex16
	ld	a,'b'
	call	putc
	jr	ds8
ds7:	ld	a,'-'
	call	putc
ds8:	inc	b
	ld	a,b
	cp	4
	jr	nz,ds1
	ret

; ------------------------------------------------------------ memory test
memtest: ld	hl,s_mem
	call	puts
	; bank 0: $1000-$FDFF pattern test
	ld	hl,1000h
mt1:	ld	a,h
	xor	l
	xor	55h
	ld	(hl),a
	inc	hl
	ld	a,h
	cp	0FEh
	jr	nz,mt1
	ld	hl,1000h
mt2:	ld	a,h
	xor	l
	xor	55h
	cp	(hl)
	jr	nz,mtf
	inc	hl
	ld	a,h
	cp	0FEh
	jr	nz,mt2
	; banks: write bank number at $4000 of banks 0-15, then check
	ld	b,16
mt3:	ld	a,b
	dec	a
	out	(BANK),a
	ld	(4000h),a
	djnz	mt3
	ld	b,16
mt4:	ld	a,b
	dec	a
	out	(BANK),a
	ld	c,a
	ld	a,(4000h)
	cp	c
	jr	nz,mtb
	djnz	mt4
	xor	a
	out	(BANK),a
	ld	hl,s_memok
	jp	puts
mtf:	push	hl
	ld	hl,s_memf
	call	puts
	pop	hl
	call	phex16
	ret
mtb:	xor	a
	out	(BANK),a
	ld	hl,s_bankf
	call	puts
	ld	a,c
	call	phex8
	ret

; ------------------------------------------------------------ line input
getline: ld	hl,lbuf
	ld	b,0
gl1:	call	getc
	cp	0Dh
	jr	z,gl3
	cp	08h
	jr	z,gl2
	cp	7Fh
	jr	z,gl2
	cp	20h
	jr	c,gl1
	ld	c,a
	ld	a,b
	cp	78
	jr	nc,gl1
	ld	a,c
	ld	(hl),a
	inc	hl
	inc	b
	call	putc
	jr	gl1
gl2:	ld	a,b
	or	a
	jr	z,gl1
	dec	hl
	dec	b
	ld	a,08h
	call	putc
	ld	a,' '
	call	putc
	ld	a,08h
	call	putc
	jr	gl1
gl3:	ld	(hl),0
	ret

skipsp:	ld	hl,(argp)
sk1:	ld	a,(hl)
	cp	' '
	ret	nz
	inc	hl
	ld	(argp),hl
	jr	sk1

; parse hex number at argp -> HL; CY if none
gethex:	call	skipsp
	ld	hl,(argp)
	ex	de,hl
	ld	hl,0
	ld	c,0			; digit count
gh1:	ld	a,(de)
	call	hexval
	jr	c,gh2
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	or	l
	ld	l,a
	inc	de
	inc	c
	jr	gh1
gh2:	ex	de,hl
	ld	(argp),hl
	ex	de,hl
	ld	a,c
	or	a
	scf
	ret	z
	or	a
	ret

hexval:	cp	'0'
	ret	c
	cp	'9'+1
	jr	c,hv1
	and	0DFh
	cp	'A'
	ret	c
	cp	'F'+1
	ccf
	ret	c
	sub	7
hv1:	sub	'0'
	or	a
	ret

; ------------------------------------------------------------ keyboard
; getc: wait for a key from PS/2 or the C64 keyboard, return ASCII in A
getc:	push	bc
	push	de
	push	hl
gc1:	in	a,(KSTAT)
	rrca
	jr	c,gc_ps2
	call	c64scan
	jr	nc,gc1
	jr	gcx
gc_ps2:	in	a,(KFLAG)
	ld	d,a			; bit7 pressed, bit6 extended
	in	a,(KCODE)
	ld	e,a
	call	ps2key
	jr	nc,gc1
gcx:	pop	hl
	pop	de
	pop	bc
	ret

; PS/2 set 2: D=flags, E=code -> CY + A=ASCII when a character results
ps2key:	ld	a,e
	ld	hl,kmods
	cp	12h			; left shift
	jr	z,pk_sh
	cp	59h			; right shift
	jr	z,pk_sh
	cp	14h			; ctrl
	jr	z,pk_ct
	bit	7,d
	jr	z,pk_no			; ignore other releases
	cp	58h			; caps lock
	jr	z,pk_cl
	bit	6,d
	jr	nz,pk_ext
	cp	80h
	jr	nc,pk_no
	ld	c,a
	ld	b,0
	ld	hl,ps2_lo
	ld	a,(kmods)
	bit	0,a
	jr	z,pk1
	ld	hl,ps2_hi
pk1:	add	hl,bc
	ld	a,(hl)
	or	a
	jr	z,pk_no
	ld	c,a
	ld	a,(kmods)
	bit	2,a			; caps lock: swap case of letters
	jr	z,pk2
	ld	a,c
	and	0DFh
	cp	'A'
	jr	c,pk2
	cp	'Z'+1
	jr	nc,pk2
	ld	a,c
	xor	20h
	ld	c,a
pk2:	ld	a,(kmods)
	bit	1,a
	ld	a,c
	jr	z,pk_yes
	and	1Fh			; ctrl
pk_yes:	scf
	ret
pk_no:	or	a
	ret
pk_sh:	ld	a,(hl)
	res	0,a
	bit	7,d
	jr	z,pk_s1
	set	0,a
pk_s1:	ld	(hl),a
	or	a
	ret
pk_ct:	ld	a,(hl)
	res	1,a
	bit	7,d
	jr	z,pk_s1
	set	1,a
	jr	pk_s1
pk_cl:	ld	a,(hl)
	xor	4
	ld	(hl),a
	or	a
	ret
pk_ext:	cp	74h			; right  -> ^D
	ld	c,04h
	jr	z,pk_e
	cp	6Bh			; left   -> ^S
	ld	c,13h
	jr	z,pk_e
	cp	75h			; up     -> ^E
	ld	c,05h
	jr	z,pk_e
	cp	72h			; down   -> ^X
	ld	c,18h
	jr	z,pk_e
	cp	71h			; delete -> DEL
	ld	c,7Fh
	jr	z,pk_e
	cp	5Ah			; keypad enter
	ld	c,0Dh
	jr	z,pk_e
	jr	pk_no
pk_e:	ld	a,c
	scf
	ret

; C64 matrix: scan once; CY + A=ASCII on a new key press
c64scan: ld	c,KROW0
	ld	hl,tmp
	ld	b,8
cs1:	in	a,(c)
	ld	(hl),a
	inc	hl
	inc	c
	djnz	cs1
	; modifiers: LSHIFT PB7/PA1, RSHIFT PB4/PA6, CTRL PB2/PA7
	ld	e,0
	ld	a,(tmp+7)
	bit	1,a
	jr	nz,cs2
	set	0,e
cs2:	ld	a,(tmp+4)
	bit	6,a
	jr	nz,cs3
	set	0,e
cs3:	ld	a,(tmp+2)
	bit	7,a
	jr	nz,cs4
	set	1,e
cs4:	; find a key that is down now and was up before (ignore modifiers)
	ld	d,0			; d = PB row
	ld	hl,tmp
	ld	ix,kprev
cs5:	ld	a,(ix+0)		; previous (1 = up)
	cpl
	or	(hl)			; up now OR down before -> not new
	ld	c,a
	ld	a,(hl)
	ld	(ix+0),a		; remember
	ld	a,c
	cp	0FFh
	jr	nz,cs7
cs6:	inc	hl
	inc	ix
	inc	d
	ld	a,d
	cp	8
	jr	nz,cs5
	or	a
	ret
cs7:	ld	b,0			; b = PA column of first new key
cs8:	rrca
	jr	nc,cs9
	inc	b
	jr	cs8
cs9:	; index = PB*8 + PA
	ld	a,d
	add	a,a
	add	a,a
	add	a,a
	add	a,b
	ld	c,a
	; skip modifier keys
	cp	7*8+1			; LSHIFT
	jr	z,cs6r
	cp	4*8+6			; RSHIFT
	jr	z,cs6r
	cp	2*8+7			; CTRL
	jr	z,cs6r
	cp	5*8+7			; C=
	jr	z,cs6r
	ld	b,0
	ld	hl,c64_lo
	bit	0,e
	jr	z,cs10
	ld	hl,c64_hi
cs10:	add	hl,bc
	ld	a,(hl)
	or	a
	jr	z,cs6r
	bit	1,e
	jr	z,cs11
	and	1Fh
cs11:	; finish copying the rest of the matrix into kprev
	push	af
cs12:	inc	ix
	inc	d
	ld	a,d
	cp	8
	jr	z,cs13
	ld	hl,tmp
	ld	b,0
	ld	c,d
	add	hl,bc
	ld	a,(hl)
	ld	(ix+0),a
	jr	cs12
cs13:	pop	af
	scf
	ret
cs6r:	ld	hl,tmp			; restore hl for the row loop
	ld	b,0
	ld	c,d
	add	hl,bc
	jr	cs6

; ------------------------------------------------------------ screen
cls:	xor	a
	out	(VADDRL),a
	out	(VADDRH),a
	ld	a,' '
	out	(BFILL),a
	ld	a,0D0h			; 2000 = $7D0
	out	(BCNTL),a
	ld	a,07h
	out	(BCNTH),a
	ld	a,1
	out	(BCMD),a
	call	bwait
	xor	a			; attributes $800..
	out	(VADDRL),a
	ld	a,08h
	out	(VADDRH),a
	xor	a
	out	(BFILL),a
	ld	a,0D0h
	out	(BCNTL),a
	ld	a,07h
	out	(BCNTH),a
	ld	a,1
	out	(BCMD),a
	call	bwait
	ld	hl,0
	ld	(cur),hl
	jp	setcur

bwait:	in	a,(BCMD)
	rrca
	jr	c,bwait
	ret

setcur:	ld	hl,(cur)
	ld	a,l
	out	(CURL),a
	ld	a,h
	out	(CURH),a
	ret

crlf:	ld	a,0Dh
	call	putc
	ld	a,0Ah
	; fall through
putc:	push	af
	push	bc
	push	de
	push	hl
	ld	hl,(cur)
	cp	0Dh
	jr	z,pc_cr
	cp	0Ah
	jr	z,pc_lf
	cp	08h
	jr	z,pc_bs
	ld	c,a
	ld	a,l
	out	(VADDRL),a
	ld	a,h
	out	(VADDRH),a
	ld	a,c
	out	(VDATA),a
	inc	hl
	ld	de,2000
	or	a
	push	hl
	sbc	hl,de
	pop	hl
	jr	c,pc_done
	ld	hl,1920			; wrapped past the end: scroll, column 0 of last line
	call	scroll
	jr	pc_done
pc_cr:	; column 0 of the current line
	ld	de,80
	ld	c,0
pcr1:	or	a
	sbc	hl,de
	jr	c,pcr2
	inc	c
	jr	pcr1
pcr2:	ld	h,0
	ld	l,c
	call	mul80
	jr	pc_done
pc_lf:	ld	de,80
	add	hl,de
	push	hl
	ld	de,2000
	or	a
	sbc	hl,de
	pop	hl
	jr	c,pc_done
	ld	de,80
	or	a
	sbc	hl,de
	call	scroll
	jr	pc_done
pc_bs:	ld	a,h
	or	l
	jr	z,pc_done
	dec	hl
pc_done: ld	(cur),hl
	call	setcur
	pop	hl
	pop	de
	pop	bc
	pop	af
	ret

; HL = L * 80
mul80:	ld	h,0
	add	hl,hl			; *2
	add	hl,hl			; *4
	add	hl,hl			; *8
	add	hl,hl			; *16
	ld	d,h
	ld	e,l
	add	hl,hl			; *32
	add	hl,hl			; *64
	add	hl,de			; *80
	ret

; scroll up one line with the copy engine, blank the last line
scroll:	push	hl
	xor	a			; dest 0
	out	(VADDRL),a
	out	(VADDRH),a
	ld	a,80			; src 80
	out	(BSRCL),a
	xor	a
	out	(BSRCH),a
	ld	a,80h			; 1920 = $780
	out	(BCNTL),a
	ld	a,07h
	out	(BCNTH),a
	ld	a,2
	out	(BCMD),a
	call	bwait
	ld	a,' '			; VADDR is now 1920
	out	(BFILL),a
	ld	a,80
	out	(BCNTL),a
	xor	a
	out	(BCNTH),a
	ld	a,1
	out	(BCMD),a
	call	bwait
	pop	hl
	ret

puts:	ld	a,(hl)
	or	a
	ret	z
	call	putc
	inc	hl
	jr	puts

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
	jp	putc

; ------------------------------------------------------------ text
banner:	defb	"Chameleon CP/M core - boot monitor v0.1",0Dh,0Ah
	defb	"Z80 (T80) at 4.2 MHz, 80x25 display, SD disk images",0Dh,0Ah,0
s_mem:	defb	0Dh,0Ah,"RAM test: ",0
s_memok: defb	"64K + 16 banks OK",0
s_memf:	defb	"FAILED at ",0
s_bankf: defb	"bank FAILED: ",0
s_drv:	defb	0Dh,0Ah,"Disks:",0
s_prompt: defb	0Dh,0Ah,"> ",0
s_what:	defb	0Dh,0Ah,"? (H for help)",0
s_err:	defb	0Dh,0Ah,"syntax error",0
s_derr:	defb	0Dh,0Ah,"disk error (no image?)",0
s_ok:	defb	0Dh,0Ah,"ok",0
s_keys:	defb	0Dh,0Ah,"Key test: press keys, ESC / RUN-STOP to exit",0
s_boot:	defb	0Dh,0Ah,"Booting CP/M 3 from drive A...",0Dh,0Ah,0
s_nosys: defb	0Dh,0Ah,"no CP/M system on drive A",0
s_help:	defb	0Dh,0Ah,"D [addr]        dump 256 bytes"
	defb	0Dh,0Ah,"M addr bb ..    modify memory"
	defb	0Dh,0Ah,"G addr          jump"
	defb	0Dh,0Ah,"R d lba addr    read 512-byte block from drive d (0-3)"
	defb	0Dh,0Ah,"W d lba addr    write 512-byte block"
	defb	0Dh,0Ah,"S               disk status"
	defb	0Dh,0Ah,"K               keyboard test"
	defb	0Dh,0Ah,"B               boot CP/M 3 from drive A",0

; ------------------------------------------------------------ key tables
; PS/2 scan code set 2 -> ASCII, codes 00-7F
ps2_lo:	defb	0,0,0,0,0,0,0,0,0,0,0,0,0,09h,'`',0
	defb	0,0,0,0,0,'q','1',0,0,0,'z','s','a','w','2',0
	defb	0,'c','x','d','e','4','3',0,0,' ','v','f','t','r','5',0
	defb	0,'n','b','h','g','y','6',0,0,0,'m','j','u','7','8',0
	defb	0,',','k','i','o','0','9',0,0,'.','/','l',';','p','-',0
	defb	0,0,27h,0,'[','=',0,0,0,0,0Dh,']',0,5Ch,0,0
	defb	0,0,0,0,0,0,08h,0,0,'1',0,'4','7',0,0,0
	defb	'0','.','2','5','6','8',1Bh,0,0,'+','3','-','*','9',0,0
ps2_hi:	defb	0,0,0,0,0,0,0,0,0,0,0,0,0,09h,'~',0
	defb	0,0,0,0,0,'Q','!',0,0,0,'Z','S','A','W','@',0
	defb	0,'C','X','D','E','$','#',0,0,' ','V','F','T','R','%',0
	defb	0,'N','B','H','G','Y','^',0,0,0,'M','J','U','&','*',0
	defb	0,'<','K','I','O',')','(',0,0,'>','?','L',':','P','_',0
	defb	0,0,22h,0,'{','+',0,0,0,0,0Dh,'}',0,'|',0,0
	defb	0,0,0,0,0,0,08h,0,0,'1',0,'4','7',0,0,0
	defb	'0','.','2','5','6','8',1Bh,0,0,'+','3','-','*','9',0,0

; C64 matrix -> ASCII, index PB*8+PA
;        PA0   PA1  PA2  PA3  PA4  PA5  PA6  PA7
c64_lo:	defb	08h,  '3', '5', '7', '9', '+', 5Ch,'1'	; PB0: DEL 3 5 7 9 + pound 1
	defb	0Dh,  'w', 'r', 'y', 'i', 'p', '*', '_'	; PB1: RET W R Y I P * left-arrow
	defb	04h,  'a', 'd', 'g', 'j', 'l', ';', 0	; PB2: CRSR-RT A D G J L ; CTRL
	defb	0,    '4', '6', '8', '0', '-', 0Ch,'2'	; PB3: F7 4 6 8 0 - HOME 2
	defb	0,    'z', 'c', 'b', 'm', '.', 0,  ' '	; PB4: F1 Z C B M . RSHIFT SPACE
	defb	0,    's', 'f', 'h', 'k', ':', '=', 0	; PB5: F3 S F H K : = C=
	defb	0,    'e', 't', 'u', 'o', '@', '^', 'q'	; PB6: F5 E T U O @ up-arrow Q
	defb	18h,  0,   'x', 'v', 'n', ',', '/', 1Bh	; PB7: CRSR-DN LSHIFT X V N , / RUN-STOP
c64_hi:	defb	7Fh,  '#', '%', 27h, ')', '|', 5Ch,'!'
	defb	0Dh,  'W', 'R', 'Y', 'I', 'P', '}', '`'
	defb	13h,  'A', 'D', 'G', 'J', 'L', ']', 0
	defb	0,    '$', '&', '(', '0', '_', 0Ch,22h
	defb	0,    'Z', 'C', 'B', 'M', '>', 0,  ' '
	defb	0,    'S', 'F', 'H', 'K', '[', '=', 0
	defb	0,    'E', 'T', 'U', 'O', '{', '~', 'Q'
	defb	05h,  0,   'X', 'V', 'N', '<', '?', 1Bh
