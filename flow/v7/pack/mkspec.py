#!/usr/bin/env python3
"""mkspec.py: design.spec from simulation logs and the APR report; no number is typed by hand.
import: collect(simdirs, tree) -> facts; spec(facts) -> text.   A sim dir is the output of v7/apr/sim.sh:
  00_TB/testbench.sv, one of 01_RTL|03_GATE|05_POST with the simulated SCE* files and pN/{comp,sim}.log."""
import hashlib, re
from decimal import Decimal as D
from pathlib import Path
FILES = {'01_RTL': ['SCE.v'], '03_GATE': ['SCE_syn.v', 'SCE_syn.sdf'], '05_POST': ['SCE_pr.v', 'SCE_pr.sdf']}
TB_SHA = '28435f2a53de15d09fa99175a0af2c3cc33cbb9d61734de84c5f82988995ac5d'  # TA v3 testbench
def sha(p): return hashlib.sha256(Path(p).read_bytes()).hexdigest()

def collect(simdirs, tree, bad):
    """bad(msg) is called for every problem. Returns {stage: {'period', 'cyc': {pat: n}, 'runs'}}."""
    out = {}
    for d in map(Path, simdirs):
        st = [s for s in FILES if (d / s).is_dir()]
        if len(st) != 1: bad(f'{d}: need exactly one of {list(FILES)}'); continue
        st = st[0]; tb = (d / '00_TB/testbench.sv').read_text(); m = re.search(r'^`define PERIOD +([0-9.]+)', tb, re.M); per = D(m[1])
        ts = re.search(r'^`timescale +(\S+)', tb, re.M)[1]
        orig = (Path.home() / '.local/state/sce356/ta3/1151_final/00_TB/testbench.sv').read_text()
        if hashlib.sha256(orig.encode()).hexdigest() != TB_SHA: bad('TA testbench copy is not v3')
        norm = lambda t: re.sub(r'^`timescale .*$', '', re.sub(r'^(`define PERIOD +)[0-9.]+', r'\1P', t, flags=re.M), flags=re.M)
        if norm(tb) != norm(orig): bad(f'{d}: testbench differs from TA v3 in more than PERIOD/timescale')
        if ts != '1ns/10ps' and ts != '1ns/1ps': bad(f'{d}: timescale {ts}')
        for f in FILES[st] if tree else ():
            if not (d / st / f).exists() or sha(d / st / f) != sha(tree / st / f): bad(f'{d}: simulated {f} is not the packed file')
        cyc = {}
        for p in range(6):
            r = d / st / f'p{p}'; lg = r / 'sim.log'
            if not lg.exists(): bad(f'{st} {ts} PAT{p}: no log'); continue
            t = lg.read_text(errors='replace'); c = re.search(r'Sim\. Cycle: (\d+)', t)
            if f'PAT{p} PASS!' not in t or 'FAIL!' in t or not c: bad(f'{st} {ts} PAT{p}: not PASS'); continue
            cyc[p] = int(c[1]); n = t.count('Timing violation')
            if n: bad(f'{st} {ts} PAT{p}: {n} timing violations')
            cl = (r / 'comp.log').read_text(errors='replace')
            if re.search(r'Error-\[SDF|SDFCOM_.*Error|SDF.*not found|^Error', cl, re.M): bad(f'{st} {ts} PAT{p}: compile or SDF errors')
            if 'tsmc13' in cl and 'CELLV' in cl: bad(f'{st}: diagnostic cell model')
        o = out.setdefault(st, dict(period=per, cyc=cyc, runs=[])); o['runs'].append(ts)
        if o['period'] != per: bad(f'{st}: two periods {o["period"]} and {per}')
        if o['cyc'] != cyc: bad(f'{st}: cycles differ between runs')
    for st in FILES:
        if st not in out: bad(f'no simulation of {st}')
    if '05_POST' in out:
        if set(out['05_POST']['runs']) != {'1ns/10ps', '1ns/1ps'}: bad('post-layout simulation needs both 10ps (TA) and 1ps runs')
        if out['05_POST']['period'] % D('0.02') or out['05_POST']['period'] < 1: bad('post period is not a multiple of 0.02 ns (or below 1 ns)')
    c = [o['cyc'] for o in out.values()]
    if any(x != c[0] for x in c): bad('cycle counts differ between RTL, gate and post')
    return out

def total(o): return o['period'] * (o['cyc'].get(2, 0) + o['cyc'].get(5, 0))

def spec(f, area, drc, lvs):
    L = ['# Please fill up this form, for the 32-seam simulation (PAT2, PAT5)', '# This is an example, you can only modify the result after the colon.', '', 'Team number: team055', '']
    for st, a, b in (('01_RTL', 'RTL', 'RTL'), ('03_GATE', 'gate', 'GATE'), ('05_POST', 'post-layout', 'POST')):
        o = f.get(st); ok = bool(o) and len(o['cyc']) == 6
        L += [f'Pass {a} simulation (yes/no): {"yes" if ok else "no"}', f'{b}-SIM clock period (ns): {o["period"] if o else "TBD"}',
              f'{b}-SIM total simulation time (ns): {format(total(o), ".2f") if ok else "TBD"}', '']
    return '\n'.join(L + [f'APR area (um^2): {area}', '', f'Number of DRC violations: {drc}', f'Status of LVS check (pass/fail): {lvs}']) + '\n'
