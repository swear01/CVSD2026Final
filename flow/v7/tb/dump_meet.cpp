// g++ -O2 -std=c++17 ../tb/dump_meet.cpp -o dump_meet
// ./dump_meet /var/tmp/cyc55/me/IMG0?.raw > meet.vec
#define main arch_main
#include "../model/arch.cpp"
#undef main

// Four buses in little-lane order. Include junk in all unused lanes.
struct Lane { int f,g,d,k; };
struct Slab { int w; Lane a[NL]; };
using Test = array<Slab,NS>;
static mt19937 rng(1234);
static int rnd(int n) { return rng()%n; }

static void bus(const Slab &x, int Lane::*field, int bits) {
    int val=0, count=0;
    putchar(' ');
    for(int i=NL-1; i>=0; --i) {
        int data=x.a[i].*field;
        assert(data>=0 && data<(1<<bits));
        val=(val<<bits)|data;
        count+=bits;
        while(count>=4) {
            count-=4;
            putchar("0123456789abcdef"[val>>count]);
            val&=(1<<count)-1;
        }
    }
}

// Same sequential fold as Sce::meet, applied to arbitrary external F steps.
static int emit(const Test &t) {
    int best=INT_MAX, want=-1;
    K run;
    for(int s=0;s<NS;++s) {
        const Slab &x=t[s];
        for(int l=0;l<x.w;++l) {
            Lane a=x.a[l];
            int cost=a.f+a.g;
            if(cost<best || (cost==best && run.w)) {
                best=cost; want=(s<<7)|(l<<2)|a.d; run=K{};
            }
            run=mx(run,K{65+(a.k>>1),a.k&1});
        }
    }
    printf("%03x\n",want);
    for(auto &x:t) {
        printf("%d",x.w);
        bus(x,&Lane::f,14); bus(x,&Lane::g,14);
        bus(x,&Lane::d,2); bus(x,&Lane::k,7);
        putchar('\n');
    }
    return want;
}

static void image_cases(const char *file) {
    ifstream in(file,ios::binary);
    VV p(H,V(W0));
    for(auto &row:p) for(int &x:row) {
        x=in.get();
        if(x<0) throw runtime_error(file);
    }
    Sce m{};
    m.load(p);
    for(int pass=0;pass<32;++pass) {
        m.pass(pass==0);
        Test t{};
        for(int s=0;s<NS;++s) {
            t[s].w=m.w[s];
            for(int l=0;l<m.w[s];++l) {
                Pos a{s,l};
                int f=m.M[0][s][l],d=0;
                auto step=[&](Pos q,int dir) {
                    int c=m.M[0][q.s][q.l]+abs(m.P[0][s][l]-m.P[1][q.s][q.l]);
                    if(c<f) f=c,d=dir;
                };
                if(s || l) step(m.prev(a),1);
                if(s<7 || l+1<m.w[s]) step(m.next(a),2);
                K k=m.G[s][l];
                t[s].a[l]={f,m.M[1][s][l],d,2*(k.r-65)+k.w};
            }
        }
        Pos k,h;
        m.meet(k,h);
        int delta=(h.s*32+h.l)-(k.s*32+k.l);
        int got=emit(t);
        assert(got==((k.s<<7)|(k.l<<2)|(delta<0?1:delta>0?2:0)));
    }
}

static void random_case(int n) {
    Test t;
    for(auto &x:t) {
        x.w=n%7==0 ? 1 : n%7==1 ? NL : 1+rnd(n%7==2?4:NL);
        for(auto &a:x.a) {
            int cost;
            switch(n%6) {
                case 0: cost=32766; break;       // max 15-bit sum, all tied
                case 1: cost=16384+rnd(2); break;
                case 2: cost=rnd(3); break;
                case 3: cost=16383; break;
                default: cost=rnd(32767);
            }
            int lo=max(0,cost-16383);
            int f=lo+rnd(min(cost,16383)-lo+1);
            int row=n%5==0 ? 0 : rnd(n%5==1?2:64);
            a={f,cost-f,rnd(3),2*row+rnd(2)};
        }
        for(int l=x.w;l<NL;++l) x.a[l]={0,0,3,127};
    }
    emit(t);
}

int main(int argc,char **argv) {
    MARG=12;
    const int random_count=10000;
    printf("%d\n",32*(argc-1)+random_count);
    for(int i=1;i<argc;++i) image_cases(argv[i]);
    for(int i=0;i<random_count;++i) random_case(i);
}
