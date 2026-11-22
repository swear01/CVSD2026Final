import sys, itertools; sys.path.insert(0,'.')
from nlsweep import seams, H
def run(S, NL, choice):
    alive=[[True]*188 for _ in range(H)]; pend=[[] for _ in range(H)]
    off=0; w=188; rd=wr=0; j=0
    def add(seam):
        for i in range(H):
            k=-1
            for sc,a in enumerate(alive[i]):
                if a:
                    k+=1
                    if k==seam[i]: alive[i][sc]=False; pend[i].append(sc); break
    add(S[0])
    for p in range(1,32):
        rd += H*((off+w-1)//24 - off//24 + 1)
        if len(pend[0])==NL:
            nw=w-NL
            if choice[j]: wr+=sum((off+max(pend[i]))//24 - (off+NL)//24 + 1 for i in range(H)); off+=NL
            else: wr+=sum((off+nw-1)//24 - (off+min(pend[i]))//24 + 1 for i in range(H))
            j+=1; w=nw; alive=[[True]*nw for _ in range(H)]; pend=[[] for _ in range(H)]
        add(S[p])
    return rd+wr
for n in ["IMG00","IMG01"]:
    S=seams(n); base=run(S,4,[0]*8)
    best=min((run(S,4,list(c)),c) for c in itertools.product([0,1],repeat=7))
    print(n,"base",base,"best",best[0],"delta",best[0]-base,best[1])
