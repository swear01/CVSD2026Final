"""O1 v23 packer + static audit (v22.1 method, adapted for 97r 8650-lt15 ep1).
usage: pack23.py <workdir W>   (W/pkg = dereferenced copy of the frozen ECO pkg, W/out/geometry_final.def)
Reference = v22.1 tar (3f0af8cd): 01_RTL/02_SYN/03_GATE/post_sim.f/design.spec come from it unchanged except the
design.spec APR area line; 04_APR + 05_POST/SCE_pr.{v,sdf} come from W/pkg. Writes W/seal_1600/{team055_final_v23_1600.tar.gz,
TAR.sha256, V23_MANIFEST.sha256, extract/}. Prints the static audit; any failed check raises SystemExit('FAIL ...')."""
from pathlib import Path
from decimal import Decimal as D
import gzip, hashlib, os, re, shutil, subprocess, sys, tarfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'a2/ta80'))
from verify_seal import normalized_sdc  # same SDC normaliser as the v20-v22.1 seals

REF = Path('/tmp/a1data8710.YhmHcVfO/seal_1600/team055_final_8710_1600.tar.gz')
REF_SHA = '3f0af8cd4a75065a2e742284f46470e3921141d001481a099649c65aba3cb5f8'
NOOVERLAP = Path.home() / '.local/state/eco155/kit/nooverlap.py'
PS = 1600; CYCLES = 42894 + 47132
TAG = os.environ.get('V23TAG', 'v23'); SRC = os.environ.get('V23SRC', 'ep1')  # v23.1: V23TAG=v23.1 V23SRC=cb3
APR = '04_APR/'; DB = APR + 'final.dat/'; RPT = APR + 'Report/'
SDC = DB + 'mmmc/modes/func_mode/func_mode.sdc'; SPEC = 'reports/design.spec'


def require(ok, msg):
    if not ok:
        raise SystemExit('FAIL ' + str(msg))


def sha(b):
    return hashlib.sha256(b).hexdigest()


def fsha(p):
    return sha(Path(p).read_bytes())


W = Path(sys.argv[1]).resolve(); pkg = W / 'pkg'; s = W / f'seal_{PS}'; t = s / 'build/team055_final'
require(fsha(REF) == REF_SHA, 'v22.1 reference tar')
require(not any(p.is_symlink() for p in pkg.rglob('*')), 'pkg copy still has symlinks')
s.mkdir()
ref = {}
with tarfile.open(REF) as a:
    for m in a:
        if m.isfile():
            ref[m.name.split('/', 1)[1]] = a.extractfile(m).read()
# 1. unchanged front end from v22.1
for k, data in ref.items():
    if k.startswith(('01_RTL/', '02_SYN/', '03_GATE/')) or k in ('05_POST/post_sim.f', SPEC):
        y = t / k; y.parent.mkdir(parents=True, exist_ok=True); y.write_bytes(data)
# 2. APR + POST from the frozen ep1 export
apr = t / '04_APR'; r = apr / 'Report'; r.mkdir(parents=True)
shutil.copy2(pkg / 'final', apr / 'final')
shutil.copytree(pkg / 'final.dat', apr / 'final.dat', symlinks=False)
shutil.copy2(pkg / 'chk/SCE.gds', apr / 'SCE.gds')
for f in ('SCE_pr.sdf', 'SCE_pr.v'):
    shutil.copy2(pkg / 'chk' / f, t / '05_POST' / f)
shutil.copy2(pkg / 'rpt/summaryReport.rpt', r / 'summaryReport.rpt')
for src, dst in (('drc_FINAL', 'SCE.geom'), ('conn_FINAL', 'SCE.conn'), ('ant', 'SCE.antenna')):
    shutil.copy2(W / 'out' / f'{src}.rpt', r / f'{dst}.rpt')
for f in ('SCE_postRoute.summary', 'SCE_postRoute_hold.summary'):
    (r / f).write_bytes(gzip.decompress((pkg / 'rpt/timingReports' / (f + '.gz')).read_bytes()))
q = subprocess.check_output([sys.executable, '-I', str(NOOVERLAP), '04_APR/SCE.gds', '--std', '--std-fail'], cwd=t, text=True)
require('NOOVERLAP: PASS' in q, 'Q25 nooverlap')
(r / 'Q25_nooverlap.rpt').write_text(f'# Q25 SRAM no-overlap check of team055_final/04_APR/SCE.gds\n# tool nooverlap.py sha256 {fsha(NOOVERLAP)}  gds sha256 {fsha(apr / "SCE.gds")}\n' + q)
# 3. area: DEF DIEAREA (formal) must equal summaryReport chip area
die = re.search(r'^DIEAREA \( 0 0 \) \( (\d+) (\d+) \) ;', (W / 'out/geometry_final.def').read_text(), re.M)
units = int(re.search(r'^UNITS DISTANCE MICRONS (\d+) ;', (W / 'out/geometry_final.def').read_text(), re.M)[1])
area = D(die[1]) / units * D(die[2]) / units
rep = D(re.search(r'Total area of Chip:\s+([0-9.]+)', (r / 'summaryReport.rpt').read_text())[1])
require(abs(area - rep) < D('0.001'), (area, rep))
per = D(PS).scaleb(-3); duration = CYCLES * per; at = duration * area
# 4. design.spec: only the APR area line changes (period 1.600 and 144041.60 ns already match v22.1)
spec = (t / SPEC).read_text(); old = 'APR area (um^2): 2684906.582'
require(old in spec and f'POST-SIM clock period (ns): {per}' in spec and f'POST-SIM total simulation time (ns): {duration:.2f}' in spec, 'spec base')
(t / SPEC).write_text(spec.replace(old, f'APR area (um^2): {rep}'))
# 5. tree checks against v22.1
files = {f.relative_to(t).as_posix(): f for f in sorted(t.rglob('*')) if f.is_file()}
require(not any(f.is_symlink() for f in t.rglob('*')), 'symlink in tree')
shard = re.compile(re.escape(DB) + r'vbin/SCE\.v\.bin_\d+$')
diff = set(files) ^ set(ref)
require(all(shard.fullmatch(k) for k in diff), sorted(diff))
require(DB + 'mmmc/pathgroup.sdc' not in files, 'custom groups (pathgroup.sdc)')
idx = sorted(int(k.rsplit('_', 1)[1]) for k in files if shard.fullmatch(k))
require(idx == list(range(len(idx))), 'vbin shard gap')
same = [k for k in ref if k.startswith(('01_RTL/', '02_SYN/', '03_GATE/', DB + 'libs/')) or k in ('05_POST/post_sim.f', DB + 'viewDefinition.tcl')]
require(all(fsha(files[k]) == sha(ref[k]) for k in same), [k for k in same if fsha(files[k]) != sha(ref[k])])
print('Unchanged vs v22.1: RTL, SYN, GATE, post_sim.f, libraries (symlinks dereferenced), viewDefinition.tcl:', len(same), 'files')
for view in ('max', 'min'):
    rpt = files['02_SYN/SCE_syn.timing_' + view].read_text()
    require(rpt.count('slack (MET)') == 10 and 'VIOLATED' not in rpt, 'DC ' + view)
mode = files[DB + 'SCE.mode'].read_text(); sdc = files[SDC].read_text()
require(re.findall(r'-SIAware\s+(\w+)', mode) == ['true'] and not re.search(r'-coupled\s+false', mode), 'SI')
require(re.search(r'setSIMode -hold_slack 3\b', mode) and re.search(r'setSIMode -setup_slack 3\b', mode), 'A76 3/3')
require(set(re.findall(r'\bsetPathGroupOptions\s+(\S+)', mode)) <= {'tdgp_reg2reg_default'}, 'path groups in mode')
require(normalized_sdc(sdc) == normalized_sdc(ref[SDC].decode()), 'SDC differs from v22.1')
require('-period 2.900000 ' in sdc and 'set_propagated_clock' in sdc and 'set_clock_uncertainty 0.1' in sdc, 'APR CYCLE 2.900')
require(not re.search(r'\b(group_path|set_clock_latency|set_io_latency|set_false_path|set_multicycle_path|set_ideal_network)\b', sdc + mode), 'forbidden command')
for v in ('av_min', 'av_max'):
    require(files[DB + f'mmmc/views/{v}/latency.sdc'].read_bytes() == b'', 'latency ' + v)
print('SI on, SIAware true, setSIMode setup 3 hold 3, no custom groups; SDC = v22.1 APR SDC (2.900, unc 0.1, propagated), latency.sdc empty')
for name, token in (('summaryReport.rpt', f'Total area of Chip: {rep} um^2'), ('SCE.geom.rpt', 'No DRC violations were found'),
                    ('SCE.antenna.rpt', 'No Violations Found'), ('SCE.conn.rpt', 'Found no problems or warnings.')):
    require(token in files[RPT + name].read_text(), name)
require({'n_inst: 28', 'n_overlap_pairs: 0', 'n_leaf_into_macro: 0', 'NOOVERLAP: PASS'} <= set(files[RPT + 'Q25_nooverlap.rpt'].read_text().splitlines()), 'Q25 rpt')
for suf in ('', '_hold'):
    txt = files[RPT + 'SCE_postRoute' + suf + '.summary'].read_text()
    wns, tns = [D(re.search(k + r' \(ns\):\|\s*([-\d.]+)', txt)[1]) for k in ('WNS', 'TNS')]
    require(wns >= 0 and tns == 0, 'APR timing ' + suf)
    print('APR', suf or 'setup', 'WNS', wns, 'TNS', tns)
for f in ('SCE_pr.sdf', 'SCE_pr.v'):
    require(fsha(files['05_POST/' + f]) == fsha(pkg / 'chk' / f), f)
require(fsha(files[APR + 'SCE.gds']) == fsha(pkg / 'chk/SCE.gds'), 'gds')
# 6. tar, manifest, extraction round trip
ar = s / f'team055_final_{TAG}_{PS}.tar.gz'
def mode_(h):
    h.mode = 0o755 if h.isdir() else 0o644; h.uid = h.gid = 0; h.uname = h.gname = ''
    return h
with tarfile.open(ar, 'x:gz', compresslevel=5) as a:
    a.add(t, arcname='team055_final', filter=mode_)
tsha = fsha(ar)
(s / 'TAR.sha256').write_text(f'{tsha}  {ar.name}\n')
src = lambda k: 'v22.1' if k in ref and sha(ref[k]) == fsha(files[k]) else ('spec' if k == SPEC else SRC)
(s / f'{TAG.upper()}_MANIFEST.sha256').write_text(
    f'# {TAG} a14c 8650-lt15 97r {SRC} {per} ns {CYCLES} cycles die {area} um^2 AT {at} tar SHA256 {tsha}\n'
    + ''.join(f'{fsha(f)}  {f.stat().st_size}  {src(k)}  {k}\n' for k, f in files.items()))
with tarfile.open(ar) as a:
    a.extractall(s / 'extract', filter='data')
ex = s / 'extract/team055_final'
require({p.relative_to(ex).as_posix() for p in ex.rglob('*') if p.is_file()} == set(files), 'extract set')
require(all(fsha(ex / k) == fsha(f) for k, f in files.items()), 'extract content')
dirs = {p.relative_to(ex).as_posix() for p in ex.rglob('*') if p.is_dir()}
print('Tar', ar, 'SHA256', tsha, 'files', len(files), 'directories', len(dirs) + 1)
print('Extraction matches, no links, no pathgroup.sdc, contiguous vbin shards', len(idx))
print('SDF', fsha(files['05_POST/SCE_pr.sdf']), 'netlist', fsha(files['05_POST/SCE_pr.v']), 'gds', fsha(files[APR + 'SCE.gds']))
print(f'PASS static archive audit. {CYCLES} cycles x {per} = {duration:.2f} ns, die (DEF DIEAREA) {area} um^2, AT {at}')
