#!/usr/bin/env python3
"""mksyn.py OUTDIR PERIOD [RETIME=0|1 RT_ITERS=6 UNC=0.1 CRIT0=0.40 CRIT=0.05 QUICK=0 HIER=0 CG=1 "NOMERGE=icen_reg*" BLKGRP=0 ICGE=0 OPTA=0 CORES=n]
Writes OUTDIR/{syn.tcl,SCE_dc.sdc,flist.sv} in the form the TA allows: the TA v3 syn.tcl byte for byte, only the lines between
'YOU CAN ONLY MODIFY HERE' and 'END MODIFIABLE' replaced by the commands of v7/syn/syn_v7.tcl with fixed values; SDC = TA v3 with only CYCLE set.
At the end both scripts are run with stub commands (trace.tcl) and must give the same recipe; if syn_v7.tcl changed, this stops: update this file.
ICGE=0.35: during the incremental compiles the clock-gate enable pins must arrive 0.35 ns earlier (temporary set_max_delay, icge.tcl; proofs "ICGE STRICTER" and "ICGE REMOVED" in the DC log).
OPTA=1: optimize_netlist -area after the last incremental compile, before the hold step (TA #998349, #981740).
ICGE and OPTA exist only here, so the comparison with syn_v7.tcl is made without their lines. Same knob names and defaults as run_syn.sh. Use the knobs of the run that won (they are in its DONE file)."""
import os, re, shutil, subprocess, sys
from pathlib import Path
here = Path(__file__).resolve().parent; root = here.parents[2]
out = Path(sys.argv[1]); per = sys.argv[2]; k = dict(RETIME='0', RT_ITERS='6', UNC='0.1', CRIT0='0.40', CRIT='0.05', QUICK='0', HIER='0', CG='1', NOMERGE='icen_reg*', BLKGRP='0', ICGE='0', OPTA='0', CORES='')
for a in sys.argv[3:]:
    n, v = a.split('=', 1); n = {'MAXCORES': 'CORES'}.get(n, n)
    if n not in k: sys.exit(f'unknown knob {n}')
    k[n] = v
if float(k['UNC']) < 0.1: sys.exit('UNC below the TA value 0.1 would relax the constraint')
icge = float(k['ICGE'])
if icge and (not 0 < icge < float(per)/2 or k['QUICK'] == '1' or k['CG'] != '1'): sys.exit('ICGE needs a positive margin below half the period, CG=1 and QUICK=0')
if k['OPTA'] not in ('0', '1') or (k['OPTA'] == '1' and k['QUICK'] == '1'): sys.exit('OPTA is 0 or 1 and needs QUICK=0')
cg = (' -gate_clock' if k['CG'] == '1' else '') + (' -no_autoungroup' if k['HIER'] == '1' else '')
s = []
if k['CORES']: s += [f'set_host_options -max_cores {k["CORES"]}']
s += ['uniquify']
if k['CG'] == '1':
    s += ['set_dont_use [get_lib_cells */TLATNTSCA*]',
          'set_clock_gating_style -sequential_cell latch -positive_edge_logic {integrated:TLATNCAX12} -control_point none -minimum_bitwidth 4 -max_fanout 32']
s += ['set nog [get_cells -quiet -hierarchical -filter "full_name=~u_meet/* && is_sequential==true"]',
      'if {[sizeof_collection $nog]} {set_clock_gating_objects -exclude $nog}',
      '# duplicated launch flip-flops stay separate, one per SRAM (TA #998922)',
      'foreach g {%s} { set c [get_cells -quiet -hierarchical $g]; if {[sizeof_collection $c]} {set_register_merging $c false}; puts "NOMERGE $g [sizeof_collection $c]" }' % k['NOMERGE'],
      'set_fix_multiple_port_nets -all -buffer_constants [get_designs *]',
      f'set_critical_range {k["CRIT0"]} [current_design]',
      '# stricter setup uncertainty during compile only, back to the course value below (TA A51, A75)',
      f'set_clock_uncertainty -setup {k["UNC"]} [get_clocks i_clk]']
if k['BLKGRP'] == '1':
    s += ['# one path group per block during compile: priority only, removed before the reports (TA #999695)',
          'set blk {u_bt u_meet u_dp}',
          'foreach b $blk { set q [filter_collection [all_registers -edge_triggered] "full_name=~$b/*"]',
          '  set d [get_pins -quiet -of_objects $q -filter "direction==in"]; puts "GROUP $b regs [sizeof_collection $q] pins [sizeof_collection $d]"',
          f'  group_path -name g_$b -to $d -critical_range {k["CRIT0"]} }}']
if k['QUICK'] == '1': s += ['compile_ultra' + cg]
else:
    n = int(k['RT_ITERS']); s += [f'compile_ultra{cg} -timing_high_effort_script', '@ICGE_ON']
    if k['RETIME'] == '1': s += ['compile_ultra -incremental -retime'] * n + [f'set_critical_range {k["CRIT"]} [current_design]'] + ['compile_ultra -incremental -retime'] * n
    else: s += [f'set_critical_range {k["CRIT"]} [current_design]', 'compile_ultra -incremental']
    s += ['compile_ultra -incremental -area_high_effort_script', '@OPTA']
src = (root / 'v7/syn/syn_v7.tcl').read_text()
m = re.search(r'^proc v7_hold \{\} \{\n.*?^\}\n', src, re.M | re.S)
if not m: sys.exit('proc v7_hold not found in syn_v7.tcl')
s += ['# hold on paths from ungated to clock-gated flops: stricter than the course check, removed before the reports (TA A44, A154)'] + m[0].rstrip().split('\n')
s += ['v7_hold', 'compile -incremental_mapping -only_hold_time', 'reset_path -from [all_registers] -to [all_registers]', 'set_clock_uncertainty 0.1 [get_clocks i_clk]', '@ICGE_OFF']
if k['BLKGRP'] == '1': s += ['foreach b $blk { remove_path_group g_$b }']
A, B = '### YOU CAN ONLY MODIFY HERE ###\n', '### END MODIFIABLE ###\n'
ta = (here / 'ta_v3_syn.tcl').read_text(); h, r = ta.split(A); _, t = r.split(B)
out.mkdir(parents=True, exist_ok=True); base = [x for x in s if not x.startswith('@')]; (out / 'syn.tcl').write_text(h + A + '\n'.join(base) + '\n' + B + t)  # compared below, then the ICGE and OPTA lines are added
sdc = (root / 'v7/syn/SCE_dc.sdc').read_text(); new, c = re.subn(r'^(set CYCLE +)[0-9.]+', rf'\g<1>{per}', sdc, count=1, flags=re.M)
if c != 1: sys.exit('CYCLE line')
(out / 'SCE_dc.sdc').write_text(new); (out / 'flist.sv').write_text('// Include all the RTL files in 01_RTL/\n`include "../01_RTL/SCE.v"\n')
if not shutil.which('tclsh'): sys.exit('tclsh missing: recipe not compared with syn_v7.tcl')
env = {a: b for a, b in os.environ.items() if a not in k and a != 'MAXCORES'} | {a: b for a, b in k.items() if a != 'CORES'}
def trace(f):
    p = subprocess.run(['tclsh', here / 'trace.tcl', f], env=env, capture_output=True, text=True)
    if p.returncode: sys.exit(f'{f}: {p.stderr}')
    return p.stdout.splitlines()
a, b = trace(out / 'syn.tcl'), trace(root / 'v7/syn/syn_v7.tcl')
if a != b:
    import difflib; (out / 'syn.tcl').rename(out / 'syn.tcl.MISMATCH')
    sys.exit('recipe differs from syn_v7.tcl:\n' + '\n'.join(difflib.unified_diff(a, b, 'mksyn', 'syn_v7', lineterm='')))
if icge or k['OPTA'] == '1':
    rep = {'@ICGE_ON': (here / 'icge.tcl').read_text().rstrip().split('\n') + [f'icge_on {k["ICGE"]}'], '@ICGE_OFF': ['icge_off']} if icge else {'@ICGE_ON': [], '@ICGE_OFF': []}
    rep['@OPTA'] = ['optimize_netlist -area'] if k['OPTA'] == '1' else []
    (out / 'syn.tcl').write_text(h + A + '\n'.join(y for x in s for y in rep.get(x, [x])) + '\n' + B + t)
print(f'OK {out} period {per} knobs {k}')
