import pickle, sys
sys.path.insert(0, "/Users/user/.agent-worktrees/cvsd-final/final/model"); import sce
H,W=128,188
for name in ["IMG00","IMG01"]:
    px=sce.load(sce.PAT/f"{name}_in.dat"); S=pickle.load(open(f"seams_{name}.pkl","rb"))
    out,_=sce.carve(px,32); ok=True
    for i in range(H):
        th=[]
        for seam in S: c=seam[i]; th=sorted([t if t<=c else t-1 for t in th]+[c])
        row=px[i*W:(i+1)*W]; w=W-32
        rec=[row[O+sum(1 for t in th if t<=O)] for O in range(w)]
        ok &= rec==out[i*w:(i+1)*w]
    print(name,"round-trip out[O]=stored[O+#{t<=O}] with 32 pending:",ok)
