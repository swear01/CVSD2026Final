import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from sce import load, PAT, H, W0
def Mfull(img):
    w=len(img[0]); M=[[0]*w]
    for i in range(1,H):
        r,u,P=img[i],img[i-1],M[-1]; n=[0]*w
        for j in range(w):
            L,R,U=r[j-1],r[(j+1)%w],u[j]; cu=abs(R-L); b=P[j]+cu
            if j>0: b=min(b,P[j-1]+cu+abs(U-L))
            if j<w-1: b=min(b,P[j+1]+cu+abs(U-R))
            n[j]=b
        M.append(n)
    return M
for name in ("IMG00","IMG01"):
    img=[r[:] for r in [load(PAT/f"{name}_in.dat")[i*W0:(i+1)*W0] for i in range(H)]]
    M=Mfull(img); fr=[]; span=[]
    for k in range(32):
        w=len(img[0]); last=M[-1]; j=last.index(min(last)); s=[0]*H
        for i in range(H-1,-1,-1):  # backtrace by recompute
            s[i]=j
            if i:
                r,u,P=img[i],img[i-1],M[i-1]; L,R,U=r[j-1],r[(j+1)%w],u[j]; cu=abs(R-L)
                c=[(P[j]+cu,0)]
                if j>0:c.append((P[j-1]+cu+abs(U-L),-1))
                if j<w-1:c.append((P[j+1]+cu+abs(U-R),1))
                j+=min(c,key=lambda t:(t[0],[0,-1,1].index(t[1])))[1]
        for i in range(H): del img[i][s[i]]; del M[i][s[i]]
        N=Mfull(img); d=[[a!=b for a,b in zip(x,y)] for x,y in zip(M,N)]
        fr.append(sum(map(sum,d))/(H*(w-1)))
        span.append(sum((max(j for j,v in enumerate(r) if v)-min(j for j,v in enumerate(r) if v)+1) if any(r) else 0 for r in d)/(H*(w-1)))
        M=N
    print(name,"changed-cell frac avg %.3f  bbox-span frac avg %.3f max %.3f"%(sum(fr)/32,sum(span)/32,max(span)))
