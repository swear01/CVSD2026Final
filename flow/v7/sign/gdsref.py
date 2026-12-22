import struct,sys,itertools
f=open(sys.argv[1],'rb').read(); i=0; cur=None; refs=[]; el=None; dbu=None
def real8(b):
    s=-1 if b[0]&0x80 else 1; e=(b[0]&0x7f)-64; m=int.from_bytes(b[1:8],'big')
    return s*m/(2**56)*16**e
while i<len(f):
    L,rt,dt=struct.unpack('>HBB',f[i:i+4]); d=f[i+4:i+L]; i+=L
    if L==0: break
    if rt==0x03: dbu=real8(d[8:16])  # meters per dbu
    elif rt==0x06: cur=d.rstrip(b'\0').decode()
    elif rt==0x0A: el={'t':'S'}
    elif rt==0x12 and el is not None: el['n']=d.rstrip(b'\0').decode()
    elif rt==0x1A and el is not None: el['st']=struct.unpack('>H',d)[0]
    elif rt==0x1C and el is not None: el['a']=real8(d)
    elif rt==0x10 and el is not None: el['xy']=struct.unpack('>ii',d[:8])
    elif rt==0x11:
        if el is not None and el.get('n')==sys.argv[2]: refs.append((cur,el))
        el=None
u=dbu/1e-6
W,H=float(sys.argv[3]),float(sys.argv[4])
boxes=[]
for top,e in refs:
    x,y=e['xy'][0]*u,e['xy'][1]*u; a=e.get('a',0.0); mir=bool(e.get('st',0)&0x8000)
    pts=[(0,0),(W,0),(0,H),(W,H)]
    out=[]
    for px,py in pts:
        if mir: py=-py
        if a==90: px,py=-py,px
        elif a==180: px,py=-px,-py
        elif a==270: px,py=py,-px
        out.append((x+px,y+py))
    xs=[p[0] for p in out]; ys=[p[1] for p in out]
    boxes.append((top,min(xs),min(ys),max(xs),max(ys),a,mir))
print('n',len(boxes),'parents',set(b[0] for b in boxes))
ov=0;minsep=1e9
for A,B in itertools.combinations(boxes,2):
    dx=max(A[1],B[1])-min(A[3],B[3]); dy=max(A[2],B[2])-min(A[4],B[4])
    if dx<-1e-6 and dy<-1e-6: ov+=1
    minsep=min(minsep,max(dx,dy))
print('overlap_pairs',ov,'min_gap_um',round(minsep,4))
print('W,H',W,H,'bbox_all',min(b[1] for b in boxes),min(b[2] for b in boxes),max(b[3] for b in boxes),max(b[4] for b in boxes))
