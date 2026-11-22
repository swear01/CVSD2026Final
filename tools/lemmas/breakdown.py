import re,sys,collections
lib=open(sys.argv[1]).read(); area={}
for m in re.finditer(r'cell\s*\(\s*"?(\w+)"?\s*\)\s*\{(.*?)area\s*:\s*([\d.]+)',lib,re.S): area[m.group(1)]=float(m.group(3))
net=open(sys.argv[2]).read()
seq=collections.Counter(); comb=collections.Counter(); tot=collections.Counter()
for m in re.finditer(r'^\s*([A-Z][A-Z0-9]+)\s+(\\?\S+)\s*\(',net,re.M):
    c,inst=m.group(1),m.group(2)
    if c not in area: continue
    a=area[c]; kind='seq' if re.match(r'(DFF|SDFF|EDFF|TLAT|DFFTR|DFFHQ|DFFN)',c) else 'comb'
    fam=re.sub(r'^\\','',inst); fam=re.sub(r'(_reg|\[|_\d+_).*','',fam) if kind=='seq' else 'comb'
    (seq if kind=='seq' else comb)[fam]+=a; tot[kind]+=a
print({k:round(v) for k,v in tot.items()})
for f,a in seq.most_common(30): print(f"{f:14s} {a:9.0f}")
