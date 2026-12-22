"""report.py RUNDIR: summary of the logs of regress.sh; exit 1 on any failure. A process that died (assert, crash, timeout) counts as a failure of the first line it did not finish."""
import collections, glob, re, sys
W = sys.argv[1]; bad = 0; tot = collections.OrderedDict()
for b in ('base', 'rnd', 'xprop', 'latch', 'inj', 'rst', 'porx', 'porr', 'cov', 'gate'):
    parts = sorted(glob.glob(f'{W}/part.{b}.*'))
    if not parts: continue
    n = p = 0; cyc = []; kinds = collections.Counter(); shown = 0; passes = 0
    for q in parts:
        want = [l.split() for l in open(q)]; pre = []; k = 0
        for l in open(q.replace('/part.', '/log.'), errors='replace'):
            if l.startswith('RUN '):
                a = l.split(); st = next((x for x in a if x.startswith(('PASS', 'FAIL'))), 'FAIL'); n += 1
                if st.startswith('PASS'):
                    p += 1
                    if st == 'PASS' and a[2:4] == ['32', '0']: cyc.append(int(a[9].split('=')[1]))
                else:
                    kinds[st] += 1
                    if shown < 6:
                        shown += 1; print(f'{b} {st}: ' + ' '.join(a[1:8])); print(''.join('   ' + x for x in pre[:6]), end=''); print('   ' + ' '.join(a[9:]))
                pre = []; k += 1
            elif l.startswith('  ') and 'V C S' not in l and len(pre) < 20: pre.append(l)
        if k < len(want): kinds['DIED'] += 1; print(f'{b} DIED at: ' + ' '.join(want[k]) + '   log ' + q.replace('/part.', '/log.')); print(''.join('   ' + x for x in pre[:4]), end='')
    bad += sum(kinds.values())
    print(f'{b:6s} runs {n:5d}  pass {p:5d}  fail {dict(kinds) if kinds else 0}' + (f'   32 seams without gaps: mean {sum(cyc)/len(cyc):.0f} max {max(cyc)} cycles' if cyc else ''))
o = [open(f).read().split() for f in sorted(glob.glob(f'{W}/res.official.*'))]
if o:
    c = {x[1]: int(x[4]) for x in o if len(x) > 4}; ok = sum(x[2] == 'PASS' for x in o if len(x) > 2); bad += len(o) - ok
    print(f'official pass {ok}/{len(o)}  ' + ' '.join(f'{k} {v}' for k, v in c.items()) + f'   PAT2+PAT5 {c.get("PAT2", 0) + c.get("PAT5", 0)}')
mx = [int(l.split()[1]) for f in glob.glob(f'{W}/log.*') for l in open(f, errors='replace') if l.startswith('MAXWFN')]
if mx: print('largest wall FIFO fill', max(mx), dict(sorted(collections.Counter(mx).items())))
ev = collections.Counter()
for f in glob.glob(f'{W}/log.*'):
    for l in open(f, errors='replace'):
        if l.startswith('EVT '): ev[l.split()[1]] += int(l.split()[2])
if ev: print('events: ' + '  '.join(f'{k} {v}' for k, v in sorted(ev.items())))
sys.exit(bad > 0)
