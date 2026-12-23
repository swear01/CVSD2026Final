# called by xmargin.sh: <sdf> <prefix> <period>
import re,sys,collections
sdf,o,P=sys.argv[1],sys.argv[2],float(sys.argv[3]); S={}; i=""
for l in open(sdf):
    s=l.strip()
    if s.startswith("(INSTANCE"): i=s[9:].strip().rstrip(")").strip()
    elif s.startswith("(SETUPHOLD"):
        m=re.match(r"\(SETUPHOLD \((pos|neg)edge (\S+)\) \(\w+ \S+\) \(([-\d.:]+)\)",s)
        if m: S[(i+"/"+m[2],m[1])]=float(m[3].split(":")[-1])
T=collections.defaultdict(dict)
for e in("rise","fall"):
    for l in open(o+"."+e):
        c=l.rstrip("\n").split("\t"); T[c[2]][e]=(float(c[0]),c[1])
R=[]; miss=0
for p,t in T.items():
    if (p,"pos") not in S or (p,"neg") not in S: miss+=1; continue
    r,f=S[(p,"pos")],S[(p,"neg")]; c=[]
    # an X can arrive as late as either edge and is checked with either limit (0 -> X like a rise, 1 -> X like a fall)
    if "rise" in t: c+=[(t["rise"][0]-max(0,f-r),t["rise"][0],max(0,f-r),t["rise"][1],"1->X")]
    if "fall" in t: c+=[(t["fall"][0]-max(0,r-f),t["fall"][0],max(0,r-f),t["fall"][1],"0->X")]
    m=min(c); R.append((m[0],p)+m[1:])
R.sort()
with open(o+".txt","w") as f:
    print("X_margin pin STA_slack setup_difference startpoint change",file=f)
    for r in R: print("%.3f %s %.3f %.3f %s %s"%r,file=f)
B=lambda p: "dp/key,cost,M arrays" if re.match(r"u_dp/u_(k|m|p)[fg][/_]",p) else "dp" if p.startswith("u_dp") else "meet" if p.startswith("u_meet") else "bt" if p.startswith("u_bt") else "SRAM" if re.match(r"(IMG|WAL|PTR)",p) else "top"
neg=[r for r in R if r[0]<0]; c=collections.Counter(B(r[1]) for r in neg)
for b in sorted({B(r[1]) for r in R}): q=[r for r in R if B(r[1])==b]; print("  %-22s pins %5d  short %3d  worst %+.3f %s"%(b,len(q),c[b],q[0][0],q[0][1]))
if miss: print("  pins without both limits in the SDF:",miss)
print("XMARGIN %s period %.2f: %d pins predicted short if an X reaches them, worst %+.3f %s; list %s.txt"%("PASS" if not neg else "CHECK",P,len(neg),R[0][0],R[0][1],o))
sys.exit(bool(neg))
