#!/usr/bin/env python3
"""Generate util/xmasdata.inc for XMAS.COM: the night scene (block-graphics
cell values + attributes), tree lights, twinkling stars, sleigh sprite,
5x7 font, title messages, scroll text and the music (public-domain carols:
Jingle Bells, We Wish You a Merry Christmas, Deck the Halls).
usage: mkxmas.py out.inc [preview.png]"""
import math, random, sys

W, H = 160, 96                     # scene pixels (cell rows 0-23); row 24 = scroller
px = [[0] * W for _ in range(H)]
ca = [[0] * 80 for _ in range(25)]  # cell attributes: 08h dim, 80h snow sticks here
DIM, STICK = 0x08, 0x80

def put(x, y, attr=None, on=1):
    if 0 <= x < W and 0 <= y < H:
        px[y][x] = on
        if attr is not None:
            ca[y // 4][x // 2] = (ca[y // 4][x // 2] & STICK) | attr

# ---- distant ridge (dim line)
for x in range(W):
    y = int(66 + 5 * math.sin(x / 11.0) + 3 * math.sin(x / 4.3 + 2))
    put(x, y, DIM)

# ---- snowy ground
surf = [int(86 + 2.5 * math.sin(x / 13.0) + 1.5 * math.sin(x / 5.1 + 1)) for x in range(W)]
for x in range(W):
    for y in range(surf[x], H):
        put(x, y, 0)
for x in range(W):
    r = surf[x] // 4
    for rr in (r - 1, r, r + 1):
        if 0 <= rr < 24:
            ca[rr][x // 2] |= STICK

# ---- house (dim walls and roof, lit windows, dark door)
for y in range(64, 90):
    for x in range(100, 140):
        if y < surf[x] + 1:
            put(x, y, DIM)
for y in range(46, 64):
    half = (y - 46) * 24 // 17
    for x in range(120 - half, 120 + half + 1):
        put(x, y, DIM)
for y in range(48, 60):                 # chimney
    for x in range(129, 133):
        put(x, y, DIM)
for x in range(96, 145):                 # roof edge collects snow
    for y in range(44, 64):
        if px[y][x]:
            ca[y // 4][x // 2] |= STICK
            if y // 4 > 0:
                ca[y // 4 - 1][x // 2] |= STICK
            break
for wx in (104, 128):                    # two lit windows, 6 x 8 with a cross
    for y in range(68, 76):
        for x in range(wx, wx + 6):
            put(x, y, 0, 0 if (y == 71 or x == wx + 2) else 1)
for y in range(72, 90):                  # door
    for x in range(116, 122):
        if y < surf[x]:
            put(x, y, None, 0)

# ---- snowman
for (cx, cy, r) in ((72, 82, 6), (72, 72, 4.5), (72, 64, 3.5)):
    for y in range(int(cy - r - 1), int(cy + r + 2)):
        for x in range(int(cx - r - 1), int(cx + r + 2)):
            if (x - cx) ** 2 + (y - cy) ** 2 <= r * r:
                put(x, y, 0)
for (x, y) in ((71, 63), (73, 63), (72, 70), (72, 73), (72, 76)):
    put(x, y, None, 0)                   # eyes and buttons
for y in range(57, 61):                  # hat
    for x in range(70, 75):
        put(x, y, DIM)
for x in range(68, 77):
    put(x, 60, DIM)

# ---- tree
cx = 34
tiers = ((37, 52, 10), (47, 65, 15), (59, 80, 21))
for (top, bot, hw) in tiers:
    for y in range(top, bot + 1):
        w = hw * (y - top) // (bot - top)
        for x in range(cx - w, cx + w + 1):
            put(x, y, DIM)
for y in range(80, 90):
    for x in range(cx - 2, cx + 3):
        put(x, y, DIM)
star = ("..#..", ".###.", "#####", ".###.", ".#.#.")
for dy, row in enumerate(star):
    for dx, ch in enumerate(row):
        if ch == '#':
            put(cx - 2 + dx, 31 + dy, 0)
def inside_tree(x, y):
    for (top, bot, hw) in tiers:
        if top <= y <= bot and abs(x - cx) <= hw * (y - top) // (bot - top) - 1:
            return True
    return False
lights = []
cand = [(r, c) for r in range(9, 21) for c in range(5, 30)
        if all(inside_tree(2 * c + dx, 4 * r + dy) for dx in (0, 1) for dy in range(4))]
random.seed(25)
random.shuffle(cand)
for (r, c) in cand:
    if len(lights) >= 22:
        break
    if all(abs(r - r2) + abs(c - c2) > 2 for (r2, c2, _) in lights):
        lights.append((r, c, random.randrange(8)))
for (r, c, _) in lights:
    for dy in range(4):
        for dx in range(2):
            px[4 * r + dy][2 * c + dx] = 1
star_cells = sorted({((31 + dy) // 4, (cx - 2 + dx) // 2) for dy in range(5) for dx in range(5)
                     if star[dy][dx] == '#'})
for i, (r, c) in enumerate(star_cells):
    lights.append((r, c, 3 + (i & 1) * 4))

# ---- crescent moon
for y in range(2, 26):
    for x in range(132, 160):
        if (x - 146) ** 2 + (y - 13) ** 2 <= 49 and (x - 149.5) ** 2 + (y - 10.5) ** 2 > 36:
            put(x, y, 0)

# ---- stars (not in the title band y 3-12, nor near the moon)
random.seed(7)
stars = []
while len(stars) < 48:
    x, y = random.randrange(W), random.randrange(0, 46)
    if 2 <= y <= 12 or (x > 128 and y < 28) or px[y][x]:
        continue
    if any(abs(x - a) < 3 and abs(y - b) < 3 for a, b in stars):
        continue
    if y > 28 and (x < 60 or x > 92):
        continue                        # keep the tree / house sky clear
    stars.append((x, y))
    put(x, y, 0)

# ---- cell values (Kaypro '84 block graphics: row n left = bit 2n+1, right = bit 2n)
bg = [0] * 2000
for r in range(24):
    for c in range(80):
        v = 0
        for n in range(4):
            if px[4 * r + n][2 * c]:
                v |= 1 << (2 * n + 1)
            if px[4 * r + n][2 * c + 1]:
                v |= 1 << (2 * n)
        bg[r * 80 + c] = v
cattr = [ca[r][c] for r in range(25) for c in range(80)]

# ---- sleigh sprite (facing left), two leg frames
deer_a = ["#.#.........", ".#..........", "###.........", ".##.........",
          "..#########.", "..##########", "..#.#...#.#.", ".#...#.#...#"]
deer_b = deer_a[:6] + ["...##...##..", "...##...##.."]
sleigh = ["...........##...", "..........####..", "...........##...", "#.........####..",
          "##.......######.", "################", ".##############.", "..#..........#..",
          "################"]
def sprite(deer):
    pts = set()
    for ox in (0, 14):
        for dy, row in enumerate(deer):
            for dx, ch in enumerate(row):
                if ch == '#':
                    pts.add((ox + dx, dy))
    for x in (12, 13, 26, 27):
        pts.add((x, 4))
    for dy, row in enumerate(sleigh):
        for dx, ch in enumerate(row):
            if ch == '#':
                pts.add((28 + dx, dy - 1))
    return sorted((x, y + 1) for x, y in pts)
spr_a, spr_b = sprite(deer_a), sprite(deer_b)
assert len(spr_a) < 256 and len(spr_b) < 256

# ---- 5x7 font
F = {
 'A': ".###. #...# #...# ##### #...# #...# #...#", 'B': "####. #...# #...# ####. #...# #...# ####.",
 'C': ".###. #...# #.... #.... #.... #...# .###.", 'D': "####. #...# #...# #...# #...# #...# ####.",
 'E': "##### #.... #.... ####. #.... #.... #####", 'F': "##### #.... #.... ####. #.... #.... #....",
 'G': ".###. #...# #.... #.### #...# #...# .####", 'H': "#...# #...# #...# ##### #...# #...# #...#",
 'I': ".###. ..#.. ..#.. ..#.. ..#.. ..#.. .###.", 'J': "..### ...#. ...#. ...#. ...#. #..#. .##..",
 'K': "#...# #..#. #.#.. ##... #.#.. #..#. #...#", 'L': "#.... #.... #.... #.... #.... #.... #####",
 'M': "#...# ##.## #.#.# #.#.# #...# #...# #...#", 'N': "#...# #...# ##..# #.#.# #..## #...# #...#",
 'O': ".###. #...# #...# #...# #...# #...# .###.", 'P': "####. #...# #...# ####. #.... #.... #....",
 'Q': ".###. #...# #...# #...# #.#.# #..#. .##.#", 'R': "####. #...# #...# ####. #.#.. #..#. #...#",
 'S': ".#### #.... #.... .###. ....# ....# ####.", 'T': "##### ..#.. ..#.. ..#.. ..#.. ..#.. ..#..",
 'U': "#...# #...# #...# #...# #...# #...# .###.", 'V': "#...# #...# #...# #...# #...# .#.#. ..#..",
 'W': "#...# #...# #...# #.#.# #.#.# #.#.# .#.#.", 'X': "#...# #...# .#.#. ..#.. .#.#. #...# #...#",
 'Y': "#...# #...# .#.#. ..#.. ..#.. ..#.. ..#..", 'Z': "##### ....# ...#. ..#.. .#... #.... #####",
 '0': ".###. #...# #..## #.#.# ##..# #...# .###.", '1': "..#.. .##.. ..#.. ..#.. ..#.. ..#.. .###.",
 '2': ".###. #...# ....# ...#. ..#.. .#... #####", '3': "####. ....# ....# .###. ....# ....# ####.",
 '4': "...#. ..##. .#.#. #..#. ##### ...#. ...#.", '5': "##### #.... ####. ....# ....# #...# .###.",
 '6': ".###. #.... #.... ####. #...# #...# .###.", '7': "##### ....# ...#. ..#.. .#... .#... .#...",
 '8': ".###. #...# #...# .###. #...# #...# .###.", '9': ".###. #...# #...# .#### ....# ....# .###.",
 '/': "....# ....# ...#. ..#.. .#... #.... #....", '!': "..#.. ..#.. ..#.. ..#.. ..#.. ..... ..#..",
 '-': "..... ..... ..... ##### ..... ..... .....", '.': "..... ..... ..... ..... ..... ..... ..#..",
 "'": "..#.. ..#.. ..... ..... ..... ..... ....."}
font = []
for code in range(32, 96):
    g = F.get(chr(code), '.' * 35).replace(' ', '')
    assert len(g) == 35, chr(code)
    for r in range(7):
        bits = 0
        for c in range(5):
            if g[r * 5 + c] == '#':
                bits |= 0x80 >> c
        font.append(bits)
msgs = ["MERRY CHRISTMAS", "HAPPY NEW YEAR 2027", "SEASON'S GREETINGS", "FROM CHAMELEON CP/M"]
for m in msgs:
    assert len(m) * 6 - 1 <= 120, m

stext = ("    *** MERRY CHRISTMAS FROM THE CHAMELEON CP/M PLUS MACHINE ***    "
         "Z80 at 4 MHz, Kaypro '84 block graphics at 160 x 100, and an SN76489 playing "
         "Jingle Bells, We Wish You a Merry Christmas and Deck the Halls ...    "
         "Greetings to everyone still running CP/M in 2026!    "
         "Press any key to return to CP/M ...    ")

# ---- music
NOTE = {'C': 0, 'C#': 1, 'D': 2, 'D#': 3, 'E': 4, 'F': 5, 'F#': 6, 'G': 7, 'G#': 8, 'A': 9, 'A#': 10, 'B': 11}
def period(name):
    n, o = name[:-1], int(name[-1])
    midi = 12 * (o + 1) + NOTE[n]
    f = 440.0 * 2 ** ((midi - 69) / 12.0)
    p = round(3579545 / (32 * f))
    assert 1 <= p <= 1023, name
    return p
CH = {'G': ('G', 'B', 'D'), 'C': ('C', 'E', 'G'), 'D': ('D', 'F#', 'A'), 'Am': ('A', 'C', 'E'),
      'A': ('A', 'C#', 'E'), 'Em': ('E', 'G', 'B')}
def bassn(n):
    return n + ('2' if NOTE[n] >= NOTE['A'] else '3')

def song(q, meter, measures, bells=False):
    """measures: (chord, [(note or None, beats), ...]); returns four event lists"""
    mel, bas, har, noi = [], [], [], []
    for chord, notes in measures:
        beats = sum(b for _, b in notes)
        for n, b in notes:
            t = round(b * q)
            if n is None:
                mel.append((0, t))
            else:
                mel += [(period(n), t - 2), (0, 2)]
        root, third, fifth = CH[chord]
        if beats == meter == 4:
            bas += [(period(bassn(root)), 2 * q), (period(bassn(fifth)), 2 * q)]
            har += [(0, q), (period(third + '4'), q), (0, q), (period(fifth + '4'), q)]
        elif beats == meter == 3:
            bas += [(period(bassn(root)), 3 * q)]
            har += [(0, q), (period(third + '4'), q), (period(fifth + '4'), q)]
        else:
            bas.append((0, round(beats * q)))
            har.append((0, round(beats * q)))
        t = round(beats * q)
        if bells:
            e = q // 2
            noi += [(4, e)] * (t // e) + ([(0, t % e)] if t % e else [])
        else:
            noi.append((0, t))
    rest = 2 * q
    out = []
    for lst in (mel, bas, har, noi):
        lst.append((0, rest))
        merged = []
        for p, t in lst:
            while t > 255:
                merged.append((p, 255)); t -= 255
            if t > 0:
                merged.append((p, t))
        out.append(merged)
    tot = [sum(t for _, t in l) for l in out]
    assert len(set(tot)) == 1, tot
    return out

def M(chord, s):
    notes = []
    for tok in s.split():
        n, b = tok.split(':')
        notes.append((None if n == 'r' else n, float(b)))
    return (chord, notes)

jingle = [
 M('G', "D4:1 B4:1 A4:1 G4:1"), M('G', "D4:3 D4:.5 D4:.5"), M('G', "D4:1 B4:1 A4:1 G4:1"), M('C', "E4:4"),
 M('Am', "E4:1 C5:1 B4:1 A4:1"), M('D', "F#4:4"), M('D', "D5:1 D5:1 C5:1 A4:1"), M('G', "B4:4"),
 M('G', "D4:1 B4:1 A4:1 G4:1"), M('G', "D4:3 D4:.5 D4:.5"), M('G', "D4:1 B4:1 A4:1 G4:1"), M('C', "E4:3 E4:1"),
 M('Am', "E4:1 C5:1 B4:1 A4:1"), M('D', "D5:1 D5:1 D5:1 D5:1"), M('D', "E5:1 D5:1 C5:1 A4:1"), M('G', "G4:2 D5:2"),
]
chorus1 = [M('G', "B4:1 B4:1 B4:2"), M('G', "B4:1 B4:1 B4:2"), M('G', "B4:1 D5:1 G4:1.5 A4:.5"), M('G', "B4:4"),
           M('C', "C5:1 C5:1 C5:1.5 C5:.5"), M('G', "C5:1 B4:1 B4:1 B4:.5 B4:.5")]
jingle += chorus1 + [M('A', "B4:1 A4:1 A4:1 B4:1"), M('D', "A4:2 D5:2")]
jingle += chorus1 + [M('D', "D5:1 D5:1 C5:1 A4:1"), M('G', "G4:4")]

wish_a = [M('G', "G4:1 G4:.5 A4:.5 G4:.5 F#4:.5"), M('C', "E4:1 E4:1 E4:1"),
          M('D', "A4:1 A4:.5 B4:.5 A4:.5 G4:.5"), M('D', "F#4:1 D4:1 D4:1"),
          M('Em', "B4:1 B4:.5 C5:.5 B4:.5 A4:.5"), M('C', "G4:1 E4:1 D4:.5 D4:.5"),
          M('D', "E4:1 A4:1 F#4:1")]
wish = [M('G', "D4:1")] + wish_a + [M('G', "G4:2 D4:1"),
        M('G', "G4:1 G4:1 G4:1"), M('D', "F#4:2 F#4:1"), M('Em', "G4:1 F#4:1 E4:1"), M('D', "D4:2 A4:1"),
        M('G', "B4:1 A4:1 G4:1"), M('D', "D5:1 D4:1 D4:.5 D4:.5"), M('D', "E4:1 A4:1 F#4:1"), M('G', "G4:2 D4:1")]
wish += wish_a + [M('G', "G4:3")]

deck_a = [M('G', "D5:1.5 C5:.5 B4:1 A4:1"), M('G', "G4:1 A4:1 B4:1 G4:1"),
          M('D', "A4:.5 B4:.5 C5:.5 A4:.5 B4:1.5 A4:.5"), M('G', "G4:1 F#4:1 G4:2")]
deck = deck_a + deck_a + [
 M('D', "A4:1.5 B4:.5 C5:1 A4:1"), M('G', "B4:1.5 C5:.5 D5:1 A4:1"),
 M('G', "B4:.5 C5:.5 D5:1 E5:.5 F#5:.5 G5:1"), M('D', "F#5:1 E5:1 D5:2"),
 M('G', "D5:1.5 C5:.5 B4:1 A4:1"), M('G', "G4:1 A4:1 B4:1 G4:1"),
 M('C', "E5:.5 E5:.5 E5:.5 E5:.5 D5:1.5 C5:.5"), M('G', "B4:1 A4:1 G4:2")]

songs = [song(22, 4, jingle, bells=True), song(24, 3, wish), song(26, 4, deck)]

# ---- write the include
o = []
def db(label, data):
    o.append(f"{label}:")
    for i in range(0, len(data), 16):
        o.append("\tdefb\t" + ",".join(str(v) for v in data[i:i + 16]))
db("scnbg", bg)
db("scnca", cattr)
o.append("lighttab:\tdefb\t%d" % len(lights))
for (r, c, ph) in lights:
    o.append("\tdefw\t%d\n\tdefb\t%d" % (r * 80 + c, ph))
st = [stars[i] for i in range(0, 48, 48 // 32)][:32]
db("startab", [v for xy in st for v in xy])
for name, sp in (("spra", spr_a), ("sprb", spr_b)):
    db(name, [len(sp)] + [v for xy in sp for v in xy])
db("font", font)
o.append("msgs:")
for m in msgs:
    o.append("\tdefb\t%d,\"%s\",0" % ((160 - (len(m) * 6 - 1)) // 2, m))
o.append("\tdefb\t0FFh")
o.append("stext:\tdefb\t\"%s\",0" % stext.replace('"', "'"))
o.append("songs:")
for i in range(len(songs)):
    o.append("\tdefw\t" + ",".join(f"s{i}c{k}" for k in range(4)))
o.append("\tdefw\t0")
for i, s in enumerate(songs):
    for k, ev in enumerate(s):
        o.append(f"s{i}c{k}:")
        for j in range(0, len(ev), 8):
            o.append("\tdefb\t" + ",".join(f"{p & 255},{p >> 8},{t}" for p, t in ev[j:j + 8]))
        o.append("\tdefb\t255,255,0")
open(sys.argv[1], "w").write("; generated by tools/mkxmas.py - do not edit\n" + "\n".join(o) + "\n")
print("lights", len(lights), "sprite", len(spr_a), len(spr_b),
      "songs", [sum(t for _, t in s[0]) for s in songs], "ticks")

if len(sys.argv) > 2:
    from PIL import Image
    img = Image.new("RGB", (640, 400))
    pix = img.load()
    sp = set((x + 60, y + 24) for x, y in spr_a)
    for y in range(100):
        for x in range(160):
            on = y < 96 and (px[y][x] or (x, y) in sp)
            dim = y < 96 and ca[y // 4][x // 2] & DIM
            col = (0, 0, 0) if not on else ((40, 150, 40) if dim else (90, 255, 90))
            for yy in range(4):
                for xx in range(4):
                    pix[4 * x + xx, 4 * y + yy] = col
    img.save(sys.argv[2])
