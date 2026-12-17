"""Trace SRAM-to-register data and receiver clocks in the scored routed SDF."""
from pathlib import Path
from collections import defaultdict, deque
import csv
import re
import sys

sdf, out = map(Path, sys.argv[1:])
masters, upstream = {}, {}
loads, out_arcs = defaultdict(set), defaultdict(set)
seq = re.compile(r'^(?:DFF|EDFF|SDFF|MDFF|SEDFF|TLAT|sram_)', re.I)
for line in sdf.open():
    row = line.strip()
    if row.startswith('(INTERCONNECT '):
        _, driver, sink = row.split(None, 3)[:3]
        assert upstream.setdefault(sink, driver) == driver, sink
        loads[driver].add(sink)
    elif row.startswith('(CELLTYPE'):
        master = row.split('"')[1]
    elif row.startswith('(INSTANCE'):
        cell = row[len('(INSTANCE'):-1].strip()
        if cell:
            masters[cell] = master
    elif row.startswith('(IOPATH'):
        arc = re.match(r'\(IOPATH\s+(?:\((?:pos|neg)edge\s+([^\s)]+)\)|([^\s)]+))\s+([^\s)]+)', row)
        if arc:
            p, q = arc[1] or arc[2], arc[3]
            out_arcs[(cell, p)].add(q)

def clock_path(endpoint):
    cell = endpoint.rsplit('/', 1)[0]
    clock = cell + '/CK'
    assert clock in upstream, clock
    path, gates, seen = [clock], [], set()
    while clock in upstream:
        driver = upstream[clock]
        assert driver not in seen, driver
        seen.add(driver)
        path.append(driver)
        if driver == 'i_clk':
            return ' > '.join(reversed(path)), '|'.join(gates) or 'main'
        inst, outpin = driver.rsplit('/', 1)
        typ = masters[inst]
        if typ.startswith('TLAT'):
            gates.append(inst)
            inpin = 'CK'
        else:
            assert 'BUF' in typ or 'INV' in typ, (inst, typ)
            inpin = 'A'
        clock = inst + '/' + inpin
        path.append(clock)
    raise ValueError((endpoint, path))

driving_instances={driver.rsplit('/',1)[0] for driver in loads}
with out.open('w') as output:
    writer = csv.writer(output, delimiter='\t', lineterminator='\n')
    writer.writerow(['source','sram_pin','endpoint','master','gate','data_path','clock_path'])
    for kind, bits in [('IMG',range(192)),('PTR',range(32))]:
        for bit in bits:
            source = f'G_{kind}_{bit//8}__u_{kind.lower()}/Q[{bit%8}]'
            queue = deque([(source, [source])])
            visited, endpoints = set(), set()
            while queue:
                driver, chain = queue.popleft()
                if driver in visited:
                    continue
                visited.add(driver)
                for sink in sorted(loads[driver]):
                    inst, pin = sink.rsplit('/', 1)
                    if inst not in masters and re.fullmatch(r'(?:W3_)?DIODE_\d+',inst) and pin=='A' and inst not in driving_instances:
                        continue
                    if seq.match(masters[inst]):
                        if sink in endpoints:
                            continue
                        endpoints.add(sink)
                        cpath, gate = clock_path(sink)
                        writer.writerow([f'{kind}{bit}',source,sink,masters[inst],gate,' > '.join([*chain,sink]),cpath])
                        continue
                    arcs = out_arcs[(inst, pin)]
                    if not arcs:
                        raise ValueError(f'Missing combinational IOPATH for {sink}')
                    for dest in arcs:
                        op = inst + '/' + dest
                        queue.append((op,[*chain, sink, op]))
            assert endpoints, source
