#!/usr/bin/env python3
"""mkfacts.py --out DIR [--run APRDIR] [--syn 02_SYN] [--sign SIGNDIR] [--sim DIR ...] [--set Name=value ...]
Every number of the report and the README, read from the logs. Writes DIR/facts.tex (one macro per number) and DIR/facts.md (README table). Missing = TBD; pack7.py refuses a report with TBD.
--set is only for numbers that no log of this flow holds (ImgCount, HsPass, CycIn, CycOut, CycScan, CycBt, CycJoin, CritText = the sentence about the critical paths of this layout, RstText = optional sentence about reset runs on its netlist); they are listed as hand-typed in facts.md."""
import argparse, gzip, json, re, sys
from decimal import Decimal as D
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent)); import mkspec
P = argparse.ArgumentParser(); P.add_argument('--out', type=Path, required=True)
for a in ('run', 'syn', 'sign'): P.add_argument('--' + a, type=Path)
P.add_argument('--fm', type=Path, help='fm.log of 03_GATE against SCE_pr.v'); P.add_argument('--clk', type=Path, help='JSON file of clkcheck.py: the clock step of this layout'); P.add_argument('--nat', type=Path, help='directory with v6.txt and v71.txt, cycles per natural image (/var/tmp/v7main/p7/res)')
P.add_argument('--sim', type=Path, action='append', default=[]); P.add_argument('--set', action='append', default=[]); A = P.parse_args()
NAMES = '''DieArea DieW DieH DieAreaRaw Period CycZero CycOne CycTwo CycThree CycFour CycFive CycSum AT ATgain PRtl PGate TRtl TGate TPost TTwo TFive NSram MacroArea StdArea StdLogic Density StdCells
SynCycle SynSetup SynHold SynArea SynIcg AprCycle AprSetup AprHold AprIcg Rows IcvDrc FmPass FmFail ImgCount HsPass CycIn CycOut CycScan CycBt CycJoin SramQ NatCount NatOld NatNew NatGain CritText ClkText DlyText'''.split()
F = dict.fromkeys(NAMES, 'TBD') | {'RstText': ''}; rd = lambda p: Path(p).read_text(errors='replace'); c3 = lambda x: f'{D(x):,}'
sgn = lambda x: f'{D(x):+}'
def put(n, f):
    try: v = f()
    except Exception as e: print(f'TBD {n}: {type(e).__name__} {e}'); return
    if v is not None: F[n] = str(v)
g = lambda pat, t: re.search(pat, t, re.M)[1]
if A.run:
    R = A.run / 'out'
    try: s = rd(R / 'summaryReport.rpt')
    except OSError: s = ''
    put('DieAreaRaw', lambda: g(r'Total area of Chip:\s+([\d.]+)', s)); put('DieArea', lambda: c3(F['DieAreaRaw']) if F['DieAreaRaw'] != 'TBD' else None)
    put('MacroArea', lambda: c3(g(r'Total area of Macros:\s+([\d.]+)', s))); put('NSram', lambda: g(r'# Hard Macros:\s+(\d+)', s)); put('StdArea', lambda: c3(g(r'Total area of Standard cells:\s+([\d.]+)', s)))
    put('StdLogic', lambda: c3(g(r'Total area of Standard cells\(Subtracting Physical Cells\):\s+([\d.]+)', s)))
    def die():
        t = rd(R / 'geometry_final.def'); u = D(g(r'^UNITS DISTANCE MICRONS (\d+)', t)); m = re.search(r'^DIEAREA \( 0 0 \) \( (\d+) (\d+) \)', t, re.M); F['DieW'], F['DieH'] = (str(D(x) / u) for x in m.groups()); F['Rows'] = str(len(re.findall(r'^ROW ', t, re.M)))
    put('DieW', die)
    def tim(f, k):
        t = gzip.decompress((R / f'timingReports/{f}.gz').read_bytes()).decode(); m = re.search(r'Density:\s+([\d.]+)%', t)
        if m: F['Density'] = m[1]
        return sgn(g(r'WNS \(ns\):\|\s*([-\d.]+)', t))
    put('AprSetup', lambda: tim('SCE_postRoute.summary', 0)); put('AprHold', lambda: tim('SCE_postRoute_hold.summary', 0))
    put('AprCycle', lambda: D(g(r'create_clock.*?-period ([\d.]+)', rd(A.run / 'DBS/final.dat/mmmc/modes/func_mode/func_mode.sdc'))).quantize(D('0.001')))
    put('AprIcg', lambda: len(re.findall(r'^\s*TLATN(?:TS)?CA', rd(R / 'SCE_pr.v'), re.M)))
    put('SramQ', lambda: f"{max(float(z) for b in re.split(r'\(CELL\b', rd(R / 'SCE_pr.sdf')) if '\"sram_1024x8_t13\"' in b for a in re.findall(r'\(IOPATH \(posedge CLK\)[^\n]*', b) for z in re.findall(r'\d+\.\d+', a)):.3f}")
    put('StdCells', lambda: c3(len(re.findall(r'^\s*[A-Z][A-Z0-9]*X[0-9A-Z]+\s+\\?\S+\s*\(', rd(R / 'SCE_pr.v'), re.M))))
if A.syn:
    ws = lambda v: sgn(min(D(x) for x in re.findall(r'slack \((?:MET|VIOLATED)[^)]*\)\s+(-?[\d.]+)', rd(A.syn / f'Report/SCE_syn.timing_{v}'))))
    put('SynSetup', lambda: ws('max')); put('SynHold', lambda: ws('min')); put('SynArea', lambda: c3(g(r'Total cell area:\s+([\d.]+)', rd(A.syn / 'Report/SCE_syn.area')))); put('SynCycle', lambda: g(r'^set CYCLE +([\d.]+)', rd(A.syn / 'SCE_dc.sdc')))
    put('SynIcg', lambda: len(re.findall(r'^\s*TLATNCA', rd(A.syn / 'Netlist/SCE_syn.v'), re.M)))
if A.sign: put('IcvDrc', lambda: '0' if 'CLEAN' in rd(A.sign / 'drc/summary.txt') else None)
if A.sim:
    f = mkspec.collect(A.sim, None, lambda m: print('NOTE', m))
    for st, p, t in (('01_RTL', 'PRtl', 'TRtl'), ('03_GATE', 'PGate', 'TGate'), ('05_POST', 'Period', 'TPost')):
        if st in f and len(f[st]['cyc']) == 6: F[p] = str(f[st]['period']); F[t] = f'{mkspec.total(f[st]):,.2f}'
    c = next((f[s]['cyc'] for s in ('05_POST', '03_GATE', '01_RTL') if s in f and len(f[s]['cyc']) == 6), None)
    if c:
        for i, n in enumerate(('Zero', 'One', 'Two', 'Three', 'Four', 'Five')): F['Cyc' + n] = c3(c[i])
        F['CycSum'] = c3(c[2] + c[5])
        if F['Period'] != 'TBD':
            p = D(F['Period']); F['TTwo'] = f'{p * c[2]:,.2f}'; F['TFive'] = f'{p * c[5]:,.2f}'
            if F['DieAreaRaw'] != 'TBD': at = D(F['DieAreaRaw']) * p * (c[2] + c[5]); F['AT'] = f'{at / D(10) ** 11:.5f}'; F['ATgain'] = f'{(at / D("3.8566655e11") - 1) * 100:+.2f}'
if A.fm:
    t = rd(A.fm); put('FmPass', lambda: c3(re.findall(r'^Passing \(equivalent\).*\s(\d+)\s*$', t, re.M)[-1]) if 'Verification SUCCEEDED' in t else None); put('FmFail', lambda: re.findall(r'^Failing \(not equivalent\).*\s(\d+)\s*$', t, re.M)[-1])
if A.clk:
    def clk():
        c = json.loads(rd(A.clk)); fall = r'The different rise and fall delays of the two cell types make the clock-low time at the SRAMs longer.'
        if c['mode'] == 'none': return r'After that, no clock cell is inserted, replaced, or reconnected by hand, and nothing is done to change the duty cycle.' + (rf" The post-route optimization of Innovus (\texttt{{optDesign}}) itself resizes {c['tool'] - c['toolnew'] - c['toolgone']} clock cells within the same cell family" + (rf" and adds {c['toolnew']}" if c['toolnew'] else '') + (rf" and removes {c['toolgone']}" if c['toolgone'] else '') + '.' if c.get('tool') else '')
        if c['mode'] == 'pair':
            if c['bad'] or len(c['types']) != 1 or c['pairs'] != c['srams']: raise ValueError(f"clock pairs: {c['bad']}")
            x, y = c['types'][0]
            if not c['how'] or not all('(addInst, attachTerm)' in l for l in c['how']): raise ValueError(f"how were the pairs inserted? {c['how']}")
            cmd = r'Before clock-tree synthesis, the Innovus commands \texttt{addInst} and \texttt{attachTerm}'
            nor = ' with both inputs tied together' if y.startswith('NOR2') else ''
            return rf'{cmd} insert one clock buffer in front of the clock pin of each of the {c["srams"]} SRAMs: two inverting cells in series, \texttt{{{x}}} and \texttt{{{y}}}{nor}, that drive only this pin. {fall}'
        sw = {}
        for l in c['swaps']:
            m = re.match(r'V7 DUTY swap (\S+) (\w+)->(\w+) ', l)
            if not m: raise ValueError(f'no text for: {l}')
            sw[m[1]] = (sw.get(m[1], (m[2],))[0], m[3])
        k = {}
        for x in sw.values(): k[x] = k.get(x, 0) + 1
        w = {1: 'one', 2: 'two', 3: 'three', 4: 'four', 5: 'five', 6: 'six'}; n = len(sw)
        l = ', '.join((f'{w[q]} ' if n > 1 else '') + rf'\texttt{{{a}}} by \texttt{{{b}}}' for (a, b), q in sorted(k.items(), reverse=True))
        return rf'After that, the Innovus command \texttt{{ecoChangeCell}} replaces {w[n]} clock-tree inverter{"s" if n > 1 else ""} by {"cells" if n > 1 else "a cell"} with the same function ({l}). The different rise and fall delays of \texttt{{INV}} cells make the clock-low time at the SRAMs longer. This step adds or removes no clock cell and no connection.'
    put('ClkText', clk)
if A.run and A.syn:
    def dly():
        cell = r'^\s*(DLY\w+)\s+(\\?\S+)\s*\((.*?)\)\s*;'; t = re.findall(cell, rd(A.run / 'out/SCE_pr.v'), re.M | re.S); old = {i for _, i, _ in re.findall(cell, rd(A.syn / 'Netlist/SCE_syn.v'), re.M | re.S)}
        new = [(c, i, re.search(r'\.A\s*\(\s*(.*?)\s*\)', b, re.S)[1]) for c, i, b in t if i not in old]
        if not new: return ''
        if any('FE_PHC' not in i for _, i, _ in new): raise ValueError('a delay cell that is no hold fix of optDesign')
        k = sorted({c for c, _, _ in new}); n = sum('i_in_data' in a for _, _, a in new)
        return rf' As hold fixes, \texttt{{optDesign}} inserts {len(new)} delay cells ({", ".join(rf"\texttt{{{c}}}" for c in k)}), {n} of them on input data (\texttt{{i\_in\_data}}); none is on the clock.'
    put('DlyText', dly)
if A.nat:
    def nat(v):
        t = [l for l in rd(A.nat / f'{v}.txt').splitlines() if l.startswith('p7')]; d = {l.split('.raw')[0]: int(g(r'PASS cycles=(\d+) errors=0', l)) for l in t}
        if len(d) != len(t): raise ValueError('an image twice')
        return d
    def natall():
        a, b = nat('v6'), nat('v71')
        if set(a) != set(b): raise ValueError('image sets differ')
        x, y = (D(sum(z.values())) / len(z) for z in (a, b)); F['NatOld'], F['NatNew'] = f'{x:,.0f}', f'{y:,.0f}'; F['NatGain'] = f'{(y / x - 1) * 100:+.1f}'; return len(a)
    put('NatCount', natall)
for s in A.set:
    n, v = s.split('=', 1)
    if n not in ('ImgCount', 'HsPass', 'CycIn', 'CycOut', 'CycScan', 'CycBt', 'CycJoin', 'CritText', 'RstText'): sys.exit(f'{n} must come from a log')
    F[n] = v
A.out.mkdir(parents=True, exist_ok=True)
(A.out / 'facts.tex').write_text('% written by mkfacts.py, do not edit\n' + ''.join(f'\\newcommand{{\\{n}}}{{{v}}}\n' for n, v in F.items()))
f = F
(A.out / 'facts.md').write_text(f'''| 項目 | 數值 |
|---|---|
| 週期（宣告） | {f['Period']} ns |
| cycles PAT2 + PAT5 | {f['CycSum']}（{f['CycTwo']} + {f['CycFive']}） |
| 晶片面積 | {f['DieArea']} um^2（{f['DieW']} x {f['DieH']} um，標準元件 {f['Rows']} 列） |
| 分數 AT = 面積 x 週期 x cycles | {f['AT']}e11（比 v6 {f['ATgain']}%） |
| 合成 | CYCLE {f['SynCycle']}：setup {f['SynSetup']}、hold {f['SynHold']} ns |
| 佈局 STA | CYCLE {f['AprCycle']}、SI on：setup {f['AprSetup']}、hold {f['AprHold']} ns |
''' + (f'\n手動輸入的數值：{", ".join(A.set)}\n' if A.set else ''))
print('TBD left:', ' '.join(n for n, v in F.items() if v == 'TBD') or 'none')
