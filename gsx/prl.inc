; prl.inc - page relocatable (.PRL) file loader, shared by gsx.asm (GSX.SYS) and
; gsxldr.asm (the loader in front of GSX programs).
;
; The includer defines:
;   sysbd    BDOS entry to use (the real BDOS)
;   prlfcb   36-byte FCB; the caller fills in drive, name and type (bytes 0-11)
;   prlbuf   128-byte record buffer, prlptr one byte, prltmp one byte
;
; PRL format: a 256-byte header (bytes 1-2 = program length), the program assembled
; for 100h, then the relocation bitmap (one bit per program byte, most significant bit
; first). Loading at page P adds P-1 to every byte whose bit is set.

; prlopena: as prlopen, but a file named without a drive that is not on the current
; drive is also looked for on A: (so GSX programs can run from any drive).
prlopena:
	call	prlopen
	ret	z
	ld	a,(prlfcb)
	or	a
	jr	nz,poa_nf
	inc	a
	ld	(prlfcb),a		; A:
	call	prlopen
	ret	z
	xor	a
	ld	(prlfcb),a		; report the name as it was given
poa_nf:	or	1
	ret

; prlopen: open the file in prlfcb and read the first header record.
; Returns Z and HL = program length, or NZ if the file does not exist.
prlopen:
	ld	hl,prlfcb+12
	ld	b,24
po_clr:	ld	(hl),0
	inc	hl
	djnz	po_clr
	ld	de,prlfcb
	ld	c,15			; open file
	call	sysbd
	inc	a
	jr	z,po_nf			; 0FFh: not found
	call	prlrec
	ld	hl,(prlbuf+1)
	xor	a
	ret
po_nf:	or	1
	ret

; prlread: HL = load address (page aligned), DE = program length (from prlopen).
; Reads the rest of the file, loads and relocates the program.
prlread:
	push	hl
	push	de
	call	prlrec			; second header record (unused)
	ld	a,128
	ld	(prlptr),a		; the program starts in the next record
	pop	bc			; BC = length
	pop	hl			; HL = load address
	push	hl
	push	bc
pr_ld:	call	prlget
	ld	(hl),a
	inc	hl
	dec	bc
	ld	a,b
	or	c
	jr	nz,pr_ld
	pop	de			; DE = length
	pop	hl			; HL = load address
	ld	b,h
	dec	b			; B = relocation offset (page - 1)
pr_byte:
	ld	c,8
	call	prlget			; next bitmap byte
pr_bit:	rlca
	jr	nc,pr_next
	push	af
	ld	a,(hl)
	add	a,b
	ld	(hl),a
	pop	af
pr_next:
	inc	hl
	dec	de
	push	af
	ld	a,d
	or	e
	jr	z,pr_done
	pop	af
	dec	c
	jr	nz,pr_bit
	jr	pr_byte
pr_done:
	pop	af
	ret

; prlrec: read the next record into prlbuf; a read error is fatal.
prlrec:	ld	de,prlbuf
	ld	c,26			; set DMA
	call	sysbd
	ld	de,prlfcb
	ld	c,20			; read sequential
	call	sysbd
	or	a
	ret	z
	ld	de,prl_eof
	jr	prlfail

; prlget: A = next byte of the file. Other registers are kept.
prlget:	push	hl
	push	de
	push	bc
	ld	a,(prlptr)
	cp	128
	jr	c,pg_have
	call	prlrec
	xor	a
pg_have:
	ld	e,a
	inc	a
	ld	(prlptr),a
	ld	d,0
	ld	hl,prlbuf
	add	hl,de
	ld	a,(hl)
	pop	bc
	pop	de
	pop	hl
	ret

; prlfail: show "d:NAME.TYP" from prlfcb and the $-terminated message at DE, then
; warm boot.
prlfail:
	call	prlshow
	jp	0

; prlshow: show "d:NAME.TYP" from prlfcb, then the $-terminated message at DE.
prlshow:
	push	de
	ld	a,(prlfcb)
	or	a
	jr	z,ps_name
	add	a,'@'
	call	prlch
	ld	a,':'
	call	prlch
ps_name:
	ld	hl,prlfcb+1
	ld	b,11
ps_loop:
	ld	a,b
	cp	3
	jr	nz,ps_ch
	ld	a,'.'
	call	prlch
ps_ch:	ld	a,(hl)
	and	7Fh
	cp	' '
	call	nz,prlch
	inc	hl
	djnz	ps_loop
	pop	de
	ld	c,9			; print string
	jp	sysbd

; prlch: show the character in A; HL and BC are kept.
prlch:	push	hl
	push	bc
	ld	e,a
	ld	c,2			; console output
	call	sysbd
	pop	bc
	pop	hl
	ret

prl_eof:
	defb	": read error",13,10,"$"
