#!/usr/bin/env python3
"""loads.py SCE_pr.v : combinational and clock cells whose output drives nothing (dummy loads, forbidden by TA #1000298). Exit 1 if there are any."""
import collections, re, sys
NAME = r'\\\S+(?:\s*\[\d+\])?|[A-Za-z_][\w$]*(?:\[\d+\])?'; key = lambda n: re.sub(r'\s+', '', n); base = lambda n: re.sub(r'\[\d+\]$', '', key(n))
bad = tot = 0
for m in re.split(r'^module ', re.sub(r'//.*', '', open(sys.argv[1]).read()), flags=re.M)[1:]:
    head, body = m.split(';', 1); ports = {base(n) for d in re.findall(r'^\s*(?:output|inout)\b([^;]*);', body, re.M) for n in re.findall(NAME, d)}
    body = re.sub(r'^\s*(?:wire|input|output|inout)\b[^;]*;', '', body, flags=re.M)  # declarations are no loads
    use = collections.Counter(key(n) for n in re.findall(NAME, body))
    for c, i, b in re.findall(r'^\s*([A-Z][A-Z0-9]*X[0-9A-Z]+)\s+(\\\S+|\S+)\s*\((.*?)\)\s*;', body, re.S | re.M):
        if re.match(r'S?E?DFF|FILL|ANT', c): continue
        tot += 1; o = [key(x) for x in re.findall(r'\.(?:Y|S|CO|ECK)\s*\(\s*(.*?)\s*\)', b)]
        if not any(w and (use[w] > 1 or base(w) in ports or '[' in w and use[base(w)] > 0) for w in o): bad += 1; print('no load:', re.split(r'\W', head)[0], c, i, o)
print(f'{sys.argv[1]}: {tot} cells, {bad} without a load'); sys.exit(bad > 0)
