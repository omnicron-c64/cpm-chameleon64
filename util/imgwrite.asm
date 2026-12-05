; IMGWRITE - write a Teledisk (.TD0) disk image to a real disk in the 1571
; (Chameleon CP/M core, z80asm)
;
;   IMGWRITE B:              image file mounted in OSD drive slot B (raw)
;   IMGWRITE NAME.TD0        image as a CP/M file
;   IMGWRITE NAME.TD0 OUT    decode only: write the sector data to file OUT
;                            (used to verify the decoder, runs under RunCPM)
;
; Each track of the image is formatted exactly as recorded (burst Format
; MFM with an explicit sector table: ids, size, side) and then its sectors
; are written with burst writes.  The 1571 does MFM at 250 kbit/s, 40 tracks.
;
; Teledisk format: see tools/td0ref.py.  "td" images are compressed with
; Okumura's LZHUF (N 4096, F 60, threshold 2, window filled with spaces).

BDOS:	equ	5
FCB1:	equ	5Ch
FCB2:	equ	6Ch
DSEL:	equ	0B0h			; SD image block interface (as in the BIOS)
DLBA0:	equ	0B1h
DCMD:	equ	0B5h
DPTR:	equ	0B6h
DDATA:	equ	0B7h
DSIZE:	equ	0B8h			; size of the selected image in blocks

LZN:	equ	4096			; LZHUF window
LZF:	equ	60			; lookahead
NCHAR:	equ	314			; 256 - threshold + F
TT:	equ	627			; table size  2*NCHAR-1
RR:	equ	626			; root
MAXF:	equ	8000h
TRKMAX:	equ	16384			; track buffer
SECMAX:	equ	30			; sectors per track (burst format table)

	org	100h
start:	ld	sp,stack
	call	mkdtab
	ld	hl,FCB1			; save both FCBs (they overlap)
	ld	de,ifcb
	ld	bc,12
	ldir
	ld	hl,FCB2
	ld	de,ofcb
	ld	bc,12
	ldir
	ld	de,s_hello
	call	print
	; input: "X:" alone = OSD slot X, otherwise a CP/M file
	ld	a,(ifcb+1)
	cp	' '
	jr	nz,st2
	ld	a,(ifcb)
	or	a
	jp	z,usage
	dec	a
	cp	4
	jp	nc,usage
	ld	(slot),a
	ld	a,1
	ld	(srcslot),a
	in	a,(DCMD)		; image mounted on that slot?
	rrca
	rrca
	rrca
	rrca
	ld	b,a
	ld	a,(slot)
	inc	a
st1:	dec	a
	jr	z,st1b
	rrc	b
	jr	st1
st1b:	bit	0,b
	jp	z,nomount
	jr	st3
st2:	xor	a
	ld	(srcslot),a
	ld	de,ifcb
	ld	c,15			; open
	call	BDOS
	inc	a
	jp	z,noinput
st3:	ld	a,(ofcb+1)		; output file given: decode only
	cp	' '
	jr	z,st4
	ld	a,1
	ld	(tofile),a
	ld	de,ofcb
	ld	c,19			; delete
	call	BDOS
	ld	de,ofcb
	ld	c,22			; make
	call	BDOS
	inc	a
	jp	z,nooutput
st4:	; ---- Teledisk header (12 bytes, never compressed)
	ld	hl,hdr
	ld	b,12
st5:	call	getc
	ld	(hl),a
	inc	hl
	djnz	st5
	ld	hl,hdr			; "IMD " = ImageDisk
	ld	de,s_imdsig
	ld	b,4
st5i:	ld	a,(de)
	cp	(hl)
	jr	nz,st5t
	inc	hl
	inc	de
	djnz	st5i
	jp	isimd
st5t:	ld	a,(hdr)
	and	0DFh
	cp	'T'
	jp	nz,israw
	ld	a,(hdr+1)
	and	0DFh
	cp	'D'
	jp	nz,israw
	ld	hl,hdr
	ld	bc,10
	call	crc16
	ld	hl,(hdr+10)
	or	a
	sbc	hl,de
	jp	nz,notd0
	ld	a,(hdr)
	cp	't'			; lower case: advanced compression
	ld	a,0
	jr	nz,st6
	inc	a
st6:	ld	(comp),a
	or	a
	call	nz,lzinit
	ld	de,s_info
	call	print
	ld	a,(hdr+4)
	call	pdec			; version
	ld	de,s_rate
	call	print
	ld	a,(hdr+5)
	and	3
	ld	de,s_250
	jr	z,st7
	ld	de,s_300
	dec	a
	jr	z,st7
	ld	de,s_500
st7:	call	print
	ld	a,(hdr+5)
	and	80h
	ld	de,s_fm
	jr	nz,st7b
	ld	de,s_mfm
st7b:	call	print
	ld	de,s_sides
	call	print
	ld	a,(hdr+9)
	call	pdec
	ld	a,(comp)
	or	a
	ld	de,s_comp
	call	nz,print
	ld	de,s_crlf
	call	print
	; ---- comment block
	ld	a,(hdr+7)
	and	80h
	jr	z,st9
	ld	b,10
	ld	hl,chdr
st8:	call	rdbyte
	ld	(hl),a
	inc	hl
	djnz	st8
	ld	hl,(chdr+2)		; comment length
	ld	a,h
	or	l
	jr	z,st9
	ld	de,s_note
	call	print			; (BDOS changes HL)
	ld	hl,(chdr+2)
st8b:	push	hl
	call	rdbyte
	or	a
	jr	nz,st8c
	ld	a,' '
st8c:	cp	' '
	jr	c,st8d
	cp	7Fh
	jr	nc,st8d
	ld	e,a
	call	putc
st8d:	pop	hl
	dec	hl
	ld	a,h
	or	l
	jr	nz,st8b
	ld	de,s_crlf
	call	print
st9:	; ---- writing to the 1571: check the image and ask first
	ld	a,(tofile)
	or	a
	jp	nz,trk0
	ld	a,(ftype)		; Teledisk: whole-disk data rate
	or	a
	jr	nz,st9b
	ld	a,(hdr+5)
	and	03h			; 250 or 300 kbit/s (bit 7 = some FM tracks)
	cp	2
	jp	nc,badrate
st9b:	ld	de,s_ask
	call	print
	ld	c,1
	call	BDOS
	and	0DFh
	cp	'Y'
	jp	nz,quit
	ld	de,s_crlf
	call	print
	call	busfree
	ld	hl,cmdm1		; 1571 (double sided, MFM capable) mode
	ld	b,5
	xor	a
	ld	(fastreq),a
	call	bsend
	jp	c,nodrv
	ld	a,1
	ld	(fastreq),a
	call	rdstat
	jp	c,nodrv

; ---- one track per pass
trk0:	ld	a,(ftype)
	cp	1
	jp	z,imdtrk
	cp	2
	jp	z,rawtrk
	call	rdbyte
	cp	0FFh
	jp	z,done
	ld	(tnsec),a
	call	rdbyte
	ld	(tcyl),a
	call	rdbyte
	ld	(theadr),a		; bit 7: FM track
	and	1
	ld	(thead),a
	call	rdbyte			; crc
	ld	a,(tnsec)
	cp	SECMAX+1
	jp	nc,toomany
	ld	hl,trkbuf
	ld	(tptr),hl
	ld	hl,secinfo
	ld	(sip),hl
	ld	a,(tnsec)
	or	a
	jp	z,trkout
	ld	(scnt),a
sec0:	ld	hl,(sip)		; cyl, head, id, size, flags, crc
	ld	b,6
sec1:	call	rdbyte
	ld	(hl),a
	inc	hl
	djnz	sec1
	ld	ix,(sip)
	ld	a,(ix+3)
	cp	4
	jp	nc,badsize		; 128..1024 bytes only
	ld	hl,128
	or	a
	jr	z,sec2
	ld	b,a
sec1b:	add	hl,hl
	djnz	sec1b
sec2:	ld	(ssize),hl
	ex	de,hl			; room in the track buffer?
	ld	hl,(tptr)
	add	hl,de
	ld	de,trkbuf+TRKMAX+1
	or	a
	sbc	hl,de
	jp	nc,toobig
	ld	a,(ix+4)
	and	30h			; no data recorded
	jr	z,sec3
	ld	hl,(tptr)
	ld	bc,(ssize)
	ld	a,0E5h
	call	fillm
	jp	sec9
sec3:	call	rdbyte			; data header: length (incl. method), method
	ld	l,a
	call	rdbyte
	ld	h,a
	dec	hl
	ld	(dlen),hl		; encoded bytes after the method byte
	call	rdbyte
	or	a
	jr	z,enc0
	dec	a
	jr	z,enc1
	dec	a
	jp	z,enc2
	jp	badenc
	; raw: (dlen) bytes, (ssize) of them are the sector
enc0:	ld	hl,(tptr)
	ld	bc,(ssize)
e0a:	call	rdbyte
	ld	(hl),a
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,e0a
	ld	hl,(dlen)		; skip any surplus
	ld	de,(ssize)
	or	a
	sbc	hl,de
	jp	c,sec8
	jp	z,sec8
e0b:	call	rdbyte
	dec	hl
	ld	a,h
	or	l
	jr	nz,e0b
	jp	sec8
	; repeated 2-byte pattern: count (word), 2 bytes ... until the sector is full
enc1:	ld	hl,(tptr)
	ld	bc,(ssize)
e1a:	call	rdbyte
	ld	e,a
	call	rdbyte
	ld	d,a			; DE = count
	call	rdbyte
	ld	(pat),a
	call	rdbyte
	ld	(pat+1),a
e1b:	ld	a,d
	or	e
	jr	z,e1c
	ld	a,(pat)
	ld	(hl),a
	inc	hl
	dec	bc
	ld	a,(pat+1)
	ld	(hl),a
	inc	hl
	dec	bc
	dec	de
	ld	a,b
	or	c
	jr	nz,e1b
	jp	sec8
e1c:	ld	a,b
	or	c
	jr	nz,e1a
	jp	sec8
	; run-length blocks: 0, n, n literal bytes | k, count, 2k-byte pattern
enc2:	ld	hl,(tptr)
	ld	bc,(ssize)
e2a:	ld	a,b
	or	c
	jp	z,sec8
	call	rdbyte
	or	a
	jr	nz,e2c
	call	rdbyte			; literal run
	ld	e,a
e2b:	ld	a,e
	or	a
	jr	z,e2a
	call	rdbyte
	ld	(hl),a
	inc	hl
	dec	bc
	dec	e
	jr	e2b
e2c:	add	a,a			; pattern length
	ld	(plen),a
	call	rdbyte
	ld	(prep),a		; repeat count
	push	hl
	ld	hl,pat
	ld	a,(plen)
	ld	e,a
e2d:	call	rdbyte
	ld	(hl),a
	inc	hl
	dec	e
	jr	nz,e2d
	pop	hl
e2e:	ld	a,(prep)
	or	a
	jr	z,e2a
	dec	a
	ld	(prep),a
	ld	de,pat
	ld	a,(plen)
e2f:	push	af
	ld	a,(de)
	ld	(hl),a
	inc	hl
	inc	de
	dec	bc
	pop	af
	dec	a
	jr	nz,e2f
	jr	e2e
	; check the sector against its CRC (low byte of CRC-16/A097)
sec8:	ld	hl,(tptr)
	ld	bc,(ssize)
	call	crc16
	ld	ix,(sip)
	ld	a,e
	cp	(ix+5)
	jp	z,sec9
	ld	hl,(crcbad)
	inc	hl
	ld	(crcbad),hl
sec9:	ld	hl,(tptr)
	ld	de,(ssize)
	add	hl,de
	ld	(tptr),hl
	ld	hl,(sip)
	ld	de,6
	add	hl,de
	ld	(sip),hl
	ld	a,(scnt)
	dec	a
	ld	(scnt),a
	jp	nz,sec0

; ---- the track is in trkbuf: write it out
trkout:	ld	hl,(ntrk)
	inc	hl
	ld	(ntrk),hl
	ld	a,(tofile)
	or	a
	jp	z,tr1571
	; decode only: append the sector data to the output file
	ld	hl,(tptr)
	ld	de,trkbuf
	or	a
	sbc	hl,de
	add	hl,hl			; records of 128 = bytes / 128
	ld	b,h
	ld	a,b
	or	a
	jp	z,trk0
	ld	hl,trkbuf
tf1:	push	bc
	push	hl
	ex	de,hl
	ld	c,26			; set DMA
	call	BDOS
	ld	de,ofcb
	ld	c,21			; write sequential
	call	BDOS
	pop	hl
	pop	bc
	or	a
	jp	nz,wrfull
	ld	de,128
	add	hl,de
	djnz	tf1
	ld	e,'.'
	call	putc
	jp	trk0

; format this track as recorded, then write its sectors
tr1571:	ld	a,(theadr)		; FM track, or beyond the 40 tracks of a
	and	80h			; 48 tpi disk (Teledisk often reads
	jp	nz,trskip		; phantom tracks 40/41): skip
	ld	a,(tcyl)
	cp	40
	jp	nc,trskip
	; usable sectors: not "no ID mark" (flag 40h); same size; the table
	ld	ix,secinfo
	ld	hl,fbuf+11
	ld	c,0			; count
	ld	a,0FFh
	ld	(tsz),a
	ld	a,(tnsec)
	ld	b,a
tr1:	ld	a,(ix+4)
	and	40h
	jr	nz,tr1c
	ld	a,(tsz)
	cp	0FFh
	jr	nz,tr1b
	ld	a,(ix+3)		; first one: size and id cylinder
	ld	(tsz),a
	ld	a,(ix+0)
	ld	(tidcyl),a
tr1b:	ld	a,(tsz)
	cp	(ix+3)
	jp	nz,mixsize
	ld	a,(ix+2)		; sector id into the format table
	ld	(hl),a
	inc	hl
	inc	c
tr1c:	ld	de,6
	add	ix,de
	djnz	tr1
	ld	a,c
	or	a
	jp	z,trskip
	ld	(tnfmt),a
	call	ptrack			; "c12 h0 "
	; burst Format MFM: "U0" N MD CP SZ LT NS ST S FL table
	ld	hl,fbuf
	ld	(hl),'U'
	inc	hl
	ld	(hl),'0'
	inc	hl
	ld	a,(thead)		; N: format drive 0, side select bit 4
	add	a,a
	add	a,a
	add	a,a
	add	a,a
	or	06h
	ld	(hl),a
	inc	hl
	ld	(hl),0C0h		; MD: MFM, sector table given
	inc	hl
	ld	(hl),0			; CP: interleave (table given)
	inc	hl
	ld	a,(tsz)
	ld	(hl),a			; SZ
	inc	hl
	ld	a,(tidcyl)
	ld	(hl),a			; LT = ST: just this track
	inc	hl
	ld	a,(tnfmt)
	ld	(hl),a			; NS
	inc	hl
	ld	a,(tidcyl)
	ld	(hl),a			; ST: track number in the ids
	inc	hl
	ld	a,(tcyl)
	ld	(hl),a			; S: steps from track 0
	inc	hl
	ld	(hl),0E5h		; FL (the sector table follows, built above)
	ld	a,(tnfmt)
	add	a,11
	ld	b,a
	ld	hl,fbuf
	call	bsend
	jp	c,nodrv
	ld	hl,6000			; up to 5 minutes for the format
	ld	(wlmax),hl
	call	rdstat
	ld	hl,200
	ld	(wlmax),hl
	jp	c,nodrv
	ld	a,(sbuf)
	cp	'0'
	jp	nz,fmterr
	ld	a,(sbuf+1)
	cp	'0'
	jp	nz,fmterr
	ld	e,'f'
	call	putc
	; write the sectors that have data
	ld	hl,trkbuf
	ld	(tptr),hl
	ld	hl,secinfo
	ld	(sip),hl
	ld	a,(tnsec)
	ld	(scnt),a
tr3:	ld	ix,(sip)
	ld	a,(ix+3)
	ld	hl,128
	or	a
	jr	z,tr4
	ld	b,a
tr3b:	add	hl,hl
	djnz	tr3b
tr4:	ld	(ssize),hl
	ld	a,(ix+4)
	and	70h
	jr	nz,tr6			; no data in the image / no id: leave it
	ld	a,(ix+0)
	ld	(wcyl),a
	ld	a,(ix+2)
	ld	(wsec),a
	call	fwrsec
	or	a
	jp	nz,wrerr
	ld	e,'.'
	call	putc
tr6:	ld	hl,(tptr)
	ld	de,(ssize)
	add	hl,de
	ld	(tptr),hl
	ld	hl,(sip)
	ld	de,6
	add	hl,de
	ld	(sip),hl
	ld	a,(scnt)
	dec	a
	ld	(scnt),a
	jr	nz,tr3
	jp	trk0

; ---- ImageDisk (.IMD): "IMD v.vv: date" text up to 1Ah, then per track:
; mode (0-2 FM, 3-5 MFM 500/300/250 kbit/s), cylinder, head (bit 7 cylinder
; map follows, bit 6 head map), sectors, size code (0FFh = size table);
; sector numbering map [, cylinder map] [, head map] [, size table]; then per
; sector a record: 0 none, odd = data, even = compressed (one fill byte);
; 3/4 deleted, 5-8 with a data error.  No end marker: the file just ends.
isimd:	ld	a,1
	ld	(ftype),a
	ld	de,s_imd
	call	print
	ld	hl,hdr			; header text: the 12 bytes read so far...
	ld	b,12
im1:	ld	a,(hl)
	cp	1Ah
	jr	z,im4
	push	hl
	push	bc
	call	pchr
	pop	bc
	pop	hl
	inc	hl
	djnz	im1
im2:	call	getc			; ...and the rest, up to 1Ah
	ld	b,a
	ld	a,(atend)
	or	a
	jp	nz,notd0
	ld	a,b
	cp	1Ah
	jr	z,im4
	call	pchr
	jr	im2
im4:	ld	de,s_crlf
	call	print
	jp	st9
; print A if printable, CR / LF too
pchr:	cp	0Dh
	jr	z,pc1
	cp	0Ah
	jr	z,pc1
	cp	' '
	ret	c
	cp	7Fh
	ret	nc
pc1:	ld	e,a
	jp	putc

imdtrk:	call	getc			; mode
	ld	b,a
	ld	a,(atend)
	or	a
	jp	nz,done
	ld	a,b
	ld	(imode),a
	call	getc
	ld	(tcyl),a
	call	getc
	ld	(imhd),a
	and	1
	ld	(thead),a
	ld	a,(imode)		; 250 kbit/s MFM, or 300 (a 360 rpm PC drive
	sub	4			; reading a double density disk)
	cp	2
	ld	a,(thead)
	jr	c,imt1
	or	80h			; (marks the track to be skipped)
imt1:	ld	(theadr),a
	call	getc
	ld	(tnsec),a
	cp	SECMAX+1
	jp	nc,toomany
	call	getc
	ld	(imsz),a
	ld	hl,imids		; sector numbering map
	call	imrdmap
	ld	a,(imhd)
	bit	7,a
	ld	hl,imcyl
	call	nz,imrdmap
	ld	a,(imhd)
	bit	6,a
	ld	hl,imhds
	call	nz,imrdmap
	ld	a,(imsz)
	cp	0FFh
	jp	z,badsize		; per-sector size table: not supported
	cp	4
	jp	nc,badsize
	ld	hl,128			; sector size
	or	a
	jr	z,imt2
	ld	b,a
imt1b:	add	hl,hl
	djnz	imt1b
imt2:	ld	(ssize),hl
	ld	hl,trkbuf
	ld	(tptr),hl
	ld	hl,secinfo
	ld	(sip),hl
	ld	a,(tnsec)
	or	a
	jp	z,trkout
	ld	(scnt),a
	xor	a
	ld	(imidx),a
imt3:	ld	ix,(sip)		; sector info: cyl, head, id, size, flags
	ld	a,(imidx)
	ld	e,a
	ld	d,0
	ld	a,(tcyl)
	ld	(ix+0),a
	ld	a,(imhd)
	bit	7,a
	jr	z,imt4
	ld	hl,imcyl
	add	hl,de
	ld	a,(hl)
	ld	(ix+0),a
imt4:	ld	a,(thead)
	ld	(ix+1),a
	ld	a,(imhd)
	bit	6,a
	jr	z,imt5
	ld	hl,imhds
	add	hl,de
	ld	a,(hl)
	ld	(ix+1),a
imt5:	ld	hl,imids
	add	hl,de
	ld	a,(hl)
	ld	(ix+2),a
	ld	a,(imsz)
	ld	(ix+3),a
	ld	(ix+5),0
	call	getc			; data record
	ld	(ix+4),0
	or	a
	jr	nz,imt6
	ld	(ix+4),30h		; no data
	ld	hl,(tptr)
	ld	bc,(ssize)
	ld	a,0E5h
	call	fillm
	jr	imt9
imt6:	cp	5			; 5..8: data error in the original
	jr	c,imt7
	ld	(ix+4),02h
imt7:	bit	0,a
	jr	z,imt8			; even: compressed
	ld	hl,(tptr)
	ld	bc,(ssize)
imt7b:	call	getc
	ld	(hl),a
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,imt7b
	jr	imt9
imt8:	call	getc			; fill byte
	ld	hl,(tptr)
	ld	bc,(ssize)
	call	fillm
imt9:	ld	hl,(tptr)
	ld	de,(ssize)
	add	hl,de
	ld	(tptr),hl
	ld	hl,(sip)
	ld	de,6
	add	hl,de
	ld	(sip),hl
	ld	hl,imidx
	inc	(hl)
	ld	a,(scnt)
	dec	a
	ld	(scnt),a
	jp	nz,imt3
	jp	trkout
; read (tnsec) bytes to HL
imrdmap: ld	a,(tnsec)
	or	a
	ret	z
	ld	b,a
imr1:	call	getc
	ld	(hl),a
	inc	hl
	djnz	imr1
	ret

; ---- raw Kaypro image (no header): 400 blocks Kaypro II (40 tracks, one
; side), 800 blocks Kaypro 4 (80 logical tracks, sides alternate, side 2
; numbered 10-19).  Data is in logical sector order; tracks are formatted
; with the Kaypro sector order found in the Teledisk images (0 8 3 6 1 9 4 7 2 5).
israw:	ld	a,(srcslot)
	or	a
	jr	z,rw1
	ld	a,(slot)		; size of the mounted image in blocks
	out	(DSEL),a
	in	a,(DSIZE)
	ld	l,a
	in	a,(DSIZE+1)
	ld	h,a
	jr	rw2
rw1:	ld	de,ifcb			; file size in records / 4
	ld	c,35
	call	BDOS
	ld	hl,(ifcb+33)
	srl	h
	rr	l
	srl	h
	rr	l
rw2:	ld	de,400
	or	a
	sbc	hl,de
	ld	a,40
	ld	b,0
	ld	de,s_kay2
	jr	z,rw3
	ld	de,400			; 800 - 400
	or	a
	sbc	hl,de
	jp	nz,notd0
	ld	a,80
	ld	b,1
	ld	de,s_kay4
rw3:	ld	(rntrk),a
	ld	a,b
	ld	(rds),a
	call	print
	ld	a,2
	ld	(ftype),a
	xor	a			; back to the start of the image
	ld	(rtrk),a
	ld	(ieof),a
	ld	(atend),a
	ld	(ifcb+12),a
	ld	(ifcb+14),a
	ld	(ifcb+32),a
	ld	hl,0
	ld	(lba),hl
	ld	(inpos),hl
	ld	(inlen),hl
	jp	st9

rawtrk:	ld	a,(rtrk)
	ld	hl,rntrk
	cp	(hl)
	jp	nc,done
	ld	c,a			; cylinder / side
	ld	b,0
	ld	a,(rds)
	or	a
	jr	z,rt1
	srl	c
	rl	b
rt1:	ld	a,c
	ld	(tcyl),a
	ld	a,b
	ld	(thead),a
	ld	(theadr),a
	ld	hl,trkbuf+8192		; the track in logical order
	ld	bc,10*512
rt2:	call	getc
	ld	(hl),a
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,rt2
	ld	a,10
	ld	(tnsec),a
	ld	hl,trkbuf
	ld	(tptr),hl
	ld	ix,secinfo
	ld	iy,kskew
	ld	b,10
rt3:	push	bc
	ld	a,(tcyl)
	ld	(ix+0),a
	ld	a,(thead)
	ld	(ix+1),a
	ld	a,(iy+0)		; logical sector, in Kaypro order
	ld	c,a
	ld	a,(thead)		; side 2 numbered 10-19
	or	a
	ld	a,c
	jr	z,rt4
	add	a,10
rt4:	ld	(ix+2),a
	ld	(ix+3),2		; 512 bytes
	ld	(ix+4),0
	ld	(ix+5),0
	ld	h,c			; copy logical sector C to the track buffer
	ld	l,0
	add	hl,hl			; * 512
	ld	de,trkbuf+8192
	add	hl,de
	ld	de,(tptr)
	ld	bc,512
	ldir
	ld	(tptr),de
	ld	de,6
	add	ix,de
	inc	iy
	pop	bc
	djnz	rt3
	ld	hl,rtrk
	inc	(hl)
	jp	trkout
kskew:	defb	0, 8, 3, 6, 1, 9, 4, 7, 2, 5

trskip:	ld	hl,(nskip)
	inc	hl
	ld	(nskip),hl
	jp	trk0

; burst write one sector: (wcyl), (wsec), side (thead), (ssize) bytes at
; (tptr).  A = 0 ok, else the status byte (0FFh = timeout).
fwrsec:	ld	hl,wbuf
	ld	(hl),'U'
	inc	hl
	ld	(hl),'0'
	inc	hl
	ld	a,(thead)
	add	a,a
	add	a,a
	add	a,a
	add	a,a
	or	02h			; write, side bit
	ld	(hl),a
	inc	hl
	ld	a,(wcyl)
	ld	(hl),a
	inc	hl
	ld	a,(wsec)
	ld	(hl),a
	inc	hl
	ld	(hl),1
	ld	hl,wbuf
	ld	b,6
	call	bsend
	jr	c,fw9
	ld	hl,(tptr)
	ld	de,(ssize)
	ld	c,0			; CLK state last seen (released)
fw1:	ld	a,c
	xor	IECCLK
	ld	c,a
	push	bc
	push	de
	ld	b,IECCLK
	call	waitlong
	pop	de
	pop	bc
	jr	c,fw9
	ld	a,(hl)
	out	(FSDAT),a
	inc	hl
fw2:	in	a,(FSST)
	and	2
	jr	nz,fw2
	dec	de
	ld	a,d
	or	e
	jr	nz,fw1
	ld	a,2
	out	(FSST),a
	ld	a,IECCLK		; CLK low: send the status
	call	setb
	call	fsget
	jr	c,fw9
	ld	(wstat),a
	call	busfree
	ld	a,(wstat)
	and	0Eh
	ret	z
	ld	a,(wstat)
	ret
fw9:	call	busfree
	ld	a,0FFh
	ld	(wstat),a
	ret

done:	ld	a,(tofile)
	or	a
	jr	z,dn1
	ld	de,ofcb
	ld	c,16			; close
	call	BDOS
dn1:	ld	de,s_done
	call	print
	ld	hl,(ntrk)
	call	pdec16
	ld	de,s_tracks
	call	print
	ld	hl,(nskip)
	ld	a,h
	or	l
	jr	z,dn2
	ld	de,s_skip
	call	print
	ld	hl,(nskip)
	call	pdec16
	ld	de,s_skip2
	call	print
dn2:	ld	hl,(crcbad)
	ld	a,h
	or	l
	jr	z,quit
	ld	de,s_crcw
	call	print
	ld	hl,(crcbad)
	call	pdec16
	ld	de,s_crlf
	call	print
quit:	call	busfree
	ld	c,0
	jp	BDOS

; ---- messages for the error exits
usage:	ld	de,s_usage
	jr	fail
nomount: ld	de,s_nomnt
	jr	fail
noinput: ld	de,s_noin
	jr	fail
nooutput: ld	de,s_noout
	jr	fail
notd0:	ld	de,s_notd0
	jr	fail
badrate: ld	de,s_brate
	jr	fail
toomany: ld	de,s_many
	jr	fail
toomanyc: ld	de,s_cyl
	jr	fail
badsize: ld	de,s_bsize
	jr	fail
toobig:	ld	de,s_big
	jr	fail
badenc:	ld	de,s_benc
	jr	fail
mixsize: ld	de,s_mix
	jr	fail
wrfull:	ld	de,s_full
	jr	fail
nodrv:	ld	de,s_nodrv
	jr	fail
fmterr:	ld	de,s_fmte
	call	print
	ld	de,sbuf
	jr	fail
wrerr:	ld	de,s_wre
	call	print
	ld	a,(wstat)
	call	phex
	ld	de,s_crlf
fail:	call	print
	jp	quit

; ---- input: raw bytes of the image file
; A = next byte (0 past the end)
getc:	push	hl
	push	de
	push	bc
	ld	hl,(inpos)
	ld	de,(inlen)
	or	a
	sbc	hl,de
	jr	c,gc2
	call	refill
	ld	hl,(inlen)
	ld	a,h
	or	l
	jr	z,gc3			; end of file
gc2:	ld	hl,(inpos)
	ld	de,inbuf
	add	hl,de
	ld	a,(hl)
	ld	hl,(inpos)
	inc	hl
	ld	(inpos),hl
	pop	bc
	pop	de
	pop	hl
	ret
gc3:	ld	a,1			; past the end of the file
	ld	(atend),a
	xor	a
	pop	bc
	pop	de
	pop	hl
	ret

; read the next 512 bytes into inbuf: (inlen) = bytes read
refill:	ld	hl,0
	ld	(inpos),hl
	ld	(inlen),hl
	ld	a,(ieof)
	or	a
	ret	nz
	ld	a,(srcslot)
	or	a
	jr	nz,rfslot
	ld	hl,inbuf		; CP/M file: four 128-byte records
	ld	b,4
rf1:	push	bc
	push	hl
	ex	de,hl
	ld	c,26
	call	BDOS
	ld	de,ifcb
	ld	c,20			; read sequential
	call	BDOS
	pop	hl
	pop	bc
	or	a
	jr	nz,rf2
	ld	de,128
	add	hl,de
	push	hl
	ld	hl,(inlen)
	add	hl,de
	ld	(inlen),hl
	pop	hl
	djnz	rf1
	ret
rf2:	ld	a,1
	ld	(ieof),a
	ret
rfslot:	ld	a,(slot)		; raw block of the mounted image
	out	(DSEL),a
	ld	hl,(lba)
	ld	a,l
	out	(DLBA0),a
	ld	a,h
	out	(DLBA0+1),a
	xor	a
	out	(DLBA0+2),a
	out	(DLBA0+3),a
	ld	a,1			; read
	out	(DCMD),a
rk1:	in	a,(DCMD)
	rrca
	jr	c,rk1
	rrca
	jr	c,rf2			; error: treat as end of file
	xor	a
	out	(DPTR),a
	ld	hl,inbuf
	ld	c,DDATA
	ld	b,0
	inir
	inir
	ld	hl,(lba)
	inc	hl
	ld	(lba),hl
	ld	hl,512
	ld	(inlen),hl
	ret

; A = next byte of the Teledisk data (after the header): raw or LZHUF
rdbyte:	ld	a,(comp)
	or	a
	jp	z,getc
	push	hl
	push	de
	push	bc
	ld	a,(cpcnt)
	or	a
	jr	nz,rz2
	call	dchar			; HL = symbol
	ld	a,h
	or	a
	jr	nz,rz3
	ld	a,l			; literal
	jr	rzput
rz3:	ld	a,l			; match: length = c - 253
	add	a,3
	ld	(cpcnt),a
	call	dpos			; HL = distance - 1
	ex	de,hl
	ld	hl,(rpos)
	or	a
	sbc	hl,de
	dec	hl
	ld	a,h
	and	0Fh
	ld	h,a
	ld	(cppos),hl
rz2:	ld	hl,(cppos)		; next byte of the match
	ld	de,text
	add	hl,de
	ld	b,(hl)
	ld	hl,(cppos)
	inc	hl
	ld	a,h
	and	0Fh
	ld	h,a
	ld	(cppos),hl
	ld	a,(cpcnt)
	dec	a
	ld	(cpcnt),a
	ld	a,b
rzput:	ld	b,a			; into the window
	ld	hl,(rpos)
	ld	de,text
	add	hl,de
	ld	(hl),b
	ld	hl,(rpos)
	inc	hl
	ld	a,h
	and	0Fh
	ld	h,a
	ld	(rpos),hl
	ld	a,b
	pop	bc
	pop	de
	pop	hl
	ret

; ---- LZHUF (Okumura 1988), decoding side
lzinit:	ld	hl,0
li1:	ld	(ri),hl			; leaves: freq 1, son = i+T, prnt[i+T] = i
	ld	de,1
	ld	bc,freq
	call	stw
	ld	hl,(ri)
	ld	de,TT
	add	hl,de
	ex	de,hl
	ld	hl,(ri)
	push	de
	ld	bc,son
	call	stw
	pop	hl
	ld	de,(ri)
	ld	bc,prnt
	call	stw
	ld	hl,(ri)
	inc	hl
	push	hl
	ld	de,NCHAR
	or	a
	sbc	hl,de
	pop	hl
	jr	c,li1
	ld	hl,0
	ld	(ri),hl
	ld	hl,NCHAR
	ld	(rj),hl
li2:	ld	hl,(ri)			; internal nodes
	ld	bc,freq
	call	ldwi
	inc	hl
	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	ex	de,hl
	add	hl,bc
	ex	de,hl
	ld	hl,(rj)
	ld	bc,freq
	call	stw			; freq[j] = freq[i] + freq[i+1]
	ld	hl,(rj)
	ld	de,(ri)
	ld	bc,son
	call	stw			; son[j] = i
	ld	hl,(ri)
	ld	de,(rj)
	ld	bc,prnt
	call	stw			; prnt[i] = j
	ld	hl,(ri)
	inc	hl
	ld	de,(rj)
	ld	bc,prnt
	call	stw			; prnt[i+1] = j
	ld	hl,(ri)
	inc	hl
	inc	hl
	ld	(ri),hl
	ld	hl,(rj)
	inc	hl
	ld	(rj),hl
	ld	de,RR+1
	or	a
	sbc	hl,de
	jr	c,li2
	ld	hl,0FFFFh
	ld	(freq+TT*2),hl
	ld	hl,0
	ld	(prnt+RR*2),hl
	ld	hl,text			; window: spaces, the rest zero
	ld	de,text+1
	ld	bc,LZN+LZF
	ld	(hl),0
	ldir
	ld	hl,text
	ld	de,text+1
	ld	bc,LZN-LZF-1
	ld	(hl),' '
	ldir
	ld	hl,LZN-LZF
	ld	(rpos),hl
	xor	a
	ld	(cpcnt),a
	ld	(getlen),a
	ld	hl,0
	ld	(getbuf),hl
	ret

; HL = decoded symbol (0..313)
dchar:	ld	hl,(son+RR*2)
dc1:	ld	de,TT
	or	a
	sbc	hl,de
	jr	nc,dc2
	add	hl,de
	push	hl
	call	getbit
	pop	hl
	ld	e,a
	ld	d,0
	add	hl,de
	ld	bc,son
	call	ldwi
	ex	de,hl
	jr	dc1
dc2:	push	hl
	call	update
	pop	hl
	ret

; HL = match position (12 bits)
dpos:	call	getbyte
	ld	l,a
	ld	h,0
	ld	(pi),hl
	ld	de,dcode
	add	hl,de
	ld	a,(hl)
	ld	(pc6),a
	ld	hl,(pi)
	ld	de,dlent
	add	hl,de
	ld	a,(hl)
	sub	2
	ld	b,a
	ld	hl,(pi)
dp1:	ld	a,b
	or	a
	jr	z,dp2
	add	hl,hl
	call	getbit
	ld	e,a
	ld	d,0
	add	hl,de
	dec	b
	jr	dp1
dp2:	ld	a,l
	and	3Fh
	ld	c,a
	ld	a,(pc6)
	ld	l,a
	ld	h,0
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	add	hl,hl
	ld	a,l
	or	c
	ld	l,a
	ret

; adaptive Huffman update for symbol HL
update:	push	hl
	ld	hl,(freq+RR*2)
	ld	de,MAXF
	or	a
	sbc	hl,de
	call	z,reconst
	pop	hl
	ld	de,TT
	add	hl,de
	call	gprnt
up1:	ld	(uc),hl			; c
	add	hl,hl
	ld	de,freq
	add	hl,de
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	inc	de			; k = ++freq[c]
	ld	(hl),d
	dec	hl
	ld	(hl),e
	ld	(uk),de
	inc	hl
	inc	hl			; &freq[c+1]
	ld	(upf),hl
	call	gtw
	ex	de,hl
	ld	de,(uk)
	or	a
	sbc	hl,de			; freq[l] < k ?
	jp	nc,up9
	ld	hl,(upf)
up2:	inc	hl
	inc	hl
	push	hl
	call	gtw
	ex	de,hl
	ld	de,(uk)
	or	a
	sbc	hl,de			; freq[l+1] < k ?
	pop	hl
	jr	c,up2
	dec	hl
	dec	hl
	ld	(upf),hl
	ld	de,freq
	or	a
	sbc	hl,de
	srl	h
	rr	l
	ld	(ul),hl			; l
	ld	hl,(upf)
	call	gtw
	ld	hl,(uc)
	ld	bc,freq
	call	stw			; freq[c] = freq[l]
	ld	hl,(ul)
	ld	de,(uk)
	ld	bc,freq
	call	stw			; freq[l] = k
	ld	hl,(uc)
	ld	bc,son
	call	ldwi
	ld	(ui),de			; i = son[c]
	ex	de,hl
	push	hl
	ld	de,(ul)
	ld	bc,prnt
	call	stw			; prnt[i] = l
	pop	hl
	call	islt
	jr	nc,up4
	inc	hl
	ld	de,(ul)
	ld	bc,prnt
	call	stw			; prnt[i+1] = l
up4:	ld	hl,(ul)
	ld	bc,son
	call	ldwi
	ld	(uj),de			; j = son[l]
	ld	hl,(ul)
	ld	de,(ui)
	ld	bc,son
	call	stw			; son[l] = i
	ld	hl,(uj)
	push	hl
	ld	de,(uc)
	ld	bc,prnt
	call	stw			; prnt[j] = c
	pop	hl
	call	islt
	jr	nc,up5
	inc	hl
	ld	de,(uc)
	ld	bc,prnt
	call	stw			; prnt[j+1] = c
up5:	ld	hl,(uc)
	ld	de,(uj)
	ld	bc,son
	call	stw			; son[c] = j
	ld	hl,(ul)
	ld	(uc),hl			; c = l
up9:	ld	hl,(uc)
	call	gprnt			; c = prnt[c]
	ld	a,h
	or	l
	jp	nz,up1
	ret

; rebuild the tree when the root frequency reaches MAXF
reconst: ld	hl,freq
	ld	(pfs),hl
	ld	(pfd),hl
	ld	hl,son
	ld	(pss),hl
	ld	(psd),hl
	ld	bc,TT
rc1:	push	bc
	ld	hl,(pss)
	call	gtw
	ld	hl,TT-1
	or	a
	sbc	hl,de			; leaf (son >= T)?
	jr	nc,rc2
	push	de
	ld	hl,(pfs)
	call	gtw
	inc	de
	srl	d
	rr	e
	ld	hl,(pfd)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	(pfd),hl
	pop	de
	ld	hl,(psd)
	ld	(hl),e
	inc	hl
	ld	(hl),d
	inc	hl
	ld	(psd),hl
rc2:	ld	hl,(pfs)
	inc	hl
	inc	hl
	ld	(pfs),hl
	ld	hl,(pss)
	inc	hl
	inc	hl
	ld	(pss),hl
	pop	bc
	dec	bc
	ld	a,b
	or	c
	jr	nz,rc1
	ld	hl,0
	ld	(ri),hl
	ld	hl,NCHAR
	ld	(rj),hl
rc3:	ld	hl,(ri)
	ld	bc,freq
	call	ldwi
	inc	hl
	ld	c,(hl)
	inc	hl
	ld	b,(hl)
	ex	de,hl
	add	hl,bc
	ld	(rf),hl			; f = freq[i] + freq[i+1]
	ex	de,hl
	ld	hl,(rj)
	ld	bc,freq
	call	stw			; freq[j] = f
	ld	hl,(rj)
	dec	hl
rc4:	push	hl
	ld	bc,freq
	call	ldwi
	ld	hl,(rf)
	or	a
	sbc	hl,de			; f < freq[k] ?
	pop	hl
	jr	nc,rc5
	dec	hl
	jr	rc4
rc5:	inc	hl
	ld	(rk),hl
	ex	de,hl
	ld	hl,(rj)
	or	a
	sbc	hl,de			; j - k words to move up
	ld	a,h
	or	l
	jr	z,rc6
	add	hl,hl
	ld	b,h
	ld	c,l
	push	bc
	ld	hl,(rj)
	add	hl,hl
	ld	de,freq
	add	hl,de
	inc	hl
	ld	d,h
	ld	e,l
	dec	hl
	dec	hl
	lddr
	pop	bc
	ld	hl,(rj)
	add	hl,hl
	ld	de,son
	add	hl,de
	inc	hl
	ld	d,h
	ld	e,l
	dec	hl
	dec	hl
	lddr
rc6:	ld	hl,(rk)
	ld	de,(rf)
	ld	bc,freq
	call	stw			; freq[k] = f
	ld	hl,(rk)
	ld	de,(ri)
	ld	bc,son
	call	stw			; son[k] = i
	ld	hl,(ri)
	inc	hl
	inc	hl
	ld	(ri),hl
	ld	hl,(rj)
	inc	hl
	ld	(rj),hl
	ld	de,TT
	or	a
	sbc	hl,de
	jp	c,rc3
	ld	hl,0			; connect the parents
rc7:	ld	(ri),hl
	ld	bc,son
	call	ldwi
	ex	de,hl
	ld	(rk),hl
	ld	de,(ri)
	ld	bc,prnt
	call	stw			; prnt[k] = i
	ld	hl,(rk)
	call	islt
	jr	nc,rc8
	inc	hl
	ld	de,(ri)
	ld	bc,prnt
	call	stw			; prnt[k+1] = i
rc8:	ld	hl,(ri)
	inc	hl
	call	islt
	jr	c,rc7
	ret

; bit / byte input (16-bit getbuf, as in the original MS-DOS code)
getbit:	push	hl
	push	de
	push	bc
	call	gfill
	ld	hl,(getbuf)
	add	hl,hl
	ld	(getbuf),hl
	ld	a,(getlen)
	dec	a
	ld	(getlen),a
	ld	a,0
	rla
	pop	bc
	pop	de
	pop	hl
	ret
getbyte: push	hl
	push	de
	push	bc
	call	gfill
	ld	hl,(getbuf)
	ld	a,h
	ld	h,l
	ld	l,0
	ld	(getbuf),hl
	ld	b,a
	ld	a,(getlen)
	sub	8
	ld	(getlen),a
	ld	a,b
	pop	bc
	pop	de
	pop	hl
	ret
gfill:	ld	a,(getlen)
	cp	9
	ret	nc
	call	getc
	ld	e,a
	ld	d,0
	ld	a,(getlen)
	ld	b,a
	ld	a,8
	sub	b
	jr	z,gf2
	ld	b,a
gf1:	sla	e
	rl	d
	djnz	gf1
gf2:	ld	hl,(getbuf)
	ld	a,l
	or	e
	ld	l,a
	ld	a,h
	or	d
	ld	h,a
	ld	(getbuf),hl
	ld	a,(getlen)
	add	a,8
	ld	(getlen),a
	jr	gfill

; d_code / d_len tables for the upper 6 position bits
mkdtab:	ld	hl,dcode
	ld	de,dlent
	ld	ix,dgrp
	ld	c,0
md1:	ld	a,(ix+0)
	or	a
	ret	z
	ld	(mdbits),a
	ld	b,(ix+1)
md2:	push	bc
	ld	a,(mdbits)
	ld	b,a
	ld	a,8
	sub	b
	ld	b,a
	ld	a,1
	jr	z,md4
md3:	add	a,a
	djnz	md3
md4:	ld	b,a
md5:	ld	(hl),c
	inc	hl
	ld	a,(mdbits)
	ld	(de),a
	inc	de
	djnz	md5
	pop	bc
	inc	c
	djnz	md2
	inc	ix
	inc	ix
	jr	md1
dgrp:	defb	3,1, 4,3, 5,8, 6,12, 7,24, 8,16, 0

; ---- word table helpers
gtw:	ld	e,(hl)			; DE = (HL)
	inc	hl
	ld	d,(hl)
	dec	hl
	ret
ldwi:	add	hl,hl			; DE = word BC[HL]
	add	hl,bc
	ld	e,(hl)
	inc	hl
	ld	d,(hl)
	ret
stw:	add	hl,hl			; word BC[HL] = DE
	add	hl,bc
	ld	(hl),e
	inc	hl
	ld	(hl),d
	ret
gprnt:	ld	bc,prnt			; HL = prnt[HL]
	call	ldwi
	ex	de,hl
	ret
islt:	push	hl			; CY if HL < T (HL kept)
	ld	de,TT
	or	a
	sbc	hl,de
	pop	hl
	ret

; CRC-16 poly A097, init 0, of BC bytes at HL -> DE
crc16:	ld	de,0
cr1:	ld	a,(hl)
	xor	d
	ld	d,a
	push	bc
	ld	b,8
cr2:	sla	e
	rl	d
	jr	nc,cr3
	ld	a,d
	xor	0A0h
	ld	d,a
	ld	a,e
	xor	097h
	ld	e,a
cr3:	djnz	cr2
	pop	bc
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,cr1
	ret

; fill BC bytes at HL with A
fillm:	ld	(hl),a
	inc	hl
	dec	bc
	ld	d,a
	ld	a,b
	or	c
	ld	a,d
	jr	nz,fillm
	ret

; ---- console
print:	ld	c,9
	jp	BDOS
putc:	ld	c,2
	jp	BDOS
phex:	push	af
	rrca
	rrca
	rrca
	rrca
	call	phex1
	pop	af
phex1:	and	0Fh
	add	a,90h
	daa
	adc	a,40h
	daa
	ld	e,a
	jp	putc
pdec:	ld	l,a			; A in decimal
	ld	h,0
pdec16:	ld	bc,-10000		; HL in decimal, no leading zeros
	ld	a,0
	ld	(pdz),a
	call	pd1
	ld	bc,-1000
	call	pd1
	ld	bc,-100
	call	pd1
	ld	bc,-10
	call	pd1
	ld	a,1
	ld	(pdz),a
	ld	bc,-1
pd1:	ld	a,'0'-1
pd2:	inc	a
	add	hl,bc
	jr	c,pd2
	sbc	hl,bc
	cp	'0'
	jr	nz,pd3
	ld	d,a
	ld	a,(pdz)
	or	a
	ret	z
	ld	a,d
pd3:	push	hl
	ld	e,a
	call	putc
	pop	hl
	ld	a,1
	ld	(pdz),a
	ret
ptrack:	ld	e,' '
	call	putc
	ld	e,'c'
	call	putc
	ld	a,(tcyl)
	call	pdec
	ld	e,'h'
	call	putc
	ld	a,(thead)
	add	a,'0'
	ld	e,a
	jp	putc

	include	"iec.inc"

; ---- data
cmdm1:	defb	"U0>M1"
s_imdsig: defb	"IMD "
s_imd:	defb	"ImageDisk: $"
s_kay2:	defb	"Raw Kaypro II image (40 tracks, single sided)",0Dh,0Ah,"$"
s_kay4:	defb	"Raw Kaypro 4 image (40 tracks, double sided)",0Dh,0Ah,"$"
s_hello: defb	"IMGWRITE - Teledisk (.TD0) image to a disk in the 1571 (device 8)",0Dh,0Ah,"$"
s_usage: defb	"usage: IMGWRITE B:          (image mounted in OSD slot B..D)",0Dh,0Ah
	defb	"       IMGWRITE NAME.TD0    (image file on a CP/M drive)",0Dh,0Ah
	defb	"       IMGWRITE NAME.TD0 OUT.RAW   (decode only)",0Dh,0Ah,"$"
s_info:	defb	"Teledisk v$"
s_rate:	defb	", $"
s_250:	defb	"250 kbit/s $"
s_300:	defb	"300 kbit/s $"
s_500:	defb	"500 kbit/s $"
s_fm:	defb	"MFM (+FM tracks), sides $"
s_mfm:	defb	"MFM, sides $"
s_sides: defb	"$"
s_comp:	defb	", compressed$"
s_note:	defb	"Comment: $"
s_ask:	defb	"ALL DATA ON THE DISK IN THE 1571 WILL BE REPLACED. Write it (Y/N)? $"
s_done:	defb	0Dh,0Ah,"Done: $"
s_tracks: defb	" tracks.",0Dh,0Ah,"$"
s_skip:	defb	"Skipped (FM, beyond track 39 or no sector ids): $"
s_skip2: defb	" tracks.",0Dh,0Ah,"$"
s_crcw:	defb	"Warning: sectors with a CRC mismatch in the image: $"
s_nomnt: defb	"No image mounted in that slot.",0Dh,0Ah,"$"
s_noin:	defb	"Image file not found.",0Dh,0Ah,"$"
s_noout: defb	"Cannot create the output file.",0Dh,0Ah,"$"
s_notd0: defb	"Unknown image: not Teledisk, ImageDisk or a raw Kaypro II/4 image.",0Dh,0Ah,"$"
s_brate: defb	"The 1571 can only write MFM at 250 kbit/s (5.25-inch double density).",0Dh,0Ah,"$"
s_many:	defb	0Dh,0Ah,"Too many sectors on a track.",0Dh,0Ah,"$"
s_cyl:	defb	0Dh,0Ah,"Cylinder beyond 41: not a 40-track (48 tpi) disk.",0Dh,0Ah,"$"
s_bsize: defb	0Dh,0Ah,"Unsupported sector size.",0Dh,0Ah,"$"
s_big:	defb	0Dh,0Ah,"Track too large.",0Dh,0Ah,"$"
s_benc:	defb	0Dh,0Ah,"Unknown sector encoding in the image.",0Dh,0Ah,"$"
s_mix:	defb	0Dh,0Ah,"Track with mixed sector sizes: not supported.",0Dh,0Ah,"$"
s_full:	defb	0Dh,0Ah,"Output disk full.",0Dh,0Ah,"$"
s_nodrv: defb	0Dh,0Ah,"No answer from the 1571 (device 8).",0Dh,0Ah,"$"
s_fmte:	defb	0Dh,0Ah,"Format error: $"
s_wre:	defb	0Dh,0Ah,"Write error, status $"
s_crlf:	defb	0Dh,0Ah,"$"

ifcb:	defs	36,0
ofcb:	defs	36,0
hdr:	defs	12,0
chdr:	defs	10,0
slot:	defb	0
srcslot: defb	0
tofile:	defb	0
comp:	defb	0
ieof:	defb	0
lba:	defw	0
inpos:	defw	0
inlen:	defw	0
cpcnt:	defb	0
cppos:	defw	0
rpos:	defw	0
getbuf:	defw	0
getlen:	defb	0
pi:	defw	0
pc6:	defb	0
mdbits:	defb	0
uc:	defw	0
uk:	defw	0
ul:	defw	0
ui:	defw	0
uj:	defw	0
upf:	defw	0
ri:	defw	0
rj:	defw	0
rk:	defw	0
rf:	defw	0
pfs:	defw	0
pfd:	defw	0
pss:	defw	0
psd:	defw	0
tnsec:	defb	0
tcyl:	defb	0
thead:	defb	0
theadr:	defb	0
tnfmt:	defb	0
nskip:	defw	0
tsz:	defb	0
tidcyl:	defb	0
scnt:	defb	0
tptr:	defw	0
sip:	defw	0
ssize:	defw	0
dlen:	defw	0
plen:	defb	0
prep:	defb	0
pat:	defs	256,0
ntrk:	defw	0
ftype:	defb	0			; 0 Teledisk, 1 ImageDisk, 2 raw Kaypro
atend:	defb	0
imode:	defb	0
imhd:	defb	0
imsz:	defb	0
imidx:	defb	0
imids:	defs	32,0
imcyl:	defs	32,0
imhds:	defs	32,0
rtrk:	defb	0
rntrk:	defb	0
rds:	defb	0
crcbad:	defw	0
wcyl:	defb	0
wsec:	defb	0
wstat:	defb	0
pdz:	defb	0
wbuf:	defs	8,0
fbuf:	defs	48,0
secinfo: defs	6*SECMAX,0
	defs	256,0
stack:

; ---- big buffers past the end of the program (not in the .COM file)
bufs:	equ	($+255) & 0FF00h
freq:	equ	bufs			; (T+1) words
prnt:	equ	freq+(TT+1)*2		; (T+NCHAR) words
son:	equ	prnt+(TT+NCHAR)*2	; T words
text:	equ	son+TT*2		; window
inbuf:	equ	text+LZN+LZF+4
dcode:	equ	inbuf+512
dlent:	equ	dcode+256
trkbuf:	equ	dlent+256
bufend:	equ	trkbuf+TRKMAX
