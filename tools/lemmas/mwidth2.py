import sys, random, math; sys.path.insert(0,'.'); sys.path.insert(0, sys.argv[1])
from sce import H, W0, one_seam
from mwidth import seam_sat
def run(name, px, bits):
    img=[px[i*W0:(i+1)*W0] for i in range(H)]; ok=True; mx=0
    for k in range(32):
        g=one_seam(img); s,m,b=seam_sat(img,bits,'prev'); ok&=(s==g); mx=max(mx,m)
        if not ok: break
        for i in range(H): del img[i][g[i]]
    print(name,"bits",bits,"exact" if ok else "MISMATCH","maxM",mx, flush=True)
random.seed(7); C=lambda v:max(0,min(255,int(v)))
gens={
 "gauss":lambda r,c: C(random.gauss(128,60)),
 "saltpep":lambda r,c: random.choice([0,255]) if random.random()<0.3 else 128,
 "grad_noise":lambda r,c: C(c*1.3+random.gauss(0,40)),
 "checker1":lambda r,c: 255*((r+c)%2),
 "vstripe1":lambda r,c: 255*(c%2),
 "blocks":lambda r,c: (hash((r//8,c//8))%256),
 "sin":lambda r,c: C(128+127*math.sin(c*0.7+r*0.3)),
 "uniform_hi_low":lambda r,c: random.choice([0,255]),
}
for n,f in gens.items():
    px=[f(r,c) for r in range(H) for c in range(W0)]
    run(n,px,10)
