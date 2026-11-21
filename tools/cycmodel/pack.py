import math, pickle
H=128
def run(S, NL, packed):
    w_img=188; pend=[]  # pend: list of per-row stored columns (stored coords)
    alive=[[True]*188 for _ in range(H)]
    rd=wr=0
    def add(seam):
        cols=[]
        for i in range(H):
            k=-1
            for sc,a in enumerate(alive[i]):
                if a:
                    k+=1
                    if k==seam[i]: c=sc; break
            alive[i][c]=False; cols.append(c)
        pend.append(cols)
    add(S[0])
    for p in range(1,32):
        # RTL read rule (Fable): nR = ceil((w+4)/24) on non-write passes; use stored width here
        rd += math.ceil(H*w_img/24) if packed else H*math.ceil(w_img/24)
        if len(pend)==NL:
            nw=w_img-NL
            if packed:
                # every pixel after the first deleted one (row 0's leftmost seam) moves: rewrite from that chunk to the end
                first = min(pend[k][0] for k in range(NL))      # row 0 leftmost pending column (linear address = col)
                wr += math.ceil(H*nw/24) - first//24
            else:
                nC=math.ceil(nw/24)
                for i in range(H): wr += max(0, nC - min(pc[i] for pc in pend)//24)
            for i in range(H): alive[i]=[True]*nw
            w_img=nw; pend=[]
        add(S[p])
    return rd, wr
for name in ["IMG00","IMG01"]:
    S=pickle.load(open(f"seams_{name}.pkl","rb"))
    for NL in [4,8,12,24,32]:
        a=run(S,NL,False); b=run(S,NL,True)
        print(f"{name} NL{NL:2d} aligned rd {a[0]} wr {a[1]} = {sum(a)} | packed rd {b[0]} wr {b[1]} = {sum(b)} | packed-aligned {sum(b)-sum(a)}")
