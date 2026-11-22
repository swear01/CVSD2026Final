import sys; sys.path.insert(0,'.')
from nlsweep import seams, H
from bidir import model
def model2(S, NL, mode):
    rows_alive=[[True]*188 for _ in range(H)]; pend=[[] for _ in range(H)]
    off=0; w=188; rd=wr=0
    def add(seam):
        for i in range(H):
            k=-1
            for sc,a in enumerate(rows_alive[i]):
                if a:
                    k+=1
                    if k==seam[i]: rows_alive[i][sc]=False; pend[i].append(sc); break
    add(S[0])
    for p in range(1,32):
        rd += H*((off+w-1)//24 - off//24 + 1)
        if len(pend[0])==NL:
            nw=w-NL
            cl=sum((off+nw-1)//24 - (off+min(pend[i]))//24 + 1 for i in range(H))
            cr=sum((off+max(pend[i]))//24 - (off+NL)//24 + 1 for i in range(H))
            right = (mode==1 and cr<cl)
            if right: wr+=cr; off+=NL
            else: wr+=cl
            w=nw; rows_alive=[[True]*nw for _ in range(H)]; pend=[[] for _ in range(H)]
        add(S[p])
    return rd,wr
t={}
for n in ["IMG00","IMG01"]:
    S=seams(n)
    for m in [0,1]:
        rd,wr=model2(S,4,m); t[(n,m)]=rd+wr; print(n,"passdir",m,"rd",rd,"wr",wr,"sum",rd+wr)
print("delta PAT2+PAT5", sum(t[(n,1)]-t[(n,0)] for n in ["IMG00","IMG01"]))
