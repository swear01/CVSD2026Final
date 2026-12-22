#!/usr/bin/env python3
"""pack7.py: build and check both submission packages of v7. It uploads nothing. Run on host2 (the runs are there).
  python3 -I pack7.py --run APRDIR --syn 02_SYN --rtl SCE.v --sign SIGNDIR --sim DIR [--sim DIR ...] --pdf REPORT.pdf --out NEWDIR [--ver 7] [--nsram 32] [--dry]
  APRDIR  /var/tmp/v7/apr/<tag> after finish.tcl      02_SYN  directory with Netlist/ and Report/     SCE.v  output of mkrtl.py
  SIGNDIR /var/tmp/v7/sign/<tag> (ICV DRC, LVS)       --sim   output directories of v7/apr/sim.sh: rtl, gate, post 10ps, post 1ps
Every failed check stops the build. --dry lists all failed checks, still builds, and marks the archives DRYRUN."""
import argparse, gzip, hashlib, re, shutil, subprocess, sys, tarfile
from decimal import Decimal as D
from pathlib import Path
sys.dont_write_bytecode = True; here = Path(__file__).resolve().parent; sys.path.insert(0, str(here))
import mkspec; from mkspec import sha
P = argparse.ArgumentParser()
for a in ('run', 'syn', 'rtl', 'sign', 'pdf', 'out'): P.add_argument('--' + a, type=Path, required=True)
P.add_argument('--sim', type=Path, action='append', default=[]); P.add_argument('--ver', type=int, default=7); P.add_argument('--nsram', type=int, default=32); P.add_argument('--dry', action='store_true')
P.add_argument('--candidate', metavar='TAG', help='TAG_adfp_candidate.tar.gz and TAG_cool_candidate.tar.gz instead of the submission names'); P.add_argument('--rtldir', type=Path, default=here.parents[0] / 'rtl', help='directory with the five RTL files of the packed version')
A = P.parse_args(); root = here.parents[1]; bads = []
if A.ver < 7: sys.exit('versions up to 6 are already submitted')
if A.out.exists(): sys.exit(f'{A.out} exists')
def bad(m):
    bads.append(m); print('FAIL', m, flush=True)
    if not A.dry: sys.exit(1)
def need(ok, m):
    if not ok: bad(m)
    return ok
rd = lambda p: Path(p).read_text(errors='replace')
nohdr = lambda t: '\n'.join(l.rstrip() for l in t.splitlines() if not l.startswith('#') and l.strip())
V6 = Path('/var/tmp/v6sign/pack/out_t6_97/adfp/team055_final')  # read only: reference for the APR SDC

# 1. copy
T = A.out / 'adfp/team055_final'
for d in ('01_RTL', '02_SYN', '03_GATE', '04_APR/Report', '05_POST', 'reports'): (T / d).mkdir(parents=True)
R = A.run / 'out'
def cp(s, d):
    if need(s.is_file(), f'missing source {s}'): shutil.copyfile(s, T / d)
cp(A.rtl, '01_RTL/SCE.v'); cp(root / '01_RTL/rtl_sim.f', '01_RTL/rtl_sim.f'); cp(root / '03_GATE/gate_sim.f', '03_GATE/gate_sim.f'); cp(root / '05_POST/post_sim.f', '05_POST/post_sim.f')
for f in ('area', 'timing_max', 'timing_min'): cp(A.syn / f'Report/SCE_syn.{f}', f'02_SYN/SCE_syn.{f}')
for f in ('v', 'sdf'): cp(A.syn / f'Netlist/SCE_syn.{f}', f'03_GATE/SCE_syn.{f}'); cp(R / f'SCE_pr.{f}', f'05_POST/SCE_pr.{f}')
cp(A.run / 'DBS/final', '04_APR/final'); shutil.copytree(A.run / 'DBS/final.dat', T / '04_APR/final.dat', symlinks=False); cp(R / 'SCE.gds', '04_APR/SCE.gds')
cp(R / 'summaryReport.rpt', '04_APR/Report/summaryReport.rpt')
for f in ('geom', 'conn', 'antenna'): cp(R / f'SCE.{f}.rpt', f'04_APR/Report/SCE.{f}.rpt')
for f in ('SCE_postRoute.summary', 'SCE_postRoute_hold.summary'): (T / '04_APR/Report' / f).write_bytes(gzip.decompress((R / f'timingReports/{f}.gz').read_bytes()))
cp(A.pdf, 'reports/team055_report.pdf')

# 2. RTL, filelists
p = T / '01_RTL/rtl_sim.f'; t = rd(p)
if not re.search(r'\b[A-Z][A-Z0-9]*X\d+[A-Z]?\s+\w+\s*\(', rd(T / '01_RTL/SCE.v')):  # no library cell in the RTL: no cell models in the RTL file list
    p.write_text(re.sub(r'// Standard cell models[^\n]*\n-v [^\n]*tsmc13_neg\.v\n\n?', '', t))
r = subprocess.run([sys.executable, '-I', str(here / 'mkrtl.py'), str(A.out / 'mkrtl_check.v'), str(A.rtldir)], capture_output=True, text=True)
need(r.returncode == 0, 'mkrtl.py: ' + r.stdout[-300:] + r.stderr[-300:])
if r.returncode == 0: need(sha(A.out / 'mkrtl_check.v') == sha(T / '01_RTL/SCE.v'), f'SCE.v is not the joined RTL of {A.rtldir}')
for f in ('01_RTL/rtl_sim.f', '03_GATE/gate_sim.f', '05_POST/post_sim.f'):
    t = rd(T / f); o = rd(Path.home() / f'.local/state/sce356/ta3/1151_final/{f}'); cut = lambda x: re.split(r'Can Only Modify The Part Below', x)[0].rstrip()
    need(cut(t) == cut(o), f'{f}: part above the modifiable section differs from TA v3')
    need(re.search(r'^\.\./sram_1024x8_t13/sram_1024x8_t13\.v', t, re.M), f'{f}: SRAM 1024 model not enabled')

# 3. synthesis
for v in ('max', 'min'):
    t = rd(T / f'02_SYN/SCE_syn.timing_{v}'); s = [D(x) for x in re.findall(r'slack \((?:MET|VIOLATED)[^)]*\)\s+(-?[\d.]+)', t)]
    need(s and min(s) >= 0 and 'VIOLATED' not in t, f'DC timing_{v}: worst slack {min(s) if s else "none"}')
t = rd(T / '03_GATE/SCE_syn.v'); cells = set(re.findall(r'^\s+([A-Z][A-Z0-9]+X[0-9A-Z]+)\s+\\?\S+\s*\(', t, re.M))
need(len(re.findall(r'^\s*sram_1024x8_t13\s', t, re.M)) == A.nsram, f'{A.nsram} SRAMs in the DC netlist')
need(not [c for c in cells if c.startswith('TLAT') and not c.startswith('TLATNCA')], f'latch cells {[c for c in cells if c.startswith("TLAT")]}')
need(not [c for c in cells if c.startswith('RF')], 'RF cells in the netlist')
blk = re.split(r'\(CELL\b', rd(T / '03_GATE/SCE_syn.sdf')); sr = [b for b in blk if '"sram_1024x8_t13"' in b]
need(len(sr) == A.nsram and all(re.search(r'SETUPHOLD|SETUP|HOLD', b) for b in sr), f'SRAM setup/hold in SCE_syn.sdf: {len(sr)} cells')
s = A.syn / 'syn.tcl'
if need(s.exists(), f'{s} missing: the netlist was not made by the TA-form syn.tcl'):
    X, Y = '### YOU CAN ONLY MODIFY HERE ###\n', '### END MODIFIABLE ###\n'; o = rd(here / 'syn/ta_v3_syn.tcl'); t = rd(s)
    need(X in t and Y in t and t.split(X)[0] == o.split(X)[0] and t.split(Y)[1] == o.split(Y)[1], 'syn.tcl differs from TA v3 outside the section')
s = A.run / 'netlist.v'; need(s.exists() and sha(s) == sha(T / '03_GATE/SCE_syn.v'), 'the APR input netlist is not 03_GATE/SCE_syn.v')

# 4. layout database and reports
need(sorted(p.name for p in (T / '04_APR').iterdir() if p.name.endswith('.dat')) == ['final.dat'], '04_APR holds another database than final.dat')
for p in T.rglob('*.mode'): need(all(float(x) == 0 for x in re.findall(r'opt_(?:setup|hold)_target_slack\s+([-\d.]+)', rd(p))), f'{p.relative_to(T)} keeps a target slack')
DB = T / '04_APR/final.dat'; mode = rd(DB / 'SCE.mode'); sdc = rd(DB / 'mmmc/modes/func_mode/func_mode.sdc')
need(not [p for p in T.rglob('*') if p.is_symlink()], 'symlink in the tree')
i = [0] if (DB / 'SCE.v.bin').is_file() and (DB / 'SCE.v.bin_lib').is_file() and '/SCE.v.bin]' in rd(DB / 'SCE.globals') and not (DB / 'vbin').exists() else sorted(int(m[1]) for p in (DB / 'vbin').iterdir() if (m := re.fullmatch(r'SCE\.v\.bin_(\d+)', p.name))); need(i == list(range(len(i))) and i, 'vbin shard gap')
need('final.dat' in rd(T / '04_APR/final') and str(A.run) not in rd(T / '04_APR/final'), '04_APR/final has an absolute path')
mk = DB / 'SCE.marker.gz'; nm = len(re.findall(rb'^\d+(?: -?\d+){10,}', gzip.decompress(mk.read_bytes()), re.M)) if mk.exists() else 0; need(nm == 0, f'the database holds {nm} stored check markers: clearDrc before saveDesign')
need(re.findall(r'-SIAware\s+(\w+)', mode) == ['true'] and not re.search(r'-coupled\s+false', mode), 'SI not on')
need(re.search(r'setSIMode -hold_slack 3\b', mode) and re.search(r'setSIMode -setup_slack 3\b', mode), 'setSIMode slack 3/3')
need(set(re.findall(r'\bsetPathGroupOptions\s+(\S+)', mode)) <= {'tdgp_reg2reg_default'} and not (DB / 'mmmc/pathgroup.sdc').exists(), 'path groups in the database')
need(not re.search(r'\b(group_path|set_clock_latency|set_io_latency|set_false_path|set_multicycle_path|set_ideal_network|set_case_analysis)\b', sdc + mode), 'forbidden command in the database')
m = re.search(r'create_clock.*?-period (\d+\.\d+)', sdc); cyc = m and D(m[1])
canon = lambda t: re.sub(r'(-period |-waveform \{)[^\n]*', r'\1', nohdr(t))
if V6.exists(): need(canon(sdc) == canon(rd(V6 / '04_APR/final.dat/mmmc/modes/func_mode/func_mode.sdc')), 'APR SDC differs from v6 in more than the period')
else: bad('v6 reference not found: run on host2')
need(all((DB / f'mmmc/views/{v}/latency.sdc').read_bytes() == b'' for v in ('av_min', 'av_max')), 'latency.sdc not empty')
q = T / '04_APR/Report'; tim = {}
for k, f in (('setup', 'SCE_postRoute.summary'), ('hold', 'SCE_postRoute_hold.summary')):
    t = rd(q / f); w, n = (D(re.search(x + r' \(ns\):\|\s*([-\d.]+)', t)[1]) for x in ('WNS', 'TNS')); tim[k] = w; need(w >= 0 and n == 0, f'APR {k} WNS {w} TNS {n} at CYCLE {cyc}')
for f, k in (('SCE.geom.rpt', 'No DRC violations were found'), ('SCE.conn.rpt', 'Found no problems or warnings.'), ('SCE.antenna.rpt', 'No Violations Found')): need(k in rd(q / f), f'{f} not clean')
need('No violating Checks' in rd(R / 'min_pulse_width.rpt') and len(re.findall('No (?:paths|violating)', rd(R / 'clock_checks.rpt'))) == 2, 'pulse width or clock period check')
dt = rd(R / 'geometry_final.def'); u = D(re.search(r'^UNITS DISTANCE MICRONS (\d+)', dt, re.M)[1]); x, y = (D(v) / u for v in re.search(r'^DIEAREA \( 0 0 \) \( (\d+) (\d+) \)', dt, re.M).groups())
area = re.search(r'Total area of Chip:\s+([0-9.]+)', rd(q / 'summaryReport.rpt'))[1]; need(abs(D(area) - x * y) < D('0.001'), f'die area {area} is not DEF {x * y}')
t = subprocess.run([sys.executable, '-I', str(Path.home() / '.local/state/eco155/kit/nooverlap.py'), str(T / '04_APR/SCE.gds'), '--std', '--std-fail'], capture_output=True, text=True).stdout
need('NOOVERLAP: PASS' in t and f'n_inst: {A.nsram}' in t, 'SRAM overlap check: ' + ' '.join(t.split())[:200])
if need((A.sign / 'drc/summary.txt').exists() and (A.sign / 'lvs/summary.txt').exists(), 'no ICV results'):
    need(sha(A.sign / 'drc/layout.gds') == sha(A.sign / 'lvs/layout.gds') == sha(T / '04_APR/SCE.gds'), 'ICV ran on another GDS')
    need('CLEAN' in rd(A.sign / 'drc/summary.txt'), 'ICV DRC'); t = rd(A.sign / 'lvs/summary.txt'); need('LVS Compare Result: PASS' in t or 'SRAM-only classification PASS' in t, 'ICV LVS')

# 5. design.spec
f = mkspec.collect(A.sim, T, bad); (T / 'reports/design.spec').write_text(mkspec.spec(f, area, 0, 'pass')); print(rd(T / 'reports/design.spec'))
hdr = (T / 'reports/team055_report.pdf').read_bytes()[:5]; need(hdr == b'%PDF-', 'report is not a PDF')
pt = subprocess.run(['pdftotext', str(T / 'reports/team055_report.pdf'), '-'], capture_output=True, text=True).stdout.replace(',', '')
need(not re.search(r'TBD|\?\?|@[A-Z_0-9]+@', pt), 'report has open placeholders')
if '05_POST' in f and len(f['05_POST']['cyc']) == 6:
    o = f['05_POST']; n = o['cyc'][2] + o['cyc'][5]
    for v in (area, str(n), str(o['period']), str(o['cyc'][2]), str(o['cyc'][5]), format(mkspec.total(o), '.2f')): need(v in pt, f'report does not contain {v}')
    print(f'PACKAGE FACTS die {area} ({x} x {y}) period {o["period"]} cycles {n} AT {D(area) * o["period"] * n:.5E} APR CYCLE {cyc} setup {tim["setup"]} hold {tim["hold"]}')

# 6. archives
C = A.out / 'cool/team055_final'
for g in ('01_RTL/SCE.v', '01_RTL/rtl_sim.f', 'reports/design.spec', 'reports/team055_report.pdf'): (C / g).parent.mkdir(parents=True, exist_ok=True); shutil.copyfile(T / g, C / g)
tag = 'DRYRUN_' if A.dry else ''; res = []; names = (f'{A.candidate}_adfp_candidate.tar.gz', f'{A.candidate}_cool_candidate.tar.gz') if A.candidate else (f'cvsd_hw_team055_final_v{A.ver}.tar.gz', f'team055_final_v{A.ver}.tar.gz')
def fix(h): h.mode = 0o755 if h.isdir() else 0o644; h.uid = h.gid = 0; h.uname = h.gname = ''; return h
for top, name in ((T, tag + names[0]), (C, tag + names[1])):
    ar = A.out / name
    with tarfile.open(ar, 'x:gz', compresslevel=6) as z: z.add(top, 'team055_final', filter=fix)
    want = {'team055_final/' + p.relative_to(top).as_posix(): sha(p) for p in top.rglob('*') if p.is_file()}
    with tarfile.open(ar) as z: got = {m.name: hashlib.sha256(z.extractfile(m).read()).hexdigest() for m in z if m.isfile()}
    need(got == want, f'{name}: archive content differs'); (A.out / (name + '.files.sha256')).write_text(''.join(f'{v}  {k}\n' for k, v in sorted(want.items())))
    res.append(f'{sha(ar)}  {name}'); print(res[-1], ar.stat().st_size, 'bytes', len(want), 'files')
(A.out / 'PKG.sha256').write_text('\n'.join(res) + '\n')
if V6.exists():
    g = lambda b: {re.sub(r'bin_\d+', 'bin_N', p.relative_to(b).as_posix()) for p in b.rglob('*') if p.is_file()}
    print('file list against v6: missing', sorted(g(V6) - g(T)), 'new', sorted(g(T) - g(V6)))
print(f'{"DRY RUN" if A.dry else "PASS"}: {len(bads)} failed checks')
