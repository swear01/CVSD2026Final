import re,sys,collections
# hot.py paths.rpt : weak data cells shared by violating reg2reg paths, ranked by summed negative slack
f=sys.argv[1]; C=collections.defaultdict(lambda:[0,0,None,0,0]); paths=[]
cur=None
for l in open(f):
    m=re.match(r'Path \d+:',l)
    if m: cur={'cells':[],'data':True,'io':'External' in l}; paths.append(cur); continue
    if cur is None: continue
    if l.startswith('Endpoint'): cur['ep']=l.split()[1]
    if l.startswith('Beginpoint'): cur['bp']=l.split()[1]
    if l.startswith('= Slack Time'): cur['s']=float(l.split()[-1])
    if 'Other End Path' in l: cur['data']=False
    if cur['data'] and l.lstrip().startswith('|'):
        a=[x.strip() for x in l.strip().strip('|').split('|')]
        if len(a)>=9 and '->' in a[3]:
            cur['cells'].append((a[0],a[1],float(a[5] or 0),float(a[6] or 0),float(a[7] or 0)))
P=[p for p in paths if not p['io'] and p.get('s',1)<0 and '/' in p['ep']]
for p in P:
    st=next((i for i,c in enumerate(p['cells']) if c[0]==p['bp'].split('/')[0]),None)
    if st is None: continue
    for c in p['cells'][st+1:]:
        x=C[c[0]]; x[0]+=1; x[1]+=p['s']; x[2]=c[1]; x[3]=max(x[3],c[3]); x[4]=max(x[4],c[4])
print(len(P),'viol r2r',round(sum(p['s'] for p in P),3))
for k,v in sorted(C.items(),key=lambda t:t[1][1])[:int(sys.argv[2])]: print(f"{k:28s}{v[2]:12s} n{v[0]:3d} sum{v[1]:7.3f} slew{v[3]:.2f} d{v[4]:.2f}")
print(); 
for p in sorted(P,key=lambda p:p['s'])[:int(sys.argv[3])]: print(p['s'],p['bp'],p['ep'],' '.join(f"{c[0]}:{c[1]}:{c[4]:.2f}" for c in p['cells'][[c[0] for c in p['cells']].index(p['bp'].split('/')[0]):]))
