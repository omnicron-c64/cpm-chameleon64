#!/usr/bin/env python3
"""Decode an HxC .hfe (v1, "HXCPICFE") MFM floppy image to sectors and write
a raw Kaypro image in logical order (cpmtools kpii / kpiv layout).

usage: hfe2img.py in.hfe out.img [-v]

HFE v1: 512-byte header (tracks @9, sides @10, bitrate @12, track list block
@18), a track list (per track: offset in 512-byte blocks, length in bytes),
track data in 512-byte blocks: 256 bytes of side 0, then 256 of side 1; bits
LSB first, MFM cells (clock + data).  Sectors: sync 4489 x3 (A1 with a missing
clock), then FE C H R N crc (ID) or FB/F8 data crc; CRC-CCITT from FFFF over
A1 A1 A1 + mark + field.
Kaypro: side 0 sectors 0-9, side 1 sectors 10-19 (Kaypro 4) on 40 cylinders.
"""
import sys

def crc16(data, crc=0xFFFF):
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc

def cells(raw):
    """HFE bytes -> MFM cell string (LSB first)."""
    return ''.join(format(b, '08b')[::-1] for b in raw)

SYNC = format(0x4489, '016b') * 3

def decode_track(c):
    """yield (kind, offset_in_cells, bytes) for ID and data fields"""
    i = c.find(SYNC)
    found = []
    while i >= 0:
        p = i + len(SYNC)
        def byte_at(q):
            s = c[q:q + 16]
            if len(s) < 16:
                return None
            return int(s[1::2], 2)       # data bits are the odd cells
        mark = byte_at(p)
        if mark == 0xFE:
            f = [byte_at(p + 16 * k) for k in range(1, 7)]
            if None not in f:
                ok = crc16(bytes([0xA1, 0xA1, 0xA1, 0xFE] + f[:4])) == (f[4] << 8 | f[5])
                found.append(('id', p, f[:4], ok))
        elif mark in (0xFB, 0xF8):
            found.append(('data', p, mark, None))
        i = c.find(SYNC, i + 16)
    return found

def main():
    raw = open(sys.argv[1], 'rb').read()
    verbose = '-v' in sys.argv
    assert raw[:8] == b'HXCPICFE', 'not an HFE v1 image'
    ntr, nsides, enc = raw[9], raw[10], raw[11]
    rate = raw[12] | raw[13] << 8
    tlist = (raw[18] | raw[19] << 8) * 512
    if verbose:
        print(f'HFE: {ntr} tracks, {nsides} sides, encoding {enc}, {rate} kbit/s')
    sectors = {}
    bad = 0
    for t in range(ntr):
        off = (raw[tlist + 4 * t] | raw[tlist + 4 * t + 1] << 8) * 512
        ln = raw[tlist + 4 * t + 2] | raw[tlist + 4 * t + 3] << 8
        sides = [bytearray(), bytearray()]
        for blk in range(0, ln, 512):
            b = raw[off + blk: off + blk + 512]
            sides[0] += b[:256]
            sides[1] += b[256:512]
        for h in range(nsides):
            c = cells(sides[h])
            n0 = len(c)
            if n0 < 1000:
                continue
            while len(c) < n0 + 40000:     # the track is a loop
                c = c + c[:n0]
            fields = decode_track(c)
            for k, (kind, p, f, ok) in enumerate(fields):
                if kind != 'id' or not ok or p >= n0:
                    continue
                cyl, head, sid, n = f
                if n > 3:
                    continue
                size = 128 << n
                # the data field follows within ~60 bytes
                nxt = [x for x in fields[k + 1:k + 2] if x[0] == 'data' and x[1] - p < 16 * 80]
                if not nxt:
                    continue
                q = nxt[0][1]
                mark = nxt[0][2]
                if q + 16 * (size + 3) > len(c):
                    continue
                data = bytes(int(c[q + 16 * (j + 1): q + 16 * (j + 2)][1::2], 2) for j in range(size + 2))
                good = crc16(bytes([0xA1, 0xA1, 0xA1, mark]) + data[:size]) == (data[size] << 8 | data[size + 1])
                key = (cyl, h, sid)
                if key not in sectors or (good and not sectors[key][1]):
                    sectors[key] = (data[:size], good)
    cyls = sorted({k[0] for k in sectors})
    heads = sorted({k[1] for k in sectors})
    ids = sorted({k[2] for k in sectors})
    bad = [k for k, v in sectors.items() if not v[1]]
    if verbose:
        print(f'cylinders {cyls[0]}..{cyls[-1]} ({len(cyls)}), heads {heads}, sector ids {ids[0]}..{ids[-1]}')
        print(f'{len(sectors)} sectors, {len(bad)} with CRC errors', sorted(bad)[:8])
    # Kaypro layout: 40 cylinders, 10 sectors of 512 per side; side 1 ids 10..19
    ds = 1 in heads
    out = bytearray()
    missing = 0
    for cyl in range(40):
        for h in ((0, 1) if ds else (0,)):
            for s in range(10):
                sid = s + (10 if h == 1 else 0)
                v = sectors.get((cyl, h, sid))
                if v is None:
                    missing += 1
                    out += b'\xe5' * 512
                else:
                    out += v[0].ljust(512, b'\xe5')[:512]
    open(sys.argv[2], 'wb').write(out)
    print(f'{sys.argv[2]}: {"Kaypro 4 (DS)" if ds else "Kaypro II (SS)"}, {len(out)} bytes, '
          f'{len(bad)} CRC errors, {missing} missing sectors')

main()
