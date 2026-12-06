#!/usr/bin/env python3
"""Generate util/noeldata.inc for NOEL.COM (util/noel.asm), the colour Christmas
demo for the 640x400 graphics screen (core v0.6+).

usage: mknoel.py rtl/font8x16.hex util/noeldata.inc [preview.png]

The scene is drawn by the GDC as horizontal runs (colour, length) for each row,
plus "overlay" spans drawn in set mode with a 16-bit line pattern (ordered
dither: each overlay ORs colour bits into the pixels its pattern selects).

Palette plan: the sky colours 0, 1, 3, 7 XOR 8 give the whites 8, 9, 11, 15, so
snowflakes, smoke and settled snow are drawn with XOR colour 8 (or 9) and erased
exactly by drawing them again.  Lights and title letters use 12-14, whose palette
entries cycle.  Music: public-domain carols - Hark! The Herald Angels Sing, Good
King Wenceslas, Joy to the World and Silent Night.
"""
import math, random, sys

W, H = 640, 400
S0, S1, S2, S3 = 0, 1, 3, 7            # sky bands (top to horizon)
WH, SH, W11, MOON = 8, 9, 11, 15        # = sky XOR 8: snow white, shadow, whites
DG, GR, BR, RD, GOLD = 2, 4, 5, 6, 10
L1, L2, L3 = 12, 13, 14                 # cycling lights
PAL = {0: 0x002, 1: 0x014, 3: 0x126, 7: 0x338,
       8: 0xFFF, 9: 0xBCF, 11: 0xDEF, 15: 0xFFD,
       2: 0x041, 4: 0x283, 5: 0x842, 6: 0xD12, 10: 0xFC4,
       12: 0xF22, 13: 0xFD2, 14: 0x2E4}
LITSEQ = [0xF22, 0xFC2, 0x2E4, 0x48F, 0xE3E, 0xF82]     # light colours, chased
FLICK = [0xFC4, 0xFB3, 0xFD5, 0xEB3, 0xFC5, 0xFA3, 0xFC4, 0xEC4]
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

TY, TH = 4, 52                          # title band rows
SPY = 68                                # sleigh top row
DARK = 366                              # dark bar for the text rows 23-24
FLAKE_TOP = 32                          # flakes start at big-pixel row 32 (y 64)

random.seed(2026)


def skybase(y):
    return S0 if y < 192 else S1 if y < 248 else S2 if y < 280 else S3


def skyov(y):
    if 160 <= y < 192:
        return (1, (y - 160) * 17 // 32)
    if 224 <= y < 248:
        return (2, (y - 224) * 17 // 24)
    if 264 <= y < 280:
        return (4, (y - 264) * 17 // 16)
    return None


img = [[skybase(y) for x in range(W)] for y in range(H)]
obj = [[False] * W for _ in range(H)]
solid = [[False] * W for _ in range(H)]
flt = [[False] * W for _ in range(H)]
ovm = [[None] * W for _ in range(H)]


def put(x, y, c, s=False, f=False, ov=None):
    if 0 <= x < W and 0 <= y < H:
        img[y][x] = c
        obj[y][x] = True
        solid[y][x] = s
        flt[y][x] = f
        ovm[y][x] = ov


def disc(cx, cy, r, c, s=False, f=False, sy=1.0):
    for y in range(int(cy - r * sy) - 1, int(cy + r * sy) + 2):
        for x in range(int(cx - r) - 1, int(cx + r) + 2):
            if ((x - cx) / r) ** 2 + ((y - cy) / (r * sy)) ** 2 <= 1.0:
                put(x, y, c, s, f)


def rect(x0, y0, x1, y1, c, s=True):
    for y in range(y0, y1):
        for x in range(x0, x1):
            put(x, y, c, s)


# ---------------------------------------------------------------- hills
for x in range(W):
    r1 = int(262 + 9 * math.sin(x / 61.0) + 5 * math.sin(x / 19.0 + 1.3))
    for y in range(r1, 300):
        put(x, y, S1)
    r2 = int(292 + 8 * math.sin(x / 45.0 + 0.5) + 4 * math.sin(x / 13.0))
    for y in range(r2, 330):
        put(x, y, S0)
for px in (18, 47, 268, 300, 383, 610, 628):    # pines on the near ridge
    base = int(292 + 8 * math.sin(px / 45.0 + 0.5) + 4 * math.sin(px / 13.0)) + 2
    ht = 14 + (px * 7) % 11
    for y in range(base - ht, base):
        hw = (y - (base - ht)) * 5 // ht + ((y - base) % 4 == 0)
        for x in range(px - hw, px + hw + 1):
            put(x, y, S0)

# ---------------------------------------------------------------- snowy ground
def gy(x):
    return int(322 + 9 * math.sin(x / 83.0 + 0.7) + 4 * math.sin(x / 29.0 + 2.1))


for x in range(W):
    for y in range(gy(x), DARK):
        lv = max(0, min(12, int((y - 330) * 0.42)))
        put(x, y, WH, s=True, ov=(1, lv) if lv else None)
for (cx, cy, rx, ry) in ((96, 347, 78, 8), (300, 336, 30, 5), (404, 352, 40, 6)):
    for y in range(cy - ry, cy + ry + 1):
        for x in range(cx - rx, cx + rx + 1):
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1 and y >= gy(x):
                put(x, y, SH, s=True)

# ---------------------------------------------------------------- tree
CX = 150
tiers = ((240, 338, 116), (192, 292, 92), (148, 238, 68), (116, 182, 44))
inside = set()
for (top, bot, hw) in tiers:
    tier = set()
    for y in range(top, bot + 1):
        t = (y - top) / (bot - top)
        w = hw * t ** 0.9 + 5 * ((y - top) % 9) / 9.0
        for x in range(int(CX - w), int(CX + w) + 1):
            if y <= bot - 5 * abs(math.sin((x - CX) / 9.0)):
                tier.add((x, y))
    for (x, y) in tier:
        w = hw * ((y - top) / (bot - top)) ** 0.9
        lit = (x - CX) > -0.1 * w + 0.18 * w * math.sin(y / 9.0)
        cap = any((x, y - k) not in tier for k in (1, 2, 3))
        put(x, y, WH if cap else (GR if lit else DG), s=True)
        inside.add((x, y))
    # a gold garland across the tier
    for x in range(CX - hw, CX + hw, 5):
        yg = int(top + 0.62 * (bot - top) + 0.16 * (bot - top) * (x - CX) / hw
                 + 4 * math.sin((x - CX) / 14.0))
        if all((x + dx, yg + dy) in tier and img[yg + dy][x + dx] in (GR, DG)
               for dx in (0, 1) for dy in (0, 1)):
            for dx in (0, 1):
                for dy in (0, 1):
                    put(x + dx, yg + dy, GOLD, s=True)
for y in range(330, 352):
    for x in range(CX - 9, CX + 10):
        if img[y][x] not in (GR, DG):
            put(x, y, BR, s=True)
lights = []
cand = [(x, y) for (x, y) in inside if 126 <= y <= 330]
random.shuffle(cand)
for (x, y) in cand:
    if len(lights) >= 36:
        break
    if all(img[y + dy][x + dx] in (GR, DG) for dx in range(-3, 4) for dy in range(-3, 4)) \
            and all((x - a) ** 2 + (y - b) ** 2 > 17 ** 2 for a, b, _ in lights):
        lights.append((x, y, (L1, L2, L3)[len(lights) % 3]))
for (x, y, c) in lights:
    disc(x, y, 3.2, c, s=True)
    put(x - 1, y - 1, WH, s=True)
pts = []
for k in range(10):                     # star on top
    a = -math.pi / 2 + k * math.pi / 5
    r = 13 if k % 2 == 0 else 5.5
    pts.append((CX + r * math.cos(a), 106 + r * math.sin(a)))


def inpoly(x, y, poly):
    c = False
    for i in range(len(poly)):
        (x1, y1), (x2, y2) = poly[i], poly[i - 1]
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            c = not c
    return c


for y in range(90, 122):
    for x in range(CX - 15, CX + 16):
        if inpoly(x + 0.5, y + 0.5, pts):
            put(x, y, GOLD, s=True)
for (x, y) in ((CX, 105), (CX - 1, 106), (CX, 106), (CX + 1, 106), (CX, 107)):
    put(x, y, WH, s=True)

# presents under the tree: x, width, height, colour, ribbon
for (px, pw, ph, c, rb) in ((86, 34, 22, RD, GOLD), (124, 26, 30, GR, RD),
                            (176, 40, 20, GOLD, RD), (220, 24, 16, RD, WH)):
    bot = 348
    for y in range(bot - ph, bot):
        for x in range(px, px + pw):
            mid = px + pw // 2
            rib = abs(x - mid) <= 2 or abs(y - (bot - ph // 2)) <= 1
            put(x, y, rb if rib else c, s=True)
    mid = px + pw // 2
    for k in range(6):                  # bow
        for x in (mid - 1 - k, mid + 1 + k):
            for y in range(bot - ph - 1 - (k + 1) // 2 - (5 - k) // 2, bot - ph):
                put(x, y, rb, s=True)

# ---------------------------------------------------------------- snowman
SX = 330
for (cy, r) in ((321, 22), (288, 16), (262, 11)):
    for y in range(cy - r - 1, cy + r + 2):
        for x in range(SX - r - 1, SX + r + 2):
            d = ((x - SX) / r) ** 2 + ((y - cy) / r) ** 2
            if d <= 1:
                shade = (x - SX) / r < -0.35 + 0.25 * ((y - cy) / r)
                put(x, y, SH if shade else WH, s=True)
for (x, y) in ((326, 258), (334, 258), (330, 280), (330, 290), (330, 300), (330, 312)):
    for dx in (0, 1):
        for dy in (0, 1):
            put(x + dx, y + dy, S0, s=True)
for x in range(330, 344):                   # carrot
    for y in range(262, 266 - (x - 330) // 4):
        put(x, y, GOLD, s=True)
for x in range(316, 345):                   # scarf
    for y in range(271, 276):
        put(x, y, RD, s=True)
for y in range(276, 290):
    for x in range(336, 342):
        put(x + (y - 276) // 5, y, RD, s=True)
rect(316, 249, 345, 252, S0)                # top hat
rect(321, 230, 340, 249, S0)
rect(321, 244, 340, 247, RD)
for t in range(24):                         # arms with twigs
    put(314 - t, 288 - t * 2 // 3, BR, s=True)
    put(346 + t, 288 - t * 2 // 3, BR, s=True)
for t in range(6):
    put(296 - t, 276 - t, BR, s=True)
    put(364 + t, 276 - t, BR, s=True)

# ---------------------------------------------------------------- house
HX0, HX1 = 420, 588
rect(548, 196, 567, 240, RD)                # chimney (the roof covers its foot)
for y in range(200, 240, 6):
    rect(548, y, 567, y + 1, BR)
rect(546, 192, 569, 198, WH)
for y in range(262, 348):
    for x in range(HX0, HX1):
        put(x, y, S0 if (y - 262) % 9 == 8 else BR, s=True)
for y in range(192, 266):                   # snow-covered roof
    half = (y - 192) * 96 // 72
    for x in range(504 - half, 504 + half + 1):
        if 408 <= x <= 600:
            put(x, y, SH if y >= 261 else WH, s=True)
for x in range(410, 600, 9):                # icicles
    for k in range(5):
        put(x + k // 3, 266 + k, W11, s=True)
for i, x in enumerate(range(414, 598, 14)):  # eave lights
    disc(x, 269, 2.2, (L1, L2, L3)[i % 3], s=True)
for wx in (440, 538):                       # lit windows
    rect(wx - 2, 282, wx + 32, 314, WH)
    rect(wx, 284, wx + 30, 312, GOLD)
    rect(wx + 14, 284, wx + 16, 312, S0)
    rect(wx, 297, wx + 30, 299, S0)
    rect(wx - 3, 312, wx + 33, 316, WH)
rect(488, 284, 520, 348, S0)                # door
rect(490, 286, 518, 348, RD)
for y in range(290, 315):
    for x in range(494, 515):
        d = (x - 504) ** 2 + (y - 302) ** 2
        if 25 <= d <= 81:
            put(x, y, RD if (x * 7 + y * 3) % 11 == 0 else GR, s=True)
for (x, y) in ((502, 293), (506, 293), (503, 294), (505, 294), (504, 295)):
    put(x, y, RD, s=True)
rect(512, 318, 515, 321, GOLD)

# ---------------------------------------------------------------- moon
MX, MY = 560, 88
disc(MX, MY, 33, S1, f=True)
disc(MX, MY, 24, MOON, f=True)
for (x, y, r) in ((552, 80, 5), (568, 94, 4), (556, 100, 3), (570, 76, 2.5)):
    disc(x, y, r, W11, f=True)

# ---------------------------------------------------------------- dark bar
for y in range(DARK, H):
    for x in range(W):
        put(x, y, S0)

# ---------------------------------------------------------------- sky dither
for y in range(H):
    o = skyov(y)
    if o:
        for x in range(W):
            if not obj[y][x]:
                ovm[y][x] = o


def fin(x, y):
    c = img[y][x]
    o = ovm[y][x]
    if o and o[1] > BAYER[y & 3][x & 3]:
        c |= o[0]
    return c


# ---------------------------------------------------------------- heights
topy = []
for x in range(W):
    t = next((y for y in range(H) if solid[y][x]), DARK)
    topy.append(t)
hgt0 = [min(topy[2 * b], topy[2 * b + 1]) // 2 for b in range(320)]
LANEB = (SPY + 26) // 2 + 2
hmin = [max(h - 10, LANEB + 2) for h in hgt0]

# ---------------------------------------------------------------- stars
stars = []
tries = 0
while len(stars) < 64 and tries < 20000:
    tries += 1
    x, y = random.randrange(4, 636), random.randrange(102, 256)
    if any(obj[y + dy][x + dx] for dx in range(-3, 4) for dy in range(-3, 4)):
        continue
    if (x - MX) ** 2 + (y - MY) ** 2 < 52 ** 2 or (520 <= x <= 620 and y > 100):
        continue
    if min(topy[max(0, x - 6):x + 7]) - y < 26:
        continue
    if any(abs(x - a) < 14 and abs(y - b) < 14 for a, b, _, _ in stars):
        continue
    off = fin(x, y)
    on = MOON if random.random() < 0.6 else W11
    stars.append((x, y, on, off))
for (x, y, on, off) in stars:
    put(x, y, on, f=True)
    ovm[y][x] = None
big = 0
while big < 10:
    x, y = random.randrange(10, 630), random.randrange(104, 250)
    if any(obj[y + dy][x + dx] for dx in range(-5, 6) for dy in range(-5, 6)):
        continue
    if (x - MX) ** 2 + (y - MY) ** 2 < 56 ** 2 or (520 <= x <= 620 and y > 100):
        continue
    if min(topy[max(0, x - 8):x + 9]) - y < 30:
        continue
    for k in (-2, -1, 1, 2):
        put(x + k, y, W11, f=True)
        put(x, y + k, W11, f=True)
    put(x, y, MOON, f=True)
    for k in (-2, -1, 0, 1, 2):
        ovm[y][x + k] = ovm[y + k][x] = None
    big += 1

# ---------------------------------------------------------------- flake mask
fmask = [0] * 500
for cy in range(50):
    for cx in range(80):
        m = cy < FLAKE_TOP // 4
        if not m:
            m = any(flt[y][x] for y in range(cy * 8, cy * 8 + 8) for x in range(cx * 8, cx * 8 + 8))
        if m:
            n = cy * 80 + cx
            fmask[n >> 3] |= 1 << (n & 7)

# ---------------------------------------------------------------- runs + overlays
def runs_of(row):
    out = []
    x = 0
    while x < W:
        c = row[x]
        n = 1
        while x + n < W and row[x + n] == c:
            n += 1
        out.append((c, n))
        x += n
    return out


scn_rows = [runs_of(img[y]) for y in range(H)]
ovl = []
for y in range(H):
    x = 0
    while x < W:
        o = ovm[y][x]
        if not o or o[1] == 0:
            x += 1
            continue
        n = 1
        while x + n < W and ovm[y][x + n] == o:
            n += 1
        pat = sum(1 << i for i in range(16) if o[1] > BAYER[y & 3][(x + i) & 3])
        ovl.append((y, x, n, o[0], pat))
        x += n

# ---------------------------------------------------------------- title messages
rom = [int(l, 16) for l in open(sys.argv[1]).read().split()]
MSGS = ["MERRY CHRISTMAS", "HAPPY NEW YEAR 2027", "SEASON'S GREETINGS",
        "FROM CHAMELEON CP/M", "PEACE ON EARTH"]


def render_msg(m):
    rows = [[S0] * W for _ in range(TH)]
    x0 = (W - len(m) * 24) // 2
    ci = 0
    for i, ch in enumerate(m):
        if ch == ' ':
            continue
        col = (L1, L2, L3)[ci % 3]
        ci += 1
        g = rom[ord(ch) * 16:ord(ch) * 16 + 16]
        on = lambda r, c: 0 <= r < 16 and 0 <= c < 8 and (g[r] >> (7 - c)) & 1
        for r in range(16):
            for c in range(8):
                if not on(r, c):
                    continue
                cap = not on(r - 1, c)
                for dy in range(3):
                    for dx in range(3):
                        y = 2 + r * 3 + dy - 2 * 0
                        y = r * 3 + dy + 1
                        if y < TH:
                            rows[y][x0 + i * 24 + c * 3 + dx] = WH if (cap and dy < 2) else col
    return rows


msg_rows = [render_msg(m) for m in MSGS]
for y in range(TH):                     # message 0 is part of the preview scene
    for x in range(W):
        img[TY + y][x] = msg_rows[0][y][x] if y < TH else img[TY + y][x]

# ---------------------------------------------------------------- sleigh sprite
CMAP = {'.': None, 'b': BR, 'y': GOLD, 'r': RD, 'w': WH, 'g': GR, 'k': S0}
deer_top = [
    "..y..y........................",
    ".y.yy.y.......................",
    "..yyyy........................",
    "...bb.........................",
    "..bbbb........................",
    "rbbbbbbb......................",
    "..bkbbb.......................",
    "....bbbb......................",
    ".....bbbbbbbbbbbbbbbbbbbbb....",
    ".....bbbbbbbbbbbbbbbbbbbbbbb..",
    "......bbbbbbbbbbbbbbbbbbbbbbbw",
    "......bbbbbbbbbbbbbbbbbbbbbb..",
    ".......bbbbbbbbbbbbbbbbbbbb...",
]
legs_a = [
    ".....bb.bb............bb.bb...",
    "....bb...bb............bb.bb..",
    "...bb.....bb............b...bb",
    "..bb.......b..................",
]
legs_b = [
    ".......bbb.bbb........bbb.bbb.",
    "........b...b..........b...b..",
    ".......b...b..........b...b...",
    "..............................",
]
sleigh = [
    "..........................rr..........................",
    "........................rrrrw.........................",
    ".......................rrrrrr.........................",
    "......................wwwwwwww........................",
    ".......................yyyyyy.....ggg.rrr.............",
    "......................wwwwwwww...gggrrrrr.............",
    ".....................rwwwwwwwwr.bbbbbbbbbbb...........",
    "....................rrrwwwwwwrrrbbbbbbbbbbbb..........",
    "....r..............rrrrrwwwwrrrrbbbbbbbbbbbbb.........",
    "....rr.............rrrrrrrrrrrrrbbbbbbbbbbbbb.........",
    "....rrr.......rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr......",
    ".....rrrr.....ryyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyr......",
    "......rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr......",
    ".......rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr.......",
    "........rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr........",
    "..........yy..........................yy..............",
    "..........yy..........................yy..............",
    "..yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy..",
    "yy....................................................",
]
SPW, SPH = 128, 23


def make_sprite(legs):
    spr = [[None] * SPW for _ in range(SPH)]

    def blit(art, ox, oy):
        for r, line in enumerate(art):
            for c, ch in enumerate(line):
                if CMAP[ch] is not None:
                    spr[oy + r][ox + c] = CMAP[ch]
    for ox in (0, 36):
        blit(deer_top + legs, ox, 6)
    blit(sleigh, 74, 0)
    for x in list(range(27, 37)) + list(range(63, 80)):   # harness
        spr[15][x] = GOLD
    return spr


sprA, sprB = make_sprite(legs_a), make_sprite(legs_b)
SDX = 3                                 # pixels per step (one step = two frames)


def diff(old, new):
    rows = []
    nseg = 0
    for r in range(SPH):
        segs = []
        x = 0
        while x < SPW + SDX:
            nc = new[r][x] if x < SPW else None
            oc = old[r][x - SDX] if 0 <= x - SDX < SPW else None
            if nc == oc:
                x += 1
                continue
            act = 0xFF if nc is None else nc
            n = 1
            while x + n < SPW + SDX:
                nc2 = new[r][x + n] if x + n < SPW else None
                oc2 = old[r][x + n - SDX] if 0 <= x + n - SDX < SPW else None
                if nc2 == oc2 or (0xFF if nc2 is None else nc2) != act:
                    break
                n += 1
            segs.append((x, n, act))
            x += n
        if segs:
            rows.append((r, segs))
            nseg += len(segs)
    return rows, nseg


trans = {}
for a, sa in (('A', sprA), ('B', sprB)):
    for b, sb in (('A', sprA), ('B', sprB)):
        trans[a + b] = diff(sa, sb)

# ---------------------------------------------------------------- music
NOTE = {'C': 0, 'C#': 1, 'D': 2, 'D#': 3, 'E': 4, 'F': 5, 'F#': 6, 'G': 7, 'G#': 8,
        'A': 9, 'A#': 10, 'Bb': 10, 'B': 11}


def period(name):
    n, o = name[:-1], int(name[-1])
    midi = 12 * (o + 1) + NOTE[n]
    f = 440.0 * 2 ** ((midi - 69) / 12.0)
    p = round(3579545 / (32 * f))
    assert 1 <= p <= 1023, name
    return p


CH = {'C': ('C', 'E', 'G'), 'G': ('G', 'B', 'D'), 'D': ('D', 'F#', 'A'), 'A': ('A', 'C#', 'E'),
      'F': ('F', 'A', 'C'), 'E': ('E', 'G#', 'B'), 'Am': ('A', 'C', 'E'), 'Em': ('E', 'G', 'B'), 'Bm': ('B', 'D', 'F#')}


def bassn(n):
    return n + ('2' if NOTE[n] >= NOTE['A'] else '3')


def harmn(n):
    return n + ('3' if NOTE[n] >= NOTE['A'] else '4')


def parse(s):
    out = []
    for tok in s.split():
        n, b = tok.split(':')
        out.append((None if n == 'r' else n, float(b)))
    return out


def build(q, bar, mel, chords, hpat, bpat, bells=None):
    tick = lambda t: int(round(t * q))
    T = sum(b for _, b in mel)
    cb = []
    for c, b in chords:
        cb += [c] * int(b)
    assert len(cb) == T, (len(cb), T)
    m, t = [], 0.0
    for i, (n, b) in enumerate(mel):
        a, e = tick(t), tick(t + b)
        t += b
        nxt = mel[i + 1][0] if i + 1 < len(mel) else None
        gap = 6 if n == nxt else 2      # a clear break before the same note again
        m += [(0, e - a)] if n is None else [(period(n), e - a - gap), (0, gap)]
    bas, har, noi = [], [], []
    ev = []
    for b in range(int(T)):
        pos = b % bar
        if pos in bpat or b == 0 or cb[b] != cb[b - 1]:
            sym = 'R' if (pos == 0 or b == 0 or cb[b] != cb[b - 1]) else bpat[pos]
            ev.append((b, sym))
    for i, (b, sym) in enumerate(ev):
        e = ev[i + 1][0] if i + 1 < len(ev) else T
        root, third, fifth = CH[cb[b]]
        n = {'R': root, '3': third, '5': fifth}[sym]
        bas.append((period(bassn(n)), tick(e) - tick(b)))
    for b in range(int(T)):
        root, third, fifth = CH[cb[b]]
        sym = hpat[b % bar]
        d = tick(b + 1) - tick(b)
        if sym is None:
            har.append((0, d))
        else:
            n = {'3': third, '5': fifth, '8': root}[sym]
            har.append((period(harmn(n)), d))
        if bells and bells[b % bar]:
            h = d // 2
            noi += [(4, h), (0, d - h)]
        else:
            noi.append((0, d))
    out = []
    for lst in (m, bas, har, noi):
        lst = lst + [(0, 2 * q)]
        merged = []
        for p, t in lst:
            while t > 255:
                merged.append((p, 255))
                t -= 255
            if t > 0:
                merged.append((p, t))
        out.append(merged)
    tot = [sum(t for _, t in l) for l in out]
    assert len(set(tot)) == 1, tot
    return out


def chords(s, unit=1):
    return [(c, unit) for c in s.split()]


# Hark! The Herald Angels Sing (Mendelssohn / Cummings), G major, 4/4; melody
# and harmony from the hymn score (F major there, one tone up here)
p1 = "D4:1 G4:1 G4:1.5 F#4:.5 G4:1 B4:1 B4:1 A4:1 "
p5 = "D5:1 D5:1 D5:1 G4:1 C5:1 B4:1 B4:1 A4:1 "
p8 = "A4:1 B4:.5 C5:.5 D5:1.5 G4:.5 G4:1 A4:1 "
hark_m = parse(p1 + "D5:1 D5:1 D5:1.5 C5:.5 B4:1 A4:1 B4:2 " + p1 +
               "D5:1 A4:1 A4:1.5 F#4:.5 F#4:1 E4:1 D4:2 " + p5 + p5 +
               "E5:1 E5:1 E5:1 D5:1 C5:1 B4:1 C5:2 " + p8 + "B4:2 "
               "E5:1.5 E5:.5 E5:1 D5:1 C5:1 B4:1 C5:2 " + p8 + "G4:4 r:2")
c5 = "D D D G D G D D "
c7 = "C C C C Am E Am Am D D G G G D G G "
hark_c = chords("G G G D G G D D G Bm C Am G D G G G G G D Em G A A Bm A D D G A D D " +
                c5 + c5 + c7 + c7 + "G G G G")

# Good King Wenceslas (Piae Cantiones), G major, 4/4
g1 = "G4:1 G4:1 G4:1 A4:1 G4:1 G4:1 D4:2 "
g2 = "E4:1 D4:1 E4:1 F#4:1 G4:2 G4:2 "
king_m = parse(g1 + g2 + g1 + g2 + "D5:1 C5:1 B4:1 A4:1 B4:1 A4:1 G4:2 " + g2 +
               "D4:1 D4:1 E4:1 F#4:1 G4:1 G4:1 A4:2 "
               "D5:1 C5:1 B4:1 A4:1 G4:2 C5:2 G4:4")
k1 = "G G G D G G D D "
k2 = "C G C D G G G G "
king_c = chords(k1 + k2 + k1 + k2 + "G Am G D G D G G " + k2 +
                "G G C D G Em D D G Am G D G G C C G G G G")

# Joy to the World (Antioch), D major, 2/4
joy_m = parse("D5:1 C#5:.75 B4:.25 A4:1.5 G4:.5 F#4:1 E4:1 D4:1.5 A4:.5 "
              "B4:1.5 B4:.5 C#5:1.5 C#5:.5 D5:1.5 D5:.5 "
              "D5:.5 C#5:.5 B4:.5 A4:.5 A4:.75 G4:.25 F#4:.5 D5:.5 "
              "D5:.5 C#5:.5 B4:.5 A4:.5 A4:.75 G4:.25 F#4:.5 F#4:.5 "
              "F#4:.5 F#4:.5 F#4:.5 F#4:.25 G4:.25 A4:1.5 G4:.25 F#4:.25 "
              "E4:.5 E4:.5 E4:.5 E4:.25 F#4:.25 G4:1.5 F#4:.25 E4:.25 "
              "D4:.5 D5:1 B4:.5 A4:.75 G4:.25 F#4:.5 G4:.5 F#4:1 E4:1 D4:2 r:2")
joy_c = chords("D A D A D A D D G G A A D D D G D D D G D D D D D D A A A A "
               "D G D A D A D D D D")

# Silent Night (Gruber), C major, 6/8 counted in eighths
sn5 = "A4:4 A4:2 C5:3 B4:1 A4:2 G4:3 A4:1 G4:2 E4:6 "
silent_m = parse("G4:3 A4:1 G4:2 E4:6 G4:3 A4:1 G4:2 E4:6 D5:4 D5:2 B4:6 C5:4 C5:2 G4:6 " +
                 sn5 + sn5 + "D5:4 D5:2 F5:3 D5:1 B4:2 C5:6 E5:6 "
                 "C5:3 G4:1 E4:2 G4:3 F4:1 D4:2 C4:12")
silent_c = chords("C C C C C C C C G G G G C C C C F F F F C C C C F F F F C C C C "
                  "G G G G C C C C C C G G C C C C", 3)

SONGS = [
    ("Hark! The Herald Angels Sing", build(34, 4, hark_m, hark_c, [None, '3', None, '5'], {0: 'R', 2: '5'})),
    ("Good King Wenceslas", build(30, 4, king_m, king_c, [None, '3', '5', '3'], {0: 'R', 2: '5'},
                                  bells=[1, 1, 1, 1])),
    ("Joy to the World", build(36, 2, joy_m, joy_c, ['5', '3'], {0: 'R'})),
    ("Silent Night", build(22, 6, silent_m, silent_c, [None, '3', '5', None, '3', '5'], {0: 'R', 3: '5'})),
]

STEXT = ("      *** MERRY CHRISTMAS FROM THE CHAMELEON CP/M PLUS MACHINE ***      "
         "640 x 400 pixels in 16 colours from 4096, drawn by the uPD7220-compatible "
         "graphics controller ... falling and settling snow, a sleigh across the moon, "
         "chasing tree lights and a crackling fire in the windows ...      "
         "The SN76489 plays Hark! The Herald Angels Sing, Good King Wenceslas, "
         "Joy to the World and Silent Night ...      "
         "Happy New Year 2027 to everyone still running CP/M!      "
         "Press any key to return to CP/M ...      ")

# ---------------------------------------------------------------- output
o = []


def db(label, data):
    if label:
        o.append(f"{label}:")
    for i in range(0, len(data), 16):
        o.append("\tdefb\t" + ",".join(str(v) for v in data[i:i + 16]))


def palbytes(v):
    return [(v >> 8) & 15, v & 0xFF]


assert len(stars) == 64 and SPH <= 2 * 12 + 1
for name, val in (("NSTAR", len(stars)), ("NMSG", len(MSGS)), ("TY", TY), ("TH", TH),
                  ("SPY", SPY), ("SPW", SPW), ("SPH", SPH), ("SDX", SDX),
                  ("LANE0", SPY // 2), ("LANE1", (SPY + SPH - 1) // 2 + 1), ("FTOP", FLAKE_TOP)):
    o.append(f"{name}:\tequ\t{val}")
o.append("y40:")
for y in range(0, H, 16):
    o.append("\tdefw\t" + ",".join(str(40 * v) for v in range(y, y + 16)))
pal16 = []
for i in range(16):
    pal16 += palbytes(PAL[i])
db("pal16", pal16)
db("fadetab", [round(c * k / 15) for k in range(16) for c in range(16)])
db("litseq", [b for v in LITSEQ for b in palbytes(v)])
db("flick", [b for v in FLICK for b in palbytes(v)])


def runbytes(runs):
    out = []
    for c, n in runs:
        out += [(c << 4) | (n >> 8), n & 0xFF]
    return out


o.append("scnrow:")
for y in range(H):
    o.append(f"\tdefw\tsr{y}")
nrun = 0
for y in range(H):
    db(f"sr{y}", runbytes(scn_rows[y]))
    nrun += len(scn_rows[y])
o.append("ovl:")
for (y, x, n, bits, pat) in ovl:
    o.append(f"\tdefw\t{y},{x},{n}\n\tdefb\t{bits},{pat & 255},{pat >> 8}")
o.append("\tdefw\t0FFFFh")
db("hgt0", hgt0)
db("hmin", hmin)
db("fmask", fmask)
o.append("stars:")
for (x, y, on, off) in stars:
    o.append(f"\tdefw\t{x},{y}\n\tdefb\t{on},{off}")
o.append("msgtab:")
o.append("\tdefw\t" + ",".join(f"msg{i}" for i in range(len(MSGS))))
mrun = 0
for i, rows in enumerate(msg_rows):
    o.append(f"msg{i}:")
    for r in rows:
        rr = runs_of(r)
        mrun += len(rr)
        db(None, runbytes(rr))
o.append("sprtab:")
o.append("\tdefw\t" + ",".join(f"tr{k}" for k in ("AA", "AB", "BA", "BB")))
for k in ("AA", "AB", "BA", "BB"):
    rows, _ = trans[k]
    o.append(f"tr{k}:")
    for (r, segs) in rows:
        db(None, [r, len(segs)] + [v for s in segs for v in s])
    o.append("\tdefb\t0FFh")
o.append("songs:")
for i in range(len(SONGS)):
    o.append("\tdefw\t" + ",".join(f"s{i}c{k}" for k in range(4)) + f",snm{i}")
o.append("\tdefw\t0")
for i, (name, s) in enumerate(SONGS):
    o.append(f"snm{i}:\tdefb\t\"{name}\",0")
    for k, ev in enumerate(s):
        o.append(f"s{i}c{k}:")
        for j in range(0, len(ev), 8):
            o.append("\tdefb\t" + ",".join(f"{p & 255},{p >> 8},{t}" for p, t in ev[j:j + 8]))
        o.append("\tdefb\t255,255,0")
o.append("stext:\tdefb\t\"%s\",0" % STEXT.replace('"', "'"))
open(sys.argv[2], "w").write("; generated by tools/mknoel.py - do not edit\n" + "\n".join(o) + "\n")
print("scene runs", nrun, "overlays", len(ovl), "message runs", mrun, "stars", len(stars),
      "lights", len(lights))
print("sprite segments per step", {k: v[1] for k, v in trans.items()})
print("songs (ticks)", [(n, sum(t for _, t in s[0])) for n, s in SONGS])

if len(sys.argv) > 3:
    from PIL import Image
    im = Image.new("RGB", (W, H))
    px = im.load()
    for y in range(H):
        for x in range(W):
            v = PAL[fin(x, y)]
            px[x, y] = (((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17)
    for r in range(SPH):
        for c in range(SPW):
            if sprA[r][c] is not None:
                v = PAL[sprA[r][c]]
                px[440 + c, SPY + r] = (((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17)
    im.save(sys.argv[3])
