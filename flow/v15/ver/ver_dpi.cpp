// DPI side of the regression bench (tb_ver.sv).
//  * golden(): written from the project PDF (pp. 9-16), shares nothing with arch.cpp / gold.cpp; checked by selftest.sh against the
//    official .dat files (images and seam columns) and tools/model/sce.py.
//  * arch.cpp (current v7/model) runs in lockstep: after every pass the contents of all macros and of the frontier are compared.
#define main arch_main
static int TFORCE=-1,TDIFF=0;                       // slab t used by the RTL: any legal choice is correct, the model follows it (build.sh patches this into a copy of arch.cpp)
#ifdef ARCH_T
#include "arch_t.cpp"
#else
#include "../../model/arch.cpp"
#endif
#undef main
#ifndef NOSV
#include "svdpi.h"
#endif
namespace ver {
typedef vector<vector<int>> Img;
static Img cur; static vector<int> outpix; static Sce S; static int passes; static int inpix[H*W0];
static vector<vector<int>> cols;                       // seam columns of the golden
static uint32_t va[48][256], vb[48][256];              // macro contents (4-state): 0-23 image, 24-28 pointer, 29-31 wall
static bool hit[48];
static bool frontier, fsee[5]; static uint32_t fa[8][5][24], fb[8][5][24];

static bool load(const char*fn){
  string s(fn); FILE*f=fopen(fn,"rb"); if(!f) return false; bool ok=true;
  if(s.size()>4&&s.substr(s.size()-4)==".dat"){ for(int i=0;i<H*W0/4&&ok;i++){ unsigned x; ok=fscanf(f,"%x",&x)==1; for(int b=0;b<4;b++) inpix[4*i+b]=(x>>(24-8*b))&255; } }
  else for(int i=0;i<H*W0&&ok;i++){ int c=fgetc(f); ok=c>=0; inpix[i]=c; }
  fclose(f); return ok; }
// forward energy seam carving straight from the slides
static void golden(int seams){
  Img p(H); for(int i=0;i<H;i++) p[i].assign(inpix+i*W0,inpix+(i+1)*W0); cols.clear();
  for(int n=0;n<seams;n++){
    int W=(int)p[0].size(); vector<vector<long>> M(H,vector<long>(W,0));
    auto CU=[&](int i,int j){ return (long)abs(p[i][(j+1)%W]-p[i][(j-1+W)%W]); };
    auto CL=[&](int i,int j){ return CU(i,j)+abs(p[i-1][j]-p[i][(j-1+W)%W]); };
    auto CR=[&](int i,int j){ return CU(i,j)+abs(p[i-1][j]-p[i][(j+1)%W]); };
    auto best=[&](int i,int j,int&from){ long m=M[i-1][j]+CU(i,j); from=j;
      if(j-1>=0){ long c=M[i-1][j-1]+CL(i,j); if(c<m){m=c;from=j-1;} }
      if(j+1<W){ long c=M[i-1][j+1]+CR(i,j); if(c<m){m=c;from=j+1;} } return m; };
    int from; for(int i=1;i<H;i++) for(int j=0;j<W;j++) M[i][j]=best(i,j,from);
    int j=0; for(int q=1;q<W;q++) if(M[H-1][q]<M[H-1][j]) j=q;
    vector<int> col(H); for(int i=H-1;;i--){ col[i]=j; if(!i) break; best(i,j,from); j=from; }
    for(int i=0;i<H;i++) p[i].erase(p[i].begin()+col[i]); cols.push_back(col); }
  outpix.clear(); for(auto&r:p) for(int x:r) outpix.push_back(x); }
static unsigned word(const int*x){ return (unsigned)x[0]<<24|x[1]<<16|x[2]<<8|x[3]; }

static int nbad; static void bad(const char*fmt,...){ if(nbad++<6){ va_list a; va_start(a,fmt); printf("  STATE pass %d: ",passes); vprintf(fmt,a); puts(""); va_end(a);} }
#ifndef ROT
#define ROT 0
#endif
#ifndef FWD
#define FWD 0   // the first pass is a forward DP over all rows: rows 64.. hold forward pointers, the G registers forward costs; compared from pass 2 on
#endif
static const int svROT=ROT,svFWD=FWD;
static bool rotated(){ return svROT; }   // image bank of lane l in row i: v7.2 rotates by 9 per row
static int ibank(int i,int l){ return rotated()?(l+9*i)%24:i<64?l:23-l; }
static bool get(int m,int a,int hi,int lo,unsigned&v){ unsigned x=vb[m][a/4]>>(8*(a%4)),y=va[m][a/4]>>(8*(a%4)),k=((1u<<(hi-lo+1))-1); v=(y>>lo)&k; return ((x>>lo)&k)==0; }
static int code(int d){ return d<0?1:d*2; }
static int pc(int a,int b){ a=code(a);b=code(b); return a==2&&b==2?7:3*a+b; }
static int check(){
  nbad=0; unsigned v;
  bool all=true; for(int m=0;m<32;m++) all&=hit[m]; if(!all){ bad("macro contents not delivered"); return nbad; }
  for(int i=0;i<H;i++) for(int s=0;s<NS;s++){ int a=i*8+s;
    for(int l=0;l<S.w[s];l++){
      if(!get(ibank(i,l),a,7,0,v)||(int)v!=S.img[i][s][l]) bad("image row %d slab %d lane %d is %x want %x",i,s,l,v,S.img[i][s][l]);
      if(i>=1&&i<=126&&!(svFWD&&passes==1&&i>=64)){ int g=l/5,r=l%5,m=24+(g+i)%5,d=S.ptr[i][s][l]; bool ok;
        if(r==4){ ok=get(m,a,7,6,v)&&(int)v==code(d); }
        else { int lo=(r/2)*3; int q=l-(r&1); int p0=S.ptr[i][s][q],p1=q+1<S.w[s]?S.ptr[i][s][q+1]:0; ok=get(m,a,lo+2,lo,v);
          // partner lane outside the slab: its half of the pair code is free
          if(q+1<S.w[s]) ok=ok&&(int)v==pc(p0,p1); else ok=ok&&(v<6?(int)v/3:2)==code(p0); }
        if(!ok) bad("pointer row %d slab %d lane %d code %x, want dir %d",i,s,l,v,code(d)); } } }
  // U: walls at every slab border of the forward half. Backward rows as before; forward records {pair, M (13 bits, saturated)} in 16 bits at byte places, forward edge word = word 7 of backward row 64+i
  static int MF[64][NS][NL];
  for(int i=0;i<64;i++) for(int s=0;s<NS;s++) for(int l=0;l<S.w[s];l++){ Pos a{s,l}; bool c0=s==0&&l==0,cl=s==7&&l==S.w[7]-1; Pos p=c0?Pos{7,S.w[7]-1}:S.prev(a),n=cl?Pos{0,0}:S.next(a);
    if(!i){ MF[i][s][l]=0; continue; } int L=S.img[i][p.s][p.l],R=S.img[i][n.s][n.l],U=S.img[i-1][s][l],b=MF[i-1][s][l]; if(!c0) b=min(b,MF[i-1][p.s][p.l]+abs(U-L)); if(!cl) b=min(b,MF[i-1][n.s][n.l]+abs(U-R)); MF[i][s][l]=b+abs(L-R); }
  for(int i=0;i<H;i++){ unsigned x0,x1,x2; auto rd=[&](int a){ return get(29,a,7,0,x0)&get(30,a,7,0,x1)&get(31,a,7,0,x2); };
    if(!rd(i<64?(64+i)*8+7:i*8)||(int)x0!=S.e0[i]||(int)x1!=S.e1[i]||(int)x2!=S.e2[i]) bad("edge word row %d is %02x%02x%02x want %02x%02x%02x",i,x2,x1,x0,S.e2[i],S.e1[i],S.e0[i]);
    if(i<64) for(int k=0;k<12;k++){ int s=k<6?k+1:0; if(k>=6) for(int q=1;q<7;q++) if(6+3*((q-1)/3)+q%3==k) s=q;
      unsigned lo,hi; bool kn=get(29+2*k%3,i*8+2*k/3,7,0,lo)&get(29+(2*k+1)%3,i*8+(2*k+1)/3,7,0,hi); unsigned w=hi<<8|lo; int l0=k<6?0:S.w[s]-2,m=k<6?1:S.w[s]-2;
      int M=MF[i][s][m]; unsigned want=(unsigned)pc(i?S.ptr[i][s][l0]:0,i?S.ptr[i][s][l0+1]:0)<<13|(unsigned)min(M,8191); if(!kn||w!=want) bad("forward wall row %d place %d (%s of slab %d) is %04x%s want %04x",i,k,k<6?"start":"end",s,w,kn?"":" (x)",want); }
    else for(int idx=1;idx<7&&!(svFWD&&passes==1);idx++){ Rec&r=idx<4?S.wl[i][idx]:S.wr[i][idx-4]; rd(i*8+idx); unsigned w=x2<<16|x1<<8|x0; int own=idx<4?r.p1:r.p0;
      bool key=i<127&&own!=0; unsigned want=(key?(unsigned)((r.k.r-65)*2+r.k.w)<<17:0)|pc(r.p0,r.p1)<<14|r.M,mask=key?0xffffff:0x1ffff;
      unsigned xm=0; for(int b=0;b<3;b++) xm|=((vb[29+b][(i*8+idx)/4]>>(8*((i*8+idx)%4)))&255)<<(8*b);
      if((xm&mask)||(w&mask)!=want) bad("wall row %d idx %d is %06x (x %06x) want %06x",i,idx,w&mask,xm&mask,want); } }
  // key of slab 7 lane 19: there is no gap behind the last pixel of the row
  if(frontier) for(int s=0;s<NS;s++) for(int l=0;l<S.w[s];l++){ int want[5]={S.P[0][s][l],S.P[1][s][l],S.M[0][s][l],S.M[1][s][l],((S.G[s][l].r-65)&63)*2+S.G[s][l].w};
    static const char*nm[5]={"P_F","P_G","M_F","M_G","key"}; for(int q=0;q<5;q++) if(fsee[q]&&!(q==4&&s==7&&l>=19)&&!(svFWD&&passes==1&&(q&1||q==4))&&(fb[s][q][l]||(int)fa[s][q][l]!=want[q])) bad("%s slab %d lane %d is %x (x %x) want %x",nm[q],s,l,fa[s][q][l],fb[s][q][l],want[q]); }
  return nbad; }
}
#ifndef NOSV
using namespace ver;
extern "C" int v_open(const char*fn,int seams){ if(!load(fn)) return 0; golden(seams); VV p(H,V(W0)); for(int i=0;i<H;i++) for(int j=0;j<W0;j++) p[i][j]=inpix[i*W0+j];
  MARG=12; S=Sce(); S.load(p); passes=0; memset(hit,0,sizeof hit); return 1; }
extern "C" unsigned v_in(int i){ return word(inpix+4*i); }
extern "C" unsigned v_gold(int i){ return word(&outpix[4*i]); }
extern "C" void v_put(int m,const svLogicVecVal*x){ hit[m]=true; for(int i=0;i<256;i++){ va[m][i]=x[i].aval; vb[m][i]=x[i].bval; } }
extern "C" void v_front(int s,int q,int wd,const svLogicVecVal*x){ frontier=fsee[q]=true; for(int l=0;l<24;l++){ uint32_t a=0,b=0; for(int k=0;k<wd;k++){ int n=l*wd+k; a|=((x[n/32].aval>>(n%32))&1)<<k; b|=((x[n/32].bval>>(n%32))&1)<<k; } fa[s][q][l]=a&~b; fb[s][q][l]=b; } }
// one pass of the model, then compare. 0 = equal. The model may differ in its plan without being wrong: the caller reports that separately from output errors.
extern "C" int v_path(int i){ return S.d[i].s*32+S.d[i].l; }      // seam found by the model after the last pass, slab * 32 + lane
extern "C" int v_tdiff(){ return TDIFF; }
extern "C" int v_check(int t){ TFORCE=t; long r=S.replays,o=S.shiftonly; S.pass(passes==0); passes++; (void)r;(void)o; int n=check(); memset(hit,0,sizeof hit); return n; }
#endif
