"""Cross-check each expanded SRAM label against the DEF at its ICV origin."""
import os,re,gzip
from collections import defaultdict,Counter
from pathlib import Path
NM=int(os.environ.get("NSRAM","32"))  # macro count of the design
def verify(def_file,net_file,reported,schematic):
 if not __debug__:raise ValueError('assertions required')
 expected={f'{t}[{j}]' for t,w in [('A',10),('D',8),('Q',8)] for j in range(w)}|{'CEN','WEN','CLK','VDD','VSS'}
 assert Counter(schematic)==Counter(expected)
 text=Path(def_file).read_text()
 assert 'UNITS DISTANCE MICRONS 2000 ;' in text
 loc={}
 for n,x,y,o in re.findall(r'(?m)^- (\S+) sram_1024x8_t13 .*?\( (\d+) (\d+) \) (\w+)',text):
  assert o in ('FS','N')
  # The routed 98-row DB macro height is 241.93 um, including its ring.
  loc[int(x),int(y)+(483860 if o=='FS' else 0),int(o=='FS')]=n
 assert len(loc)==NM and len(set(loc.values()))==NM
 pins={}; macros=set(loc.values())
 for rec in text.split('\nNETS ',1)[1].split('\nEND NETS',1)[0].split('\n- ')[1:]:
  for cell,pin in re.findall(r'\( (\S+) (\S+) \)',rec.split('+',1)[0]):
   if cell not in macros: continue
   assert (cell,pin) not in pins
   pins[cell,pin]=rec.split()[0]
 assert len(pins)==29*NM,len(pins)
 s=re.sub(r'\n\+\s*',' ',gzip.open(net_file,'rt').read())
 p=re.search(r'(?mi)^\.subckt sram_1024x8_t13 (.+)',s)[1].split()
 assert Counter(p)==Counter(reported) and len(p)==len(set(p))
 names=[]
 for t in p:
  m=re.fullmatch(r'ICV_\d+_(.+)',t);assert m,t
  names.append(m[1])
 assert set(names)==expected and all(1<=n<=(4 if k in ('VSS','VDD') else 3) for k,n in Counter(names).items())
 used=Counter(); chosen=defaultdict(list); matched=set(); net={};rev={}
 for line in s.splitlines():
  if not line.startswith('X') or ' sram_1024x8_t13 $T=' not in line:continue
  vals,xy=line.split(' sram_1024x8_t13 $T=')
  x,y,mirror,rot=xy.split()[:4]; assert rot=='0'
  cell=loc[round(float(x)*2000),round(float(y)*2000),int(mirror)]
  assert cell not in matched; matched.add(cell)
  row=vals.split()[1:]; assert len(row)==len(p)
  live=defaultdict(list)
  for t,k,g in zip(p,names,row):
   if g.startswith('_GENERATED_'):continue
   used[t]+=1;live[k].append(g);chosen[t].append(cell)
  assert set(live)==expected
  for k,vs in live.items():
   if k in ('VSS','VDD'):
    assert set(vs)=={k}
    continue
   assert len(vs)==1,(cell,k,vs)
   v=vs[0]; n=pins[cell,k]
   assert net.setdefault(n,v)==v and rev.setdefault(v,n)==n,(cell,k,v,n)
 assert len(matched)==NM and set(p)==set(used)
 counts=Counter(names)
 lines=['logical\taliases\tactive_instances_per_alias\tICV_labels\tbanks_per_alias']
 for k in sorted(counts):
  aliases=[t for t,x in zip(p,names) if x==k]
  lines.append('\t'.join([k,str(len(aliases)),','.join(str(used[t]) for t in aliases),','.join(aliases),' | '.join(','.join(c.split('__')[0][2:] for c in chosen[t]) for t in aliases)]))
 report=f'31 schematic ports, {len(p)} ICV aliases. {NM}/{NM} macros, {29*NM}/{29*NM} unique live signal connections, {len(net)} SRAM-touching nets partition-identical in DEF and ICV, {2*NM}/{2*NM} PG checks. Unused alias slots are _GENERATED_.'
 return report,'\n'.join(lines)+'\n'
