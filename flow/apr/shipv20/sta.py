from pathlib import Path
import gzip,re,sys,json
from decimal import Decimal
root=Path(sys.argv[1]); out=Path(sys.argv[2])
rows={}
for mode,ext in [('setup',''),('hold','_hold')]:
 f=root/f'SCE_postRoute{ext}.summary.gz'
 s=gzip.open(f,'rt').read()
 def get(key):
  vs=[line.split('|')[2].strip() for line in s.splitlines() if key+':' in line and line.startswith('|')]
  assert len(vs)==1,(f,key,vs)
  return Decimal(vs[0])
 w,t,n=get('WNS (ns)'),get('TNS (ns)'),get('Violating Paths')
 rows[mode]=dict(wns_ps=float(1000*w),tns_ps=float(1000*t),violations=int(n),met=w>=0 and t==0 and n==0)
rows['met']=all(v['met'] for v in rows.values())
out.write_text(json.dumps(rows,indent=2)+'\n')
print(rows)
if not rows['met']:raise SystemExit(11)
