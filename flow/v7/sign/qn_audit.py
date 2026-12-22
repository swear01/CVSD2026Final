#!/usr/bin/env python3
"""Audit live Q/QN and sum/carry ports in named-pin structural DC/APR Verilog."""
import argparse
from collections import defaultdict
from pathlib import Path
import re
import sys

LIB = '/path/to/cell_library/Verilog/tsmc13_neg.v'
MODULE = re.compile(r'\bmodule\s+(\S+)\s*\((.*?)\)\s*;(.*?)\bendmodule\b', re.S)
ID = r'(?:\\\S+|[a-zA-Z_$][\w$]*)'
NET = re.compile(ID + r'(?:\s*\[\s*\d+\s*\])?')
INST = re.compile(r'(\w+)\s+(' + ID + r')\s*\((.*)\)$', re.S)
PORT = re.compile(r'\.(\\\S+|\w+)\s*\(\s*([^()]*)\s*\)')  # v7: escaped port names (bit-split ports of kept modules)
DUMMY = re.compile(r'^(?:SYNOPSYS_)?UNCONNECTED(?:_|$)', re.I)

def clean(path):
    return re.sub(r'/\*.*?\*/|//[^\n]*', ' ', Path(path).read_text(), flags=re.S)

def outputs(body):
    for declaration in re.findall(r'\boutput\s+([^;]+);', body):
        for field in declaration.split(','):
            yield field.split()[-1]

def library(path):
    cells = {m: tuple(outputs(body)) for m, _, body in MODULE.findall(clean(path))}
    pairs = {m: pins for m, pins in cells.items()
             if {'Q','QN'} <= set(pins) or ('S' in pins and ('CO' in pins or 'CON' in pins))}
    if not pairs:
        raise ValueError('no dual-output cells in library')
    return cells, pairs

def audit(path, lib):
    cells, pairs = lib
    text = clean(path)
    modules = MODULE.findall(text)
    if not modules or len(modules) != len(re.findall(r'\bmodule\b', text)):
        raise ValueError('unparsed module')
    # saveNetlist may retain definitions for flattened, truly empty clock wrappers.
    empty = set()
    defined = set()
    cells = dict(cells)
    for m, ports, body in modules:
        if m in defined or m in pairs:
            raise ValueError('duplicate or shadowed module ' + m)
        defined.add(m)
        if not ports.strip() and not body.strip() and re.fullmatch(r'SNPS_CLOCK_GATE_HIGH_SCE_\d+', m):
            empty.add(m)
        cells[m] = tuple(outputs(body))
    groups = defaultdict(list)
    for scope, _, body in modules:
        loads, aliases, outputs_here = defaultdict(set), [], set(outputs(body))
        instances = []
        def connect(expr, target):
            for token in NET.findall(expr):
                loads[re.sub(r'\s+', '', token)].add(target)
        def live(net):
            return bool(net and not DUMMY.match(net.lstrip('\\')) and
                        (loads.get(net) or net.split('[')[0] in outputs_here))
        for line in body.split(';'):
            line = line.strip()
            if not line or line.split()[0] in {'input','output','inout','wire','tri','supply0','supply1','parameter'}:
                continue
            if line.startswith('assign '):
                dst, src = line[7:].split('=', 1)
                aliases.append((re.sub(r'\s+', '', dst), src))
                continue
            match = INST.fullmatch(line)
            if not match:
                raise ValueError('expected structural instance: ' + line[:100])
            m, name, args = match.groups()
            if not args.strip() and m in empty:
                continue
            pins = PORT.findall(args)
            if PORT.sub('', args).replace(',', '').strip() or (not pins and (args.strip() or m not in pairs)):
                raise ValueError('expected named pins on ' + name)
            wired = {}
            for pin, expr in pins:
                if pin in wired:
                    raise ValueError('duplicate pin on ' + name)
                wired[pin] = re.sub(r'\s+', '', expr)
                if pin not in cells.get(m, ()):
                    connect(expr, name + '/' + pin)
                elif m in pairs and expr.strip() and not NET.fullmatch(expr.strip()):
                    raise ValueError('unsupported output expression on ' + name)
            if m in pairs:
                instances.append((m, name, wired))
        while aliases:
            pending = []
            for dst, src in aliases:
                if live(dst):
                    connect(src, 'assign:' + dst)
                else:
                    pending.append((dst, src))
            if len(pending) == len(aliases):
                break
            aliases = pending
        for m, name, pins in instances:
            active = {}
            for pin in pairs[m]:
                net = pins.get(pin, '')
                if live(net):
                    sinks = sorted(loads[net])
                    if net.split('[')[0] in outputs_here:
                        sinks.append('OUTPUT')
                    active[pin] = (net, sinks)
            groups[m].append((scope + '/' + name, active))
    if not groups:
        raise ValueError('no dual-output cells parsed')
    return groups

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('netlist')
    parser.add_argument('--lib', default=LIB)
    parser.add_argument('--summary', action='store_true', help='only the master table')
    parser.add_argument('--strict', action='store_true', help='exit 1 on missing master ports')
    args = parser.parse_args()
    lib = library(args.lib)
    groups = audit(args.netlist, lib)
    print('master\tcount\tlive_counts\tmissing_at_master')
    rows, failures = [], 0
    for m, items in sorted(groups.items()):
        counts = {p:sum(p in a for _, a in items) for p in lib[1][m]}
        missing = ','.join(p for p, n in counts.items() if not n)
        failures += bool(missing)
        print(m, len(items), ','.join(f'{p}={n}' for p,n in counts.items()), missing or '-', sep='\t')
        for inst, active in sorted(items):
            unused = ','.join(p for p in counts if p not in active)
            if unused:
                details = [f'{p}={net}->' + ','.join(sinks) for p,(net,sinks) in active.items()]
                rows.append((m, inst, unused, missing or '-', ' '.join(details) or '-'))
    if not args.summary:
        print('master\tinstance\tunused_here\tmissing_at_master\tlive_net_and_sinks')
        for row in rows:
            print(*row, sep='\t')
    print(f'# masters={len(groups)} incomplete_masters={failures} partial_or_empty_instances={len(rows)}')
    return int(args.strict and failures > 0)

if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError) as err:
        print('audit error: ' + str(err), file=sys.stderr)
        sys.exit(2)

