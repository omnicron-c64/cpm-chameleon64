#!/usr/bin/env python3
"""Reference Teledisk (.TD0) decoder used to verify the Z80 IMGWRITE tool.

usage: td0ref.py image.td0 [out.raw]   -- lists the tracks; writes the decoded
       sector data in file order (track by track, sectors as stored) to out.raw

Format (from fluxfox td0.rs, MIT, and Dunfield's TD0 notes):
  12-byte header "TD"/"td", seq, chkseq, version, rate, drive, stepping
  (bit 7 = comment block), dos-alloc, heads, crc16.  "td" = everything after
  the header is Okumura LZHUF (N 4096, F 60, threshold 2, window filled
  with spaces, no length header).  Then optional comment block (10-byte
  header: crc, length, date/time; then text), then tracks:
  track header: nsec (0xFF = end), cyl, head, crc;  per sector: cyl, head,
  id, size code (128<<n), flags, crc; unless flags & 0x30: data header
  len(word, includes encoding byte), encoding 0 raw / 1 repeated 2-byte
  pattern (count word + 2 bytes) / 2 RLE blocks (0,len,literal | n,count,
  2n-byte pattern).
"""
import sys

N, F, THRESHOLD = 4096, 60, 2
N_CHAR = 256 - THRESHOLD + F
T = N_CHAR * 2 - 1
R = T - 1
MAX_FREQ = 0x8000


def d_tables():
    code, ln = [], []
    for val, bits, count in ((0, 3, 1), (1, 4, 3), (4, 5, 8), (12, 6, 12), (24, 7, 24), (48, 8, 16)):
        for k in range(count):
            reps = 1 << (8 - bits)
            code += [val + k] * reps
            ln += [bits] * reps
    assert len(code) == 256
    return code, ln


D_CODE, D_LEN = d_tables()


class LZHUF:
    def __init__(self, data):
        self.data, self.pos = data, 0
        self.getbuf, self.getlen = 0, 0
        self.freq = [0] * (T + 1)
        self.prnt = [0] * (T + N_CHAR)
        self.son = [0] * T
        for i in range(N_CHAR):
            self.freq[i] = 1
            self.son[i] = i + T
            self.prnt[i + T] = i
        i, j = 0, N_CHAR
        while j <= R:
            self.freq[j] = self.freq[i] + self.freq[i + 1]
            self.son[j] = i
            self.prnt[i] = self.prnt[i + 1] = j
            i += 2
            j += 1
        self.freq[T] = 0xFFFF
        self.prnt[R] = 0

    def getc(self):
        if self.pos < len(self.data):
            c = self.data[self.pos]
            self.pos += 1
            return c
        return 0

    def getbit(self):
        while self.getlen <= 8:
            self.getbuf |= self.getc() << (8 - self.getlen)
            self.getlen += 8
        i = self.getbuf
        self.getbuf = (self.getbuf << 1) & 0xFFFF
        self.getlen -= 1
        return 1 if i & 0x8000 else 0

    def getbyte(self):
        while self.getlen <= 8:
            self.getbuf |= self.getc() << (8 - self.getlen)
            self.getlen += 8
        i = self.getbuf
        self.getbuf = (self.getbuf << 8) & 0xFFFF
        self.getlen -= 8
        return i >> 8

    def reconst(self):
        j = 0
        for i in range(T):
            if self.son[i] >= T:
                self.freq[j] = (self.freq[i] + 1) // 2
                self.son[j] = self.son[i]
                j += 1
        i, j = 0, N_CHAR
        while j < T:
            k = i + 1
            f = self.freq[j] = self.freq[i] + self.freq[k]
            k = j - 1
            while f < self.freq[k]:
                k -= 1
            k += 1
            self.freq[k + 1:j + 1] = self.freq[k:j]
            self.freq[k] = f
            self.son[k + 1:j + 1] = self.son[k:j]
            self.son[k] = i
            i += 2
            j += 1
        for i in range(T):
            k = self.son[i]
            if k >= T:
                self.prnt[k] = i
            else:
                self.prnt[k] = self.prnt[k + 1] = i

    def update(self, c):
        if self.freq[R] == MAX_FREQ:
            self.reconst()
        c = self.prnt[c + T]
        while True:
            self.freq[c] += 1
            k = self.freq[c]
            l = c + 1
            if k > self.freq[l]:
                while k > self.freq[l + 1]:
                    l += 1
                self.freq[c] = self.freq[l]
                self.freq[l] = k
                i = self.son[c]
                self.prnt[i] = l
                if i < T:
                    self.prnt[i + 1] = l
                j = self.son[l]
                self.son[l] = i
                self.prnt[j] = c
                if j < T:
                    self.prnt[j + 1] = c
                self.son[c] = j
                c = l
            c = self.prnt[c]
            if c == 0:
                break

    def decode_char(self):
        c = self.son[R]
        while c < T:
            c = self.son[c + self.getbit()]
        c -= T
        self.update(c)
        return c

    def decode_position(self):
        i = self.getbyte()
        c = D_CODE[i] << 6
        j = D_LEN[i] - 2
        while j:
            i = (i << 1) + self.getbit()
            j -= 1
        return c | (i & 0x3F)

    def expand(self):
        text = bytearray(b' ' * (N - F) + bytes(F))
        r = N - F
        out = bytearray()
        while self.pos < len(self.data):
            c = self.decode_char()
            if c < 256:
                out.append(c)
                text[r] = c
                r = (r + 1) & (N - 1)
            else:
                i = (r - self.decode_position() - 1) & (N - 1)
                for k in range(c - 255 + THRESHOLD):
                    c2 = text[(i + k) & (N - 1)]
                    out.append(c2)
                    text[r] = c2
                    r = (r + 1) & (N - 1)
        return bytes(out)


def crc16(data, crc=0):
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ (0xA097 if crc & 0x8000 else 0)) & 0xFFFF
    return crc


def main():
    raw = open(sys.argv[1], 'rb').read()
    hdr = raw[:12]
    sig = hdr[:2]
    assert sig in (b'TD', b'td'), 'not a Teledisk image'
    print('sig %s version %d rate %02X drive %d stepping %02X heads %d hdrcrc %s' % (
        sig.decode(), hdr[4], hdr[5], hdr[6], hdr[7], hdr[9],
        'ok' if crc16(hdr[:10]) == hdr[10] | hdr[11] << 8 else 'BAD'))
    body = LZHUF(raw[12:]).expand() if sig == b'td' else raw[12:]
    p = 0
    if hdr[7] & 0x80:
        ln = body[2] | body[3] << 8
        print('comment:', body[10:10 + ln].replace(b'\0', b' / ').decode('latin-1').strip())
        p = 10 + ln
    out = bytearray()
    ntr = 0
    while p < len(body):
        nsec, cyl, head = body[p], body[p + 1], body[p + 2]
        p += 4
        if nsec == 0xFF:
            break
        ids = []
        for _ in range(nsec):
            c, h, sid, sz, fl, scrc = body[p:p + 6]
            p += 6
            size = 128 << sz
            data = bytes([0xE5]) * size
            if not fl & 0x30:
                ln = body[p] | body[p + 1] << 8
                enc = body[p + 2]
                blk = body[p + 3:p + 2 + ln]
                p += 2 + ln
                if enc == 0:
                    data = blk[:size]
                elif enc == 1:
                    d = bytearray()
                    q = 0
                    while len(d) < size:
                        cnt = blk[q] | blk[q + 1] << 8
                        d += bytes([blk[q + 2], blk[q + 3]]) * cnt
                        q += 4
                    data = bytes(d[:size])
                elif enc == 2:
                    d = bytearray()
                    q = 0
                    while len(d) < size:
                        code = blk[q]
                        if code == 0:
                            n = blk[q + 1]
                            d += blk[q + 2:q + 2 + n]
                            q += 2 + n
                        else:
                            n = code * 2
                            rep = blk[q + 1]
                            d += blk[q + 2:q + 2 + n] * rep
                            q += 2 + n
                    data = bytes(d[:size])
                else:
                    raise SystemExit('unknown encoding %d' % enc)
                if (crc16(data) & 255) != scrc:
                    print('  data crc mismatch c%d h%d s%d' % (c, h, sid))
            ids.append('%d%s' % (sid, '' if size == 512 else '/%d' % size))
            out += data
        ntr += 1
        if ntr <= 4 or nsec == 0:
            print('track c%-2d h%d n%-2d ids %s' % (cyl, head & 1, nsec, ' '.join(ids)))
    print('%d tracks, %d bytes of sector data' % (ntr, len(out)))
    if len(sys.argv) > 2:
        open(sys.argv[2], 'wb').write(out)


main()
