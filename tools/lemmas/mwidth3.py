import sys, random; sys.path.insert(0,'.'); sys.path.insert(0, sys.argv[1])
from sce import H, W0, one_seam
from mwidth import seam_sat
def run(name, px, bits):
    img=[px[i*W0:(i+1)*W0] for i in range(H)]; ok=True; mx=0
    for k in range(32):
        g=one_seam(img); s,m,b=seam_sat(img,bits,'prev'); mx=max(mx,m)
        if s!=g: ok=False; break
        for i in range(H): del img[i][g[i]]
    print(name,"bits",bits,"exact" if ok else f"MISMATCH@seam{k}","maxM",mx, flush=True)
for seed in [1,2,3]:
    random.seed(seed); px=[random.choice([0,255]) for _ in range(H*W0)]
    for b in [10,11,12]: run(f"hilo{seed}",px,b)
random.seed(9); px=[random.choice([0,255]) if random.random()<0.6 else random.randrange(256) for _ in range(H*W0)]
for b in [11,12]: run("mix",px,b)
