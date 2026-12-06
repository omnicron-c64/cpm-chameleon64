; Chameleon CP/M core - CP/M Plus 3.0 banked BIOS (z80asm)
;
; Built twice (ORG 0 and ORG 100h, SCB base 0FE00h and 0FF00h) by tools/mkspr.py
; into BNKBIOS3.SPR; GENCPM relocates it and points the SCB references at the real SCB.
; Split at bnkbase (mkspr --split): console, jump table and drive dispatch are
; common; the IEC / 1571 / 1581 / MFM and image drivers run from bank 0.
;
; Disk format of native images (drive A: and other 8 MB images):
;   32 blocks per "track", 2 reserved tracks (CPM3.SYS lives in blocks 0..63),
;   4 KB allocation blocks, 1024 directory entries.  Smaller images in B: - D:
;   are recognised by size (Kaypro, C128 .d64/.d71/.d81, Apple, IBM 3740) or
;   set with SETFMT; E: / F: are real 1571 / 1581 drives on IEC 8 / 9.

SCB:	equ	SCBBASE			; 0FE00h (build A) / 0FF00h (build B)
MXTPA:	equ	SCB+62h			; top of TPA / BDOS entry (word)
CIVEC:	equ	SCB+22h			; device vectors: bit 15 = CRT (device 0), bit 14 = SIO (1)
COVEC:	equ	SCB+24h
AIVEC:	equ	SCB+26h
AOVEC:	equ	SCB+28h
LOVEC:	equ	SCB+2Ah
SDATE:	equ	SCB+58h			; days since 31 Dec 1977 (word), then BCD hour, min, sec
SHOUR:	equ	SCB+5Ah
SMIN:	equ	SCB+5Bh
SSEC:	equ	SCB+5Ch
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
JOYP:	equ	93h			; joysticks (core v0.2+)
OPTP:	equ	94h			; OSD options (core v0.2+)
SNP:	equ	0E0h			; SN76489 (core v0.5+)
BELLP:	equ	0E1h			; bell (core v0.5+)
BANKP:	equ	0A1h
TICK:	equ	0A2h
DSEL:	equ	0B0h
DLBA0:	equ	0B1h
DCMD:	equ	0B5h
DPTR:	equ	0B6h
DDATA:	equ	0B7h
DSIZE:	equ	0B8h			; size of the selected image in blocks (3 bytes)
IECO:	equ	0C0h			; IEC out: bit0 ATN, 1 CLK, 2 DATA (1 = pull low)
IECI:	equ	0C1h			; IEC in: same bits, 1 = line low
USL:	equ	0C2h			; microsecond counter (read USL first)
USH:	equ	0C3h
FSST:	equ	0C4h			; fast serial: bit0 rx ready, bit1 txing; write 2 = reset rx
FSDAT:	equ	0C5h
SIOBAUD: equ	00h			; serial port (core v0.6p5+, docs/SERIAL.md): baud code
SIOD:	equ	04h			; SIO channel A data
SIOC:	equ	06h			; SIO channel A control / status (RR0)
SLINE:	equ	0E8h			; bit 0 DCD, 4 PC program attached; bits 7-5 0
RTCP:	equ	0F0h			; RTC (core v0.6p6+): F0h-F6h BCD s m h day month year wday
RTCST:	equ	0F7h			; bit 7 a time has arrived
RTCAGE:	equ	0F8h			; seconds since it arrived
IECATN:	equ	1
IECCLK:	equ	2
IECDAT:	equ	4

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
	call	busfree
	call	coninit
	call	devboot		; device vectors, serial port
	call	raminit			; M: RAM disk (before anything uses bank 1+)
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

noccp:	xor	a
	call	selmem
	ld	hl,s_noccp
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
	cp	12			; M: = RAM disk
	jp	z,selram
	cp	6
	ret	nc
	cp	4
	jp	nc,sel71		; E:/F: = real 1571/1581 on the IEC port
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
	bit	0,e			; login: find the image's format (phase A)
	jr	nz,sd3
	ld	hl,bimglog
	call	bnkcall
	ld	a,h			; unsupported image: select error
	or	l
	ret	z
	ld	a,(curdsk)
sd3:	ld	l,a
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

read:	ld	a,(curdsk)
	cp	12
	jp	z,ramrd
	cp	4
	jp	nc,f71rd
	call	imgt			; foreign image format?
	jr	z,rd1
	xor	a
	jr	imgio
rd1:	call	setlba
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

write:	ld	a,(curdsk)
	cp	12
	jp	z,ramwr
	cp	4
	jp	nc,f71wr
	call	imgt
	jr	z,wr1
	ld	a,2
imgio:	ld	hl,bimgio		; Kaypro / C128 GCR image: banked driver
	jp	bnkcall
; Z if drive (curdsk) holds a native 8 MB image, else A = its imgtypt entry
imgt:	ld	hl,imgtypt
	ld	a,(curdsk)
	add	a,l
	ld	l,a
	jr	nc,it1
	inc	h
it1:	ld	a,(hl)
	or	a
	ret
wr1:	call	setlba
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

dtbl:	defw	dph0,dph1,dph2,dph3,dph4,dph5
	defw	0,0,0,0,0,0,dphm,0,0,0

; ---- M: RAM disk in SDRAM banks RDB0+1..254 (core v0.4: 8-bit bank
; register; bank RDB0 holds the "formatted" signature).  CP/M track t is
; bank RDB0+t (t = 1..238, OFF 1), 128-byte records 0..383 at 0000-BFFF.
; Bank 255 holds the graphics planes (core v0.6), so M: stops at bank 254.
; 4 KB blocks, 512 directory entries, about 11 MB; permanent (no checksums).
RDB0:	equ	16
dphm:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpbm,0FFFEh,0FFFEh,0FFFEh,0FFFFh,0FFFEh
	defb	0
dpbm:	defw	384			; 48 KB per track
	defb	5,31,1			; 4 KB blocks, EXM 1 (DSM > 255)
	defw	2855,511		; 238 * 12 blocks, 512 entries
	defb	0F0h,0			; directory: 4 blocks
	defw	8000h,1			; permanent drive, one reserved track
	defb	0,0			; 128-byte physical records

selram:	ld	hl,0
	ld	a,(ramok)
	or	a
	ret	z			; core without 8-bit banks: no M:
	ld	a,12
	ld	(curdsk),a
	ld	hl,dphm
	ret

; READ / WRITE a 128-byte record: bank RDB0 + track, address sector * 128
ramrd:	xor	a
	jr	ramio
ramwr:	ld	a,2
ramio:	push	af
	ld	a,(curtrk)
	add	a,RDB0
	ld	b,a			; RAM disk bank
	ld	hl,(cursec)		; HL = sector (0..383) * 128
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	pop	af
	or	a
	jr	nz,rm1
	ld	a,b			; read: RAM disk -> DMA
	ld	(xsb),a
	ld	a,(dmabnk)
	ld	(xdb),a
	ld	de,(dmaadr)
	jr	rm2
rm1:	ld	a,(dmabnk)		; write: DMA -> RAM disk
	ld	(xsb),a
	ld	a,b
	ld	(xdb),a
	ex	de,hl
	ld	hl,(dmaadr)
rm2:	ld	bc,128
	call	bxcopy
	ld	a,(curbnk)
	out	(BANKP),a
	xor	a
	ret

; cold boot: is the 8-bit bank register there?  If so, format M: unless it
; already carries the signature (the RAM survives a core reset)
raminit: xor	a
	ld	(ramok),a
	ld	a,RDB0
	out	(BANKP),a
	in	a,(BANKP)
	cp	RDB0
	jr	nz,ri9			; 4-bit core: bank 16 would alias bank 0
	ld	a,1
	ld	(ramok),a
	ld	hl,0			; signature at bank RDB0 address 0
	ld	de,ramsig
	ld	b,12
ri1:	ld	a,(de)
	cp	(hl)
	jr	nz,ri2
	inc	hl
	inc	de
	djnz	ri1
	jr	ri9			; formatted: keep the files
ri2:	ld	a,RDB0+1		; clear the directory (16 KB of track 1)
	out	(BANKP),a
	ld	hl,0
	ld	de,1
	ld	bc,4000h-1
	ld	(hl),0E5h
	ldir
	ld	a,RDB0
	out	(BANKP),a
	ld	hl,ramsig
	ld	de,0
	ld	bc,12
	ldir
	xor	a			; fresh M: (power on): restore it from a
	out	(BANKP),a		; RAM-disk image if a slot holds one
	ld	a,3
	ld	hl,bramfn
	call	bnkcall
	cp	0FFh
	jr	z,ri9
	ld	e,a
	push	de
	ld	hl,s_mload
	call	puts
	pop	de
	ld	a,2
	ld	hl,bramfn
	call	bnkcall
	or	a
	ld	hl,s_mlok
	jr	z,ri8
	ld	hl,s_mlerr
ri8:	call	puts
ri9:	xor	a
	out	(BANKP),a
	ret
s_mload: defb	"Loading M: from the RAM-disk image... ",0
s_mlok:	defb	"done",0Dh,0Ah,0
s_mlerr: defb	"failed",0Dh,0Ah,0
ramsig:	defb	"CHAMRAMDSK01"

; DPH: XLT, 9 scratch bytes, MF, DPB, CSV, ALV, DIRBCB, DTABCB, HASH, HBANK
; 0FFFEh asks GENCPM to allocate the buffer.
dph0:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpba,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph1:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpbb,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph2:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpbc,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph3:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpbd,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0

; A:-D: working DPBs (set at login from the image's format; start native, the
; largest, so GENCPM sizes the vectors for it) and their formats:
; 0 native 8 MB, 1 Kaypro (512-byte sectors, 10 per track), 2 C128 CP/M GCR
dpba:	defw	128
	defb	5,31,1
	defw	2039,1023
	defb	0FFh,0
	defw	256,2
	defb	2,3
dpbb:	defw	128
	defb	5,31,1
	defw	2039,1023
	defb	0FFh,0
	defw	256,2
	defb	2,3
dpbc:	defw	128
	defb	5,31,1
	defw	2039,1023
	defb	0FFh,0
	defw	256,2
	defb	2,3
dpbd:	defw	128
	defb	5,31,1
	defw	2039,1023
	defb	0FFh,0
	defw	256,2
	defb	2,3
imgtypt: defb	0,0,0,0

; 8 MB: SPT 128 records, BSH 5 / BLM 31 (4 KB), EXM 1, DSM 2039, DRM 1023,
; AL0/AL1 for 8 directory blocks, CKS 256 (removable), OFF 2, PSH 2 / PHM 3 (512)
dpb:	defw	128
	defb	5,31,1
	defw	2039,1023
	defb	0FFh,0
	defw	256,2
	defb	2,3

; E: = IEC device 8, F: = IEC device 9: real 1571 or 1581 with C128 burst
; (fast serial) transfers, C128 CP/M disk formats (cxdisk.asm)
dph4:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpb4,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
dph5:	defw	0
	defb	0,0,0,0,0,0,0,0,0,0
	defw	dpb5,0FFFEh,0FFFEh,0FFFEh,0FFFEh,0FFFEh
	defb	0
; working DPBs, set at login. They start as the largest format (1581), so
; GENCPM sizes the allocation and checksum vectors for it.
dpb4:	defw	40
	defb	4,15,0
	defw	396,127
	defb	0C0h,0
	defw	32,0
	defb	3,7
dpb5:	defw	40
	defb	4,15,0
	defw	396,127
	defb	0C0h,0
	defw	32,0
	defb	3,7

; E:/F: entry points (common): the driver itself is in the banked part
sel71:	ld	hl,bsel71
	jr	bnkcall
f71rd:	xor	a
	jr	f71e
f71wr:	ld	a,2
f71e:	ld	hl,bf71io
; call the banked routine HL with bank 0 selected, on the BIOS disk stack,
; IX preserved (Z80 programs may expect that); A, DE pass in, A/HL/flags out
bnkcall: ld	(bcfn),hl
	ld	(savsp),sp
	ld	sp,fstack
	push	ix
	push	af
	ld	a,1
	ld	(inbnk),a
	xor	a
	out	(BANKP),a
	pop	af
	ld	hl,bcret
	push	hl
	ld	hl,(bcfn)
	jp	(hl)
bcret:	push	af
	xor	a
	ld	(inbnk),a
	ld	a,(curbnk)
	out	(BANKP),a
	pop	af
	pop	ix
	ld	sp,(savsp)
	ret

; copy BC bytes from bank (xsb):HL to bank (xdb):DE through a common bounce
; buffer (either side may be outside common memory); ends in bank 0
bxcopy:	ld	a,b
	or	c
	jr	z,bx9
	ld	a,b
	or	a
	ld	a,128
	jr	nz,bx1
	ld	a,c
	cp	128
	jr	c,bx1
	ld	a,128
bx1:	ld	(bxn),a
	push	bc
	ld	a,(xsb)
	out	(BANKP),a
	push	de
	ld	de,bounce
	ld	a,(bxn)
	ld	c,a
	ld	b,0
	ldir				; source -> bounce
	pop	de
	ld	a,(xdb)
	out	(BANKP),a
	push	hl
	ld	hl,bounce
	ld	a,(bxn)
	ld	c,a
	ld	b,0
	ldir				; bounce -> destination
	pop	hl
	pop	bc
	ld	a,(bxn)
	push	hl
	ld	h,b
	ld	l,c
	ld	c,a
	ld	b,0
	or	a
	sbc	hl,bc
	ld	b,h
	ld	c,l
	pop	hl
	jr	bxcopy
bx9:	xor	a
	out	(BANKP),a
	ret

; ------------------------------------------------------------ character devices
; Device 0 CRT (screen, keyboards), device 1 SIO (serial port over USB, core v0.6p5+).
; CP/M 3 redirection: the SCB vectors choose the devices (bit 15 CRT, bit 14 SIO);
; DEVICE.COM changes them. At cold boot: console = CRT, AUX = SIO, LST = none.
devtbl:	ld	hl,devtab
	ret
devtab:	defb	"CRT   ",3,0		; input + output
	defb	"SIO   ",0Fh,14		; input + output + soft baud + serial, 9600
	defb	0

; DEVINI C = device: SIO passes its baud rate to the PC program (port 00h, Kaypro
; codes); the port itself runs at USB speed whatever the setting
devini:	ld	a,c
	dec	a
	ret	nz
	ld	a,(devtab+15)		; CP/M code: 6 300, 8 1200, 10 2400, 12 4800, 14 9600
	or	a
	ret	z
	cp	10			; Kaypro codes skip 2000 baud: 1-9 are one lower
	jr	nc,dvi1
	dec	a
dvi1:	out	(SIOBAUD),a
	ret

; vectors at cold boot; siook = the core has the serial port
devboot: ld	hl,8000h
	ld	(CIVEC),hl
	ld	(COVEC),hl
	ld	hl,4000h
	ld	(AIVEC),hl
	ld	(AOVEC),hl
	ld	hl,0
	ld	(LOVEC),hl
	in	a,(SLINE)		; older cores: FFh
	and	0E0h
	ld	a,0
	jr	nz,dvb1
	inc	a
dvb1:	ld	(siook),a
	ret

; ---- dispatch by vector.  Status: A = 0FFh if any chosen device is ready.
const:	ld	a,(CIVEC+1)
	jr	ist
auxist:	ld	a,(AIVEC+1)
ist:	bit	6,a
	jr	z,ist1
	push	af
	call	siost
	or	a
	jr	nz,ist_y
	pop	af
ist1:	bit	7,a
	jp	nz,crtst
	xor	a
	ret
ist_y:	pop	af
	ld	a,0FFh
	ret

; Input: wait until a chosen device has a character. No device chosen: ^Z.
conin:	ld	hl,CIVEC+1
	jr	inp
auxin:	ld	hl,AIVEC+1
inp:	ld	a,(hl)
	and	0C0h
	ld	a,1Ah
	ret	z
inp1:	bit	6,(hl)
	jr	z,inp2
	call	siost
	or	a
	jr	nz,siin
inp2:	bit	7,(hl)
	jr	z,inp1
	push	hl
	call	crtst
	pop	hl
	or	a
	jr	z,inp1
	jp	crtin

; Output C to every chosen device
conout:	ld	a,(COVEC+1)
	jr	outp
auxout:	ld	a,(AOVEC+1)
	jr	outp
list:	ld	a,(LOVEC+1)
outp:	bit	6,a
	jr	z,outp1
	push	af
	call	siout
	pop	af
outp1:	bit	7,a
	jp	nz,crtout
	ret

; Output status: 0FFh when every chosen device can take a character
conost:	ld	a,(COVEC+1)
	jr	ost
auxost:	ld	a,(AOVEC+1)
	jr	ost
listst:	ld	a,(LOVEC+1)
ost:	bit	6,a
	jr	z,ost_y
	call	siosto
	or	a
	ret	z
ost_y:	ld	a,0FFh
	ret

; ---- SIO: polled; output is dropped while no PC program is attached, so a console
; redirected to SIO cannot hang the machine
siost:	ld	a,(siook)		; A = 0FFh if a byte has arrived
	or	a
	ret	z
	in	a,(SIOC)
	and	1
	ret	z
	ld	a,0FFh
	ret
siin:	in	a,(SIOD)
	ret
siosto:	ld	a,(siook)		; A = 0FFh if a byte can be sent (or would be dropped)
	or	a
	jr	z,sso_y
	in	a,(SLINE)
	and	10h
	jr	z,sso_y
	in	a,(SIOC)
	and	04h
	ret	z
sso_y:	ld	a,0FFh
	ret
siout:	ld	a,(siook)
	or	a
	ret	z
sio1:	in	a,(SLINE)
	and	10h
	ret	z
	in	a,(SIOC)
	and	04h
	jr	z,sio1
	ld	a,c
	out	(SIOD),a
	ret

nothing: ret
; USERF (jump vector entry 30): C = function, E = slot (0..3 = A:..D:)
;   1 save M: to the RAM-disk image in slot E    -> A = 0 ok / error, HL = 4 KB blocks
;   2 load M: from the RAM-disk image in slot E  -> A = 0 ok / error, HL = blocks
;   3 find a slot holding a RAM-disk image        -> A = slot or 0FFh
; errors: 1 no M: (core), 2 no image / not a RAM-disk image, 3 nothing saved, 4 disk error
userf:	ld	a,c
	ld	hl,bramfn
	jp	bnkcall

; TIME: C = 0 read the RTC into the SCB date and time; C = 0FFh (set) is not kept:
; the controller only reads the RTC chip, so the clock is set from the Chameleon menu.
; Preserves HL and DE. Without the RTC (older core, no time yet) the SCB is unchanged.
time:	ld	a,c
	or	a
	ret	nz
	push	hl
	push	de
	push	bc
	ld	hl,rtcread		; bank 0
	call	bnkcall
	pop	bc
	pop	de
	pop	hl
	ret

siook:	defb	0

; ------------------------------------------------------------ console (CRT) stubs
; The keyboard and terminal code lives in bank 0.  These stubs switch to bank 0
; and the BIOS stack; a caller already in bank 0 (inside bnkcall) goes direct.
; AF, BC, DE pass through; HL, IX and IY are kept.
crtst:	push	hl
	ld	hl,bcrtst
	jr	crtc
crtin:	push	hl
	ld	hl,bcrtin
	jr	crtc
crtout:	push	hl
	ld	hl,bcrtout
	jr	crtc
coninit: push	hl
	ld	hl,bconinit
crtc:	call	crtcall
	pop	hl
	ret
crtcall: push	af
	ld	a,(inbnk)
	or	a
	jr	nz,cc_dir
	pop	af
	ld	(ccsp),sp
	ld	sp,fstack
	push	ix
	push	iy
	push	af
	xor	a
	out	(BANKP),a
	pop	af
	call	cc_jp
	push	af
	ld	a,(curbnk)
	out	(BANKP),a
	pop	af
	pop	iy
	pop	ix
	ld	sp,(ccsp)
	ret
cc_dir:	pop	af
cc_jp:	jp	(hl)

; print the string at HL (in the selected bank)
puts:	ld	a,(hl)
	or	a
	ret	z
	push	bc
	ld	c,a
	call	crtout
	pop	bc
	inc	hl
	jr	puts

; ------------------------------------------------------------ data
s_noccp: defb	0Dh,0Ah,"BIOS: A:CCP.COM not found - insert a system disk, press a key",0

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
savsp:	defw	0			; caller's stack (bnkcall)
ccsp:	defw	0			; caller's stack (crtcall)
inbnk:	defb	0			; 1 while bnkcall runs a bank-0 routine
ramok:	defb	0			; M: available (core has 8-bit banks)
bcfn:	defw	0
xsb:	defb	0			; bxcopy source / destination bank
xdb:	defb	0
bxn:	defb	0
bounce:	defs	128,0			; bxcopy bounce buffer (common)
	defs	160,0			; disk I/O stack
fstack:
	defs	64,0			; boot stack
bstack:
biosend:

; ================================================================ banked part
; Everything from here is placed by GENCPM in bank 0 (below the banked BDOS)
; and runs only with bank 0 selected: reach it through bnkcall.
	defs	(256 - ($ & 255)) & 255
bnkbase:
; ------------------------------------------------------------ CRT console (bank 0)
; Keyboard and terminal code, reached from the common stubs (bcrtst, bcrtin,
; bcrtout, bconinit) through crtcall.
; ------------------------------------------------------------ console input
; CONST: A = 0FFh if a character is waiting.  Must be cheap: programs (games
; in particular) poll it constantly, some for timing.  The PS/2 queue is one
; port read; the C64 matrix is scanned at most once per 70 Hz tick.
bcrtst:	ld	a,(kbuff)
	or	a
	jr	nz,cs_yes
	in	a,(KSTAT)		; PS/2 event waiting?
	rrca
	jr	c,cs1
	in	a,(TICK)		; matrix already scanned this tick?
	push	hl
	ld	hl,ktick
	cp	(hl)
	ld	(hl),a
	pop	hl
	jr	z,cs_no
cs1:	push	bc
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

bcrtin:	call	bcrtst
	or	a
	jr	z,bcrtin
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
kp2:	call	joyscan
	ret	c
	jp	c64scan

; Joystick (both DB9 ports merged, port JOYP: bit 0 right, 1 left, 2 down,
; 3 up, 4/5 fire) as keys, mapped by the OSD option (port OPTP bits 4..3:
; 0 cursor ^D ^S ^X ^E, 1 numbers 6 4 2 8, 2 l j k i, 3 off; bit 5: fire =
; Return instead of Space).  New presses give a key at once; a held one
; repeats like the C64 keys.  CY + A = character.
joyscan: in	a,(OPTP)
	ld	(jopt),a
	rrca
	rrca
	rrca
	and	3
	cp	3
	jr	z,js_no
	ld	(jmode),a
	in	a,(JOYP)
	and	3Fh
	ld	c,a			; held now
	ld	a,(jprev)
	and	c			; forget released directions
	ld	(jprev),a
	cpl
	and	c			; newly pressed
	jr	nz,js_new
	ld	a,c
	or	a
	jr	z,js_no
	ld	a,(jlast)		; repeat the last one while it is held
	call	jbit
	and	c
	jr	z,js_no
	in	a,(TICK)
	ld	hl,jtime
	sub	(hl)
	ld	hl,jdelay
	cp	(hl)
	jr	c,js_no
	in	a,(TICK)
	ld	(jtime),a
	ld	a,4
	ld	(jdelay),a
	ld	a,(jlast)
	jr	js_key
js_no:	or	a
	ret
js_new:	ld	b,0			; lowest new bit
js1:	rrca
	jr	c,js2
	inc	b
	jr	js1
js2:	ld	a,b
	ld	(jlast),a
	call	jbit
	ld	hl,jprev
	or	(hl)
	ld	(hl),a
	in	a,(TICK)
	ld	(jtime),a
	ld	a,35
	ld	(jdelay),a
	ld	a,(jlast)
js_key:	cp	4			; fire buttons
	jr	c,js3
	ld	a,(jopt)
	bit	5,a
	ld	a,' '
	jr	z,js_yes
	ld	a,0Dh
	jr	js_yes
js3:	ld	c,a			; direction: table[mode*4 + bit]
	ld	a,(jmode)
	add	a,a
	add	a,a
	add	a,c
	ld	c,a
	ld	b,0
	ld	hl,jtab
	add	hl,bc
	ld	a,(hl)
js_yes:	scf
	ret
; A = bit number -> A = mask
jbit:	ld	b,a
	ld	a,1
	inc	b
jb1:	dec	b
	ret	z
	add	a,a
	jr	jb1
;		right left down up
jtab:	defb	04h, 13h, 18h, 05h	; cursor (WordStar)
	defb	'6', '4', '2', '8'	; numbers (Kaypro keypad)
	defb	'l', 'j', 'k', 'i'	; i j k l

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
;  ^H left  ^L right  ^K up  ^J line feed  ^M return  ^G bell (port E1h)
bcrtout:	push	af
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
	cp	07h			; bell (core v0.5: port E1h)
	jr	nz,t_nb
	out	(BELLP),a
	ret
t_nb:	ld	b,a			; Kaypro: ^X clear to end of line,
	in	a,(OPTP)		; ^W clear to end of screen
	bit	7,a
	ret	z
	ld	a,b
	cp	18h
	jp	z,t_ceol
	cp	17h
	jp	z,t_ceos
	ret
t_escb:	ld	a,1
	ld	(escst),a
	ret

t_esc:	cp	1
	jr	nz,t_e2
	xor	a
	ld	(escst),a
	in	a,(OPTP)		; OSD terminal option: Kaypro
	bit	7,a
	jp	nz,k_esc
t_adm:	ld	a,c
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
	jp	nz,t_e3k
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

; ---- Kaypro '84 terminal (OSD Terminal = Kaypro).  Besides the ADM-3A set:
;  ESC B n / ESC C n  on / off: 0 inverse, 1 dim, 2 blink, 3 underline,
;                     4 cursor, 6 save / restore cursor
;  ESC * r c / ESC space r c  set / clear pixel (r 0..99, c 0..159, +32),
;                     drawn with the 80h-FFh block characters (core option)
;  ESC L / ESC D r1 c1 r2 c2  draw / erase a line (Bresenham, bline)
k_esc:	ld	a,c
	cp	'B'
	ld	b,5
	jr	z,k_st
	cp	'C'
	ld	b,6
	jr	z,k_st
	cp	'*'
	ld	b,7
	jr	z,k_pix
	cp	' '
	ld	b,7
	jr	z,k_pix
	cp	'L'
	jr	z,k_line
	cp	'D'
	jr	z,k_line
	jp	t_adm			; = E R ... as on the ADM-3A
k_pix:	ld	a,c			; '*' set, ' ' clear
	ld	(kpset),a
k_st:	ld	a,b
	ld	(escst),a
	ret
k_line:	cp	'L'			; ESC L draws, ESC D erases a line
	ld	a,'*'
	jr	z,k_ln1
	ld	a,' '
k_ln1:	ld	(kpset),a
	ld	a,4			; then r1 c1 r2 c2
	ld	(kskip),a
	ld	a,9
	ld	(escst),a
	ret
t_e3k:	cp	5
	jp	z,k_on
	cp	6
	jp	z,k_off
	cp	7
	jp	z,k_prow
	cp	8
	jp	z,k_pcol
	cp	9
	jp	nz,t_e4
	ld	a,(kskip)		; line coordinates r1 c1 r2 c2 (+32)
	neg
	add	a,4			; index 0..3
	ld	hl,kline
	add	a,l
	ld	l,a
	jr	nc,kl0
	inc	h
kl0:	ld	a,c
	sub	20h
	ld	(hl),a
	ld	hl,kskip
	dec	(hl)
	ret	nz
	xor	a
	ld	(escst),a
	jp	bline			; draw it
k_on:	xor	a
	ld	(escst),a
	ld	a,c
	sub	'0'
	cp	4
	jr	z,k_curon
	cp	6
	jr	z,k_save
	call	k_abit
	ret	z
	ld	hl,attr
	or	(hl)
	ld	(hl),a
	ret
k_off:	xor	a
	ld	(escst),a
	ld	a,c
	sub	'0'
	cp	4
	jr	z,k_curoff
	cp	6
	jr	z,k_rest
	call	k_abit
	ret	z
	cpl
	ld	hl,attr
	and	(hl)
	ld	(hl),a
	ret
; A = 0..3 -> attribute bit (reverse, dim, blink, underline); Z = none
k_abit:	ld	hl,k_atab
	cp	4
	jr	nc,k_ab0
	ld	e,a
	ld	d,0
	add	hl,de
	ld	a,(hl)
	or	a
	ret
k_ab0:	xor	a
	ret
k_atab:	defb	01h, 08h, 04h, 02h
k_curon: ld	a,(kvctrl)
	or	1
	jr	k_cur
k_curoff: ld	a,(kvctrl)
	and	0FEh
k_cur:	ld	(kvctrl),a
	out	(VCTRL),a
	ret
k_save:	ld	a,(row)
	ld	(ksrow),a
	ld	a,(col)
	ld	(kscol),a
	ret
k_rest:	ld	a,(ksrow)
	ld	(row),a
	ld	a,(kscol)
	ld	(col),a
	jp	t_sync
k_prow:	ld	a,c
	sub	20h
	ld	(kprow),a
	ld	a,8
	ld	(escst),a
	ret
	; pixel (kprow 0..99, c-32 0..159): cell row/4, col/2; within the cell
	; row n = r & 3, left pixel = bit 2n+1, right = bit 2n; bit 7 (bottom
	; left) only exists as the inverse of the 7-bit value
k_pcol:	xor	a
	ld	(escst),a
	ld	a,c
	sub	20h
	ld	b,a			; B = column
	ld	a,(kprow)
	ld	c,a			; C = row
; set / clear ((kpset) '*' / ' ') pixel column B (0..159), row C (0..99)
kpixel:	ld	a,b
	cp	160
	ret	nc
	ld	a,c
	cp	100
	ret	nc
	and	3
	add	a,a
	bit	0,b
	jr	nz,kx1
	inc	a			; left pixel
kx1:	ld	d,a			; D = bit number
	ld	a,c
	rrca
	rrca
	and	3Fh			; cell row
	push	bc
	push	de
	call	rowbase			; HL = row * 80
	pop	de
	pop	bc
	ld	a,b
	srl	a			; cell column
	ld	e,a
	push	de
	ld	d,0
	add	hl,de
	ex	de,hl			; DE = cell
	pop	hl			; H = bit number
	push	de
	call	vread			; vtmp = char, vtmp+1 = attribute
	ld	a,(vtmp)
	ld	c,0
	bit	7,a
	jr	z,kx2			; ordinary character: start blank
	and	7Fh
	ld	c,a
	ld	a,(vtmp+1)
	bit	0,a
	jr	z,kx2
	ld	a,c			; inverse block: value = 255 - code
	cpl
	ld	c,a
kx2:	ld	b,h			; mask for bit H
	ld	a,1
	inc	b
kx3:	dec	b
	jr	z,kx4
	add	a,a
	jr	kx3
kx4:	ld	b,a
	ld	a,(kpset)
	cp	'*'
	ld	a,c
	jr	nz,kx5
	or	b
	jr	kx6
kx5:	ld	a,b
	cpl
	and	c
kx6:	ld	c,a			; new 8-bit value
	ld	a,(vtmp+1)
	and	0FEh
	bit	7,c
	jr	z,kx7
	or	1			; bottom left on: inverse of 255 - value
	ld	b,a
	ld	a,c
	cpl
	ld	c,a
	ld	a,b
kx7:	ld	(vtmp+1),a
	ld	a,c
	or	80h
	ld	(vtmp),a
	pop	de
	jp	vwrite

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
	ld	hl,850h			; attributes, row 1 (800h + 80)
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

bconinit: xor	a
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

signon:	defb	"Chameleon CP/M Plus BIOS v1.6 (banked; ZPM3; M: RAM disk; sound; serial; RTC; A-D images, E:/F: 1571/1581 on IEC 8/9)",0Dh,0Ah,0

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

; console variables
row:	defb	0
col:	defb	0
attr:	defb	0
escst:	defb	0
escrow:	defb	0
vtmp:	defw	0
kpset:	defb	0			; Kaypro pixel: '*' set / ' ' clear
kprow:	defb	0
kskip:	defb	0
ksrow:	defb	0
kscol:	defb	0
kvctrl:	defb	05h			; shadow of VCTRL (cursor on, blinking)
kline:	defs	4,0			; ESC L / ESC D: r1 c1 r2 c2
kmods:	defb	0
kshift:	defb	0
kbuf:	defb	0
kbuff:	defb	0
klast:	defb	0FFh
ktime:	defb	0
kdelay:	defb	35
ktick:	defb	0			; TICK value of the last matrix scan
jopt:	defb	0
jmode:	defb	0
jprev:	defb	0
jlast:	defb	0
jtime:	defb	0
jdelay:	defb	35
kprev:	defs	8,0FFh
kcur:	defs	8,0FFh

; C128 CP/M on a 1581: dpb 1024,5,159,2048,128,0 (cxdisk dpb$1581)
;   5 x 1 KB sectors per CP/M track, each two 512-byte MFM sectors
dpb81:	defw	40
	defb	4,15,0
	defw	396,127
	defb	0C0h,0
	defw	32,0
	defb	3,7
; C128 CP/M double sided GCR (1571): dpb 1024,1,340,2048,128,0
;   CP/M "track" = 1 KB index (0..339) = four 256-byte GCR sectors
dpbds:	defw	8
	defb	4,15,1
	defw	169,127
	defb	0C0h,0
	defw	32,0
	defb	3,7
; C128 CP/M single sided GCR: dpb 1024,1,170,1024,64,0
dpbss:	defw	8
	defb	3,7,0
	defw	169,63
	defb	0C0h,0
	defw	16,0
	defb	3,7

;@MFMTAB@
fdevt:	defb	8,9			; IEC device of E:, F:
ftypt:	defb	0,0			; format logged in: 0 none, 1 GCR (1571), 2 1581

; ------------------------------------------------------------ IEC drive driver
; GCR layout (C128 ROM FR$trk$sect, as in ctools cpm.rs): 256-byte sector n
; (0..679 side 0, 680..1359 side 1) walks the four speed zones; each zone
; skips its reserved sectors, track = first + i / spt, sector = 5*i mod spt.
; Zone table: reserved, size (word), first track, sectors per track.
zones:	defb	2
	defw	357
	defb	1,21
	defb	1
	defw	133
	defb	18,19
	defb	0
	defw	108
	defb	25,18
	defb	0
	defw	85
	defb	31,17

; HL = 256-byte sector number -> (ftrk), (fsec), (fside) = 0 / 10h
xlat:	xor	a
	ld	(fside),a
	ld	de,680
	or	a
	sbc	hl,de
	jr	nc,xl1
	add	hl,de
	jr	xl2
xl1:	ld	a,10h
	ld	(fside),a
xl2:	ld	ix,zones
xl3:	ld	e,(ix+0)		; skip the zone's reserved sectors
	ld	d,0
	add	hl,de
	ld	e,(ix+1)
	ld	d,(ix+2)
	or	a
	sbc	hl,de
	jr	c,xl4
	ld	de,5
	add	ix,de
	jr	xl3
xl4:	add	hl,de			; HL = index inside the zone
	ld	a,(ix+3)
	ld	(ftrk),a
	ld	e,(ix+4)
	ld	d,0
xl5:	or	a			; track = first + i / spt
	sbc	hl,de
	jr	c,xl6
	ld	a,(ftrk)
	inc	a
	ld	(ftrk),a
	jr	xl5
xl6:	add	hl,de			; L = i mod spt
	ld	a,l
	add	a,a
	add	a,a
	add	a,l			; 5 * (i mod spt)
xl7:	sub	e
	jr	nc,xl7
	add	a,e
	ld	(fsec),a
	ld	a,(fside)		; side 1 of a GCR disk: tracks 36..70. The 1571
	or	a			; ignores the burst side bit for GCR (verified
	ret	z			; on hardware: track 18 + side bit = side 0 BAM)
	ld	a,(s2add)
	ld	hl,ftrk
	add	a,(hl)
	ld	(hl),a
	xor	a
	ld	(fside),a
	ret

; SELDSK E:/F: (A = 4/5) - on login (E bit 0 = 0) find out what is in the drive
bsel71:	ld	(curdsk),a
	sub	4
	ld	(fidx),a
	ld	hl,fdevt
	call	fidxhl
	ld	a,(hl)
	ld	(fdev),a
	bit	0,e
	jr	nz,sel72
	call	f71log
	ld	hl,0
	ret	c
sel72:	ld	hl,ftypt		; this drive's format
	call	fidxhl
	ld	a,(hl)
	ld	(ftype),a
	ld	a,(fidx)		; and its MFM table entry
	add	a,a
	ld	hl,fmentt
	add	a,l
	ld	l,a
	jr	nc,sel73
	inc	h
sel73:	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ld	(fment),hl
	call	setsize
	ld	hl,dph4
	ld	a,(fidx)
	or	a
	ret	z
	ld	hl,dph5
	ret

; (fsize) = bytes per CP/M physical sector: 1 KB for GCR and 1581, the
; sector size for MFM formats
setsize: ld	hl,1024
	ld	a,(ftype)
	cp	3
	jr	nz,ss1
	ld	hl,(fment)
	inc	hl
	ld	a,(hl)			; info byte: size code in bits 5..4
	rrca
	rrca
	rrca
	rrca
	and	3
	ld	b,a
	ld	hl,128
	jr	z,ss1
ss0:	add	hl,hl
	djnz	ss0
ss1:	ld	(fsize),hl
	ret

; HL += (fidx)
fidxhl:	ld	a,(fidx)
	add	a,l
	ld	l,a
	ret	nc
	inc	h
	ret

; Login (cxdisk login$154X): Inquire Disk; 512-byte sectors = 1581 format.
; Otherwise GCR: track 1 sector 0 starts with "CBM" on C128 CP/M disks and its
; last byte is 0FFh on double sided ones.  CY = no usable disk.
f71log:	call	busfree
	ld	hl,ftypt		; forget the old format
	call	fidxhl
	ld	(hl),0
	call	finq
	ret	c
	ld	a,(fstat)		; bit 7: non-Commodore (MFM) disk
	rlca
	jp	c,mfmlog
	ld	a,(fstat)		; 512-byte sectors: 1581
	and	30h
	cp	20h
	jr	nz,fl2
	ld	hl,dpb81
	ld	a,2
	jr	flset
fl2:	ld	a,1
	ld	(ftrk),a
	xor	a
	ld	(fsec),a
	ld	(fside),a
	inc	a
	ld	(fns),a
	ld	(fpg),a
	ld	hl,f71buf
	ld	(fbp),hl
	call	fread1
	or	a
	jr	nz,fl9
	ld	hl,f71buf
	ld	a,(hl)
	cp	'C'
	jr	nz,fl9
	inc	hl
	ld	a,(hl)
	cp	'B'
	jr	nz,fl9
	inc	hl
	ld	a,(hl)
	cp	'M'
	jr	nz,fl9
	ld	a,(f71buf+255)
	inc	a
	ld	hl,dpbds
	jr	z,fl3
	ld	hl,dpbss
fl3:	ld	a,1
flset:	push	hl
	push	af
	ld	hl,ftypt
	call	fidxhl
	pop	af
	ld	(hl),a
	ld	(ftype),a
	ld	de,dpb4
	ld	a,(fidx)
	or	a
	jr	z,fl4
	ld	de,dpb5
fl4:	pop	hl
	ld	bc,17
	ldir
	call	setsize
	or	a
	ret
fl9:	scf
	ret

; READ / WRITE one 1 KB CP/M sector. Returns A = 0 ok, 1 error, 2 write protected.
bf71io:	ld	(fop),a
	ld	hl,(dmaadr)
	ld	(fdma),hl
	ld	a,(fop)
	or	a
	call	nz,fromdma		; write: DMA -> f71buf
	ld	hl,f71buf
	ld	(fbp),hl
	ld	a,(ftype)
	cp	3
	jp	z,iomfm
	cp	2
	jr	z,io81
	; GCR: four 256-byte sectors, each placed by the zone map
	ld	hl,(curtrk)
	add	hl,hl
	add	hl,hl
	ld	(fnr),hl
	ld	a,4
	ld	(fcnt),a
	ld	a,1
	ld	(fns),a
	ld	(fpg),a
fi1:	ld	hl,(fnr)
	call	xlat
	call	fxfer
	or	a
	jr	nz,fiex
	ld	hl,(fnr)
	inc	hl
	ld	(fnr),hl
	ld	hl,(fbp)
	inc	h
	ld	(fbp),hl
	ld	hl,fcnt
	dec	(hl)
	jr	nz,fi1
	jr	fidone
	; 1581 (cxdisk c1581$adj): CP/M track t -> t' = t (+1 from 78 on, skipping
	; the half of cylinder 39 that holds the 1581 directory); cylinder t'/2,
	; odd t' = top side; sector s -> 512-byte sectors 2s+1, 2s+2
io81:	ld	a,(curtrk)
	cp	78
	jr	c,io1
	inc	a
io1:	srl	a
	ld	(ftrk),a
	ld	a,0
	jr	nc,io2
	ld	a,10h
io2:	ld	(fside),a
	ld	a,(cursec)
	add	a,a
	inc	a
	ld	(fsec),a
	ld	a,2
	ld	(fns),a
	ld	(fpg),a
	call	fxfer
	or	a
	jr	nz,fiex
fidone:	ld	a,(fop)
	or	a
	call	z,todma			; read: f71buf -> DMA
	xor	a
fiex:	ret

; MFM (cxdisk set$up$MFM): CP/M track t, physical sector s; B = sectors per
; side.  Type 1: cylinder t/2, odd t = side 1 (s += B);  Type 2: t >= 40 is
; side 1, cylinder 79-t;  then s >= B is side 1 (s -= B unless numbering
; continues, C1).  Sector = s + first sector number; side 1 = burst side bit.
iomfm:	ld	hl,(fment)
	inc	hl
	ld	a,(hl)
	ld	(finfo),a
	inc	hl
	ld	a,(hl)
	ld	(fsb),a
	xor	a
	ld	(fside),a
	ld	a,(cursec)
	ld	c,a			; C = sector
	ld	a,(finfo)
	and	0Eh
	ld	b,a			; B = type
	ld	a,(curtrk)		; A = track
	dec	b
	dec	b
	jr	nz,im2
	srl	a			; type 1
	jr	nc,im3
	ld	b,a
	ld	a,(fsb)
	add	a,c
	ld	c,a
	ld	a,b
	jr	im3
im2:	dec	b
	dec	b
	jr	nz,im3
	cp	40			; type 2
	jr	c,im3
	ld	b,a
	ld	a,79
	sub	b
	ld	b,a
	ld	a,10h
	ld	(fside),a
	ld	a,b
im3:	ld	(ftrk),a
	ld	a,(fsb)
	ld	b,a
	ld	a,c
	cp	b
	jr	c,im4
	ld	a,10h			; second half of the track: side 1
	ld	(fside),a
	ld	a,(finfo)
	bit	6,a
	ld	a,c
	jr	nz,im4			; C1: numbering continues on side 1
	sub	b
im4:	ld	c,a
	ld	a,(finfo)
	and	1			; first sector number 0 / 1
	add	a,c
	ld	(fsec),a
	ld	a,1
	ld	(fns),a
	ld	a,(fsize+1)		; 256-byte pages per sector
	or	a
	jr	nz,im5
	inc	a
im5:	ld	(fpg),a
	call	fxfer
	or	a
	jp	nz,fiex
	jp	fidone

; Login of an MFM disk (cxdisk MFM$type).  Build the C128 match key from the
; Inquire status (sector size of track 0/1) and a Query Disk Format of track
; 4 (sector size, sectors per track, first sector number) and look it up in
; the format table.  Several matches: query side 1 to tell single from
; double sided formats, then ask the user.
mfmlog:	ld	a,(fstat)
	and	30h
	add	a,a
	ld	(fkey0),a		; track 0 sector size << 1
	xor	a
	call	fquery
	ld	a,(fkey0)
	ld	c,60h			; query failed: sector size only
	jr	c,ml3
	ld	a,(fqbuf)		; track 4 status: sector size
	and	30h
	add	a,a
	ld	b,a
	ld	a,(fkey0)
	cp	b
	ld	c,7Fh
	jr	z,ml1
	ld	a,80h			; track 0 differs from track 4
	add	a,b
	ld	b,a
	ld	c,0FFh
ml1:	ld	a,(fqbuf+1)		; sectors per track
	sub	4
	add	a,a
	add	a,b
	ld	b,a
	ld	a,(fqbuf+3)		; first sector number
	add	a,b
ml3:	and	c
	ld	(fkey),a
	ld	a,c
	ld	(fmask),a
	xor	a
	ld	(fncand),a
	ld	hl,mfmtab
	ld	de,fcand
	ld	b,MFMN
ml4:	ld	a,(fmask)
	and	(hl)
	push	hl
	ld	hl,fkey
	cp	(hl)
	pop	hl
	jr	nz,ml5
	ld	a,l
	ld	(de),a
	inc	de
	ld	a,h
	ld	(de),a
	inc	de
	ld	a,(fncand)
	inc	a
	ld	(fncand),a
ml5:	push	de
	ld	de,31
	add	hl,de
	pop	de
	djnz	ml4
	ld	a,(fncand)
	or	a
	jr	z,mlnone
	dec	a
	jr	z,mlone
	call	mlside
	ld	a,(fncand)
	dec	a
	jr	z,mlone
	call	mlask
	jr	mlset
mlone:	ld	hl,(fcand)
mlset:	ld	(fment),hl
	ex	de,hl
	ld	a,(fidx)
	add	a,a
	ld	hl,fmentt
	add	a,l
	ld	l,a
	jr	nc,ml6
	inc	h
ml6:	ld	(hl),e
	inc	hl
	ld	(hl),d
	ld	hl,4			; DPB
	add	hl,de
	ld	a,3
	jp	flset
mlnone:	ld	hl,s_nomfm
	call	puts
	scf
	ret

; keep only the candidates whose sidedness matches the disk (side 1 present?)
mlside:	ld	a,10h
	call	fquery
	ld	a,0
	jr	c,mls0
	inc	a
mls0:	ld	(fwant),a
	ld	hl,fcand
	ld	de,fcand2
	ld	a,(fncand)
	ld	b,a
	ld	c,0
mls1:	push	bc
	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	inc	hl
	push	hl
	ld	h,b
	ld	l,c
	inc	hl
	inc	hl
	inc	hl
	ld	a,(fwant)
	cp	(hl)
	pop	hl
	jr	nz,mls2
	ld	a,c
	ld	(de),a
	inc	de
	ld	a,b
	ld	(de),a
	inc	de
	pop	bc
	inc	c
	push	bc
mls2:	pop	bc
	djnz	mls1
	ld	a,c
	or	a
	ret	z			; none left: keep the whole list
	ld	(fncand),a
	add	a,a
	ld	c,a
	ld	b,0
	ld	hl,fcand2
	ld	de,fcand
	ldir
	ret

; ask which format: 1..n, RETURN = the first.  HL = table entry
mlask:	ld	hl,s_mfmq
	call	puts
	ld	hl,fcand
	ld	a,(fncand)
	ld	b,a
	ld	c,'1'
mq1:	push	bc
	push	hl
	ld	a,' '
	call	term
	pop	hl
	pop	bc
	push	bc
	push	hl
	ld	a,c
	call	term
	ld	a,'='
	call	term
	pop	hl
	push	hl
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ld	hl,21			; name
	add	hl,de
	ld	b,10
mq2:	push	bc
	push	hl
	ld	a,(hl)
	call	term
	pop	hl
	pop	bc
	inc	hl
	djnz	mq2
	pop	hl
	inc	hl
	inc	hl
	pop	bc
	inc	c
	djnz	mq1
	ld	hl,s_mfmq2
	call	puts
mq3:	call	conin
	cp	0Dh
	ld	b,0
	jr	z,mq4
	sub	'1'
	jr	c,mq3
	ld	b,a
	ld	a,(fncand)
	dec	a
	cp	b
	jr	c,mq3
mq4:	ld	a,b
	add	a,'1'
	call	term
	ld	hl,s_crlf2
	call	puts
	ld	a,b
	add	a,a
	ld	hl,fcand
	add	a,l
	ld	l,a
	jr	nc,mq5
	inc	h
mq5:	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	ret

; Query Disk Format of track 4, A = side bit (0 / 10h): status, offset
; track status, then sectors per track, track, first sector, last sector,
; interleave in fqbuf.  CY = failed or not an MFM disk.
fquery:	or	8Ah
	ld	(bbuf+2),a
	ld	a,'U'
	ld	(bbuf),a
	ld	a,'0'
	ld	(bbuf+1),a
	ld	a,4
	ld	(bbuf+3),a
	ld	hl,bbuf
	ld	b,4
	call	bsend
	ret	c
	call	ctog
	call	fsget
	jr	c,fq9
	bit	7,a			; not MFM: nothing follows
	jr	z,fq9
	and	0Eh
	jr	nz,fq9
	call	ctog
	call	fsget
	jr	c,fq9
	ld	(fqbuf),a
	and	0Eh
	jr	nz,fq9
	ld	hl,fqbuf+1
	ld	b,5
fq1:	call	ctog
	call	fsget
	jr	c,fq9
	ld	(hl),a
	inc	hl
	djnz	fq1
	call	busfree
	or	a
	ret
fq9:	call	busfree
	scf
	ret

; one burst transfer with retries: A = 0 ok, 1 error, 2 write protected
fxfer:	ld	a,3
	ld	(ftry),a
fx1:	ld	a,(fop)
	or	a
	jr	nz,fx2
	call	fread1
	jr	fx3
fx2:	call	fwrite1
fx3:	or	a
	ret	z
	inc	a			; timeout (0FFh): no write-protect check
	jr	z,fx4
	ld	a,(fstat)
	and	0Fh
	cp	08h
	ld	a,2
	ret	z
fx4:	call	finq			; disk changed (0Bh) or error: inquire, retry
	ld	a,(ftype)
	cp	3
	jr	nz,fx5
	xor	a			; MFM: query the format again as well
	call	fquery
fx5:	ld	hl,ftry
	dec	(hl)
	jr	nz,fx1
	ld	a,1
	ret

; f71buf <-> 1 KB at (fdma) in the DMA bank
; (f71buf is in bank 0, the DMA buffer in the DMA bank: copy through common)
todma:	xor	a
	ld	(xsb),a
	ld	a,(dmabnk)
	ld	(xdb),a
	ld	hl,f71buf
	ld	de,(fdma)
	ld	bc,(fsize)
	jp	bxcopy
fromdma: ld	a,(dmabnk)
	ld	(xsb),a
	xor	a
	ld	(xdb),a
	ld	hl,(fdma)
	ld	de,f71buf
	ld	bc,(fsize)
	jp	bxcopy

; build and send "U0" cmd+side trk sec count (A = 0 read, 2 write)
fcmdsend: ld	hl,fside
	or	(hl)
	ld	(bbuf+2),a
	ld	a,'U'
	ld	(bbuf),a
	ld	a,'0'
	ld	(bbuf+1),a
	ld	a,(ftrk)
	ld	(bbuf+3),a
	ld	a,(fsec)
	ld	(bbuf+4),a
	ld	a,(fns)
	ld	(bbuf+5),a
	ld	hl,bbuf
	ld	b,6
	jp	bsend

; burst read (fns) sectors of (fpg) pages to (fbp): every status and data
; byte is clocked out by one CLK toggle. A = 0 ok, status, or 0FFh timeout
fread1:	xor	a
	call	fcmdsend
	jr	c,fto
	ld	hl,(fbp)
	ld	a,(fns)
	ld	(fcnt2),a
fr0:	call	ctog			; status byte of this sector
	call	fsget
	jr	c,fto
	ld	(fstat),a
	and	0Eh
	jr	nz,ferr
	ld	a,(fpg)
	ld	c,a
	ld	b,0
fr2:	call	ctog
	call	fsget
	jr	c,fto
	ld	(hl),a
	inc	hl
	djnz	fr2
	dec	c
	jr	nz,fr2
	ld	a,(fcnt2)
	dec	a
	ld	(fcnt2),a
	jr	nz,fr0
	call	busfree
	xor	a
	ret
ferr:	call	busfree
	ld	a,(fstat)
	ret
fto:	call	busfree
	ld	a,0FFh
	ld	(fstat),a
	ret

; burst write (cxdisk wr$1571$data): per sector the drive toggles CLK for each
; byte and we answer on the fast serial port; then we pull CLK low and the
; drive returns that sector's status byte
fwrite1: ld	a,2
	call	fcmdsend
	jr	c,fto
	ld	hl,(fbp)
	ld	a,(fns)
	ld	(fcnt2),a
fw0:	ld	a,(fpg)
	ld	d,a
	ld	b,0
	ld	c,0			; CLK state we last saw (released)
fw1:	ld	a,c
	xor	IECCLK
	ld	c,a
	push	bc
	ld	b,IECCLK
	call	waitlong
	pop	bc
	jr	c,fto
	ld	a,(hl)
	out	(FSDAT),a
	inc	hl
fw2:	in	a,(FSST)
	and	2
	jr	nz,fw2
	djnz	fw1
	dec	d
	jr	nz,fw1
	ld	a,2			; reset the receiver for the status
	out	(FSST),a
	ld	a,IECCLK
	call	setb
	call	fsget
	jr	c,fto
	ld	(fstat),a
	call	busfree
	ld	a,(fstat)
	and	0Eh
	jr	nz,ferr
	ld	a,(fcnt2)
	dec	a
	ld	(fcnt2),a
	jr	nz,fw0
	xor	a
	ret

; Inquire Disk (U0 04): logs the disk for burst access; status in (fstat).
; CY on error.
finq:	ld	a,'U'
	ld	(bbuf),a
	ld	a,'0'
	ld	(bbuf+1),a
	ld	a,04h
	ld	(bbuf+2),a
	ld	hl,bbuf
	ld	b,3
	call	bsend
	ret	c
	call	ctog
	call	fsget
	push	af
	call	busfree
	pop	af
	ret	c
	ld	(fstat),a
	and	0Eh
	ret	z
	scf
	ret

; ---- IEC host primitives (KERNAL-style, see rom/monitor.asm)
; send a burst command (HL = bytes, B = count) to channel 15 of drive 8,
; announcing fast serial; last byte with EOI. CY on error.
bsend:	ld	(bptr),hl
	ld	a,b
	ld	(blen),a
	ld	a,1
	ld	(fastm),a
	ld	a,(fdev)		; LISTEN device
	or	20h
	call	atncmd
	jr	c,bs9
	ld	a,6Fh			; channel 15
	call	sendb
	jr	c,bs9
	call	atnoff
bs1:	ld	hl,(bptr)
	ld	a,(hl)
	inc	hl
	ld	(bptr),hl
	ld	(btmp),a
	ld	a,(blen)
	dec	a
	ld	(blen),a
	jr	nz,bs2
	ld	a,1
	ld	(eoif),a
bs2:	ld	a,(btmp)
	call	sendb
	jr	c,bs9
	ld	a,(blen)
	or	a
	jr	nz,bs1
	ld	a,3Fh			; UNLISTEN (announced fast too)
	call	atncmd
	ld	de,50
	call	delay
	call	busfree
	xor	a
	ld	(fastm),a
	ld	a,2			; reset the receiver
	out	(FSST),a
	or	a
	ret
bs9:	xor	a
	ld	(fastm),a
	call	busfree
	scf
	ret

ctog:	push	hl
	ld	hl,iecsh
	ld	a,(hl)
	xor	IECCLK
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret

; wait for a fast-serial byte, up to ~4 s; A = byte, CY on timeout
fsget:	push	hl
	push	de
	push	bc
	ld	b,200
fg0:	call	usnow
	ld	(tstart),hl
fg1:	in	a,(FSST)
	rrca
	jr	c,fg2
	call	usnow
	ld	de,(tstart)
	or	a
	sbc	hl,de
	ld	de,20000
	or	a
	sbc	hl,de
	jr	c,fg1
	djnz	fg0
	pop	bc
	pop	de
	pop	hl
	scf
	ret
fg2:	in	a,(FSDAT)
	pop	bc
	pop	de
	pop	hl
	or	a
	ret

setb:	push	hl
	ld	hl,iecsh
	or	(hl)
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret
clrb:	push	hl
	cpl
	ld	hl,iecsh
	and	(hl)
	ld	(hl),a
	out	(IECO),a
	pop	hl
	ret
busfree: xor	a
	ld	(iecsh),a
	out	(IECO),a
	ret

usnow:	in	a,(USL)
	ld	l,a
	in	a,(USH)
	ld	h,a
	ret

delay:	push	bc
	push	hl
	call	usnow
	ld	(tstart),hl
dy1:	call	usnow
	ld	bc,(tstart)
	or	a
	sbc	hl,bc
	or	a
	sbc	hl,de
	jr	c,dy1
	pop	hl
	pop	bc
	ret

; wait until (IECI and B) = C, at most DE microseconds; CY on timeout
waitl:	push	hl
	call	usnow
	ld	(tstart),hl
wl1:	in	a,(IECI)
	and	b
	cp	c
	jr	z,wl2
	call	usnow
	push	bc
	ld	bc,(tstart)
	or	a
	sbc	hl,bc
	or	a
	sbc	hl,de
	pop	bc
	jr	c,wl1
	pop	hl
	scf
	ret
wl2:	pop	hl
	or	a
	ret

; same, up to ~10 s
waitlong: push	hl
	push	de
	ld	l,200
wg1:	ld	de,50000
	call	waitl
	jr	nc,wg2
	dec	l
	jr	nz,wg1
	pop	de
	pop	hl
	scf
	ret
wg2:	pop	de
	pop	hl
	or	a
	ret

; A = command under ATN; with (fastm) set announce a fast host first
; ($FF on the SRQ fast serial port, C128 KERNAL list1)
atncmd:	push	af
	ld	a,(fastm)
	or	a
	jr	z,ac0
	ld	a,(iecsh)
	and	IECATN
	jr	nz,ac0
	ld	a,0FFh
	out	(FSDAT),a
	ld	de,0
acw:	in	a,(FSST)
	and	2
	jr	z,acw2
	inc	de
	ld	a,d
	cp	40h
	jr	c,acw
acw2:	ld	de,100
	call	delay
	ld	a,2
	out	(FSST),a
ac0:	xor	a
	ld	(eoif),a
	ld	a,IECDAT
	call	clrb
	ld	a,IECATN+IECCLK
	call	setb
	ld	b,IECDAT		; a device answers by pulling DATA
	ld	c,IECDAT
	ld	de,2000
	call	waitl
	jr	c,ac9
	pop	af
	jp	sendb
ac9:	pop	af
	call	busfree
	scf
	ret

atnoff:	ld	a,IECATN
	jp	clrb

; send byte A (EOI if (eoif) <> 0); CY on error. Leaves CLK asserted.
sendb:	ld	(txb),a
	ld	a,IECCLK
	call	clrb
	ld	b,IECDAT		; wait until every listener is ready
	ld	c,0
	call	waitlong
	ret	c
	ld	a,(eoif)
	or	a
	jr	z,sb2
	ld	b,IECDAT		; EOI: listener acknowledges with a DATA pulse
	ld	c,IECDAT
	ld	de,2000
	call	waitl
	ret	c
	ld	c,0
	call	waitl
	ret	c
sb2:	ld	a,IECCLK
	call	setb
	ld	a,8
	ld	(bitn),a
sb3:	ld	a,(txb)
	rrca
	ld	(txb),a
	ld	a,IECDAT
	jr	c,sb4
	call	setb
	jr	sb5
sb4:	call	clrb
sb5:	ld	de,40
	call	delay
	ld	a,IECCLK
	call	clrb
	ld	de,40
	call	delay
	ld	a,IECCLK
	call	setb
	ld	a,IECDAT
	call	clrb
	ld	hl,bitn
	dec	(hl)
	jr	nz,sb3
	ld	b,IECDAT		; listener accepts the byte by pulling DATA
	ld	c,IECDAT
	ld	de,2000
	jp	waitl

; ------------------------------------------------------------ phase A
; Foreign raw images on the SD slots A:-D:, recognised by their size in
; 512-byte blocks (ports B8h-BAh after DSEL):
;   400 Kaypro II (.img, cpmtools kpii order: block = track*10 + sector)
;   800 Kaypro 4  (.img, kpiv: 80 logical tracks, sides alternate)
;   341 C128 CP/M single sided .d64, 683 double sided .d71 (GCR sector
;       layout as on a real 1571: zones + interleave 5, side 2 = tracks 36-70;
;       track 1 sector 0 must start with "CBM")
; anything else is our native 8 MB format.
IMGNAT:	equ	0
IMGKAY:	equ	1
IMGGCR:	equ	2
IMGD81:	equ	3			; C128 CP/M 1581 .d81 (1600 blocks, BAM full)

IMGLIN:	equ	4			; linear raw image (QX-10, C64, Apple, IBM 3740)

; Format codes (SETFMT): 0 auto, 1 native, 2 Kaypro II, 3 Kaypro 4, 4 Epson
; QX-10, 5 C128 GCR (.d64/.d71), 6 C128 1581 (.d81), 7 C64 CP/M (.d64),
; 8 Apple II Softcard DOS order (.dsk), 9 Apple ProDOS order (.po),
; 10 IBM 3740 8" SSSD.  Auto by size: 400 2, 800 3, 341/683 5, 1600 6,
; 280 8, 500 10, 8 MB and more native; QX-10, C64 CP/M and ProDOS order
; only by override (they look like Kaypro 4, a plain CBM disk, DOS order).
FMTMAX:	equ	10

; login of drive A = (curdsk) 0..3: set imgtypt[d] and the drive's DPB
bimglog: out	(DSEL),a
	ld	hl,fovr			; SETFMT override for this slot?
	call	il_slot
	ld	a,(hl)
	or	a
	jr	nz,il_code
	in	a,(DSIZE+2)		; size in blocks, bits 23..16
	or	a
	ld	a,1
	jr	nz,il_code
	in	a,(DSIZE+1)
	ld	h,a
	in	a,(DSIZE)
	ld	l,a
	ld	ix,il_sizes		; size -> format code
il_sz1:	ld	e,(ix+0)
	ld	d,(ix+1)
	ld	a,d
	or	e
	jr	z,il_sz2
	call	il_cmp
	ld	a,(ix+2)
	jr	z,il_code
	inc	ix
	inc	ix
	inc	ix
	jr	il_sz1
il_sz2:	ld	de,4000h		; smaller than 8 MB and unknown: refuse it
	or	a			; rather than write over a foreign image
	sbc	hl,de
	jp	c,il_bad
	ld	a,1
il_code: ld	(il_fc),a		; remember the format for SETFMT
	ld	hl,lfmt
	call	il_slot
	ld	a,(il_fc)
	ld	(hl),a
	cp	FMTMAX+1
	jp	nc,il_bad
	dec	a
	jp	z,il_nat
	dec	a
	jr	z,il_k2
	dec	a
	jr	z,il_k4
	dec	a
	jp	z,il_lin		; 4 QX-10
	dec	a
	jp	z,il_gcr
	dec	a
	jp	z,il_d81
	jp	il_lin			; 7..10
il_k2:	ld	de,mfmtab+5*31+4	; KayPro II DPB (generated table, entry 5)
	jr	il_kay
il_k4:	ld	de,mfmtab+4*31+4	; KayPro IV DPB (entry 4)
	jr	il_kay
il_sizes: defw	400
	defb	2
	defw	800
	defb	3
	defw	341
	defb	5
	defw	683
	defb	5
	defw	1600
	defb	6
	defw	280
	defb	8
	defw	500
	defb	10
	defw	0
; HL += (curdsk)
il_slot: ld	a,(curdsk)
	add	a,l
	ld	l,a
	ret	nc
	inc	h
	ret
; linear formats: descriptor = lintab[code - 4]
il_lin:	ld	a,(il_fc)
	sub	4
	cp	3			; codes 4, 7.. 10 -> 0, 3..6
	jr	c,il_l1
	sub	2
il_l1:	ld	l,a			; descriptor = lintab + 7 * index
	ld	h,0
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl
	add	hl,hl
	or	a
	sbc	hl,de
	ld	de,lintab
	add	hl,de
	push	hl			; this drive's descriptor
	ex	de,hl
	ld	hl,lindt
	ld	a,(curdsk)
	add	a,a
	add	a,l
	ld	l,a
	jr	nc,il_l2
	inc	h
il_l2:	ld	(hl),e
	inc	hl
	ld	(hl),d
	pop	hl
	ld	e,(hl)			; its DPB
	inc	hl
	ld	d,(hl)
	ld	a,IMGLIN
	jp	il_set
il_nat:	ld	hl,0			; a saved RAM disk is not a drive
	call	blkrd
	jr	c,il_n2
	ld	hl,blkbuf
	ld	de,rimgsig
	ld	b,12
il_n1:	ld	a,(de)
	cp	(hl)
	jr	nz,il_n2
	inc	hl
	inc	de
	djnz	il_n1
	jp	il_bad
il_n2:	ld	de,dpb
	ld	a,IMGNAT
	jr	il_set
il_kay:	ld	a,IMGKAY
	jr	il_set
il_gcr:	ld	hl,0			; boot sector: block 0, first half
	call	blkrd
	jr	c,il_bad
	ld	a,(blkbuf)		; not a C128 CP/M disk (plain CBM, C64
	cp	'C'			; CP/M ...): refuse
	jr	nz,il_bad
	ld	a,(blkbuf+1)
	cp	'B'
	jr	nz,il_bad
	ld	a,(blkbuf+2)
	cp	'M'
	jr	nz,il_bad
	ld	a,(blkbuf+255)
	inc	a
	ld	de,dpbds		; last byte 0FFh: double sided
	jr	z,il_g2
	in	a,(DSIZE+1)		; (a .d71 forced with SETFMT stays DS)
	cp	683 >> 8
	jr	z,il_g2
	ld	de,dpbss
il_g2:	ld	a,IMGGCR
	jr	il_set
	; .d81: a C128 CP/M 1581 disk has no free block in the 1581 BAM
	; (logical track 40 sector 1 and 2 = block 780 second half, block 781
	; first half; one free-count byte per track at +16, +22, ...)
il_d81:	ld	hl,780
	call	blkrd
	jr	c,il_bad
	ld	hl,blkbuf+256+16
	call	il_free
	jr	nz,il_bad
	ld	hl,781
	call	blkrd
	jr	c,il_bad
	ld	hl,blkbuf+16
	call	il_free
	jr	nz,il_bad
	ld	de,dpb81
	ld	a,IMGD81
il_set:	push	de			; DE = DPB to install, A = type
	ld	hl,imgtypt
	ld	c,a
	ld	a,(curdsk)
	ld	e,a
	ld	d,0
	add	hl,de
	ld	(hl),c
	ld	hl,dpba			; this drive's DPB: dpba + 17 * d
	ld	de,17
	inc	a
il_s1:	dec	a
	jr	z,il_s2
	add	hl,de
	jr	il_s1
il_s2:	ex	de,hl
	pop	hl
	ld	bc,17
	ldir
	ld	hl,1			; HL <> 0: select ok
	ret
il_bad:	ld	hl,0			; HL = 0: select error
	ret
; Z if the 40 free-count bytes at HL, 6 apart, are all zero
il_free: ld	b,40
	ld	de,6
	xor	a
if1:	or	(hl)
	add	hl,de
	djnz	if1
	or	a
	ret
; Z if HL = DE (HL kept)
il_cmp:	push	hl
	or	a
	sbc	hl,de
	pop	hl
	ret

; READ / WRITE (A = 0 / 2) on a Kaypro or GCR image.  A = 0 ok, 1 error.
bimgio:	ld	(fop),a
	ld	hl,(dmaadr)
	ld	(fdma),hl
	ld	a,(curdsk)
	out	(DSEL),a
	ld	hl,imgtypt
	ld	e,a
	ld	d,0
	add	hl,de
	ld	a,(hl)
	cp	IMGLIN
	jp	z,idlin
	cp	IMGD81
	jp	z,id81
	cp	IMGKAY
	jp	nz,ig1
	; Kaypro: one 512-byte sector = one block, track * 10 + sector
	ld	hl,512
	ld	(fsize),hl
	ld	hl,(curtrk)
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl
	add	hl,de
	add	hl,hl			; * 10
	ld	a,(cursec)
	ld	e,a
	ld	d,0
	add	hl,de
	ld	a,(fop)
	or	a
	jr	nz,ik2
	call	blkrd
	jr	c,ig_err
	ld	hl,blkbuf
	jr	ig_todma
ik2:	push	hl
	ld	de,blkbuf
	call	ig_fromdma
	pop	hl
	call	blkwr
	jr	c,ig_err
	xor	a
	ret
ig_todma: ld	(fbp),hl		; copy (fsize) bytes at HL (bank 0) to DMA
	xor	a
	ld	(xsb),a
	ld	a,(dmabnk)
	ld	(xdb),a
	ld	de,(fdma)
	ld	bc,(fsize)
	call	bxcopy
	xor	a
	ret
ig_fromdma: ld	a,(dmabnk)		; DMA -> blkbuf (Kaypro) / f71buf (GCR)
	ld	(xsb),a
	xor	a
	ld	(xdb),a
	ld	hl,(fdma)
	ld	bc,(fsize)
	jp	bxcopy
ig_err:	ld	a,1
	ret
	; C128 GCR: the 1 KB "track" is four 256-byte sectors placed by xlat
ig1:	ld	hl,1024
	ld	(fsize),hl
	ld	a,(fop)
	or	a
	jr	z,ig2
	ld	de,f71buf
	call	ig_fromdma
ig2:	ld	hl,(curtrk)
	add	hl,hl
	add	hl,hl
	ld	(fnr),hl
	ld	hl,f71buf
	ld	(fbp),hl
	ld	a,4
	ld	(fcnt),a
ig3:	ld	hl,(fnr)
	call	xlat			; (ftrk) 1..70, (fsec)
	ld	a,(ftrk)
	ld	b,a
	ld	a,(fsec)
	ld	c,a
	call	gcrlin			; HL = 256-byte sector index in the image
	srl	h
	rr	l			; block, CY = second half
	ld	a,0
	rla
	ld	(fhalf),a
	push	hl
	call	blkrd
	pop	hl
	jr	c,ig_err
	ld	de,blkbuf		; DE = this sector inside blkbuf
	ld	a,(fhalf)
	or	a
	jr	z,ig4
	inc	d
ig4:	ld	a,(fop)
	or	a
	jr	nz,ig5
	ex	de,hl			; read: blkbuf part -> f71buf
	ld	de,(fbp)
	ld	bc,256
	ldir
	jr	ig6
ig5:	push	hl			; write: f71buf part -> blkbuf, write back
	ld	hl,(fbp)
	ld	bc,256
	ldir
	pop	hl
	call	blkwr
	jr	c,ig_err
ig6:	ld	hl,(fbp)
	inc	h
	ld	(fbp),hl
	ld	hl,(fnr)
	inc	hl
	ld	(fnr),hl
	ld	hl,fcnt
	dec	(hl)
	jr	nz,ig3
	ld	a,(fop)
	or	a
	ld	hl,f71buf
	jp	z,ig_todma		; read: deliver the 1 KB
	xor	a			; write: done
	ret

; .d81: CP/M track t, 1 KB sector s (0..4) is linear in the image, at
; (t' * 5 + s) KB with t' = t + 1 from track 78 on (the skipped half
; cylinder is logical track 40 sectors 0-19: the 1581 directory).  Two blocks.
id81:	ld	hl,1024
	ld	(fsize),hl
	ld	a,(fop)
	or	a
	jr	z,d81x1
	ld	de,f71buf
	call	ig_fromdma
d81x1:	ld	a,(curtrk)
	cp	78
	jr	c,d81x2
	inc	a
d81x2:	ld	l,a			; HL = (t' * 5 + s) * 2
	ld	h,0
	ld	d,h
	ld	e,l
	add	hl,hl
	add	hl,hl
	add	hl,de
	ld	a,(cursec)
	ld	e,a
	add	hl,de
	add	hl,hl
	ld	(fnr),hl
	ld	de,f71buf
	ld	(fbp),de
	ld	a,2
	ld	(fcnt),a
d81x3:	ld	a,(fop)
	or	a
	jr	nz,d81x4
	ld	hl,(fnr)		; read block -> f71buf half
	call	blkrd
	jp	c,ig_err
	ld	hl,blkbuf
	ld	de,(fbp)
	ld	bc,512
	ldir
	jr	d81x5
d81x4:	ld	hl,(fbp)		; f71buf half -> block
	ld	de,blkbuf
	ld	bc,512
	ldir
	ld	hl,(fnr)
	call	blkwr
	jp	c,ig_err
d81x5:	ld	hl,(fbp)
	inc	h
	inc	h
	ld	(fbp),hl
	ld	hl,(fnr)
	inc	hl
	ld	(fnr),hl
	ld	hl,fcnt
	dec	(hl)
	jr	nz,d81x3
	ld	a,(fop)
	or	a
	ld	hl,f71buf
	jp	z,ig_todma
	xor	a
	ret

; ---- linear raw images: descriptor = DPB (word), sector size code (0 128,
; 1 256, 2 512), sectors per track, skew table (word, 0 = none), flags
; (bit 0: C64 CP/M .d64: GCR track layout, track 18 skipped)
lintab:	defw	mfmtab+1*31+4		; 0 Epson QX-10 (cpmtools epsqx10)
	defb	2,20
	defw	0
	defb	0
	defw	dpbc64			; 1 C64 CP/M (cxdisk dpb$c64$cpm)
	defb	1,17
	defw	0
	defb	1
	defw	dpbapl			; 2 Apple II Softcard, DOS order (apple-do)
	defb	1,16
	defw	skado
	defb	0
	defw	dpbapl			; 3 ProDOS order (apple-po)
	defb	1,16
	defw	skapo
	defb	0
	defw	dpbibm			; 4 IBM 3740 8" SSSD (ibm-3740, skew 6)
	defb	0,26
	defw	skibm
	defb	0
; dpb 256,17,34,1024,64,3
dpbc64:	defw	34
	defb	3,7,0
	defw	130,63
	defb	0C0h,0
	defw	16,3
	defb	1,1
; dpb 256,16,35,1024,64,3
dpbapl:	defw	32
	defb	3,7,0
	defw	127,63
	defb	0C0h,0
	defw	16,3
	defb	1,1
; dpb 128,26,77,1024,64,2
dpbibm:	defw	26
	defb	3,7,0
	defw	242,63
	defb	0C0h,0
	defw	16,2
	defb	0,0
; logical -> physical sector (0-based), from cpmtools skewtab / skew 6
skado:	defb	0,6,12,3,9,15,14,5,11,2,8,7,13,4,10,1
skapo:	defb	0,9,3,12,6,15,1,10,4,13,7,8,2,11,5,14
skibm:	defb	0,6,12,18,24,4,10,16,22,2,8,14,20,1,7,13,19,25,5,11,17,23,3,9,15,21

; READ / WRITE one physical sector of a linear image
idlin:	ld	hl,lindt		; this drive's descriptor -> IX
	ld	a,(curdsk)
	add	a,a
	add	a,l
	ld	l,a
	jr	nc,idl0
	inc	h
idl0:	ld	a,(hl)
	inc	hl
	ld	h,(hl)
	ld	l,a
	push	hl
	pop	ix
	ld	hl,128			; sector size
	ld	b,(ix+2)
	inc	b
idl1:	dec	b
	jr	z,idl2
	add	hl,hl
	jr	idl1
idl2:	ld	(fsize),hl
	ld	a,(fop)
	or	a
	jr	z,idl3
	ld	de,f71buf
	call	ig_fromdma
idl3:	ld	a,(cursec)		; physical sector, through the skew table
	ld	c,a
	ld	l,(ix+4)
	ld	h,(ix+5)
	ld	a,h
	or	l
	jr	z,idl4
	ld	b,0
	add	hl,bc
	ld	c,(hl)
idl4:	bit	0,(ix+6)
	jr	z,idl5
	ld	a,(curtrk)		; C64 CP/M: track (+1 from 18), GCR layout
	cp	18
	jr	c,idl4b
	inc	a
idl4b:	ld	b,a
	call	gcrlin			; HL = 256-byte sector index
	jr	idl6
idl5:	ld	hl,(curtrk)		; index = track * spt + sector
	ld	e,(ix+3)
	ld	d,0
	call	mul16			; HL = HL * DE
	ld	b,0
	add	hl,bc
idl6:	ld	de,0			; DE = offset within the block
	ld	a,(ix+2)
	cp	2
	jr	z,idl8			; 512: block = index
	cp	1
	jr	nz,idl7
	ld	a,l			; 256: block = index / 2, offset (index & 1) * 256
	and	1
	ld	d,a
	srl	h
	rr	l
	jr	idl8
idl7:	ld	a,l			; 128: block = index / 4, offset (index & 3) * 128
	and	3
	srl	a			; bit 1 -> D (256), bit 0 -> E bit 7 (128)
	ld	d,a
	jr	nc,idl7b
	ld	e,80h
idl7b:	srl	h
	rr	l
	srl	h
	rr	l
idl8:	ld	(lofs),de
	push	hl
	call	blkrd
	pop	hl
	jp	c,ig_err
	ld	de,(lofs)
	ld	a,(fop)
	or	a
	jr	nz,idl9
	ld	hl,blkbuf		; read: blkbuf + offset -> DMA
	add	hl,de
	jp	ig_todma
idl9:	push	hl			; write: f71buf -> blkbuf + offset, write back
	ld	hl,blkbuf
	add	hl,de
	ex	de,hl
	ld	hl,f71buf
	ld	bc,(fsize)
	ldir
	pop	hl
	call	blkwr
	jp	c,ig_err
	xor	a
	ret

; ---- Kaypro ESC L / ESC D: Bresenham line from (kline) r1 c1 to r2 c2 on
; the 160 x 100 pixel screen, each pixel through kpixel ((kpset) set/clear)
bline:	ld	a,(kline+1)		; x = column, y = row (16 bit)
	ld	l,a
	ld	h,0
	ld	(lx0),hl
	ld	a,(kline+0)
	ld	l,a
	ld	(ly0),hl
	ld	a,(kline+3)
	ld	l,a
	ld	(lx1),hl
	ld	a,(kline+2)
	ld	l,a
	ld	(ly1),hl
	ld	hl,(lx1)		; dx = |x1 - x0|, sx = sign
	ld	de,(lx0)
	or	a
	sbc	hl,de
	ld	de,1
	bit	7,h
	jr	z,bl1
	call	bneg
	ld	de,0FFFFh
bl1:	ld	(ldx),hl
	ld	(lsx),de
	ld	hl,(ly1)		; dy = -|y1 - y0|, sy = sign
	ld	de,(ly0)
	or	a
	sbc	hl,de
	ld	de,1
	bit	7,h
	jr	z,bl2
	call	bneg
	ld	de,0FFFFh
bl2:	ld	(lsy),de
	call	bneg
	ld	(ldy),hl
	ld	de,(ldx)		; err = dx + dy
	add	hl,de
	ld	(lerr),hl
bl3:	ld	a,(lx0)			; plot
	ld	b,a
	ld	a,(ly0)
	ld	c,a
	call	kpixel
	ld	hl,(lx0)		; at the end?
	ld	de,(lx1)
	or	a
	sbc	hl,de
	jr	nz,bl4
	ld	hl,(ly0)
	ld	de,(ly1)
	or	a
	sbc	hl,de
	ret	z
bl4:	ld	hl,(lerr)		; e2 = 2 * err
	add	hl,hl
	ld	(le2),hl
	ld	de,(ldy)		; e2 >= dy: err += dy, x += sx
	or	a
	sbc	hl,de
	bit	7,h
	jr	nz,bl5
	ld	hl,(lerr)
	add	hl,de
	ld	(lerr),hl
	ld	hl,(lx0)
	ld	de,(lsx)
	add	hl,de
	ld	(lx0),hl
bl5:	ld	hl,(ldx)		; e2 <= dx: err += dx, y += sy
	ld	de,(le2)
	or	a
	sbc	hl,de
	bit	7,h
	jr	nz,bl3
	ld	hl,(lerr)
	ld	de,(ldx)
	add	hl,de
	ld	(lerr),hl
	ld	hl,(ly0)
	ld	de,(lsy)
	add	hl,de
	ld	(ly0),hl
	jr	bl3
; HL = -HL
bneg:	ld	a,h
	cpl
	ld	h,a
	ld	a,l
	cpl
	ld	l,a
	inc	hl
	ret

; HL = HL * DE (16 bit)
mul16:	push	bc
	ld	b,h
	ld	c,l
	ld	hl,0
	ld	a,16
mu1:	add	hl,hl
	ex	de,hl
	add	hl,hl
	ex	de,hl
	jr	nc,mu2
	add	hl,bc
mu2:	dec	a
	jr	nz,mu1
	pop	bc
	ret

; HL = linear 256-byte sector index of track B (1..70), sector C in a
; .d64/.d71 image (side 2 = tracks 36..70 after the 683 sectors of side 1)
gcrlin:	ld	hl,0
	ld	a,b
	cp	36
	jr	c,gl1
	sub	35
	ld	hl,683
gl1:	ld	b,a
	ld	e,1
gl2:	ld	a,e
	cp	b
	jr	z,gl3
	ld	a,e
	cp	18
	ld	a,21
	jr	c,gl2a
	ld	a,e
	cp	25
	ld	a,19
	jr	c,gl2a
	ld	a,e
	cp	31
	ld	a,18
	jr	c,gl2a
	ld	a,17
gl2a:	add	a,l
	ld	l,a
	jr	nc,gl2b
	inc	h
gl2b:	inc	e
	jr	gl2
gl3:	ld	a,c
	add	a,l
	ld	l,a
	ret	nc
	inc	h
	ret

; read / write block HL of the selected image (DSEL already set) via
; blkbuf; CY on error
blkrd:	call	blklba
	ld	a,1
	call	bdcmd
	ret	c
	xor	a
	out	(DPTR),a
	ld	hl,blkbuf
	ld	c,DDATA
	ld	b,0
	inir
	inir
	or	a
	ret
blkwr:	call	blklba
	xor	a
	out	(DPTR),a
	ld	hl,blkbuf
	ld	c,DDATA
	ld	b,0
	otir
	otir
	ld	a,2
	jr	bdcmd
blklba:	ld	a,l
	out	(DLBA0),a
	ld	a,h
	out	(DLBA0+1),a
	xor	a
	out	(DLBA0+2),a
	out	(DLBA0+3),a
	ret
bdcmd:	out	(DCMD),a
bd1:	in	a,(DCMD)
	rrca
	jr	c,bd1
	rrca				; CY = error
	ret

; ------------------------------------------------------------ RAM disk image
; RAMDISK.IMG on an SD slot: block 0 = header ("CHAMRAMIMG01", then a byte
; 1 = holds a saved M:, then the number of 4 KB blocks saved); CP/M block b
; of M: at image blocks 1 + b * 8 .. + 7.  Only the directory (blocks 0-3)
; and the blocks the directory uses are written / read.
RIMGB:	equ	1 + 2868 * 8		; image size needed, in 512-byte blocks

; A = function (1 save, 2 load, 3 find), E = slot
; RTC -> SCB date and time (TIME, through bnkcall; runs in bank 0)
rtcread: in	a,(RTCST)
	cp	80h			; exactly 80h: older cores read FFh
	ret	nz
	in	a,(RTCP)		; seconds (latches F1h-F8h)
	and	7Fh
	call	bcd2b
	ld	l,a
	in	a,(RTCP+1)		; minutes
	and	7Fh
	call	bcd2b
	ld	h,a
	in	a,(RTCP+2)		; hours (24-hour mode)
	and	3Fh
	call	bcd2b
	ld	d,a
	in	a,(RTCAGE)		; add the seconds since the controller read the chip
	ld	e,0			; E = 1: the day rolled over
	add	a,l
	ld	l,a
	jr	nc,rt2
	ld	a,l			; > 255 s: add 4 min 16 s
	add	a,16
	ld	l,a
	ld	a,h
	add	a,4
	ld	h,a
rt2:	ld	a,l
	sub	60
	jr	c,rt3
	ld	l,a
	inc	h
	jr	rt2
rt3:	ld	a,h
	sub	60
	jr	c,rt4
	ld	h,a
	inc	d
	jr	rt3
rt4:	ld	a,d
	sub	24
	jr	c,rt5
	ld	d,a
	inc	e
rt5:	ld	a,d
	call	b2bcd
	ld	(SHOUR),a
	ld	a,h
	call	b2bcd
	ld	(SMIN),a
	ld	a,l
	call	b2bcd
	ld	(SSEC),a
	; date -> days since 31 Dec 1977 (day 1 = 1 Jan 1978); years 1978-2077
	ld	a,e
	ld	(rtroll),a
	in	a,(RTCP+5)		; year 00-99
	call	bcd2b
	sub	78
	jr	nc,rt6
	add	a,100
rt6:	ld	b,a			; B = years since 1978
	ld	hl,0
	ld	c,2			; C = (year - 1976) mod 4: leap when 0
rt7:	ld	a,b
	or	a
	jr	z,rt8
	ld	de,365
	ld	a,c
	or	a
	jr	nz,rt7a
	inc	de
rt7a:	add	hl,de
	ld	a,c
	inc	a
	and	3
	ld	c,a
	dec	b
	jr	rt7
rt8:	in	a,(RTCP+4)		; month 1-12
	and	1Fh
	call	bcd2b
	dec	a
	cp	12
	jr	c,rt8a
	xor	a
rt8a:	ld	b,a
	add	a,a
	ld	e,a
	ld	d,0
	push	hl
	ld	hl,mdays
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	pop	hl
	add	hl,de			; days before this month
	ld	a,b
	cp	2			; March or later in a leap year: +1
	jr	c,rt9
	ld	a,c
	or	a
	jr	nz,rt9
	inc	hl
rt9:	in	a,(RTCP+3)		; day 1-31
	and	3Fh
	call	bcd2b
	ld	e,a
	ld	d,0
	add	hl,de
	ld	a,(rtroll)
	ld	e,a
	add	hl,de
	ld	(SDATE),hl
	ret

bcd2b:	push	bc			; A BCD -> binary
	ld	b,a
	and	0F0h
	rrca
	ld	c,a			; tens * 8
	rrca
	rrca				; tens * 2
	add	a,c
	ld	c,a
	ld	a,b
	and	0Fh
	add	a,c
	pop	bc
	ret
b2bcd:	push	bc			; A binary 0-99 -> BCD
	ld	b,0
bb1:	sub	10
	jr	c,bb2
	inc	b
	jr	bb1
bb2:	add	a,10
	ld	c,a
	ld	a,b
	rlca
	rlca
	rlca
	rlca
	or	c
	pop	bc
	ret

mdays:	defw	0,31,59,90,120,151,181,212,243,273,304,334
rtroll:	defb	0

bramfn:	cp	4
	jp	z,rsetf
	cp	5
	jp	z,rgetf
	cp	3
	jp	z,rfind
	ld	(rfn),a
	ld	a,(ramok)
	or	a
	ld	a,1
	ret	z
	ld	a,e
	cp	4
	ld	a,2
	ret	nc
	ld	a,e
	ld	(rslot),a
	call	rchk			; is it a RAM-disk image?
	ld	a,2
	ret	c
	ld	hl,0
	ld	(rcount),hl
	ld	a,(rfn)
	cp	2
	jp	z,rload
	; ---- save: bitmap from M:'s directory, then the blocks
	call	rclrmap
	ld	hl,0			; directory: 32 pieces of 512 bytes
rs1:	push	hl
	call	rgetpiece		; M: piece HL -> blkbuf
	call	rmarkdir		; mark the blocks its entries use
	pop	hl
	inc	hl
	ld	a,l
	cp	32
	jr	nz,rs1
	ld	hl,0			; write every marked block
	ld	(rblk),hl
rs2:	ld	hl,(rblk)
	call	rtestmap
	jr	z,rs4
	ld	b,8			; 8 pieces of 512 bytes
	ld	hl,(rblk)
	add	hl,hl
	add	hl,hl
	add	hl,hl			; piece number = block * 8
rs3:	push	bc
	push	hl
	call	rgetpiece
	pop	hl
	push	hl
	inc	hl			; image block = 1 + piece
	ld	a,(rslot)
	out	(DSEL),a
	call	blkwr
	pop	hl
	pop	bc
	ld	a,4
	ret	c
	inc	hl
	djnz	rs3
	ld	hl,(rcount)
	inc	hl
	ld	(rcount),hl
rs4:	ld	hl,(rblk)
	inc	hl
	ld	(rblk),hl
	ld	de,2868
	or	a
	sbc	hl,de
	jr	c,rs2
	call	rhdr			; header: saved, count
	ld	a,1
	ld	(blkbuf+12),a
	ld	hl,(rcount)
	ld	(blkbuf+13),hl
	ld	a,(rslot)
	out	(DSEL),a
	ld	hl,0
	call	blkwr
	ld	a,4
	ret	c
	xor	a
	ld	hl,(rcount)
	ret

	; ---- load: directory first (it gives the bitmap), then the blocks
rload:	ld	a,(blkbuf+12)		; header (rchk left it in blkbuf)
	cp	1
	ld	a,3
	ret	nz
	call	rclrmap
	ld	hl,0
rl1:	push	hl
	inc	hl			; image block 1 + piece
	ld	a,(rslot)
	out	(DSEL),a
	call	blkrd
	pop	hl
	ld	a,4
	ret	c
	push	hl
	call	rmarkdir
	pop	hl
	push	hl
	call	rputpiece		; blkbuf -> M: piece HL
	pop	hl
	inc	hl
	ld	a,l
	cp	32
	jr	nz,rl1
	ld	hl,4			; data blocks (0-3 are the directory)
	ld	(rblk),hl
rl2:	ld	hl,(rblk)
	call	rtestmap
	jr	z,rl4
	ld	b,8
	ld	hl,(rblk)
	add	hl,hl
	add	hl,hl
	add	hl,hl
rl3:	push	bc
	push	hl
	inc	hl
	ld	a,(rslot)
	out	(DSEL),a
	call	blkrd
	pop	hl
	push	hl
	call	nc,rputpiece
	pop	hl
	pop	bc
	ld	a,4
	ret	c
	inc	hl
	djnz	rl3
	ld	hl,(rcount)
	inc	hl
	ld	(rcount),hl
rl4:	ld	hl,(rblk)
	inc	hl
	ld	(rblk),hl
	ld	de,2868
	or	a
	sbc	hl,de
	jr	c,rl2
	xor	a
	ld	hl,(rcount)
	ret

; SETFMT: function 4 = set slot E's format override to D (0 = auto),
; function 5 = slot E's format in use (L) and override (H)
rsetf:	ld	a,e
	cp	4
	ld	a,2
	ret	nc
	ld	a,d
	cp	FMTMAX+1
	ld	a,2
	ret	nc
	ld	hl,fovr
	ld	a,l
	add	a,e
	ld	l,a
	jr	nc,rsf1
	inc	h
rsf1:	ld	(hl),d
	xor	a
	ret
rgetf:	ld	a,e
	cp	4
	ld	a,2
	ret	nc
	ld	d,0
	ld	hl,fovr
	add	hl,de
	ld	b,(hl)
	ld	hl,lfmt
	add	hl,de
	ld	l,(hl)
	ld	h,b
	xor	a
	ret

; find a slot (1..3) whose image is a RAM-disk image -> A = slot / 0FFh
rfind:	ld	a,1
rf1:	ld	(rslot),a
	call	rchk
	ld	a,(rslot)
	ret	nc
	inc	a
	cp	4
	jr	nz,rf1
	ld	a,0FFh
	ret

; CY unless slot (rslot) is mounted, big enough and has the header
; signature (the header is left in blkbuf)
rchk:	ld	a,(rslot)
	ld	b,a			; mounted?
	in	a,(DCMD)
	rrca
	rrca
	rrca
	rrca
	inc	b
rc1:	dec	b
	jr	z,rc2
	rrca
	jr	rc1
rc2:	bit	0,a
	scf
	ret	z
	ld	a,(rslot)
	out	(DSEL),a
	in	a,(DSIZE+2)
	or	a
	jr	nz,rc3
	in	a,(DSIZE+1)
	ld	h,a
	in	a,(DSIZE)
	ld	l,a
	ld	de,RIMGB
	or	a
	sbc	hl,de
	ret	c			; too small
rc3:	ld	hl,0
	call	blkrd
	ret	c
	ld	hl,blkbuf
	ld	de,rimgsig
	ld	b,12
rc4:	ld	a,(de)
	cp	(hl)
	scf
	ret	nz
	inc	hl
	inc	de
	djnz	rc4
	or	a
	ret
; blkbuf = header with the signature (rest kept from the read)
rhdr:	ld	hl,rimgsig
	ld	de,blkbuf
	ld	bc,12
	ldir
	ret

; 512-byte piece HL of M: (piece p = CP/M track 1 + p / 96, offset
; (p mod 96) * 512) to / from blkbuf
rpiece:	ld	b,RDB0+1		; B = bank, HL = address
rp1:	ld	de,96
	or	a
	sbc	hl,de
	jr	c,rp2
	inc	b
	jr	rp1
rp2:	add	hl,de			; HL = piece in the bank (0..95)
	ld	h,l			; * 512
	ld	l,0
	sla	h
	ret
rgetpiece: call	rpiece
	ld	a,b
	cp	RDB0+239		; bank 255 = graphics: skip pieces of
	ret	z			; images saved before BIOS v1.4
	ld	(xsb),a
	xor	a
	ld	(xdb),a
	ld	de,blkbuf
	ld	bc,512
	jp	bxcopy
rputpiece: call	rpiece
	ld	a,b
	ld	(xdb),a
	xor	a
	ld	(xsb),a
	ex	de,hl
	ld	hl,blkbuf
	ld	bc,512
	jp	bxcopy

; mark the blocks used by the 16 directory entries in blkbuf
rmarkdir: ld	ix,blkbuf
	ld	b,16
rmd1:	push	bc
	ld	a,(ix+0)
	cp	16			; user 0-15: a file entry
	jr	nc,rmd3
	push	ix
	pop	hl
	ld	de,16
	add	hl,de			; 8 block numbers (16 bit)
	ld	b,8
rmd2:	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	hl
	push	hl
	push	bc
	ex	de,hl
	ld	a,h
	or	l
	call	nz,rsetmap
	pop	bc
	pop	hl
	djnz	rmd2
rmd3:	ld	de,32
	add	ix,de
	pop	bc
	djnz	rmd1
	ret
; bitmap of 2868 blocks (the 4 directory blocks always set)
rclrmap: ld	hl,rmap
	ld	de,rmap+1
	ld	bc,359
	ld	(hl),0
	ldir
	ld	a,0Fh
	ld	(rmap),a
	ret
; HL = block: A = bit mask, HL = byte address (or Z, CY: out of range)
rbit:	ld	de,2868
	push	hl
	or	a
	sbc	hl,de
	pop	hl
	jr	c,rbi1
	xor	a			; out of range: no bit
	ret
rbi1:	ld	a,l
	and	7
	ld	b,a
	srl	h
	rr	l
	srl	h
	rr	l
	srl	h
	rr	l
	ld	de,rmap
	add	hl,de
	ld	a,1
	inc	b
rbi2:	dec	b
	ret	z			; (A <> 0 here)
	add	a,a
	jr	rbi2
rsetmap: call	rbit
	or	a
	ret	z
	or	(hl)
	ld	(hl),a
	ret
; NZ if block HL is marked
rtestmap: call	rbit
	or	a
	ret	z
	and	(hl)
	ret

; ---- banked strings and variables
fovr:	defb	0,0,0,0			; SETFMT override per slot (0 = auto)
lfmt:	defb	0,0,0,0			; format in use per slot
lindt:	defw	0,0,0,0			; linear-image descriptor per slot
il_fc:	defb	0
lofs:	defw	0
lx0:	defw	0
ly0:	defw	0
lx1:	defw	0
ly1:	defw	0
ldx:	defw	0
ldy:	defw	0
lsx:	defw	0
lsy:	defw	0
lerr:	defw	0
le2:	defw	0
rimgsig: defb	"CHAMRAMIMG01"
rfn:	defb	0
rslot:	defb	0
rblk:	defw	0
rcount:	defw	0
rmap:	defs	360,0
s_nomfm: defb	0Dh,0Ah,"BIOS: unknown MFM disk format",0Dh,0Ah,0
s_mfmq:	defb	0Dh,0Ah,"MFM disk - format?",0
s_mfmq2: defb	"  (RETURN = 1) ",0
s_crlf2: defb	0Dh,0Ah,0
; 1571 / IEC
iecsh:	defb	0
eoif:	defb	0
txb:	defb	0
bitn:	defb	0
tstart:	defw	0
fastm:	defb	0
bptr:	defw	0
blen:	defb	0
btmp:	defb	0
bbuf:	defs	8,0
ftrk:	defb	0
fsec:	defb	0
fside:	defb	0
fstat:	defb	0
ftry:	defb	0
fop:	defb	0
fcnt:	defb	0
fcnt2:	defb	0
fns:	defb	0			; sectors per burst command
fpg:	defb	0			; 256-byte pages per sector
fbp:	defw	0			; buffer pointer
fidx:	defb	0			; 0 = E:, 1 = F:
fdev:	defb	8			; IEC device number
ftype:	defb	0
fnr:	defw	0
fdma:	defw	0
s2add:	defb	35			; GCR side 1 = tracks 36..70
fsize:	defw	1024			; bytes per CP/M physical sector
fment:	defw	0			; MFM format table entry of this drive
fmentt:	defw	0,0			; ... per drive (E:, F:)
finfo:	defb	0
fsb:	defb	0			; MFM sectors per side
fkey0:	defb	0
fkey:	defb	0
fmask:	defb	0
fwant:	defb	0
fncand:	defb	0
fcand:	defs	2*MFMN,0
fcand2:	defs	2*MFMN,0
fqbuf:	defs	6,0
fhalf:	defb	0
blkbuf:	defs	512,0			; phase A block buffer
f71buf:	defs	1024,0
