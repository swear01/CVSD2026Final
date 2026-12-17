"""Reject empty modules and pinless instances left in an Innovus structural export."""
import re
import sys
from pathlib import Path


def check(path):
    text = re.sub(r'/\*.*?\*/|//[^\n]*', ' ', path.read_text(), flags=re.S)
    modules = re.findall(r'\bmodule\s+(\S+)\s*\((.*?)\)\s*;(.*?)\bendmodule\b', text, re.S)
    names = [m for m, _, _ in modules]
    if ('SCE' not in names or len(set(names)) != len(names)
            or len(names) != len(re.findall(r'\bmodule\b', text))
            or len(names) != len(re.findall(r'\bendmodule\b', text))):
        raise ValueError(f'Cannot parse all modules in {path}')
    empty = []
    pinless = []
    for name, ports, body in modules:
        statements = [s.strip() for s in body.split(';') if s.strip()]
        logic = [s for s in statements if not re.match(
            r'^(?:input|output|wire|tri|inout|integer|parameter|supply[01])\b', s)]
        if not ports.strip() or not logic:
            empty.append(name)
        for s in logic:
            m = re.fullmatch(r'(\S+)\s+(\S+)\s*\(\s*\)', s)
            if m:
                pinless.append(f'{name}/{m[2]} {m[1]}')
    print(f'{path.name} modules={len(names)} empty={len(empty)} pinless={len(pinless)}')
    for name in empty:
        print('empty', name)
    for inst in pinless:
        print('pinless', inst)
    return not (empty or pinless)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit('usage: empty.py SCE_pr.v SCE_pg.v')
    results = [check(Path(f)) for f in sys.argv[1:]]
    sys.exit(0 if all(results) else 1)
