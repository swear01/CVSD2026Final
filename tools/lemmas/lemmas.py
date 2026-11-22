import sys, random, collections; sys.path.insert(0,'.')
from sce import load, PAT, H, W0
def dp(img):
    w=len(img[0]); M=[0]*w; Ms=[M]; back=[[0]*w]; costs=[]
    for i in range(1,H):
        r,u=img[i],img[i-1]; nM,nb=[0]*w,[0]*w
        for j in range(w):
            L,R,U=r[j-1],r[(j+1)%w],u[j]; cu=abs(R-L); best,d=M[j]+cu,0
            if j>0:
                c=M[j-1]+cu+abs(U-L)
                if c<best: best,d=c,-1
            if j<w-1:
                c=M[j+1]+cu+abs(U-R)
                if c<best: best,d=c,1
            nM[j],nb[j]=best,d
        M=nM; Ms.append(M); back.append(nb)
    return Ms, back
def study(name, px):
    img=[px[i*W0:(i+1)*W0] for i in range(H)]
    st=collections.Counter(); rl=0; adj=0; spread=0; prevseam=None; dshift=[]; rowstep=0; chg=[]
    for k in range(32):
        Ms,back=dp(img)
        for i in range(1,H):
            b=back[i]; st.update(b)
            rl+=sum(1 for j in range(len(b)-1) if b[j]==1 and b[j+1]==-1)
            mn=min(Ms[i-1]); spread=max(spread,max(Ms[i])-min(Ms[i]))
            adj=max(adj,max(abs(Ms[i][j]-Ms[i][j+1]) for j in range(len(b)-1)))
            rowstep=max(rowstep,min(Ms[i])-mn)
        M=Ms[-1]; j=M.index(min(M)); s=[0]*H
        for i in range(H-1,-1,-1): s[i]=j; j+=back[i][j]
        if prevseam: dshift.append(abs(s[H-1]-prevseam[H-1]))
        prevseam=s
        for i in range(H): del img[i][s[i]]
    n=sum(st.values())
    print(f"{name}: dirs U {st[0]/n:.3f} L {st[-1]/n:.3f} R {st[1]/n:.3f} | RL-adjacent {rl} | max row spread {spread} | max |dM| adj cols {adj} | max rowmin step {rowstep} | bottom-col shift between seams median {sorted(dshift)[len(dshift)//2]} max {max(dshift)}", flush=True)
imgs={n:load(PAT/f"{n}_in.dat") for n in ["IMG00","IMG01"]}
random.seed(1); imgs["noise"]=[random.randrange(256) for _ in range(H*W0)]
random.seed(2); imgs["hilo"]=[random.choice([0,255]) for _ in range(H*W0)]
for n,p in imgs.items(): study(n,p)
