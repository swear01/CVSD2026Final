#!/usr/bin/env python3
"""mkcells.py out.v lib.v dut.v... : write only the library modules/UDPs that the DUT files instantiate (Verilator cannot parse the whole tsmc13_neg.v)."""
import re, sys
out, lib, duts = sys.argv[1], sys.argv[2], sys.argv[3:]
txt = open(lib, errors='replace').read()
blocks = {}
for m in re.finditer(r'^\s*(module|primitive)\s+(\w+).*?^\s*end(module|primitive)\b', txt, re.S | re.M):
    blocks[m.group(2)] = m.group(0)
need, todo = {}, []
src = ' '.join(open(f, errors='replace').read() for f in duts)
def scan(s):
    for w in set(re.findall(r'\b(\w+)\s*(?:#\s*\([^)]*\)\s*)?\w+\s*\(', s))|set(re.findall(r'\b(\w+)\s*\(', s)):
        if w in blocks and w not in need: need[w] = 1; todo.append(w)
scan(src)
while todo: scan(blocks[todo.pop()])
open(out, 'w').write('`timescale 1ns/1ps\n' + '\n'.join(blocks[k] for k in need) + '\n')
print(len(need), 'cells')
