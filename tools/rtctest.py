#!/usr/bin/env python3
"""Test the BIOS RTC conversion (rtcread in bios/bios3.asm) under RunCPM.

Cuts rtcread .. rtroll out of the BIOS, replaces the RTC port reads with loads from
a test table, runs it for many dates and times (plus "seconds since the update"
values), and compares the SCB date (days since 31 Dec 1977) and BCD time with
Python's datetime.

  tools/rtctest.py            (needs z80asm and RunCPM, see tools/env.sh)
"""

import datetime
import os
import random
import re
import shutil
import subprocess
import sys

C = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNCPM = os.environ.get("RUNCPM", "/root/runcpm")
WORK = "/tmp/rtct"

src = open(os.path.join(C, "bios/bios3.asm")).read()
a = src.index("rtcread:")
b = src.index("\n", src.index("rtroll:"))
code = src[a:b + 1]
ports = {"RTCST": "t_st", "RTCP": "t_rtc", "RTCP+1": "t_rtc+1", "RTCP+2": "t_rtc+2",
         "RTCP+3": "t_rtc+3", "RTCP+4": "t_rtc+4", "RTCP+5": "t_rtc+5", "RTCAGE": "t_age"}
code = re.sub(r"\bin\s+a,\((RTC[A-Z]*(?:\+\d)?)\)", lambda m: "ld\ta,(%s)" % ports[m.group(1)], code)
assert "in\ta" not in code


def bcd(n):
    return (n // 10) * 16 + n % 10


random.seed(5)
cases = []
start = datetime.datetime(1978, 1, 1)
for _ in range(400):
    d = start + datetime.timedelta(seconds=random.randrange(0, 100 * 365 * 86400))
    cases.append((d, random.choice([0, 0, 1, 59, 60, 200, 255])))
for d in ["1978-01-01 00:00:00", "1999-12-31 23:59:59", "2000-02-29 12:00:00",
          "2000-03-01 00:00:00", "2026-12-05 23:58:30", "2077-12-31 23:59:59",
          "2024-02-29 23:59:00", "2023-12-31 23:59:50"]:
    cases.append((datetime.datetime.fromisoformat(d), 255))
cases = [(d, age) for d, age in cases if (d + datetime.timedelta(seconds=age)).year < 2078]

table = []
for d, age in cases:
    table += [bcd(d.second) | 0x80 if d.second % 7 == 0 else bcd(d.second),  # OS flag set sometimes
              bcd(d.minute), bcd(d.hour), bcd(d.day), bcd(d.month), bcd(d.year % 100), age]

harness = """	org	100h
	ld	hl,table
	ld	bc,%d
loop:	push	bc
	ld	de,t_rtc
	ld	bc,6
	ldir
	ld	a,(hl)
	ld	(t_age),a
	inc	hl
	push	hl
	call	rtcread
	ld	a,(SDATE+1)
	call	hex
	ld	a,(SDATE)
	call	hex
	ld	a,(SHOUR)
	call	hex
	ld	a,(SMIN)
	call	hex
	ld	a,(SSEC)
	call	hex
	ld	e,13
	call	chr
	ld	e,10
	call	chr
	pop	hl
	pop	bc
	dec	bc
	ld	a,b
	or	c
	jr	nz,loop
	ld	c,0
	jp	5
hex:	push	af
	rrca
	rrca
	rrca
	rrca
	call	nib
	pop	af
nib:	and	0Fh
	add	a,'0'
	cp	'9'+1
	jr	c,nb1
	add	a,7
nb1:	ld	e,a
chr:	ld	c,2
	jp	5
t_st:	defb	80h
t_rtc:	defs	6
t_age:	defb	0
SDATE:	defw	0
SHOUR:	defb	0
SMIN:	defb	0
SSEC:	defb	0
""" % len(cases) + code + "table:\n" + "".join(
    "\tdefb\t" + ",".join("%d" % x for x in table[i:i + 7]) + "\n" for i in range(0, len(table), 7))

shutil.rmtree(WORK, ignore_errors=True)
os.makedirs(WORK + "/A/0")
open(WORK + "/t.asm", "w").write(harness)
r = subprocess.run(["z80asm", "-o", WORK + "/A/0/RTCT.COM", WORK + "/t.asm"],
                   capture_output=True, text=True)
if r.returncode:
    sys.exit(r.stderr)
shutil.copy(RUNCPM + "/RunCPM/RunCPM", WORK)
for f in os.listdir(RUNCPM + "/CCP"):
    if f.startswith("CCP-DR."):
        shutil.copy(os.path.join(RUNCPM, "CCP", f), WORK)
out = subprocess.run("printf 'RTCT\\r' | timeout 90 ./RunCPM", shell=True, cwd=WORK,
                     capture_output=True).stdout.decode("latin-1")
rows = re.findall(r"^([0-9A-F]{10})\r?$", out.replace("\x1b", ""), re.M)
bad = 0
for (d, age), row in zip(cases, rows):
    t = d + datetime.timedelta(seconds=age)
    days = (t.date() - datetime.date(1977, 12, 31)).days
    want = "%04X%02X%02X%02X" % (days, bcd(t.hour), bcd(t.minute), bcd(t.second))
    if row != want:
        bad += 1
        if bad < 10:
            print("FAIL %s +%ds: got %s want %s" % (d, age, row, want))
if len(rows) != len(cases):
    print("only %d of %d results" % (len(rows), len(cases)))
    bad += 1
print("PASS: %d dates" % len(cases) if not bad else "FAIL: %d" % bad)
sys.exit(1 if bad else 0)
