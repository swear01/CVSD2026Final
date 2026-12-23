#!/usr/bin/env python3
"""mk.py <netlist.v> <out.v> <absent bits allowed, comma separated or none> : writes the top module xgate, which finds the retry registers of bt in any (synthesis or layout) netlist.
Exits 3 if an expected register bit is missing, so a renamed or merged flop can never be skipped silently."""
import re, sys
WID = {'retry5': 23, 'gl5': 5, 'gr5': 5, 'left5': 1, 'cross_r5': 1}
s = open(sys.argv[1]).read(); s = re.sub(r'//[^\n]*|/\*.*?\*/', '', s, flags=re.S)
mods = {m[1].strip().lstrip('\\'): m[2] for m in re.finditer(r'\bmodule\s+(\\\S+|\w+)(.*?)\bendmodule', s, re.S)}
IN = re.compile(r'(?:^|;)\s*(\\\S+|\w+)\s+(\\\S+\s|\w+)\s*\((\s*\.[^;]*)\)\s*(?=;)', re.S)
def inst(b): return [(a.lstrip('\\'), n.strip().lstrip('\\'), c) for a, n, c in IN.findall(b)]
if 'SCE' not in mods: sys.exit('no module SCE')
flops = []                                              # (path, cell, pins)
def walk(m, p):
    for c, n, pins in inst(mods[m]):
        if c in mods: walk(c, p + [n])
        elif 'DFF' in c: flops.append((p + [n], c, dict((k, v.strip()) for k, v in re.findall(r'\.(\w+)\s*\(([^()]*)\)', pins))))
walk('SCE', [])
hit, v5 = {}, []
for p, c, pins in flops:
    nm = '/'.join(p)
    if not re.search(r'u_bt[/_]', nm): continue
    m = re.search(r'(?:^|/|u_bt_)(retry5|gl5|gr5|left5|cross_r5)_reg(?:[\[_](\d+)[\]_])?', nm)
    if m: hit.setdefault((m[1], int(m[2] or 0)), []).append((p, pins))
    if re.search(r'(?:^|/|u_bt_)v5_reg', nm): v5.append((p, pins))
absent = [f'{r}[{i}]' for r, w in WID.items() for i in range(w) if (r, i) not in hit]
n = sum(len(v) for v in hit.values())
seen = any(re.search(r'bseen_reg', '/'.join(p)) for p, _, _ in flops)
print(f'flops {len(flops)}  retry bits {len(hit)} of 35 in {n} flops  v5 {len(v5)}  bseen {"yes" if seen else "no"}  absent {" ".join(absent) or "none"}')
if '-list' in sys.argv: sys.exit(0)
OK = set(sys.argv[3].split(','))        # bits that synthesis itself removed (constant or duplicate), read from the synthesis netlist of this layout
bad = [a for a in absent if a not in OK]
if bad or not v5: print('MISSING', ' '.join(bad), '' if v5 else 'v5'); sys.exit(3)
esc = lambda p: 'testbench.u_SCE.' + '.'.join('\\' + x + ' ' for x in p)
pin = [(esc(p) + '.' + q) for v in hit.values() for p, pins in v for q in ('Q', 'QN') if pins.get(q)]
p, pins = v5[0]; ev = ('posedge ' + esc(p) + '.Q') if pins.get('Q') else ('negedge ' + esc(p) + '.QN')
open(sys.argv[2], 'w').write('`timescale 1ns/1ps\nmodule xgate; integer m, c, nx; reg up; initial begin m = 0; void\'($value$plusargs("XG=%d", m)); c = 0; nx = 0; up = 0; end\n'
 + 'initial begin #13; @(' + ev + '); up = 1; $display("XGATE first burst at %t", $realtime); end\n'
 + '// XG=1: registers are X until the first burst returns\ninitial begin #13; if (m == 1) begin\n' + ''.join(f'force {x} = 1\'bx;\n' for x in pin)
 + '$display("XGATE forced %0d pins", ' + str(len(pin)) + '); @(posedge up);\n' + ''.join(f'release {x};\n' for x in pin) + 'end end\n'
 + '// XG=2: registers must be known from reset until the first burst returns\nwire [' + str(len(pin) - 1) + ':0] w = {' + ',\n'.join(pin) + '};\n'
 + 'always @(posedge testbench.clk) begin c = c + 1; if (m == 2 && c > 8 && !up && ^w === 1\'bx) begin nx = nx + 1; if (nx == 1) $display("XGATE REGISTER X at cycle %0d %b", c, w); end end\nendmodule\n')
