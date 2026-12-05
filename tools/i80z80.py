#!/usr/bin/env python3
"""Translate Intel 8080 assembly (RMAC/MAC syntax) into z80asm syntax.

i80z80.py <in.asm> <out.asm>

Used to build GSX-80's GSX.SYS from the DRI source (gsx/gsx80/s/sgsx.asm) with the
z80asm + tools/mkspr.py --prl tool chain, since RMAC and LINK are not on the build
host. SCCS header/trailer lines are dropped, identifiers are folded to lower case
(RMAC ignores case), and the output starts with "org ORIGIN" for mkspr.py.
Only what the GSX sources use is handled: no macros, no conditional assembly.
"""
import re, sys

REG = {'a': 'a', 'b': 'b', 'c': 'c', 'd': 'd', 'e': 'e', 'h': 'h', 'l': 'l', 'm': '(hl)'}
RP = {'b': 'bc', 'd': 'de', 'h': 'hl', 'sp': 'sp', 'psw': 'af'}
COND = {'nz': 'nz', 'z': 'z', 'nc': 'nc', 'c': 'c', 'po': 'po', 'pe': 'pe', 'p': 'p', 'm': 'm'}
ALU_R = {'add': 'add a,', 'adc': 'adc a,', 'sub': 'sub ', 'sbb': 'sbc a,', 'ana': 'and ',
         'xra': 'xor ', 'ora': 'or ', 'cmp': 'cp '}
ALU_I = {'adi': 'add a,', 'aci': 'adc a,', 'sui': 'sub ', 'sbi': 'sbc a,', 'ani': 'and ',
         'xri': 'xor ', 'ori': 'or ', 'cpi': 'cp '}
SIMPLE = {'rlc': 'rlca', 'rrc': 'rrca', 'ral': 'rla', 'rar': 'rra', 'cma': 'cpl', 'stc': 'scf',
          'cmc': 'ccf', 'daa': 'daa', 'xchg': 'ex de,hl', 'xthl': 'ex (sp),hl',
          'sphl': 'ld sp,hl', 'pchl': 'jp (hl)', 'ret': 'ret', 'nop': 'nop', 'hlt': 'halt',
          'ei': 'ei', 'di': 'di'}
IGNORE = {'title', 'page', 'cseg', 'dseg', 'aseg', 'end', 'public', 'extrn', 'name', 'maclib'}


def split_code(line):
    """code part and comment, honouring quotes"""
    q = None
    for i, ch in enumerate(line):
        if q:
            if ch == q:
                q = None
        elif ch in "'\"":
            q = ch
        elif ch == ';':
            return line[:i], line[i:]
    return line, ''


def expr(e):
    """operand expression: lower-case identifiers, RMAC operators -> z80asm"""
    out, i = [], 0
    while i < len(e):
        ch = e[i]
        if ch == "'":
            j = e.index("'", i + 1)
            while j + 1 < len(e) and e[j + 1] == "'":
                j = e.index("'", j + 2)
            s = e[i + 1:j].replace("''", "'")
            out.append(str(ord(s)) if len(s) == 1 else '"%s"' % s)
            i = j + 1
            continue
        m = re.match(r'[A-Za-z_?@$][A-Za-z0-9_?@$]*', e[i:])
        if m and not (ch == '$' and len(m.group(0)) == 1):
            w = m.group(0).lower()
            w = {'and': '&', 'or': '|', 'xor': '^', 'not': '~', 'mod': '%', 'shl': '<<',
                 'shr': '>>'}.get(w, w)
            out.append(' %s ' % w if w in '&|^%<<>>' else w)
            i += len(m.group(0))
            continue
        m = re.match(r'[0-9][0-9A-Fa-f]*[HhBbOoQqDd]?', e[i:])
        if m:
            out.append(m.group(0).lower())
            i += len(m.group(0))
            continue
        out.append(ch)
        i += 1
    return ''.join(out).strip()


def data_list(ops):
    """DB operand list: strings stay strings"""
    items, cur, q = [], '', None
    for ch in ops:
        if q:
            cur += ch
            if ch == q:
                q = None
        elif ch in "'\"":
            q = ch
            cur += ch
        elif ch == ',':
            items.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        items.append(cur.strip())
    res = []
    for it in items:
        if len(it) >= 2 and it[0] == "'" and it[-1] == "'" and len(it[1:-1].replace("''", "'")) > 1:
            res.append('"%s"' % it[1:-1].replace("''", "'"))
        else:
            res.append(expr(it))
    return ','.join(res)


def translate(mn, ops):
    mn = mn.lower()
    a = [x.strip() for x in ops.split(',')] if ops.strip() else []
    if mn in IGNORE:
        return None
    if mn in SIMPLE:
        return SIMPLE[mn]
    if mn == 'mov':
        return 'ld %s,%s' % (REG[a[0].lower()], REG[a[1].lower()])
    if mn == 'mvi':
        return 'ld %s,%s' % (REG[a[0].lower()], expr(a[1]))
    if mn == 'lxi':
        return 'ld %s,%s' % (RP[a[0].lower()], expr(','.join(a[1:])))
    if mn == 'lda':
        return 'ld a,(%s)' % expr(ops)
    if mn == 'sta':
        return 'ld (%s),a' % expr(ops)
    if mn == 'lhld':
        return 'ld hl,(%s)' % expr(ops)
    if mn == 'shld':
        return 'ld (%s),hl' % expr(ops)
    if mn == 'ldax':
        return 'ld a,(%s)' % RP[a[0].lower()]
    if mn == 'stax':
        return 'ld (%s),a' % RP[a[0].lower()]
    if mn in ALU_R:
        return ALU_R[mn] + REG[a[0].lower()]
    if mn in ALU_I:
        return ALU_I[mn] + expr(ops)
    if mn == 'inr':
        return 'inc %s' % REG[a[0].lower()]
    if mn == 'dcr':
        return 'dec %s' % REG[a[0].lower()]
    if mn == 'inx':
        return 'inc %s' % RP[a[0].lower()]
    if mn == 'dcx':
        return 'dec %s' % RP[a[0].lower()]
    if mn == 'dad':
        return 'add hl,%s' % RP[a[0].lower()]
    if mn in ('push', 'pop'):
        return '%s %s' % (mn, RP[a[0].lower()])
    if mn == 'jmp':
        return 'jp %s' % expr(ops)
    if mn == 'call':
        return 'call %s' % expr(ops)
    if mn == 'rst':
        return 'rst %d' % (int(a[0]) * 8)
    if mn == 'in':
        return 'in a,(%s)' % expr(ops)
    if mn == 'out':
        return 'out (%s),a' % expr(ops)
    if mn[0] in 'jcr' and mn[1:] in COND:
        kind = {'j': 'jp', 'c': 'call', 'r': 'ret'}[mn[0]]
        if kind == 'ret':
            return 'ret %s' % COND[mn[1:]]
        return '%s %s,%s' % (kind, COND[mn[1:]], expr(ops))
    if mn == 'db':
        return 'defb ' + data_list(ops)
    if mn == 'dw':
        return 'defw ' + ','.join(expr(x) for x in a)
    if mn == 'ds':
        return 'defs ' + expr(ops)
    if mn == 'org':
        return 'org ORIGIN+' + expr(ops)
    raise SystemExit('unknown mnemonic %r' % mn)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    lines = open(src, encoding='latin-1').read().replace('\r', '').split('\n')
    for k, l in enumerate(lines):            # SCCS s-file: body starts after "^AI 1"
        if re.match(r'^\x01I \d+\s*$', l):
            lines = lines[k + 1:]
            break
    lines = [l for l in lines if not l.startswith('\x01')]
    out = ['; translated from %s by tools/i80z80.py' % src.split('/')[-1], '\torg\tORIGIN']
    for raw in lines:
        code, comment = split_code(raw.rstrip())
        if not code.strip():
            out.append(comment)
            continue
        label = None
        if code[0] not in ' \t':
            parts = code.split(None, 1)
            label = parts[0].rstrip(':').lower()
            code = parts[1] if len(parts) > 1 else ''
        parts = code.strip().split(None, 1)
        mn = parts[0] if parts else ''
        ops = parts[1] if len(parts) > 1 else ''
        if mn.lower() in ('equ', 'set'):
            out.append('%s:\tequ\t%s\t%s' % (label, expr(ops), comment))
            continue
        ins = translate(mn, ops) if mn else None
        if label:
            out.append('%s:' % label)
        if ins:
            out.append('\t%s\t%s' % (ins, comment))
        elif comment:
            out.append('\t' + comment)
    open(dst, 'w').write('\n'.join(out) + '\n')


main()
