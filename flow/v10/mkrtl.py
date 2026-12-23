#!/usr/bin/env python3
"""mkrtl.py OUT.v [RTLDIR]: the single submission file 01_RTL/SCE.v = top, dp, farr, meet, bt in one file, DBG blocks removed.
Stops on anything the TA rules forbid in RTL (latch, negedge, simulation-only code, tri-state)."""
import re, sys
from pathlib import Path
out = Path(sys.argv[1]); d = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).resolve().parents[1] / 'rtl'
order = ['top.v', 'dp.v', 'farr.v', 'meet.v', 'bt.v']
have = sorted(p.name for p in d.glob('*.v'))
if have != sorted(order): sys.exit(f'FAIL files in {d}: {have}, expected {sorted(order)}')
KNOWN = {'DBG', 'FORCEQ', 'FQTRACE', 'KEYX_COUNT'}   # macros that are never defined in the submission
res = ['`timescale 1ns/10ps']
for f in order:
    keep = [True]
    for n, l in enumerate((d / f).read_text().splitlines(), 1):
        m = re.match(r'\s*`(\w+)\s*(\w*)', l)
        k = m and m[1]
        if k in ('ifdef', 'ifndef'):
            if m[2] not in KNOWN: sys.exit(f'FAIL {f}:{n} unknown macro {m[2]}: decide if it belongs in the submission')
            keep.append(keep[-1] and k == 'ifndef'); continue
        if k == 'else': top = keep.pop(); keep.append(keep[-1] and not top); continue
        if k == 'endif': keep.pop(); continue
        if k: 
            if k == 'timescale': continue
            sys.exit(f'FAIL {f}:{n} directive {l.strip()}')
        if keep[-1]: res.append(l.rstrip())
    if len(keep) != 1: sys.exit(f'FAIL {f}: unbalanced ifdef')
txt = '\n'.join(res) + '\n'
code = re.sub(r'//[^\n]*', '', txt)
bad = {'latch cell or gate cell': r'\b(TLAT\w*|CLKAND\w*)\b', 'negedge': r'\bnegedge\b', 'initial block': r'\binitial\b', 'system task': r'\$(?!signed|unsigned|clog2)\w+',
       'force/deposit': r'\b(force|release|deassign)\b', 'tri-state': r"'b[01xX_]*[zZ]|\btri\b|\binout\b", 'delay': r'#\s*\d', 'always_latch': r'always_latch', 'level-sensitive clk (latch)': r'if\s*\(\s*[~!]?\s*(clk|i_clk)\s*\)'}
hits = [f'{w}: {m.group(0)}' for w, r in bad.items() for m in re.finditer(r, code)]
if hits: sys.exit('FAIL forbidden in RTL: ' + '; '.join(hits[:10]))
if len(re.findall(r'\bmodule\s+SCE\b', code)) != 1: sys.exit('FAIL top module SCE')
# every rst use must be a plain synchronous reset; nothing may register i_rst
for m in re.finditer(r'<=[^;\n]*\b(i_rst|rst)\b[^;\n]*;', code): print('CHECK reset on the right side of <= :', m.group(0).strip()[:140])
if re.search(r'posedge\s+(i_)?rst', code): print('CHECK asynchronous reset used')
out.parent.mkdir(parents=True, exist_ok=True); out.write_text(txt)
print(f'OK {out} lines {len(res)} modules {re.findall(r"^\s*module\s+(\w+)", code, re.M)}')
