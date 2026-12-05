"""Reference model of the Chameleon µPD7220-compatible graphics controller.

Behaviour follows the µPD7220 as documented by MAME's upd7220.cpp (used as a
reference only), with the colour extension of docs/GDC7220.md:
  - every pixel/word operation is applied to each plane p with write-enable bit p,
    with the data ANDed with (colour bit p ? FFFF : 0000)
  - WDAT modifies only the bits set in MASK (MAME replaces the whole word)
  - RDAT reads DC+1 words of the plane selected by the read-plane register

Memory: 16384 EADs x 4 planes, interleaved: mem[4 * (ead & 3FFFh) + plane].

Also a command-stream tool for the testbench:
  python3 gdcmodel.py gen <name> <stream.txt> <expect.hex>
"""
import sys

X_DIR = (0, 1, 1, 1, 0, -1, -1, -1)
Y_DIR = (1, 1, 0, -1, -1, -1, 0, 1)

RESET, SYNC, VSYNC, CCHAR, START, BCTRL, ZOOM, CURS, PRAM, PITCH, WDAT, MASK, \
    FIGS, FIGD, GCHRD, RDAT, CURD, LPRD, DMA, INVALID = range(20)


def translate(b):
    exact = {0x00: RESET, 0x4B: CCHAR, 0x6B: START, 0x46: ZOOM, 0x49: CURS,
             0x47: PITCH, 0x4A: MASK, 0x4C: FIGS, 0x6C: FIGD, 0x68: GCHRD,
             0xE0: CURD, 0xC0: LPRD}
    if b in exact:
        return exact[b]
    if b & 0xFE == 0x0E:
        return SYNC
    if b & 0xFE == 0x6E:
        return VSYNC
    if b & 0xFE == 0x0C:
        return BCTRL
    if b & 0xF0 == 0x70:
        return PRAM
    if b & 0xE4 == 0x20:
        return WDAT
    if b & 0xE4 == 0xA0:
        return RDAT
    if b & 0xE4 in (0xA4, 0x24):
        return DMA
    return INVALID


def sext14(v):
    v &= 0x3FFF
    return v - 0x4000 if v & 0x2000 else v


class GDC:
    def __init__(self):
        self.mem = [0] * 65536
        self.color = 15          # $D2
        self.wen = 15            # $D3
        self.rplane = 0          # $D7
        self.ra = [0] * 16
        self.ead = 0
        self.mask = 0xFFFF
        self.pitch = 40
        self.mod = 0
        self.gchr = 0
        self.cr = 0
        self.pp = 0
        self.pr = [0] * 17
        self.ra_addr = 0
        self.de = 0
        self.rfifo = []
        self.pixels = 0
        self.reset_figs()

    # ------------------------------------------------------------ helpers
    def reset_figs(self):
        self.dc = 0
        self.d = 8
        self.d1 = 0x3FFF
        self.d2 = 8
        self.dm = 0x3FFF
        self.gd = 0
        self.ftype = 0
        self.dir = getattr(self, 'dir', 0)
        self.pattern = self.ra[8] | (self.ra[9] << 8)

    def sad(self):
        return self.ra[0] | (self.ra[1] << 8) | ((self.ra[2] & 3) << 16)

    def write_vram(self, ead, data, m, mod):
        base = 4 * (ead & 0x3FFF)
        for p in range(4):
            if not (self.wen >> p) & 1:
                continue
            dp = data if (self.color >> p) & 1 else 0
            cur = self.mem[base + p]
            if mod == 0:
                cur = (cur & ~m) | (dp & m)
            elif mod == 1:
                cur ^= dp & m
            elif mod == 2:
                cur &= ~(dp & m)
            else:
                cur |= dp & m
            self.mem[base + p] = cur & 0xFFFF
        self.pixels += 1

    def get_pattern(self, cycle):
        return 0xFFFF if (self.pattern >> (cycle & 15)) & 1 else 0

    def plot(self, cycle):
        self.write_vram(self.ead, self.get_pattern(cycle), self.mask, self.mod)

    def step(self):
        self.ead = (self.ead + X_DIR[self.dir] + Y_DIR[self.dir] * self.pitch) & 0x3FFFF

    def next_pixel(self, direction):
        pitch = self.pitch
        m = self.mask
        d = direction & 7
        if d in (0, 1, 7):
            self.ead += pitch
        if d in (3, 4, 5):
            self.ead -= pitch
        if d in (1, 2, 3):
            if m & 0x8000:
                self.ead += 1
            m = ((m << 1) | (m >> 15)) & 0xFFFF
        if d in (5, 6, 7):
            if m & 1:
                self.ead -= 1
            m = ((m >> 1) | (m << 15)) & 0xFFFF
        self.mask = m
        self.ead &= 0x3FFFF

    # ------------------------------------------------------------ figures
    def draw_pixel(self):
        for i in range(self.dc + 1):
            self.plot(i)
            self.next_pixel(self.dir)

    def draw_line(self):
        d, d1, d2 = sext14(self.d), sext14(self.d1), sext14(self.d2)
        octant = self.dir
        for i in range(self.dc + 1):
            self.plot(i)
            if octant & 1:
                dr = (octant + 1) & 7 if d < 0 else octant
            else:
                dr = octant if d < 0 else (octant + 1) & 7
            d += d1 if d < 0 else d2
            self.next_pixel(dr)
        self.dir = octant

    def draw_arc(self):
        err = -self.d
        d = self.d + 1
        octant = self.dir
        for i in range(self.dc + 1):
            if i >= self.dm:
                self.plot(i)
            if err < 0:
                dr = (octant + 1) & 7 if octant & 1 else octant
                err += (i + 1) << 1
            else:
                dr = octant if octant & 1 else (octant + 1) & 7
                d -= 1
                err += (i - d + 1) << 1
            self.next_pixel(dr)
        self.dir = octant

    def draw_rect(self):
        for i in range(4):
            dist = self.d2 if i & 1 else self.d
            for j in range(dist):
                self.plot(j)
                if i > 0 and j == 0:
                    self.dir = (self.dir + 2) & 7
                self.next_pixel(self.dir)

    def draw_char(self):
        change = ((2, 2, -2, -2), (1, 3, -3, -1))[(self.ftype >> 4) & 1]
        di = 0
        for i in range(self.dc + 1):
            row = self.ra[15 - (i & 7)]
            self.pattern = (row << 8) | row
            for _ in range(self.gchr + 1):
                odd = di & 1
                for j in range(self.d):
                    pat = self.get_pattern(15 - (j & 15)) if odd else self.get_pattern(j & 15)
                    for zd in range(self.gchr + 1):
                        self.write_vram(self.ead, pat, self.mask, self.mod)
                        if j != self.d - 1 or zd != self.gchr:
                            self.next_pixel(self.dir)
                self.dir = (self.dir + change[odd << 1]) & 7
                self.next_pixel(self.dir)
                self.dir = (self.dir + change[(odd << 1) + 1]) & 7
                di += 1

    # ------------------------------------------------------------ data transfer
    def wdat(self, typ):
        word = self.pr[1] | (self.pr[2] << 8)
        if typ == 0:
            data, m = word, self.mask
        elif typ == 2:
            data, m = word & 0xFF, self.mask & 0x00FF
        else:
            data, m = (word << 8) & 0xFFFF, self.mask & 0xFF00
        for _ in range(self.dc + 1):
            self.write_vram(self.ead, data, m, self.mod)
            self.step()

    def rdat(self, typ):
        for _ in range(self.dc + 1):
            w = self.mem[4 * (self.ead & 0x3FFF) + self.rplane]
            if typ == 0:
                self.rfifo += [w & 0xFF, w >> 8]
            elif typ == 2:
                self.rfifo.append(w & 0xFF)
            elif typ == 3:
                self.rfifo.append(w >> 8)
            self.step()

    # ------------------------------------------------------------ host interface
    def command(self, b):
        self.cr = b
        self.pp = 1
        c = translate(b)
        self.rfifo = []
        if c == RESET:
            self.de = 0
            self.ead = 0
        elif c == SYNC:
            self.de = b & 1
        elif c == START:
            self.de = 1
        elif c == BCTRL:
            self.de = b & 1
        elif c == PRAM:
            self.ra_addr = b & 15
        elif c == WDAT:
            self.mod = b & 3
        elif c == FIGD:
            if self.ftype == 0:
                self.draw_pixel()
            elif self.ftype == 1:
                self.draw_line()
            elif self.ftype == 4:
                self.draw_arc()
            elif self.ftype == 8:
                self.draw_rect()
            self.reset_figs()
        elif c == GCHRD:
            if self.ftype & 0xF == 2:
                self.draw_char()
            self.reset_figs()
        elif c == RDAT:
            self.mod = b & 3
            t = (b >> 3) & 3
            if t != 1:
                self.rdat(t)
            self.reset_figs()
        elif c == CURD:
            self.rfifo = [self.ead & 0xFF, (self.ead >> 8) & 0xFF, self.ead >> 16,
                          self.mask & 0xFF, self.mask >> 8]
        elif c == LPRD:
            self.rfifo = [0, 0, 0]

    def param(self, b):
        c = translate(self.cr)
        if self.pp < 17:
            self.pr[self.pp] = b
        self.pp += 1
        pp, pr = self.pp, self.pr
        if c in (RESET, SYNC):
            if pp == 9:
                self.pitch = (pr[2] + 2) & 0xFF
        elif c == ZOOM:
            self.gchr = b & 15
        elif c == CURS:
            if pp >= 3:
                hi = 0 if pp == 3 else pr[3] & 3
                self.ead = (hi << 16) | (pr[2] << 8) | pr[1]
                if pp == 4:
                    self.mask = 1 << ((pr[3] >> 4) & 15)
        elif c == PRAM:
            if self.ra_addr < 16:
                self.ra[self.ra_addr] = b
                if self.ra_addr == 8:
                    self.pattern = (self.pattern & 0xFF00) | b
                if self.ra_addr == 9:
                    self.pattern = (self.pattern & 0x00FF) | (b << 8)
                self.ra_addr += 1
            self.pp = 1
        elif c == PITCH:
            if pp == 2:
                self.pitch = b
        elif c == WDAT:
            if pp == 3 or (pp == 2 and self.cr & 0x10):
                self.pattern = (self.pattern & 0xFF00) | pr[1]
                if pp == 3:
                    self.pattern = (self.pattern & 0x00FF) | (pr[2] << 8)
                if self.ftype == 0:
                    t = (self.cr >> 3) & 3
                    if t != 1:
                        self.wdat(t)
                    self.reset_figs()
                self.pp = 1
        elif c == MASK:
            if pp == 3:
                self.mask = (pr[2] << 8) | pr[1]
        elif c == FIGS:
            if pp == 2:
                self.dir = b & 7
                self.ftype = b >> 3
            elif pp == 3:
                self.dc = pr[2] | (self.dc & 0x3F00)
            elif pp == 4:
                self.dc = pr[2] | ((pr[3] & 0x3F) << 8)
                self.gd = (pr[3] >> 6) & 1
            elif pp == 6:
                self.d = pr[4] | ((pr[5] & 0x3F) << 8)
            elif pp == 8:
                self.d2 = pr[6] | ((pr[7] & 0x3F) << 8)
            elif pp == 10:
                self.d1 = pr[8] | ((pr[9] & 0x3F) << 8)
            elif pp == 12:
                self.dm = pr[10] | ((pr[11] & 0x3F) << 8)

    def read_data(self):
        return self.rfifo.pop(0) if self.rfifo else 0xFF


# ---------------------------------------------------------------- test streams
class Stream:
    """Records host operations; applies them to a model at the same time."""
    def __init__(self, g):
        self.g = g
        self.ops = []

    def c(self, b):
        self.ops.append('C %02X' % b); self.g.command(b)

    def p(self, *bs):
        for b in bs:
            self.ops.append('P %02X' % b); self.g.param(b)

    def color(self, v):
        self.ops.append('K %X' % v); self.g.color = v

    def wen(self, v):
        self.ops.append('W %X' % v); self.g.wen = v

    def rplane(self, v):
        self.ops.append('L %X' % v); self.g.rplane = v

    def read(self, n):
        for _ in range(n):
            self.ops.append('R %02X' % self.g.read_data())

    # convenience
    def curs(self, x, y, pitch=40):
        ead = y * pitch + (x >> 4)
        self.c(0x49); self.p(ead & 0xFF, (ead >> 8) & 0xFF, ((ead >> 16) & 3) | ((x & 15) << 4))

    def figs(self, dir_, ftype, dc, d=None, d2=None, d1=None, dm=None):
        self.c(0x4C)
        self.p((ftype << 3) | dir_, dc & 0xFF, (dc >> 8) & 0x3F)
        for v in (d, d2, d1, dm):
            if v is None:
                break
            self.p(v & 0xFF, (v >> 8) & 0x3F)

    def line(self, x1, y1, x2, y2):
        dx, dy = x2 - x1, y2 - y1
        # octant: dir 0 = +y, 2 = +x; even octants have y as the major axis
        adx, ady = abs(dx), abs(dy)
        if dx >= 0 and dy >= 0:
            oct_ = 1 if adx >= ady else 0
        elif dx >= 0 and dy < 0:
            oct_ = 2 if adx >= ady else 3
        elif dx < 0 and dy < 0:
            oct_ = 5 if adx >= ady else 4
        else:
            oct_ = 6 if adx >= ady else 7
        if oct_ in (1, 2, 5, 6):
            dmaj, dmin = adx, ady
        else:
            dmaj, dmin = ady, adx
        self.curs(x1, y1)
        d = 2 * dmin - dmaj
        self.figs(oct_, 1, dmaj, d & 0x3FFF, (2 * (dmin - dmaj)) & 0x3FFF, (2 * dmin) & 0x3FFF)
        self.c(0x6C)


def mem_hex(g):
    return '\n'.join('%04X' % w for w in g.mem) + '\n'


def scene(name):
    g = GDC()
    s = Stream(g)
    s.c(0x0E)                                   # SYNC (graphics mode, AW = 40)
    s.p(0x02, 38, 0, 0, 0, 0, 0x90, 0x01)
    s.c(0x47); s.p(40)                          # PITCH 40
    s.c(0x4A); s.p(0xFF, 0xFF)                  # MASK all
    s.c(0x6B)                                   # START (display on)
    s.c(0x70); s.p(0, 0, 0, 0)                  # SAD = 0
    s.c(0x46); s.p(0x00)                        # GCHR zoom 1
    if name in ('basic', 'all'):
        # clear the screen with WDAT replace: FIGS dir 2, DC = 15999, word 0000
        s.color(15); s.wen(15)
        s.c(0x49); s.p(0, 0)
        s.figs(2, 0, 15999)
        s.c(0x20); s.p(0x00, 0x00)
        # colour stripes with WDAT and a partial MASK
        for k in range(16):
            s.color(k)
            s.c(0x49); s.p((k * 400) & 0xFF, (k * 400) >> 8)
            s.figs(2, 0, 39)
            s.c(0x20); s.p(0xFF, 0xFF)
        s.color(14)
        s.c(0x4A); s.p(0xF0, 0x0F)
        s.c(0x49); s.p(0x40, 0x06)
        s.figs(0, 0, 50)                       # vertical run of words (dir 0)
        s.c(0x23); s.p(0xAA, 0x55)             # WDAT set
        s.c(0x4A); s.p(0xFF, 0xFF)
        # dots: FIGD with no figure type, pattern from PRAM
        s.c(0x78); s.p(0x55, 0xF0)             # RA8/9 pattern
        s.color(10); s.c(0x20)                 # replace mode for figures
        s.curs(100, 200); s.figs(2, 0, 99); s.c(0x6C)
        s.color(9); s.c(0x23)                  # set mode
        s.curs(300, 210); s.figs(7, 0, 63); s.c(0x6C)
        # read back: CURD and RDAT of plane 1 and 3
        s.curs(5, 3); s.c(0xE0); s.read(5)
        s.rplane(0); s.curs(0, 10); s.figs(2, 0, 5); s.c(0xA0); s.read(12)
        s.rplane(1); s.curs(0, 30); s.figs(2, 0, 3); s.c(0xB0); s.read(4)
    if name in ('lines', 'all'):
        s.c(0x78); s.p(0xFF, 0xFF)
        s.c(0x20)
        cx, cy = 320, 200
        import math
        for k in range(32):
            a = k * math.pi / 16
            x2 = int(cx + 190 * math.cos(a)); y2 = int(cy + 190 * math.sin(a))
            s.color(1 + k % 15)
            s.line(cx, cy, x2, y2)
        s.c(0x21)                              # complement
        s.color(15)
        s.line(0, 0, 639, 399); s.line(639, 0, 0, 399)
        s.c(0x78); s.p(0xF0, 0xF0)             # dashed
        s.c(0x20); s.color(12)
        s.line(10, 390, 630, 380)
    if name in ('shapes', 'all'):
        s.c(0x78); s.p(0xFF, 0xFF)
        s.c(0x20)
        # rectangles: FIGS R, dir 0 from the top-left corner, DC 3, D = height-1, D2 = width-1
        for k, (x, y, w, h) in enumerate(((20, 20, 200, 100), (40, 40, 160, 60), (500, 300, 120, 80))):
            s.color(3 + k)
            s.curs(x, y)
            s.figs(0, 8, 3, h - 1, w - 1, 0x3FFF, 0x3FFF)
            s.c(0x6C)
        # circle as 8 arcs of radius r: DC = r / sqrt2, D = r-1, D2 = 2(r-1), D1 = 0x3FFF, DM = 0
        r = 80
        dcv = int(r / 1.41421356)
        s.color(13)
        for oct_ in range(8):
            sx, sy = ARC_START[oct_]
            s.curs(400 + sx * r, 150 + sy * r)
            s.figs(oct_, 4, dcv, r - 1, (2 * (r - 1)) & 0x3FFF, 0x3FFF, 0)
            s.c(0x6C)
        # graphic characters: 8x8 pattern in RA8-15, GCHRD dir 2 (built upwards from the
        # cursor, RA15 first), zoom 0 and 2
        s.c(0x78); s.p(0x18, 0x3C, 0x7E, 0xFF, 0xFF, 0x7E, 0x3C, 0x18)
        s.color(11); s.c(0x20)
        s.c(0x46); s.p(0x00)
        s.curs(50, 307); s.figs(2, 2, 7, 8); s.c(0x68)
        s.c(0x46); s.p(0x02)
        s.color(6)
        s.curs(80, 323); s.figs(2, 2, 7, 8); s.c(0x68)
        s.c(0x46); s.p(0x00)
        # area fill: GCHRD with an 8-row pattern over 40 x 24
        s.c(0x78); s.p(0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55)
        s.color(2)
        s.curs(200, 323); s.figs(2, 2, 23, 40); s.c(0x68)
        # XOR and erase on plane subsets
        s.c(0x78); s.p(0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF)
        s.wen(0x5); s.color(15); s.c(0x21)
        s.curs(250, 160); s.figs(2, 2, 49, 100); s.c(0x68)
        s.wen(15); s.c(0x22)
        s.curs(262, 140); s.figs(2, 2, 9, 30); s.c(0x68)
    if name == 'misc':
        s.color(15); s.wen(15)
        # several WDAT parameter pairs after one command (DC applies to the first only)
        s.c(0x49); s.p(0x10, 0x00)
        s.figs(2, 0, 3)
        s.c(0x20); s.p(0x34, 0x12, 0x78, 0x56, 0xBC, 0x9A)
        # byte WDAT: low then high byte, partial mask, complement (cached path)
        s.c(0x4A); s.p(0x0F, 0xF0)
        s.c(0x49); s.p(0x50, 0x00); s.figs(0, 0, 9)
        s.c(0x31); s.p(0xA5)
        s.c(0x49); s.p(0x51, 0x00); s.figs(0, 0, 9)
        s.c(0x3B); s.p(0x5A)
        s.c(0x4A); s.p(0xFF, 0xFF)
        # RDAT longer than the read FIFO (stalls), then byte RDATs, then LPRD
        s.rplane(2)
        s.c(0x49); s.p(0x10, 0x00); s.figs(2, 0, 19); s.c(0xA0); s.read(40)
        s.c(0x49); s.p(0x50, 0x00); s.figs(0, 0, 4); s.c(0xB0); s.read(5)
        s.c(0x49); s.p(0x51, 0x00); s.figs(0, 0, 4); s.c(0xB8); s.read(5)
        s.c(0xC0); s.read(3)
        # unread data is dropped by the next command
        s.c(0x49); s.p(0x10, 0x00); s.figs(2, 0, 3); s.c(0xA0); s.read(3)
        s.c(0xE0); s.read(5)
        # slanted characters, all eight directions, zoom 1
        s.c(0x78); s.p(0x81, 0x42, 0x24, 0x18, 0x18, 0x24, 0x42, 0xFF)
        s.c(0x46); s.p(0x01)
        s.c(0x20)
        for k in range(8):
            s.color(1 + k)
            s.curs(80 + 60 * k, 300)
            s.figs(k, 0x12, 7, 8)
            s.c(0x68)
        s.c(0x46); s.p(0x00)
        # odd pitch, then EAD wrap past 3FFFh with a word fill
        s.c(0x47); s.p(41)
        s.c(0x78); s.p(0xFF, 0xFF)
        s.color(12); s.curs(5, 220, 41); s.figs(1, 0, 60); s.c(0x6C)
        s.c(0x47); s.p(40)
        s.color(6)
        s.c(0x49); s.p(0xF0, 0x3F, 0x01); s.c(0x4A); s.p(0xFF, 0xFF)
        s.figs(2, 0, 40)
        s.c(0x20); s.p(0xF0, 0x0F)
        # FIGD / GCHRD with an unusable figure type: nothing drawn, figure reset
        s.figs(2, 0x03, 10); s.c(0x6C)
        s.figs(2, 0x01, 10); s.c(0x68)
        s.c(0x6C)
        # display control commands, SAD via PRAM 0-2, RESET with SYNC parameters
        s.c(0x70); s.p(0x50, 0x00, 0x00)
        s.c(0x6B); s.c(0x0C); s.c(0x0F); s.c(0x6E); s.c(0x4B); s.p(0, 0, 0)
        s.c(0x00); s.p(0x02, 38, 0, 0, 0, 0, 0x90, 0x01)
        s.c(0xE0); s.read(5)
    if name.startswith('random'):
        import random
        rnd = random.Random(int(name[6:] or 1))
        for _ in range(400):
            op = rnd.randrange(16)
            if op == 0:
                s.color(rnd.randrange(16))
            elif op == 1:
                s.wen(rnd.choice((15, 15, rnd.randrange(16))))
            elif op == 2:
                s.c(0x20 | rnd.randrange(4))
            elif op == 3:
                s.c(0x4A); s.p(rnd.randrange(256), rnd.randrange(256))
            elif op == 4:
                n = rnd.randrange(1, 9)
                s.c(0x70 | (8 + rnd.randrange(n % 8 + 1)) if n < 8 else 0x78)
                s.p(*[rnd.randrange(256) for _ in range(n)])
            elif op == 5:
                s.curs(rnd.randrange(640), rnd.randrange(400))
            elif op in (6, 7):
                s.line(rnd.randrange(640), rnd.randrange(400), rnd.randrange(640), rnd.randrange(400))
            elif op == 8:
                r = rnd.randrange(2, 120)
                s.curs(rnd.randrange(640), rnd.randrange(400))
                s.figs(rnd.randrange(8), 4, rnd.randrange(r), r - 1, 2 * (r - 1), 0x3FFF, rnd.randrange(r // 2 + 1))
                s.c(0x6C)
            elif op == 9:
                s.curs(rnd.randrange(640), rnd.randrange(400))
                s.figs(rnd.randrange(8), 8, 3, rnd.randrange(200), rnd.randrange(200), 0x3FFF, 0x3FFF)
                s.c(0x6C)
            elif op == 10:
                s.curs(rnd.randrange(640), rnd.randrange(400))
                s.figs(rnd.randrange(8), 0, rnd.randrange(300))
                s.c(0x6C)
            elif op == 11:
                s.c(0x46); s.p(rnd.randrange(3))
                s.curs(rnd.randrange(640), rnd.randrange(400))
                s.figs(rnd.randrange(8), rnd.choice((2, 0x12)), rnd.randrange(30), rnd.randrange(40))
                s.c(0x68)
            elif op == 12:
                s.c(0x49); e = rnd.randrange(0x40000); s.p(e & 0xFF, (e >> 8) & 0xFF)
                s.figs(rnd.randrange(8), 0, rnd.randrange(200))
                t = rnd.choice((0x20, 0x30, 0x38, 0x28)) | rnd.randrange(4)
                s.c(t)
                s.p(*[rnd.randrange(256) for _ in range(rnd.randrange(1, 5))])
            elif op == 13:
                s.rplane(rnd.randrange(4))
                s.c(0x49); e = rnd.randrange(0x40000); s.p(e & 0xFF, (e >> 8) & 0xFF)
                n = rnd.randrange(12)
                s.figs(rnd.randrange(8), 0, n)
                t = rnd.choice((0xA0, 0xB0, 0xB8))
                s.c(t)
                s.read((n + 1) * (2 if t == 0xA0 else 1))
            elif op == 14:
                s.c(0xE0); s.read(5)
            else:
                # raw random FIGS + FIGD (any figure type, short)
                s.curs(rnd.randrange(640), rnd.randrange(400))
                s.figs(rnd.randrange(8), rnd.choice((0, 1, 4, 8, 3, 2)), rnd.randrange(64),
                       rnd.randrange(0x4000), rnd.randrange(0x4000), rnd.randrange(0x4000), rnd.randrange(64))
                s.c(0x6C)
    return s, g


# arc start point (unit offsets from the centre) for each octant: even octants begin
# with a straight step along the major axis, odd octants with a straight step along x
ARC_START = {0: (-1, 0), 1: (0, -1), 2: (0, 1), 3: (-1, 0),
             4: (1, 0), 5: (0, 1), 6: (0, -1), 7: (1, 0)}

PALETTE = (0x000, 0xA00, 0x0A0, 0x00A, 0x0AA, 0xAA0, 0xA0A, 0xAAA,
           0x555, 0xF55, 0x5F5, 0x55F, 0x5FF, 0xFF5, 0xF5F, 0xFFF)


def png(g, path, sad=0, pitch=40):
    import zlib, struct
    raw = bytearray()
    for y in range(400):
        raw.append(0)
        for x in range(640):
            ead = (sad + y * pitch + (x >> 4)) & 0x3FFF
            bit = x & 15
            c = 0
            for p in range(4):
                c |= ((g.mem[4 * ead + p] >> bit) & 1) << p
            v = PALETTE[c]
            raw += bytes((((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17))

    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n')
        f.write(chunk(b'IHDR', struct.pack('>IIBBBBB', 640, 400, 8, 2, 0, 0, 0)))
        f.write(chunk(b'IDAT', zlib.compress(bytes(raw), 9)))
        f.write(chunk(b'IEND', b''))


if __name__ == '__main__':
    if len(sys.argv) >= 5 and sys.argv[1] == 'gen':
        s, g = scene(sys.argv[2])
        open(sys.argv[3], 'w').write('\n'.join(s.ops) + '\n')
        open(sys.argv[4], 'w').write(mem_hex(g))
        print('%s: %d host operations, %d pixel/word writes' % (sys.argv[2], len(s.ops), g.pixels))
        print('reads:', ' '.join(o[2:] for o in s.ops if o[0] == 'R'))
    elif len(sys.argv) >= 4 and sys.argv[1] == 'png':
        s, g = scene(sys.argv[2])
        png(g, sys.argv[3])
    elif len(sys.argv) >= 4 and sys.argv[1] == 'z80':
        # include file for util/gdctest.asm: the stream as (op, value) byte pairs and the
        # expected plane checksums of words 0..15999 (bytes low, high; s1 += b, s2 += s1)
        s, g = scene(sys.argv[2])
        codes = {'C': 1, 'P': 2, 'K': 3, 'W': 4, 'L': 5, 'R': 6}
        pairs = [(codes[o[0]], int(o[2:], 16)) for o in s.ops]
        out = ['; generated by tools/gdcmodel.py z80 %s - do not edit' % sys.argv[2],
               '; ops: 1 command, 2 parameter, 3 colour, 4 plane enable, 5 read plane,',
               ';      6 expected read byte; 0 ends the stream']
        out.append('gstream:')
        for k in range(0, len(pairs), 8):
            out.append('\tdefb\t' + ','.join('%d,%03Xh' % pv for pv in pairs[k:k + 8]))
        out.append('\tdefb\t0')
        out.append('gnops:\tdefw\t%d' % len(pairs))
        out.append('gnrd:\tdefw\t%d' % sum(1 for o in s.ops if o[0] == 'R'))
        sums = []
        for p in range(4):
            s1 = s2 = 0
            for w in range(16000):
                v = g.mem[4 * w + p]
                for b in (v & 0xFF, v >> 8):
                    s1 = (s1 + b) & 0xFFFF
                    s2 = (s2 + s1) & 0xFFFF
            sums += [s1, s2]
        out.append('gsums:\tdefw\t' + ','.join('%05Xh' % v for v in sums))
        open(sys.argv[3], 'w').write('\n'.join(out) + '\n')
        print('%s: %d ops, sums %s' % (sys.argv[2], len(pairs), ' '.join('%04X' % v for v in sums)))
    else:
        print(__doc__)
