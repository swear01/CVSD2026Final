import sys, random; sys.path.insert(0,'.')
from sce import load, PAT, H, W0, one_seam
def seam_sat(img, bits, norm):
    w=len(img[0]); CAP=(1<<bits)-1; M=[0]*w; back=[[0]*w]; mx=0
    for i in range(1,H):
        r,u=img[i],img[i-1]; base=min(M) if norm=='prev' else 0
        Mp=[min(CAP, m-base) for m in M]
        nM,nb=[0]*w,[0]*w
        for j in range(w):
            L,R,U=r[j-1],r[(j+1)%w],u[j]; cu=abs(R-L)
            best,d=Mp[j]+cu,0
            if j>0:
                c=Mp[j-1]+cu+abs(U-L)
                if c<best: best,d=c,-1
            if j<w-1:
                c=Mp[j+1]+cu+abs(U-R)
                if c<best: best,d=c,1
            nM[j],nb[j]=min(CAP,best),d
        mx=max(mx,max(nM)); M=nM; back.append(nb)
    j=M.index(min(M)); s=[0]*H
    for i in range(H-1,-1,-1): s[i]=j; j+=back[i][j]
    return s, mx, min(M)
def run(name, px, bits, norm):
    img=[px[i*W0:(i+1)*W0] for i in range(H)]; ok=True; mx=0; bm=0
    for k in range(32):
        g=one_seam(img); s,m,b=seam_sat(img,bits,norm); ok&=(s==g); mx=max(mx,m); bm=max(bm,b)
        for i in range(H): del img[i][g[i]]
    print(name,"bits",bits,"norm",norm,"exact" if ok else "MISMATCH","maxM",mx,"max_bottom_min",bm, flush=True)
if __name__=="__main__":
    imgs={n:load(PAT/f"{n}_in.dat") for n in ["IMG00","IMG01"]}
    random.seed(1); imgs["noise"]=[random.randrange(256) for _ in range(H*W0)]
    imgs["stripes"]=[(255 if (c//2)%2 else 0) for r in range(H) for c in range(W0)]
    for n,px in imgs.items():
        run(n,px,16,'none')
        for b in [9,10,11]: run(n,px,b,'prev')
