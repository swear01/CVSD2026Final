import pickle
H=128
for name in ["IMG00","IMG01"]:
    S=pickle.load(open(f"seams_{name}.pkl","rb"))
    worst=0; bad=0
    for NL in [32]:
        th=[[] for _ in range(H)]
        for k,seam in enumerate(S):
            for i in range(H):
                c=seam[i]
                th[i]=sorted([t if t<=c else t-1 for t in th[i]]+[c])
            # rankwise adjacent diff
            for i in range(H-1):
                a,b=th[i],th[i+1]
                d=max(abs(x-y) for x,y in zip(a,b))
                worst=max(worst,d); bad+= d>1
            # round-trip check: out[O] = stored[O + #{t<=O}] equals golden removal for row 0 sample
        print(name,"max rankwise |delta| over all seams/rows:",worst,"violations:",bad)
