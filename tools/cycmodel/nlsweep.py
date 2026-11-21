import sys, math, pickle, os
sys.path.insert(0, "/Users/user/.agent-worktrees/cvsd-final/final/model")
import sce
H=128
def seams(name):
    f=f"seams_{name}.pkl"
    if os.path.exists(f): return pickle.load(open(f,"rb"))
    _, s = sce.carve(sce.load(sce.PAT/f"{name}_in.dat"), 32); pickle.dump(s,open(f,"wb")); return s
def model(S, NL, verbose=False):
    # stored rows keep pending columns; pend = seams not yet compacted
    stored=[list(range(188)) for _ in range(H)]   # stored col -> original id
    alive=[[True]*188 for _ in range(H)]
    w_img=188; pend=[]   # list of per-row stored columns of pending seams
    rd=wr=0
    # seam 1 found during input; passes p=1..31 find seams 2..32
    def add_pending(seam):
        cols=[]
        for i in range(H):
            # seam[i] is index among alive columns of row i -> stored column
            k=-1; c=0
            for sc in range(len(alive[i])):
                if alive[i][sc]:
                    if k+1==seam[i]: c=sc; break
                    k+=1
            alive[i][c]=False; cols.append(c)
        pend.append(cols)
    add_pending(S[0])
    for p in range(1,32):
        nR=math.ceil(w_img/24)
        rd+=H*nR
        if len(pend)==NL:
            nw=w_img-NL; nC=math.ceil(nw/24)
            for i in range(H):
                knx=min(pc[i] for pc in pend)//24
                wr+=max(0,nC-knx)
            # compact
            for i in range(H): alive[i]=[a for a in alive[i] if a] + [False]*0
            # after compaction stored width = nw, all alive
            for i in range(H): alive[i]=[True]*nw
            w_img=nw; pend=[]
        add_pending(S[p])   # seam p+1 found by this pass
    return rd, wr
for name in ["IMG00","IMG01"]:
    S=seams(name)
    for NL in [4,6,8,12,16,32]:
        rd,wr=model(S,NL)
        print(name, "NL",NL,"rd",rd,"wr",wr,"rd+wr",rd+wr)
