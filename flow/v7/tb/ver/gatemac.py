"""gatemac.py netlist.v : finds the 32 SRAM instances of the flat top netlist and prints the MAC() lines for tb_ver.sv (IMG 0-23, PTR 24-28, WAL 29-31)."""
import re, sys
t = open(sys.argv[1], errors='replace').read(); n = 0; base = {'img': 0, 'ptr': 24, 'wal': 29}; seen = set()
for m in re.finditer(r'\bsram_1024x8_t13\s+(\\\S+\s|\w+)\s*\(', t):
    i = m.group(1).strip(); k = re.search(r'(\d+)\D*u_(img|ptr|wal)', i)
    if not k: sys.exit('cannot classify macro ' + i)
    idx = base[k.group(2)] + int(k.group(1)); seen.add(idx); n += 1
    print(f'    begin : g{idx}_ `MAC({idx}, u_SCE.{i} ) end')
if len(seen) != 32: sys.exit(f'{n} macros, {len(seen)} distinct; need 32 in one flat module')
