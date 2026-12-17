"""Keep the v20 six-bank guides for members still present in reclaim.v."""
from pathlib import Path
import re
import sys


def filter_qf(template, netlist):
    cells = set(re.findall(r'^\s*\w+\s+(\w+)\s*\(', netlist, re.M))
    groups = set(re.findall(r'^createInstGroup (\w+) ', template, re.M))
    kept, dropped, lines = set(), [], []
    for line in template.splitlines(keepends=True):
        entry = re.search(r'addInstToInstGroup (\w+) \{(\w+)\}', line)
        if entry:
            group, instance = entry.groups()
            if instance not in cells:
                dropped.append(instance)
                continue
            kept.add(group)
        lines.append(line)
    out = ''.join(lines)
    n = out.count('addInstToInstGroup ')
    if len(groups) != 6 or kept != groups or n + len(dropped) != 48:
        raise ValueError(f'invalid v20 QCAP groups={len(kept)} members={n} dropped={dropped}')
    for old, new in [('expected 6 48', f'expected 6 {n}'), ('$_n != 48', f'$_n != {n}')]:
        if out.count(old) != 1:
            raise ValueError(f'changed v20 QCAP assertion {old}')
        out = out.replace(old, new)
    return out, '\n'.join(dropped) + '\n'


if __name__ == '__main__':
    src, dest = map(Path, sys.argv[1:])
    out, dropped = filter_qf((src/'qcap.tcl').read_text(), (dest/'reclaim.v').read_text())
    (dest/'qcap.tcl').write_text(out)
    (dest/'qf_dropped.txt').write_text(dropped)
    print('QF groups 6 members', out.count('addInstToInstGroup '), 'dropped', dropped.split())
