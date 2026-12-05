#!/usr/bin/env python3
"""z80asm reads a symbol like c_foo or b_bar as the register C / B in 8-bit
operand positions, silently.  Fail on any operand symbol that starts with a
register letter and an underscore."""
import re, sys
bad = 0
for path in sys.argv[1:]:
    for n, line in enumerate(open(path), 1):
        code = line.split(';', 1)[0]
        code = re.sub(r'"[^"]*"|\'[^\']*\'', '', code)
        m = re.match(r'^(\S+:?)?\s+\S+\s+(.*)$', code)
        if m and re.search(r'(?<![\w$])[abcdehlirABCDEHLIR]_\w', m.group(2)):
            print(f'{path}:{n}: register-like symbol: {line.rstrip()}')
            bad = 1
sys.exit(bad)
