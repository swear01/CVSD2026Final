// g++ -O3 -std=c++17 fuzz.cpp -o fuzz
// ./fuzz ID > image.raw    or    ./fuzz START COUNT [--state]
// IDs 0,1 reproduce the original margin and shift-only bugs. Bit 16
// selects high-cost backgrounds. Summary: margin images bad_seams_images
// bad_state_images half_replays shift_passes min_width_images join_jumps.
// Run independent processes, not threads: arch.cpp mutates QD and MARG.
#define main arch_main
#include "arch2.cpp"
#undef main

namespace {
constexpr int seams=32;
// configurations: margin, forward extra, OPP, sticky, tolerance, REPL, zones
struct Cfg{int m,mf,o,k,tol,tw,r,z,t;};
constexpr Cfg margins[]={{1,0,0,0,0,1,1,1,0},{12,0,0,3,0,1,1,1,0},{4,0,0,3,0,1,1,1,0},{12,0,0,3,0,1,1,1,0},{2,0,0,1,0,1,1,1,0}};
void setcfg(const Cfg&c){EDG=(&c-margins)==3?1:(&c-margins)==1?0:2;SAT=EDG==1;ML=MR=c.m;MF=c.mf;OPP=c.o;STK=c.k;TOL=c.tol;TWID=c.tw;REPL=c.r;TP=c.t;for(int h=0;h<2;h++)LA[h]=c.z?0x54:0x7e,RB[h]=c.z?0x2a:0x7e;}

// A periodic background with no cheap straight path except the planted ones.
VV regression(bool shift) {
    VV p(H,V(W0));
    for(int i=0;i<H;i++) {
        V& a=p[i];
        for(int j=0;j<W0;j++) a[j]=255*((j/2%2)^(!shift && j>=50));
        if(shift) {
            // Zero-cost diagonal ends at last column. After deletion, column
            // zero wins only if SHIFTONLY refreshed the wrap pixel.
            int k=60+i;
            a[k]=255;
            a[k-1]=a[(k+1)%W0]=128;
            a[1]=i==127?128:a[187];
            if(i!=127) a[0]=17;
            a[3]=42;
            a[11]=(i==1);
        } else {
            // Deleting lane 2 changes CU of lane 1 in the F half.
            a[50]=(i==63);
            a[187]=a[186]=128;
            if(i<64) a[49]=a[51]=200;
            a[11]=2*(i==1);
        }
    }
    return p;
}

VV generate(unsigned id) {
    if(id<2) return regression(id==1);
    mt19937 rng(id);
    auto pick=[&](int n){return int(rng()%n);};
    const int walls[]={0,1,2,45,46,47,48,49,50,93,94,95,96,97,98,
                       141,142,143,144,145,146,185,186,187};
    const int periods[]={2,3,4,24,48};
    int wall=walls[pick(size(walls))], period=periods[pick(size(periods))];
    int levels=2+pick(4), phase=pick(period), slope=pick(5)-2;
    V palette(levels),tile(period);
    for(int& x:palette) x=pick(256);
    if(pick(2)) for(int j=0;j<levels;j++) palette[j]=255*j/(levels-1);
    auto color=[&](){return palette[pick(levels)];};
    for(int& x:tile) x=color();
    VV p(H,V(W0));
    int kind=id%16, cut=pick(H), radius=pick(16), sign=pick(2)?1:-1;
    int start=pick(2)?pick(61):60;
    int bg=pick(256), ink=pick(256), scale=1+pick(5);
    if(id & 65536) {
        // Every CU is 255 (except perturbations). At G64 a losing
        // candidate can exceed 14 bits even though the minimum cannot.
        int offset=pick(4), noise=pick(4), length=pick(64);
        for(int i=0;i<H;i++) {
            int a=(kind<4?offset:pick(4));
            for(int j=0;j<W0;j++)
                p[i][j]=abs(255*((j+a)/2%2)-pick(noise+1));
            int k=wall;
            if(kind>=10) k=sign>0?start+i:187-start-i;
            if(kind>=8 || (kind>=2 && abs(i-64)<length))
                for(int d=-1;d<=1;d++) p[i][(k+d+W0)%W0]=bg;
        }
        return p;
    }
    if(id%32>=16) {
        // Long runs ending or starting on an edge, both orientations.
        // Mix a competing wrap path and abrupt turns near the join.
        bool mirror=pick(2), reverse=pick(2), tie=pick(2);
        int edge=pick(3), offset=pick(32), run=88+pick(40);
        if(pick(2)) edge=offset=0;
        int back=pick(3);
        for(int i=0;i<H;i++) {
            V& row=p[reverse?127-i:i];
            for(int& x:row) x=tie?color():pick(256);
            int k=edge+clamp(i-offset,0,run);
            if(i>=64) k-=back;
            if(mirror) k=187-k;
            int r=1+pick(3);
            for(int d=-r;d<=r;d++) row[(k+d+W0)%W0]=bg;
            if(pick(8)!=0) {
                if(mirror) row[1]=row[187];
                else row[186]=row[0];
            }
        }
        return p;
    }
    int center=wall, band=pick(8), block=1+pick(24);
    for(int i=0;i<H;i++) {
        int mode=kind==15?((i<cut?band:band+3)%8):kind;
        int shade=color();
        for(int j=0;j<W0;j++) {
            int t=(j+phase+slope*i+period*H)%period;
            int x=0;
            switch(mode) {
                case 0: x=bg; break;
                case 1: x=color(); break;
                case 2: x=tile[(j+phase)%period]; break;
                case 3: x=tile[t]; break;
                case 4: x=(i/scale+j/scale)%2?ink:bg; break;
                case 5: x=abs(j-wall)<=abs(i-cut)/scale?ink:bg; break;
                case 6: x=shade; break;
                case 7: x=pick(256); break;
                case 8: x=255*((j/2+i/block)%2); break;
                case 9: x=abs(j-wall)<=radius?bg:pick(256); break;
                case 10: x=j/24==wall/24?bg:pick(256); break;
                case 11: x=(j<=radius||j>=187-radius)?shade:color(); break;
                case 12: case 13: case 14: x=pick(256); break;
            }
            p[i][j]=x;
        }
        if(kind==8 || kind>=12) {
            // Constant-valued tube: diagonal steps have zero penalty too.
            if(kind==12) center=sign>0?start+i:187-start-i;
            if(kind==13) center=clamp(wall+(i>=64?sign:0),0,187);
            if(kind==14 || kind==15) center=clamp(center+pick(3)-1,0,187);
            int r=kind==15?1+pick(4):1;
            for(int d=-r;d<=r;d++) p[i][(center+d+W0)%W0]=bg;
        }
    }
    if(id%3==0) for(int n=1+pick(99);n;n--) {
        int i=pick(2)?pick(H):62+pick(4);
        int j=pick(2)?pick(W0):walls[pick(size(walls))];
        p[i][j]=color();
    }
    return p;
}

// Repack the independently carved image and do a cold full scan with
// the same slab widths. Compare all live cells, not only the winning seam.
void rebuild(Sce& ref,const Sce& s,const VV& p) {
    copy_n(s.w,NS,ref.w);
    for(int i=0;i<H;i++) {
        int j=0;
        for(int b=0;b<NS;b++) for(int l=0;l<s.w[b];l++) ref.img[i][b][l]=p[i][j++];
        ref.e0[i]=p[i][0]; ref.e1[i]=p[i][j-1]; ref.e2[i]=p[i][j-2];
    }
    int la=LA[0],rb=RB[0];LA[0]=LA[1]=RB[0]=RB[1]=0x7e;ref.pass(true);LA[0]=LA[1]=la;RB[0]=RB[1]=rb;
}
bool same(Rec a,Rec b,bool g) {
    return a.M==b.M && a.p0==b.p0 && a.p1==b.p1 && (!g || a.k==b.k);
}
const char* diff(const Sce& s,const Sce& r) {
    for(int b=0;b<NS;b++) for(int h=0;h<2;h++) { if(s.dirty[h]>>b&1) continue;
        for(int l=0;l<s.w[b];l++) {
            if(s.M[h][b][l]!=r.M[h][b][l]) return h?"M_G":"M_F";
            if(s.P[h][b][l]!=r.P[h][b][l]) return "P";
            if(h && !(s.G[b][l]==r.G[b][l])) return "gap";
        }
        for(int i=64*h;i<64*h+64;i++) {
            if(b && !same(s.wl[i][b],r.wl[i][b],h)) return "wl";
            if(b<7 && !same(s.wr[i][b],r.wr[i][b],h)) return "wr";
            for(int l=0;l<s.w[b];l++) if(s.ptr[i][b][l]!=r.ptr[i][b][l]) return "ptr";
        }
    }
    for(int i=0;i<H;i++) {
        if(s.e0[i]!=r.e0[i] || s.e1[i]!=r.e1[i] || s.e2[i]!=r.e2[i]) return "edges";
        for(int b=0;b<NS;b++) for(int l=0;l<s.w[b];l++) if(s.img[i][b][l]!=r.img[i][b][l]) return "pixel";
    }
    return nullptr;
}
// No implicit zero reset of the frontier at image start, and no clean
// padding outside a shrunken slab. Distinct poison for equivalent -m 0/1.
void poison(Sce& s,int k,unsigned salt) {
    for(int b=0;b<NS;b++) for(int l=k?s.w[b]:0;l<NL;l++) {
        salt=1664525u*salt+1013904223u;
        for(int h=0;h<2;h++) {
            s.M[h][b][l]=(salt>>h)&16383;
            s.P[h][b][l]=(salt>>(16+h))&255;
        }
        s.G[b][l]={65+int(salt%64),int(salt>>31)};
        if(l>=s.w[b]) for(int i=0;i<H;i++) s.img[i][b][l]=(salt+i)&255;
    }
}
struct Stats {
    long bad=0,state=0,replay=0,so=0,narrow=0,jump=0,tol=0,fail=0;
};
}

int main(int argc,char** argv) {
    if(argc<2 || argc>4 || (argc==4 && string(argv[3])!="--state")) return 2;
    unsigned first=stoul(argv[1]);
    if(argc==2) {
        for(auto& row:generate(first)) for(int x:row) putchar(x);
        return ferror(stdout)!=0;
    }
    unsigned count=stoul(argv[2]);
    Stats totals[size(margins)]{};
    bool failed=false;
    for(unsigned n=0;n<count;n++) {
        unsigned id=first+n;
        VV original=generate(id),out;
        VV expected=gold(original,seams,out);
        auto ref=make_unique<Sce>();
        vector<unique_ptr<Sce>> runs;
        for(size_t m=0;m<size(margins);m++) {
            runs.emplace_back(make_unique<Sce>());
            runs.back()->load(original);
        }
        VV p=original;
        bool bad[size(margins)]{},state[size(margins)]{};
        for(int k=0;k<seams;k++) {
            bool have_ref=false;
            for(size_t m=0;m<size(margins);m++) {
                setcfg(margins[m]);
                Sce& s=*runs[m];
                Stats& st=totals[m];
                if(argc==4) poison(s,k,((id*seams+k)*8)+m);
                s.pass(k==0);
                if(argc==4 && !state[m]) {
                    if(!have_ref || !equal(s.w,s.w+NS,ref->w)) {
                        rebuild(*ref,s,p);
                        have_ref=true;
                    }
                    if(auto what=diff(s,*ref)) {
                        printf("state id=%u m=%d seam=%d %s\n",id,int(m),k+1,what);
                        state[m]=true; st.state++; failed=true;
                    }
                }
                for(int i=0;i<H;i++) {
                    Pos a=s.d[i];
                    assert(a.s>=0 && a.s<NS && a.l>=0 && a.l<s.w[a.s]);
                    int x=accumulate(s.w,s.w+a.s,a.l);
                    if(!bad[m] && x!=expected[k][i]) {
                        printf("wrong id=%u m=%d seam=%d row=%d got=%d want=%d\n",
                               id,int(m),k+1,i,x,expected[k][i]);
                        fflush(stdout);
                        bad[m]=true; st.bad++; failed=true;
                    }
                }
                if(k==seams-1) {
                    st.replay+=s.replays; st.so+=s.shiftonly;st.tol+=s.tol;st.fail+=s.tolfail;
                    st.narrow+=*min_element(s.w,s.w+NS)==MINW;
                }
                st.jump+=s.d[63].s!=s.d[64].s || s.d[63].l!=s.d[64].l;
            }
            if(argc==4) for(int i=0;i<H;i++) p[i].erase(p[i].begin()+expected[k][i]);
        }
    }
    for(size_t m=0;m<size(margins);m++) {
        auto t=totals[m];
        printf("summary cfg %d n %u bad %ld state %ld replay %ld so %ld narrow %ld jump %ld tol %ld fail %ld\n",int(m),count,
               t.bad,t.state,t.replay,t.so,t.narrow,t.jump,t.tol,t.fail);
    }
    return failed;
}
