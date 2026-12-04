; Chameleon CP/M core - CP/M Plus 3.0 banked BIOS (z80asm)
;
; Built twice (ORG 0 and ORG 100h, SCB base 0FE00h and 0FF00h) by tools/mkspr.py
; into BNKBIOS3.SPR; GENCPM relocates it and points the SCB references at the real SCB.
; The whole BIOS is common code (csize = psize), so it may switch banks freely.
;
; Disk format (all four drives): 8 MB images of 512-byte blocks.
;   32 blocks per "track", 2 reserved tracks (CPM3.SYS lives in blocks 0..63),
;   4 KB allocation blocks, 1024 directory entries.

SCB:	equ	SCBBASE			; 0FE00h (build A) / 0FF00h (build B)
MXTPA:	equ	SCB+62h			; top of TPA / BDOS entry (word)
CCPBNK:	equ	4			; bank holding the CCP copy for warm boot (GENCPM uses 2,3)

; ---- I/O ports (see ARCHITECTURE.md)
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
BANKP:	equ	0A1h
TICK:	equ	0A2h
DSEL:	equ	0B0h
DLBA0:	equ	0B1h
DCMD:	equ	0B5h
DPTR:	equ	0B6h
DDATA:	equ	0B7h

	org	ORIGIN

; ------------------------------------------------------------ jump vector
	jp	boot
wboote:	jp	wboot
	jp	const
	jp	conin
	jp	conout
	jp	list
	jp	auxout
	jp	auxin
	jp	home
	jp	seldsk
	jp	settrk
	jp	setsec
	jp	setdma
	jp	read
	jp	write
	jp	listst
	jp	sectrn
	jp	conost
	jp	auxist
	jp	auxost
	jp	devtbl
	jp	devini
	jp	drvtbl
	jp	multio
	jp	flush
	jp	move
	jp	time
	jp	selmem
	jp	setbnk
	jp	xmove
	jp	userf
	jp	nothing
	jp	nothing

; ------------------------------------------------------------ boot
boot:	di
	ld	sp,bstack
	xor	a
	ld	(curbnk),a
	out	(BANKP),a
	call	coninit
	ld	hl,signon
	call	puts
	call	setjmp
	call	ldccp			; load A:CCP.COM, keep a copy in bank CCPBNK
	jp	gocpm

wboot:	ld	sp,bstack
	call	setjmp
	call	rlccp			; restore the CCP from bank CCPBNK
gocpm:	ld	a,1			; TPA bank
	call	selmem
	ld	a,(SCB+3Eh)		; current disk (@CRDSK)
	ld	c,a
	jp	100h

; page zero of the TPA bank: JP WBOOT at 0, JP BDOS at 5
setjmp:	ld	a,1
	call	selmem
	ld	a,0C3h
	ld	(0),a
	ld	(5),a
	ld	hl,wboote
	ld	(1),hl
	ld	hl,(MXTPA)
	ld	(6),hl
	ret

; open A:CCP.COM and read it to 100h in bank 1, then copy it to bank CCPBNK
ldccp:	xor	a
	ld	(ccpfcb+15),a		; extent
	ld	(ccpfcb+32),a		; current record
	ld	de,ccpfcb
	ld	c,15			; open file
	call	5
	inc	a
	jr	z,noccp
	ld	de,100h
	ld	c,26			; set DMA
	call	5
	ld	e,128			; multi-sector count: up to 16 KB
	ld	c,44
	call	5
	ld	de,ccpfcb
	ld	c,20			; read sequential
	call	5
	ld	e,1
	ld	c,44
	call	5
	; copy 100h..0FFFh of bank 1 to bank 2
	ld	bc,0F00h
	ld	de,100h			; source
	ld	hl,100h			; destination
	ld	a,1
	ld	(xsrc),a
	ld	a,CCPBNK
	ld	(xdst),a
	ld	a,1
	ld	(xflag),a
	jp	move

rlccp:	ld	bc,0F00h		; bank 2 -> bank 1
	ld	de,100h
	ld	hl,100h
	ld	a,CCPBNK
	ld	(xsrc),a
	ld	a,1
	ld	(xdst),a
	ld	a,1
	ld	(xflag),a
	jp	move

noccp:	ld	hl,s_noccp
	call	puts
nc1:	call	conin
	jp	boot

ccpfcb:	defb	1,"CCP     COM",0,0,0,0
	defs	16,0
	defb	0,0,0,0

; ------------------------------------------------------------ memory banks
selmem:	ld	(curbnk),a
	out	(BANKP),a
	ret

setbnk:	ld	(dmabnk),a
	ret

xmove:	ld	a,c
	ld	(xsrc),a
	ld	a,b
	ld	(xdst),a
	ld	a,1
	ld	(xflag),a
	ret

; MOVE: DE = source, HL = destination, BC = count; returns DE, HL past the blocks
move:	ld	a,(xflag)
	or	a
	jr	nz,mvx
	ex	de,hl
	ldir
	ex	de,hl
	ret
mvx:	xor	a
	ld	(xflag),a
	ld	a,b
	or	c
	jr	z,mvx3
mvx1:	ld	a,(xsrc)
	out	(BANKP),a
	ld	a,(de)
	ex	af,af'
	ld	a,(xdst)
	out	(BANKP),a
	ex	af,af'
	ld	(hl),a
	inc	de
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,mvx1
mvx3:	ld	a,(curbnk)
	out	(BANKP),a
	ret

; ------------------------------------------------------------ disks
seldsk:	ld	hl,0
	ld	a,c
	cp	4
	ret	nc
	ld	(curdsk),a
	ld	b,a			; is an image mounted on this drive?
	in	a,(DCMD)
	rrca
	rrca
	rrca
	rrca
	inc	b
sd1:	dec	b
	jr	z,sd2
	rrca
	jr	sd1
sd2:	rrca
	ret	nc			; not mounted: HL = 0 (select error)
	ld	a,(curdsk)
	ld	l,a
	ld	h,0
	add	hl,hl
	ld	de,dtbl
	add	hl,de
	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ret

home:	ld	bc,0
settrk:	ld	(curtrk),bc
	ret

setsec:	ld	(cursec),bc
	ret

setdma:	ld	(dmaadr),bc
	ret

sectrn:	ld	h,b
	ld	l,c
	ret

; select drive and LBA = track * 32 + sector
setlba:	ld	a,(curdsk)
	out	(DSEL),a
	ld	hl,(curtrk)
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	ld	a,(cursec)
	add	a,l
	ld	l,a
	jr	nc,sl1
	inc	h
sl1:	ld	a,l
	out	(DLBA0),a
	ld	a,h
	out	(DLBA0+1),a
	xor	a
	out	(DLBA0+2),a
	out	(DLBA0+3),a
	ret

; run disk command A; returns A = 0 ok, 1 error
dcmd:	out	(DCMD),a
dc1:	in	a,(DCMD)
	rrca
	jr	c,dc1
	rrca
	ld	a,0
	ret	nc
	inc	a
	ret

read:	call	setlba
	ld	a,1
	call	dcmd
	or	a
	ret	nz
	out	(DPTR),a
	ld	a,(dmabnk)
	out	(BANKP),a
	ld	hl,(dmaadr)
	ld	c,DDATA
	ld	b,0
	inir
	inir
	ld	a,(curbnk)
	out	(BANKP),a
	xor	a
	ret

write:	call	setlba
	out	(DPTR),a
	ld	a,(dmabnk)
	out	(BANKP),a
	ld	hl,(dmaadr)
	ld	c,DDATA
	ld	b,0
	otir
	otir
	ld	a,(curbnk)
	out	(BANKP),a
	ld	a,2
	jp	dcmd

multio:	ret

flush:	xor	a
	ret

drvtbl:	ld	hl,dtbl			; GENCPM reads this LD HL,nnnn
	ret

dtbl:	defw	dph0,dph1,dph2,dph3
	defw	0,0,0,0,0,0,0,0,0,0,0,0

; DPH: XLT, 9 scratch bytes, MF, DPB, CSV, ALV, DIRBCB, DTABCB, HASH, HBANK
; 0FFFEh asks GENCPM to allocate the buffer.
dph0:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpb,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph1:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpb,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph2:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpb,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph3:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpb,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0

; 8 MB: SPT 128 records, BSH 5 / BLM 31 (4 KB), EXM 1, DSM 2039, DRM 1023,
; AL0/AL1 for 8 directory blocks, CKS 256 (removable), OFF 2, PSH 2 / PHM 3 (512)
dpb:	defw	128
	defb	5,31,1
	defw	2039,1023
	defb	0FFh,0
	defw	256,2
	defb	2,3

; ------------------------------------------------------------ character devices
devtbl:	ld	hl,devtab
	ret
devtab:	defb	"CRT   ",3,0
	defb	0

devini:	ret
nothing: ret
userf:	ret
time:	ret

list:	ret
auxout:	ret
auxin:	ld	a,1Ah
	ret
listst:	ld	a,0FFh
	ret
auxist:	xor	a
	ret
auxost:	ld	a,0FFh
	ret
conost:	ld	a,0FFh
	ret

; ------------------------------------------------------------ console input
; CONST: A = 0FFh if a character is waiting
const:	ld	a,(kbuff)
	or	a
	jr	nz,cs_yes
	push	bc
	push	de
	push	hl
	call	kpoll
	pop	hl
	pop	de
	pop	bc
	jr	nc,cs_no
	ld	(kbuf),a
	ld	a,1
	ld	(kbuff),a
cs_yes:	ld	a,0FFh
	ret
cs_no:	xor	a
	ret

conin:	call	const
	or	a
	jr	z,conin
	xor	a
	ld	(kbuff),a
	ld	a,(kbuf)
	ret

; poll both keyboards once: CY + A = character
kpoll:	in	a,(KSTAT)
	rrca
	jr	nc,kp2
	in	a,(KFLAG)
	ld	d,a
	in	a,(KCODE)
	ld	e,a
	call	ps2key
	ret	c
kp2:	jp	c64scan

; PS/2 set 2: D = flags (bit7 make, bit6 extended), E = code
ps2key:	ld	a,e
	ld	hl,kmods
	cp	12h
	jr	z,pk_sh
	cp	59h
	jr	z,pk_sh
	cp	14h
	jr	z,pk_ct
	bit	7,d
	jr	z,pk_no
	cp	58h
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
	bit	2,a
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
	and	1Fh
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
pk_ext:	cp	74h			; right -> ^D
	ld	c,04h
	jr	z,pk_e
	cp	6Bh			; left -> ^S
	ld	c,13h
	jr	z,pk_e
	cp	75h			; up -> ^E
	ld	c,05h
	jr	z,pk_e
	cp	72h			; down -> ^X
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

; C64 matrix (bit PB*8+PA, 0 = down). New presses produce characters;
; a held key repeats after ~0.5 s, then every ~60 ms (70 Hz tick).
c64scan: ld	c,KROW0
	ld	hl,kcur
	ld	b,8
cm1:	in	a,(c)
	ld	(hl),a
	inc	hl
	inc	c
	djnz	cm1
	ld	e,0			; e: bit0 shift, bit1 ctrl
	ld	a,(kcur+7)
	bit	1,a			; LSHIFT
	jr	nz,cm2
	set	0,e
cm2:	ld	a,(kcur+4)
	bit	6,a			; RSHIFT
	jr	nz,cm3
	set	0,e
cm3:	ld	a,(kcur+2)
	bit	7,a			; CTRL
	jr	nz,cm4
	set	1,e
cm4:	ld	a,e
	ld	(kshift),a
	; look for a new press: previous up (1) and now down (0), skipping modifiers
	ld	d,0			; row
cm5:	ld	a,d
	call	modbits			; modifier keys in this row are ignored
	ld	e,a
	ld	hl,kprev
	ld	b,0
	ld	c,d
	add	hl,bc
	ld	a,(hl)			; previous
	cpl
	ld	hl,kcur
	add	hl,bc
	or	(hl)			; 0 bits = new presses
	or	e
	cp	0FFh
	jr	nz,cm7
	inc	d
	ld	a,d
	cp	8
	jr	nz,cm5
	; no new key: repeat the last one if it is still held
	call	savprev
	ld	a,(klast)
	cp	0FFh
	jr	z,cm_no
	call	isdown
	jr	nz,cm_rel
	in	a,(TICK)
	ld	hl,ktime
	sub	(hl)
	ld	hl,kdelay
	cp	(hl)
	jr	c,cm_no
	in	a,(TICK)
	ld	(ktime),a
	ld	a,4			; repeat rate
	ld	(kdelay),a
	ld	a,(klast)
	jr	cm9
cm_rel:	ld	a,0FFh
	ld	(klast),a
cm_no:	or	a
	ret
cm7:	ld	b,0			; first 0 bit = PA column
cm8:	rrca
	jr	nc,cm8b
	inc	b
	jr	cm8
cm8b:	ld	a,d
	add	a,a
	add	a,a
	add	a,a
	add	a,b
	ld	(klast),a
	push	af
	call	savprev
	in	a,(TICK)
	ld	(ktime),a
	ld	a,35			; initial repeat delay
	ld	(kdelay),a
	pop	af
cm9:	ld	c,a			; translate key index in A
	ld	b,0
	ld	hl,c64_lo
	ld	a,(kshift)
	bit	0,a
	jr	z,cm10
	ld	hl,c64_hi
cm10:	add	hl,bc
	ld	a,(hl)
	or	a
	jr	z,cm_no
	ld	c,a
	ld	a,(kshift)
	bit	1,a
	ld	a,c
	jr	z,cm11
	and	1Fh
cm11:	scf
	ret

; A = row -> A = bits of that row that are modifier keys
modbits: cp	7
	jr	nz,mb1
	ld	a,02h			; LSHIFT (PB7, PA1)
	ret
mb1:	cp	4
	jr	nz,mb2
	ld	a,40h			; RSHIFT (PB4, PA6)
	ret
mb2:	cp	2
	jr	nz,mb3
	ld	a,80h			; CTRL (PB2, PA7)
	ret
mb3:	cp	5
	jr	nz,mb4
	ld	a,80h			; C= (PB5, PA7)
	ret
mb4:	xor	a
	ret

; Z if key index (klast) is down in kcur
isdown:	ld	a,(klast)
	ld	b,a
	rrca
	rrca
	rrca
	and	7
	ld	e,a			; row
	ld	d,0
	ld	hl,kcur
	add	hl,de
	ld	a,b
	and	7
	ld	b,a
	ld	a,(hl)
	inc	b
id1:	dec	b
	jr	z,id2
	rrca
	jr	id1
id2:	and	1
	ret

savprev: ld	hl,kcur
	ld	de,kprev
	ld	bc,8
	ldir
	ret

; ------------------------------------------------------------ console output
; ADM-31 / ADM-3A style terminal (what C128 CP/M programs are installed for):
;  ESC = r c  cursor (+32)   ^Z / ESC * / ESC :  clear screen   ^^ home
;  ESC T / t  clear to end of line   ESC Y / y  clear to end of screen
;  ESC E insert line   ESC R delete line   ESC Q insert char   ESC W delete char
;  ESC ) dim on   ESC ( dim off   ESC G n  attributes (0 normal, 2 blink, 4 reverse, 8 underline)
;  ^H left  ^L right  ^K up  ^J line feed  ^M return  ^G bell (ignored)
conout:	push	af
	push	bc
	push	de
	push	hl
	ld	a,c
	call	term
	pop	hl
	pop	de
	pop	bc
	pop	af
	ret

term:	ld	c,a
	ld	a,(escst)
	or	a
	jp	nz,t_esc
	ld	a,c
	cp	20h
	jp	nc,t_put
	cp	1Bh
	jr	z,t_escb
	cp	0Dh
	jp	z,t_cr
	cp	0Ah
	jp	z,t_lf
	cp	08h
	jp	z,t_left
	cp	0Ch
	jp	z,t_right
	cp	0Bh
	jp	z,t_up
	cp	1Ah
	jp	z,t_cls
	cp	1Eh
	jp	z,t_home
	ret
t_escb:	ld	a,1
	ld	(escst),a
	ret

t_esc:	cp	1
	jr	nz,t_e2
	xor	a
	ld	(escst),a
	ld	a,c
	cp	'='
	jr	z,t_ecur
	cp	'*'
	jp	z,t_cls
	cp	':'
	jp	z,t_cls
	cp	'T'
	jp	z,t_ceol
	cp	't'
	jp	z,t_ceol
	cp	'Y'
	jp	z,t_ceos
	cp	'y'
	jp	z,t_ceos
	cp	'E'
	jp	z,t_insl
	cp	'R'
	jp	z,t_dell
	cp	'Q'
	jp	z,t_insc
	cp	'W'
	jp	z,t_delc
	cp	')'
	jr	z,t_dim
	cp	'('
	jr	z,t_undim
	cp	'G'
	jr	z,t_eg
	ret
t_ecur:	ld	a,2
	ld	(escst),a
	ret
t_eg:	ld	a,4
	ld	(escst),a
	ret
t_dim:	ld	a,(attr)
	or	08h
	ld	(attr),a
	ret
t_undim: ld	a,(attr)
	and	0F7h
	ld	(attr),a
	ret
t_e2:	cp	2
	jr	nz,t_e3
	ld	a,c			; row
	sub	20h
	ld	(escrow),a
	ld	a,3
	ld	(escst),a
	ret
t_e3:	cp	3
	jr	nz,t_e4
	xor	a
	ld	(escst),a
	ld	a,c			; column
	sub	20h
	cp	80
	jr	c,t_e31
	ld	a,79
t_e31:	ld	(col),a
	ld	a,(escrow)
	cp	25
	jr	c,t_e32
	ld	a,24
t_e32:	ld	(row),a
	jp	t_sync
t_e4:	xor	a			; ESC G n
	ld	(escst),a
	ld	a,c
	sub	'0'
	ld	b,0
	bit	1,a
	jr	z,t_g1
	set	2,b			; blink
t_g1:	bit	2,a
	jr	z,t_g2
	set	0,b			; reverse
t_g2:	bit	3,a
	jr	z,t_g3
	set	1,b			; underline
t_g3:	ld	a,(attr)
	and	08h			; keep dim
	or	b
	ld	(attr),a
	ret

; write printable character at the cursor, advance, wrap and scroll
t_put:	call	curpos			; HL = row*80+col
	ld	a,l
	out	(VADDRL),a
	ld	a,h
	out	(VADDRH),a
	ld	a,c
	out	(VDATA),a
	ld	a,l
	out	(VADDRL),a
	ld	a,h
	or	08h
	out	(VADDRH),a
	ld	a,(attr)
	out	(VDATA),a
	ld	a,(col)
	inc	a
	ld	(col),a
	cp	80
	jp	c,t_sync
	xor	a
	ld	(col),a
	jr	t_lf

t_cr:	xor	a
	ld	(col),a
	jp	t_sync
t_lf:	ld	a,(row)
	cp	24
	jr	nc,t_lf1
	inc	a
	ld	(row),a
	jp	t_sync
t_lf1:	call	scrlup
	jp	t_sync
t_left:	ld	a,(col)
	or	a
	jp	z,t_sync
	dec	a
	ld	(col),a
	jp	t_sync
t_right: ld	a,(col)
	cp	79
	jp	nc,t_sync
	inc	a
	ld	(col),a
	jp	t_sync
t_up:	ld	a,(row)
	or	a
	jp	z,t_sync
	dec	a
	ld	(row),a
	jp	t_sync
t_home:	xor	a
	ld	(row),a
	ld	(col),a
	jp	t_sync
t_cls:	ld	hl,0
	ld	bc,2000
	call	blank
	jr	t_home

t_ceol:	call	curpos			; clear from cursor to end of line
	ld	a,(col)
	ld	b,a
	ld	a,80
	sub	b
	ld	c,a
	ld	b,0
	call	blank
	jp	t_sync
t_ceos:	call	curpos			; clear from cursor to end of screen
	push	hl
	ex	de,hl
	ld	hl,2000
	or	a
	sbc	hl,de
	ld	b,h
	ld	c,l
	pop	hl
	call	blank
	jp	t_sync

; insert a blank line at the cursor row (lines below move down)
t_insl:	ld	a,24
til1:	ld	b,a
	ld	a,(row)
	cp	b
	jr	nc,til2
	ld	a,b			; copy line b-1 -> line b
	dec	a
	call	cpyline
	ld	a,b
	dec	a
	jr	til1
til2:	ld	a,(row)
	call	blankline
	xor	a
	ld	(col),a
	jp	t_sync

; delete the cursor row (lines below move up)
t_dell:	ld	a,(row)
tdl1:	cp	24
	jr	nc,tdl2
	ld	b,a
	inc	a			; line a -> line a-1
	push	af
	ld	a,b
	inc	a
	ld	c,a
	ld	a,b
	call	cpyup
	pop	af
	jr	tdl1
tdl2:	ld	a,24
	call	blankline
	xor	a
	ld	(col),a
	jp	t_sync

; insert / delete character within the line (simple: shift via VRAM reads)
t_insc:	ld	a,(row)			; shift chars col..78 right by one
	call	rowbase			; HL = row start
	ld	de,79
	add	hl,de
	ex	de,hl			; DE = last cell of the row
	ld	a,(col)
	ld	b,a
	ld	a,79
	sub	b
	jr	z,tic2
	ld	b,a
tic1:	dec	de			; move (de) -> (de+1)
	call	vread
	inc	de
	call	vwrite
	dec	de
	djnz	tic1
tic2:	call	curpos
	ld	bc,1
	call	blank
	jp	t_sync
t_delc:	call	curpos			; shift chars col+1..79 left by one
	ex	de,hl
	ld	a,(col)
	ld	b,a
	ld	a,79
	sub	b
	jr	z,tdc2
	ld	b,a
tdc1:	inc	de
	call	vread
	dec	de
	call	vwrite
	inc	de
	djnz	tdc1
tdc2:	ex	de,hl			; HL = last cell of the row
	ld	bc,1
	call	blank
	jp	t_sync

; copy char + attr of VRAM cell DE (read) / to DE (write) via A',C'
vread:	ld	a,e
	out	(VADDRL),a
	ld	a,d
	out	(VADDRH),a
	in	a,(VDATA)
	ld	(vtmp),a
	ld	a,e
	out	(VADDRL),a
	ld	a,d
	or	08h
	out	(VADDRH),a
	in	a,(VDATA)
	ld	(vtmp+1),a
	ret
vwrite:	ld	a,e
	out	(VADDRL),a
	ld	a,d
	out	(VADDRH),a
	ld	a,(vtmp)
	out	(VDATA),a
	ld	a,e
	out	(VADDRL),a
	ld	a,d
	or	08h
	out	(VADDRH),a
	ld	a,(vtmp+1)
	out	(VDATA),a
	ret

; HL = start of row A
rowbase: ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl			; *16
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl			; *64
	add	hl,de			; *80
	ret

; HL = row*80 + col
curpos:	push	de
	ld	a,(row)
	call	rowbase
	ld	a,(col)
	ld	e,a
	ld	d,0
	add	hl,de
	pop	de
	ret

; update the hardware cursor
t_sync:	call	curpos
	ld	a,l
	out	(CURL),a
	ld	a,h
	out	(CURH),a
	ret

; blank BC cells from HL (spaces, attribute 0)
blank:	ld	a,b
	or	c
	ret	z
	push	hl
	push	bc
	ld	a,' '
	call	fill
	pop	bc
	pop	hl
	ld	a,h
	or	08h
	ld	h,a
	xor	a
	; fall through
; fill BC cells from HL with A using the block engine
fill:	out	(BFILL),a
	ld	a,l
	out	(VADDRL),a
	ld	a,h
	out	(VADDRH),a
	ld	a,c
	out	(BCNTL),a
	ld	a,b
	out	(BCNTH),a
	ld	a,1
	out	(BCMD),a
bwait:	in	a,(BCMD)
	rrca
	jr	c,bwait
	ret

blankline: call	rowbase
	ld	bc,80
	jp	blank

; copy line A to line A+1 (chars and attributes)
cpyline: push	af
	push	bc
	ld	c,a
	inc	a
	ld	b,a			; dest row b, source row c
	call	cpyrows
	pop	bc
	pop	af
	ret
; copy line C to line A (A = C - 1)
cpyup:	push	bc
	ld	b,a
	call	cpyrows
	pop	bc
	ret
; copy row C -> row B, chars and attributes
cpyrows: ld	a,b
	call	rowbase
	push	hl			; dest
	ld	a,c
	call	rowbase			; src in HL
	pop	de
	push	hl
	push	de
	call	bcopy
	pop	de
	pop	hl
	ld	a,h
	or	08h
	ld	h,a
	ld	a,d
	or	08h
	ld	d,a
; block copy 80 cells HL (src) -> DE (dest)
bcopy:	ld	a,l
	out	(BSRCL),a
	ld	a,h
	out	(BSRCH),a
	ld	a,e
	out	(VADDRL),a
	ld	a,d
	out	(VADDRH),a
	ld	a,80
	out	(BCNTL),a
	xor	a
	out	(BCNTH),a
	ld	a,2
	out	(BCMD),a
	jp	bwait

; scroll the whole screen up one line
scrlup:	ld	hl,80
	ld	de,0
	ld	bc,1920
	call	bigcopy
	ld	hl,880h			; attributes
	ld	de,800h
	ld	bc,1920
	call	bigcopy
	ld	a,24
	jp	blankline
bigcopy: ld	a,l
	out	(BSRCL),a
	ld	a,h
	out	(BSRCH),a
	ld	a,e
	out	(VADDRL),a
	ld	a,d
	out	(VADDRH),a
	ld	a,c
	out	(BCNTL),a
	ld	a,b
	out	(BCNTH),a
	ld	a,2
	out	(BCMD),a
	jp	bwait

coninit: xor	a
	ld	(escst),a
	ld	(attr),a
	ld	(kmods),a
	ld	(kbuf),a
	ld	(kbuff),a
	ld	(xflag),a
	ld	a,0FFh
	ld	(klast),a
	ld	hl,kprev
	ld	b,8
ci1:	ld	(hl),0FFh
	inc	hl
	djnz	ci1
	ld	a,05h			; cursor on, blinking underline
	out	(VCTRL),a
	ld	hl,0
	ld	bc,2000
	call	blank
	xor	a
	ld	(row),a
	ld	(col),a
	jp	t_sync

puts:	ld	a,(hl)
	or	a
	ret	z
	push	hl
	call	term
	pop	hl
	inc	hl
	jr	puts

; ------------------------------------------------------------ data
signon:	defb	"Chameleon CP/M Plus BIOS v0.1 (banked, 4 drives)",0Dh,0Ah,0
s_noccp: defb	0Dh,0Ah,"BIOS: A:CCP.COM not found - insert a system disk, press a key",0

; PS/2 scan code set 2 -> ASCII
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

; C64 matrix -> ASCII, index PB*8+PA (see rom/monitor.asm for the layout)
c64_lo:	defb	08h, '3', '5', '7', '9', '+', 5Ch,'1'
	defb	0Dh, 'w', 'r', 'y', 'i', 'p', '*', '_'
	defb	04h, 'a', 'd', 'g', 'j', 'l', ';', 0
	defb	0,   '4', '6', '8', '0', '-', 1Eh,'2'
	defb	0,   'z', 'c', 'b', 'm', '.', 0,  ' '
	defb	0,   's', 'f', 'h', 'k', ':', '=', 0
	defb	0,   'e', 't', 'u', 'o', '@', '^', 'q'
	defb	18h, 0,   'x', 'v', 'n', ',', '/', 1Bh
c64_hi:	defb	7Fh, '#', '%', 27h, ')', '|', 5Ch,'!'
	defb	0Dh, 'W', 'R', 'Y', 'I', 'P', '}', '`'
	defb	13h, 'A', 'D', 'G', 'J', 'L', ']', 0
	defb	0,   '$', '&', '(', '0', '_', 1Ah,22h
	defb	0,   'Z', 'C', 'B', 'M', '>', 0,  ' '
	defb	0,   'S', 'F', 'H', 'K', '[', '=', 0
	defb	0,   'E', 'T', 'U', 'O', '{', '~', 'Q'
	defb	05h, 0,   'X', 'V', 'N', '<', '?', 1Bh

; ------------------------------------------------------------ variables
curbnk:	defb	0
dmabnk:	defb	0
xflag:	defb	0
xsrc:	defb	0
xdst:	defb	0
curdsk:	defb	0
curtrk:	defw	0
cursec:	defw	0
dmaadr:	defw	80h
row:	defb	0
col:	defb	0
attr:	defb	0
escst:	defb	0
escrow:	defb	0
vtmp:	defw	0
kmods:	defb	0
kshift:	defb	0
kbuf:	defb	0
kbuff:	defb	0
klast:	defb	0FFh
ktime:	defb	0
kdelay:	defb	35
kprev:	defs	8,0FFh
kcur:	defs	8,0FFh
	defs	64,0			; boot stack
bstack:
biosend:
