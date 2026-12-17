# O3: + w160 golden (exp/o2/w160/ta6 + rtl307 strict.tsv candidate)
import collections,csv,re,sys,json
from pathlib import Path
if sys.argv[1]=='--stream':
    """Bound retained log size, classify every VCS timing check by latest edge."""
    from pathlib import Path
    from collections import Counter
    import re
    import sys

    log, summary, period = sys.argv[2:]
    cycle_ps = round(float(period) * 1000)
    reset = 4 * cycle_ps + 1000
    cutoff = 10 * cycle_ps
    tb_cutoff = None
    counts = Counter()
    totals, post, late = Counter(), Counter(), Counter()
    pending = None
    written = 0
    first = set()
    first_tb = None
    with Path(log).open('w') as out, Path(summary + '.first.tsv').open('w') as f:
        f.write('t_ps\tinstance\tcheck\n')
        for line in sys.stdin:
            if written < 2 * 1024 * 1024 or line.startswith('W2_') or any(
                key in line for key in ('SDF annotation', 'PASS!', 'FAIL!', 'Sim. Cycle:', 'Runtime exceeded', '$finish at')):
                out.write(line)
                written += len(line)
            if line.startswith('W2_CYCLE10 t_ps='):
                tb_cutoff = int(line.split('=')[1])
            if 'Timing violation in ' in line:
                if pending is not None:
                    counts['unparsed_tchk'] += 1
                pending = line.split('Timing violation in ',1)[1].strip()
                totals[pending] += 1
                counts['all_tchk'] += 1
            elif pending is not None and line.strip():
                stamps = [int(t) for t in re.findall(r':\s*(\d+)\s*(?=[,)])',line)]
                if not stamps:
                    counts['unparsed_tchk'] += 1
                else:
                    stamp = max(stamps)
                    if stamp > reset:
                        post[pending] += 1
                    if stamp > cutoff:
                        late[pending] += 1
                        if pending not in first:
                            f.write(f'{stamp}\t{pending}\t{line.strip()}\n')
                            f.flush()
                            first.add(pending)
                    if tb_cutoff is not None and stamp > tb_cutoff:
                        counts['after_tb_cycle10_tchk'] += 1
                        if first_tb is None:
                            first_tb = dict(t_ps=stamp, instance=pending, check=line.strip())
                            Path(summary+'.first_tb.json').write_text(json.dumps(first_tb,indent=2)+'\n')
                pending = None
    if pending is not None:
        counts['unparsed_tchk'] += 1
    counts['postreset_tchk'] = sum(post.values())
    counts['after10_tchk'] = sum(late.values())
    keys = ['all_tchk','unparsed_tchk','postreset_tchk','after10_tchk','after_tb_cycle10_tchk']
    Path(summary).write_text(''.join(f'{k} {counts[k]}\n' for k in keys))
    Path(summary+'.by_endpoint.tsv').write_text('instance\tall\tpostreset\tafter10\n'+''.join(
        f'{name}\t{n}\t{post[name]}\t{late[name]}\n' for name,n in totals.most_common()))
    sys.exit(0)
ps=int(sys.argv[3])
assert ps > 0 and ps % 20 == 0
d=Path(sys.argv[1]); pat=int(sys.argv[2])
s=(d/'sim.log').read_text(errors='replace')
assert len(re.findall('Doing SDF annotation .*Done',s))==1
counts={k:int(v) for k,v in map(str.split,(d/'counts.txt').read_text().splitlines())}
rows=list(csv.DictReader((d/'receivers.tsv').open(),delimiter='\t'))
per=collections.defaultdict(list)
for row in rows:
 per[row['source']].append(row['endpoint'].rsplit('/',1)[0])
assert set(per)=={f'{k}{i}' for k,n in [('IMG',192),('PTR',32)] for i in range(n)}
live={}
for l in s.splitlines():
 if not l.startswith('W2_LIVE '):continue
 _,q,ff,*ns=l.split()
 ck,x,x1,r,k,c=map(int,ns)
 assert 0<=c<=k<=r<=ck and (q,ff) not in live
 live[q,ff]=ck,c
assert set(live)=={(q,ff) for q in per for ff in per[q]},len(live)
def full(col):return sum(all(live[q,ff][col] for ff in per[q]) for q in per)
events=list(csv.DictReader((d/'counts.txt.by_endpoint.tsv').open(),delimiter='\t'))
ffnames={ff.replace('/','.') for q,ff in live}
qhits=sum(int(row['postreset']) for row in events if row['instance'].removeprefix('testbench.u_SCE.') in ffnames)
first=re.search(r'Timing violation in (\S+)\s*\n\s*([^\n]+)',s)
stamps=re.findall(r':\s*(\d+)\s*(?=[,)])',first[2]) if first else []
match=re.search(r'W2_MISMATCH t_ps=(\d+) word=(\d+)',s)
cyc=re.search(r'Sim. Cycle:\s*(\d+)',s)
# eco1550b/sim/shipfx/ta.txt and c307.txt, 007_Ap0lr_32.
design=sys.argv[4]
gold={'w160':{0:18464,2:42894,5:46338,7:50789},'a14c':{0:18464,2:42894,5:47132,7:50789},'v20':{0:18464,2:42894,5:48261,7:51168}}[design][pat]
func='PASS' if f'PAT{pat} PASS!' in s else 'FAIL' if f'PAT{pat} FAIL!' in s else 'TIMEOUT' if 'Runtime exceeded' in s else 'INCOMPLETE'
out=dict(pat=pat,functional=func,cycles=int(cyc[1]) if cyc else None,golden=gold,tchk=counts['all_tchk'],postreset=counts['postreset_tchk'],unparsed=counts['unparsed_tchk'],first_ps=max(map(int,stamps),default=None),first_endpoint=first[1] if first else None,first_check=first[2] if first else None,first_mismatch_ps=int(match[1]) if match else None,known_ck=full(0),known_reads=full(1),receivers=len(live),sram_postreset=qhits)
cycle10=re.search(r'W2_CYCLE10 t_ps=(\d+)', s)
progress=re.search(r'W2_PROGRESS accepted=(\d+) output_words=(\d+)', s)
assert progress and cycle10, 'missing observer receipts'
out.update(proxy='Ap0lr_32' if pat==7 else None, accepted=int(progress[1]), words=int(progress[2]), tb_cycle10_ps=int(cycle10[1]),
           after10=counts['after10_tchk'], period_ps=ps, after10_threshold_ps=10*ps, after_tb_cycle10=counts['after_tb_cycle10_tchk'])
assert out['after10']==sum(int(row['after10']) for row in events)
assert int(cycle10[1]) == 16*ps, 'unexpected TB cycle_cnt==10 timestamp'
tb_first=d/'counts.txt.first_tb.json'
assert tb_first.exists()==bool(out['after_tb_cycle10'])
out['first_after_tb_cycle10']=json.loads(tb_first.read_text()) if tb_first.exists() else None
late=next(csv.DictReader((d/'counts.txt.first.tsv').open(),delimiter='\t'),None)
assert bool(late)==bool(out['after10'])
if late: late['t_ps']=int(late['t_ps'])
out['first_after10']=late
out['design']=design
out['pass']=out['accepted']==6016 and out['words']==(5760 if pat==0 else 4992) and func=='PASS' and out['cycles']==gold and not out['after10'] and not out['unparsed'] and full(0)==full(1)==224
(d/'summary.json').write_text(json.dumps(out,indent=2)+'\n')
print(out)

sys.exit(0 if out['pass'] else 1)
