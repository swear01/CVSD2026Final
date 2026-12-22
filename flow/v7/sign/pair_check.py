# pair_check.py <final netlist SCE_pr.v> <out/ck_cts.txt> <first second | none> [final.dat/SCE.mode]: clock rules of the final netlist, one PASS / FAIL line each
#   ck_cts.txt = "instance master" of every clock-tree cell, written right after CTS + insertion. "none" = plain tree without inserted pairs.
import re,sys,glob
net,ck,pair,mode=sys.argv[1],sys.argv[2],sys.argv[3],(sys.argv[4:]+[None])[0]
t=re.sub(r"//[^\n]*|/\*.*?\*/","",open(net).read(),flags=re.S); M={}
OUT={"Y","Q","QN","ECK","S","CO"}
for m in re.finditer(r"\bmodule\s+(\S+)\s*\((.*?)\);(.*?)\bendmodule",t,re.S):
    b=m[3]; ins=[(x[1],x[2].strip().lstrip("\\"),dict(re.findall(r"\.(\w+)\s*\(((?:[^()]|\([^()]*\))*)\)",x[3])))
        for x in re.finditer(r"(?:^|;)\s*([A-Za-z_]\w*)\s+(\\\S+\s|[A-Za-z_]\w*)\s*\((\s*\..*?)\)\s*(?=;)",b,re.S)]
    M[m[1]]=(ins,re.findall(r"\bassign\s+([^=;]+?)\s*=\s*([^;]+?)\s*;",b))
par={}
def f(x):
    while par.setdefault(x,x)!=x: par[x]=par[par[x]]; x=par[x]
    return x
nm=lambda e: re.sub(r"\s+","",e).lstrip("\\")
C={}
def walk(mod,p):
    ins,asg=M[mod]
    for l,r in asg:
        if "{" not in l+r and "'" not in r: par[f(p+nm(l))]=f(p+nm(r))
    for c,i,pins in ins:
        if c in M:
            for a,e in pins.items():
                if e.strip() and "{" not in e and "'" not in e: par[f(p+i+"/"+a)]=f(p+nm(e))
            walk(c,p+i+"/")
        else: C[p+i]=(c,{a:p+nm(e) for a,e in pins.items() if e.strip() and "{" not in e and "'" not in e})
walk("SCE",""); drv={}; load={}
for i,(c,pins) in C.items():
    if c.startswith("ANTENNA"): continue
    for a,n in pins.items(): (drv if a in OUT else load).setdefault(f(n),[]).append((i,a))
S=[i for i,(c,_) in C.items() if c=="sram_1024x8_t13"]
def show(ok,name,txt): print(("PASS " if ok else "FAIL ")+name+": "+txt)
INV=re.compile(r"^((CLK)?INV|NOR2)X")
def one(n,i): return {x for x,_ in load.get(f(n),[])}=={i}
def tied(i): c,p=C[i]; return not c.startswith("NOR2") or f(p.get("A","?"))==f(p.get("B","??"))
def up(n): d=drv.get(f(n),[]); return d[0][0] if len(d)==1 else None
L=dict(l.split() for l in open(ck) if l.strip())
# (a) one own pair per SRAM CLK pin
if pair=="none": show(True,"clock pair rule","plain tree, no inserted pair")
else:
    P=pair.split(); bad=[]; used=set()
    for s in S:
        e=None; b=up(C[s][1]["CLK"]); a=up(C[b][1]["A"]) if b and INV.match(C[b][0]) else None
        if not a or not INV.match(C[a][0]): e="no pair"
        elif [C[a][0],C[b][0]]!=P: e=f"types {C[a][0]} {C[b][0]}"
        elif not tied(a) or not tied(b): e="NOR2 inputs not tied"
        elif not one(C[b][1]["Y"],s) or not one(C[a][1]["Y"],b): e="pair drives something else"
        elif a in used or b in used: e="shared"
        elif a not in L or b not in L: e=f"not in the clock list after insertion {a} {b}"
        used|={a,b}
        if e: bad.append(f"{s} {e}")
    ex=[i for i in C if "V7_PAIR_" in i and i not in used] if any("V7_PAIR_" in i for i in used) else []
    show(len(S)>0 and not bad and not ex,"clock pair rule",f"{len(S)-len(bad)} of {len(S)} SRAM CLK pins with their own pair {pair}, {len(ex)} extra pair cells "+"; ".join(bad[:4]))
# (b) clock cells unchanged since CTS + insertion; new ones listed
fin=set(); st=[f("i_clk")]; seen=set()
while st:
    n=st.pop()
    if n in seen: continue
    seen.add(n)
    for i,a in load.get(n,[]):
        c,pins=C[i]
        if i in fin or c.startswith("sram") or "FF" in c or (c.startswith("TLAT") and a not in("CK","E")) : continue
        if c.startswith("TLAT") and a=="E": continue
        fin.add(i)
        for o in OUT&set(pins): st.append(f(pins[o]))
# --- end of clock walk
def clock_cells(fn):   # {instance: type} of all cells on the clock tree of another netlist
    q=dict(re_=re,sys=sys,glob=glob); src=open(os.path.abspath(__file__)).read(); src=src[:src.index("# --- end of clock walk")].replace("sys.argv[1],sys.argv[2],sys.argv[3],(sys.argv[4:]+[None])[0]",repr(fn)+',"/dev/null","none",None')
    import io,contextlib
    with contextlib.redirect_stdout(io.StringIO()): exec(src,q)
    return {k:q["C"][k][0] for k in q["fin"]}
import os
od=os.path.dirname(os.path.abspath(ck)); logs=[x for x in glob.glob(os.path.join(od,"..","apr.log*")) if "logv" not in x]; logs.sort(key=lambda x:(x.endswith("apr.log"),x))
A=[l for x in logs for l in open(x,errors="ignore").read().split("\n") if l.startswith("<CMD>")]
def pos(n): return max([k for k,l in enumerate(A) if l.startswith("<CMD> saveNetlist out/"+n)],default=-1)
# start = the later of the netlist save after CTS and the last pair connection (6f106ae6); a run resumed after CTS has neither and is read completely
b0=max([k for k,l in enumerate(A) if l.startswith("<CMD> saveNetlist out/st_cts.v")][:1]+[k for k,l in enumerate(A) if re.match(r"<CMD> attachTerm \S+ CLK V7_PAIR_\d+_o",l)][:len(S)][-1:]+[-1])
now={i:C[i][0] for i in fin}; prev=dict(L); lo=b0; src=[]; bad=[]; allc=set(L)|set(now); names=[]
for n in ("st_ctsopt.v","st_route.v","st_pr.v",os.path.basename(net)):
    k=pos(n); cur=now if n==os.path.basename(net) else (clock_cells(os.path.join(od,n)) if k>=0 and os.path.exists(os.path.join(od,n)) else None)
    if cur is None: continue
    if k<0: k=len(A)
    d=[f"{i} {prev.get(i,'(new)')} -> {cur.get(i,'(gone)')}" for i in sorted(set(prev)|set(cur)) if prev.get(i)!=cur.get(i)]; allc|=set(cur)
    opt=[l[6:60] for l in A[lo+1:k] if re.match(r"<CMD> optDesign\b",l)]
    if d and not opt: bad.append(f"{len(d)} changes before {n} without an optimiser step, e.g. {d[0]}")
    fam=lambda m: re.sub(r"X(\d+|L)$","",m); of=[i for i in prev if i in cur and fam(prev[i])!=fam(cur[i])]
    if of: bad.append(f"{len(of)} cells changed to another family before {n}, e.g. {of[0]} {prev[of[0]]} -> {cur[of[0]]}")
    src+=[f"{x}   [{opt[0] if opt else 'NO OPTIMISER STEP'}, before {n}]" for x in d]; names.append(f"{n} {len(d)}"); prev=cur; lo=max(lo,k)
hand=[l[6:90] for l in A[b0+1:] if re.match(r"<CMD> (eco(ChangeCell|AddRepeater|DeleteRepeater|SwapSpareCell)|addInst|deleteInst|attachTerm|detachTerm|addModulePort|connectPin)\b",l) and any(w.strip("{}").split("/CK")[0].split("/A")[0] in allc or w.strip("{}") in allc for w in l.split()[2:])]
if not logs: bad.append("no apr.log")
if pair!="none" and b0<0: bad.append("no start marker in any apr.log")
try: open(os.path.join(od,"ck_changes.txt"),"w").write("\n".join(src)+"\n"); w="listed in out/ck_changes.txt"
except OSError: bad.append("cannot write out/ck_changes.txt"); w="not listed"
show(not hand and not bad,"no clock cell changed by hand",f"{len(logs)} logs read, {len(hand)} manual changes on clock cells after CTS {hand[:3]}; {len(L)} clock cells after CTS, {len(now)} at the end, {len(src)} changes by the optimiser {w} ({', '.join(names)}) "+"; ".join(bad))
nl=[i for i in fin if not any(load.get(f(C[i][1][o])) for o in OUT&set(C[i][1]))]
show(not nl,"no clock cell without load",f"{len(nl)} "+" ".join(nl[:4]))
if mode:
    x=open(mode).read(); v={k:re.findall(r"(?:opt_%s_target_slack|-%sTargetSlack)\s+\{?([-\d.]+)"%(k,k),x) for k in("setup","hold")}
    show(all(all(float(y)==0 for y in w) for w in v.values()),"slack targets removed (A48)",f"setup {v['setup'] or 'default 0'} hold {v['hold'] or 'default 0'}")
