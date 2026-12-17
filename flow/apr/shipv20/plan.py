# O3 private copy of exp/a1/si/ship/plan.py (bus-bit Q nets for v20)
from audit_outputs import audit,library,LIB
import re
lib=library(LIB)
groups=audit('out/raw.v',lib)
for m,items in groups.items():
 miss=set(lib[1][m])-set().union(*(x.keys() for n,x in items))
 if not miss: continue
 assert miss=={'QN'},(m,miss)
 opt=[(len(x['Q'][1]),n.split('/')[-1],x['Q'][0]) for n,x in items if 'Q' in x and re.fullmatch(r'\w+',n.split('/')[-1]) and re.fullmatch(r'\w+(\[\d+\])*',x['Q'][0])]
 if len(opt)>1:
  _,name,q=min(opt)
  print('inv',name,m,q)
 else:
  assert len(items)==1 and len(opt)==1
  _,name,q=opt[0]
  typ=re.sub(r'X(\d+|L)$','',m)
  sizes=['XL','X1','X2','X4','X6','X8']
  candidates=[typ+t for t in sizes if typ+t in groups and sizes.index(t)<sizes.index(m[len(typ):]) and all(any(k in x for n,x in groups[typ+t]) for k in ('Q','QN'))]
  # O3 12/16: lone master with no complete smaller size -> join a smaller same-type group that itself gets an INV on QN (>=2 items)
  if not candidates: candidates=[typ+t for t in sizes if typ+t in groups and sizes.index(t)<sizes.index(m[len(typ):]) and len(groups[typ+t])>=2]
  if not candidates:
   # O3 12/16: no smaller target -> smallest LARGER same-type size whose group already uses Q and QN (same-function swap)
   up=[typ+t for t in sizes if typ+t in groups and sizes.index(t)>sizes.index(m[len(typ):]) and all(any(k in x for n,x in groups[typ+t]) for k in ('Q','QN'))]
   if up: candidates=[up[0]]; print('change',name,m,up[0]); continue
  if not candidates and re.fullmatch(r'EDFF(X\d|XL)',m):
   # O3 12/16 (MAIN A77 GO): lone plain-EDFF with no group to join -> DFFX1 + MXI2X1 feedback, output from QN
   print('dffmux',name,m,q); continue
  assert candidates,(name,m)
  print('change',name,m,candidates[-1])
