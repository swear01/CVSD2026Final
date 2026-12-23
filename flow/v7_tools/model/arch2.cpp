// v7b model: slab-granular windows (item 1 of CYC55), wall memory organisations, RTL-calibrated cycles. Function = arrays of the hardware; checked against a plain golden model.
// g++ -O2 -std=c++17 arch2.cpp -o arch2 && ./arch2 [options] img.raw...   (options: see main). Defaults = recommended v7b configuration.
#include <bits/stdc++.h>
using namespace std;
const int H=128,W0=188,NS=8,NL=24; typedef vector<int> V; typedef vector<V> VV;
int LA[2]={0x7e,0x7e},RB[2]={0x7e,0x7e};   // slabs that may start / end a window at a wall, per half (slab 0 start and slab 7 end are image edges)
int ML=8,MR=8,MSM=-1,SMX=0;                // margins left / right; MSM: margin instead when the half extent (columns) is <= SMX
int OPP=0;                                 // opportunistic widening while both windows together stay <= OPP slabs
int TP=0,HL=12,MINW=6;                     // slab t: 0 hardware rule, 2 oracle (all candidates scheduled)
int SP[2]={7,7},QD=2,ORDER=1,LAT=7;        // row spacing per half, write queue depth, strict F/G alternation, slab issue -> queue entry visible
int ORG=1,THR=99;                          // wall memory: 0 one port (3 macros), 1 two banks (3+3), 5/4 = byte-packed macros with own addresses; THR: rows wait while more records than this are pending
int REPL=2,DET=2;                          // violation: 1 replay the half after the pass, 2 abort it DET rows after the violating row and restart at once (the other half goes on)
int HB=0,HC=1;                             // history: a side that violated in one of the last HC passes gets HB more columns of margin
int TOL=0,TWID=1;                           // tolerate a wall violation when the join proves that the winner cannot depend on it (1: only if no value fell, 2: with the bound D), repair in the next pass
int SKU=0,ONE=0,L6=0;                    // two wall macros (ORG 2): SKU no key byte for a record with pointer U; ONE: only one side of an inner border is written (1 always, 2 when both windows have >= 2 zones); L6: record of slab 6 in the free image lanes
int EDG=0;                                 // 2: edge word as today, but written by the slab 7 op of every row that lost column 0 or one of the last two columns (first pixel from the word read), so both edge zones are needed only if column 0 or the LAST column was removed
// 1: edges for ORG 2: only the last pixel in the wall memory, the first one in lane 23 of slab 7 of the image; a row that lost its last pixel reads slab 7 first; both edge zones only if column 0 or the last column was removed
int WB=0;                                 // write scheme of t6w: every macro has its own address, a queue entry can also go beside the read of a narrow slab
int KT=1;int STK=0;                                 // sticky windows: after a violation the final window of that half stays the minimum for STK more passes (dropped when the new window does not meet it)
int MF=0;                                  // extra margin of the forward half
int SAT=0;                                 // records keep 13 bits of M (saturated record = violation): 1 forward half, 2 both halves
int MIN2=1,verbose=0,ORA=0;                 // ORA: windows known in advance (no violation), bound for any margin rule
const int KFIX=11534,KPASS=1,KJOIN=47,KREP=21; // calibrated with the RTL: 63,542 = base configuration
// ---------- golden ----------
VV gold(VV p,int n,VV&out){VV s;for(int q=0;q<n;q++){int w=p[0].size();V M(w,0);VV D(H,V(w,0));for(int i=1;i<H;i++){V N(w);for(int j=0;j<w;j++){int L=p[i][(j+w-1)%w],R=p[i][(j+1)%w],U=p[i-1][j],cu=abs(R-L),b=M[j]+cu,d=0;if(j){int c=M[j-1]+cu+abs(U-L);if(c<b)b=c,d=-1;}if(j<w-1){int c=M[j+1]+cu+abs(U-R);if(c<b)b=c,d=1;}N[j]=b;D[i][j]=d;}M=N;}
  int j=min_element(M.begin(),M.end())-M.begin();V g(H);for(int i=H-1;i>=0;i--){g[i]=j;j+=D[i][j];}for(int i=0;i<H;i++)p[i].erase(p[i].begin()+g[i]);s.push_back(g);}out=p;return s;}
// ---------- keys: {merge row, win}, win=1: right one better; max by row, tie -> the right operand ----------
struct K{int r=0,w=0;bool operator==(const K&o)const{return r==o.r&&w==o.w;}}; K mx(K a,K b){return b.r>=a.r?b:a;} const K SENT{128,0};
struct Rec{int M=0,p0=0,p1=0;K k;}; // wall record: M(wall lane), pointers of (lane0,lane1) or (w-2,w-1), selected key
struct Pos{int s,l;};
struct Sce{
  int img[H][NS][NL]; int8_t ptr[H][NS][NL]; Rec wl[H][8],wr[H][8]; int e0[H],e1[H],e2[H]; // wl[z]: lane 1 of slab 2z; wr[z]: lane w-2 of slab 2z+1; edges first,last,last-1
  int M[2][NS][NL],P[2][NS][NL];K G[NS][NL]; bool dc[2][NS][NL],dk[NS][NL]; int w[NS]; Pos d[H]; bool viol[2];int Dl[2][2]={{0,0},{0,0}},dirty[2]={0,0},st[2]={0,0},sc[2]={0,0};long W3=0,fx=0,fi=0,fd=0,ft=0;long tol=0,tolfail=0,early=0; int vside[2],vr[2][2],hs[2][2]={{0,0},{0,0}};
  // statistics
  long cyc=0,scan=0,join=0,bt=0,replays=0,shiftonly=0,fulls=0,stallw=0; map<int,int> winhist;
  Pos prev(Pos a){return a.l?Pos{a.s,a.l-1}:Pos{a.s-1,a.s?w[a.s-1]-1:0};} Pos next(Pos a){return a.l<w[a.s]-1?Pos{a.s,a.l+1}:Pos{a.s+1,0};}
  void load(const VV&p){for(int s=0;s<NS;s++)w[s]=s<7?24:20;for(int i=0;i<H;i++){for(int s=0;s<NS;s++)for(int l=0;l<NL;l++)img[i][s][l]=s*24+l<W0?p[i][s*24+l]:0;e0[i]=p[i][0];e1[i]=p[i][W0-1];e2[i]=p[i][W0-2];}}
  // one row of one half. zm: zone mask of the window; t: slab whose gap grows (-1: no shift). returns number of written slabs, lane masks in wm
  int row(int h,int i,int zm,int t,bool dp,uint32_t wm[NS]){
    int wo[NS],wn[NS],nw=0;bool f0=zm&1,f3=zm>>7&1,first=h?i==127:i==0;auto in=[&](int s){return s>=0&&s<NS&&(zm>>s&1);};
    auto LW=[&](int s){return s&&in(s)&&!in(s-1);};auto RW=[&](int s){return s<7&&in(s)&&!in(s+1);}; // slab starts / ends an interval at a wall
    for(int s=0;s<NS;s++){wo[s]=w[s]+(s==t);wn[s]=w[s];wm[s]=0;}
    int x[NS][NL];memcpy(x,img[i],sizeof x);Pos D=d[i];
    int pl=e1[i];if(t>=0&&D.s==7&&D.l==wo[7]-1)pl=EDG==1?(wo[7]>1?img[i][7][wo[7]-2]:0):e2[i];if(!EDG||!dp||1){} // last pixel for column 0
    if(t>=0){
      for(int s=min(D.s,t);s<=max(D.s,t);s++)assert(in(s));
      if(D.s<=t)for(int s=D.s;s<=t;s++){for(int l=(s==D.s?D.l:0);l<wo[s];l++){x[s][l]=l==wo[s]-1?(s<t?img[i][s+1][0]:0):img[i][s][l+1];if(l<wn[s])wm[s]|=1u<<l;}}
      else for(int s=t+1;s<=D.s;s++)for(int l=0;l<=(s==D.s?D.l:wo[s]-1);l++){x[s][l]=l?img[i][s][l-1]:img[i][s-1][wo[s-1]-1];wm[s]|=1u<<l;}
      for(int s=0;s<NS;s++)if(wm[s]){memcpy(img[i][s],x[s],sizeof x[s]);nw++;}
    }
    if(EDG==2&&f3&&!f0){int l7=wn[7]-1;e1[i]=x[7][l7];e2[i]=x[7][l7-1];}
    if(f0&&f3){int l7=wn[7]-1;e0[i]=x[0][0];e1[i]=x[7][l7];e2[i]=x[7][l7-1];} // edge pixels are kept in every pass, shift-only ones too
    if(!dp)return nw;
    // DP over the window, all reads from the previous-row state
    int nM[NS][NL];int8_t nd[NS][NL];K nG[NS][NL];bool nc[NS][NL],nk[NS][NL];memset(nc,0,sizeof nc);memset(nk,0,sizeof nk);
    auto rdc=[&](Pos a){return dc[h][a.s][a.l];};auto rdk=[&](Pos a){return dk[a.s][a.l];};if(first){memset(dc[h],0,sizeof dc[h]);if(h)memset(dk,0,sizeof dk);}
    auto X=[&](Pos a){return x[a.s][a.l];};
    auto rdM=[&](Pos a){return M[h][a.s][a.l];};auto rdK=[&](Pos a){return G[a.s][a.l];};
    
    // keys seen by the row (exterior gap replaced by the record key where the wall pointer needs it)
    K hold[NS];if(h&&!first)for(int s=0;s<NS;s++){if(LW(s)&&wl[i][s].p1==-1)hold[s]=G[s][0],G[s][0]=wl[i][s].k;if(RW(s)&&wr[i][s].p0==1)hold[s]=G[s][wn[s]-2],G[s][wn[s]-2]=wr[i][s].k;}
    auto V_=[&](bool lw){int n=h?127-i:i,&x=vr[h][!lw];if(!(vside[h]&(lw?1:2)))x=n;viol[h]=1;vside[h]|=lw?1:2;};
    if(SAT&&(!h||SAT==2)&&!first)for(int s=0;s<NS;s++)if((LW(s)&&wl[i][s].M>=8191)||(RW(s)&&wr[i][s].M>=8191))V_(LW(s)&&wl[i][s].M>=8191);
    int newp0=f0?x[0][0]:0;
    for(int s=0;s<NS;s++)if(in(s))for(int l=0;l<wn[s];l++){Pos a{s,l};
      bool lw=LW(s)&&l==1,le=LW(s)&&l==0,rw=RW(s)&&l==wn[s]-2,re=RW(s)&&l==wn[s]-1;Rec&L=wl[i][s],&R=wr[i][s];
      if(le||re)continue;
      bool c0=s==0&&l==0,cl=s==7&&l==wn[7]-1;
      int pL=c0?pl:X(prev(a)),pR=cl?(f0?newp0:e0[i]):X(next(a)),pU=P[h][s][l],cu=abs(pL-pR);
      if(first){nM[s][l]=h?cu:0;nd[s][l]=0;
        if(lw||rw){Rec&q=lw?L:R;if(q.M!=nM[s][l]){V_(lw);Dl[h][!lw]=1<<20;}} continue;}
      int mU=rdM(a),mL=c0?0:rdM(prev(a))+abs(pU-pL),mR=cl?0:rdM(next(a))+abs(pU-pR);
      K kl=c0?K():rdK(prev(a)),kr=rdK(a),k2=mx(kl,kr); // gaps (j-1,j), (j,j+1)
      if(lw||rw){ // wall cell: only the inner candidate is recomputed
        Rec&q=lw?L:R;int inn=lw?1:-1,o=lw?q.p1:q.p0,c=(lw?mR:mL)+cu;bool bad;
        bool ic=!rdc(lw?next(a):prev(a));int&dd=Dl[h][!lw],D0=dd;dd=max(dd,q.M-c);
        if(o==inn)bad=c!=q.M||(h&&!((lw?kr:kl)==q.k));
        else if(!h)bad=lw?c<q.M:(o==0?c<q.M:c<=q.M);
        else{K z=o==0?(lw?kr:kl):k2;bool innerwins=lw?z.w==1:z.w==0;bad=c<q.M||(c==q.M&&innerwins);}
        if(bad)V_(lw);nM[s][l]=q.M;nd[s][l]=o;
        if(vside[h]&(lw?1:2)){nM[s][l]=max(0,min(q.M-D0,c));nc[s][l]=1;if(ic&&c<q.M-D0)nc[s][l]=0,nd[s][l]=inn;}
        continue;}
      int b=mU,dd=0;
      if(!h){if(!c0&&mL<b)b=mL,dd=-1;if(!cl&&mR<b)b=mR,dd=1;}
      else{bool LU=!c0&&(mL<mU||(mL==mU&&!kl.w)),RU=!cl&&(mR<mU||(mR==mU&&kr.w)),RL=!cl&&(c0||mR<mL||(mR==mL&&k2.w));
        if(LU&&!RL)b=mL,dd=-1;else if(RU&&(RL||!LU))b=mR,dd=1;}
      nM[s][l]=b+cu;nd[s][l]=dd;{bool q=0;Pos sel=dd<0?prev(a):dd?next(a):a;if(rdc(sel))q=1;if(rdc(a)&&mU<=b)q=1;if(!c0&&rdc(prev(a))&&mL<=b)q=1;if(!cl&&rdc(next(a))&&mR<=b)q=1;
        if(h){bool u=mU==b,l_=!c0&&mL==b,r_=!cl&&mR==b;bool gl=!c0&&rdk(prev(a)),gr=rdk(a);if((u&&l_&&gl)||(u&&r_&&gr)||(l_&&r_&&(gl||gr)))q=1;}nc[s][l]=q;}if(nM[s][l]>=16384){if(!viol[h]){puts("OVF");exit(3);}nM[s][l]&=16383;}}
    for(int s=0;s<NS;s++){if(LW(s))nd[s][0]=wl[i][s].p0;if(RW(s))nd[s][wn[s]-1]=wr[i][s].p1;}
    if(h)for(int s=0;s<NS;s++)if(in(s))for(int l=0;l<wn[s];l++){Pos a{s,l};
      bool ex=(LW(s)&&l==0)||(RW(s)&&l>=wn[s]-2);if(ex)continue;
      if(first||(s==7&&l==wn[7]-1)){nG[s][l]=SENT;continue;}
      Pos b=next(a);int c1=nd[s][l],c2=nd[b.s][b.l],df=1+c2-c1;if(df<0||(int)b.s>=NS){if(!viol[h]){puts("CROSS");exit(3);}df=1;}
      nk[s][l]=nc[s][l]||nc[b.s][b.l];if(df==0)nG[s][l]=K{i+1,c1==1};
      else{Pos g=c1<0?prev(a):c1?b:a;K k=rdK(g);nk[s][l]|=rdk(g);for(int q=1;q<df;q++){g=next(g);k=mx(k,rdK(g));nk[s][l]|=rdk(g);}nG[s][l]=k;}}
    // wall records of interior boundaries, selected key of row i+1
    auto selk=[&](Pos a){int o=nd[a.s][a.l];return first?K():o<0?rdK(prev(a)):o>0?rdK(a):K();};
    for(int s=0;s<NS;s++)if(in(s)){
      if(s&&in(s-1)){Pos a{s,1};wl[i][s]=Rec{nM[s][1],nd[s][0],nd[s][1],selk(a)};}
      if(s<7&&in(s+1)){Pos a{s,wn[s]-2};wr[i][s]=Rec{nM[s][a.l],nd[s][a.l],nd[s][a.l+1],selk(a)};}}
    // restore the held exterior keys, then commit
    if(h&&!first)for(int s=0;s<NS;s++){if(LW(s)&&wl[i][s].p1==-1)G[s][0]=hold[s];if(RW(s)&&wr[i][s].p0==1)G[s][wn[s]-2]=hold[s];}
    if(first&&t>=0&&RW(t)){int q=wn[t];M[h][t][q-1]=M[h][t][q];if(h){G[t][q-2]=G[t][q-1];G[t][q-1]=G[t][q];}}
    for(int s=0;s<NS;s++)if(in(s))for(int l=0;l<wn[s];l++){P[h][s][l]=x[s][l];ptr[i][s][l]=nd[s][l];
      bool e=(LW(s)&&l==0)||(RW(s)&&l==wn[s]-1);if(!e)M[h][s][l]=nM[s][l],dc[h][s][l]=nc[s][l];else dc[h][s][l]=viol[h]&&(vside[h]>>(l!=0)&1);
      if(h&&!(e||(RW(s)&&l==wn[s]-2)))G[s][l]=nG[s][l],dk[s][l]=nk[s][l];else if(h)dk[s][l]=viol[h]&&(vside[h]>>(l!=0)&1);}
    return nw;}
  // join: F row 64 without CU + G64, order by keys; returns k (row 64) and h (row 63)
  void meet(Pos&k,Pos&h0){int bv=1e9;Pos bk{0,0};int bd=0;K run;bool any=0;
    for(int s=0;s<NS;s++)for(int l=0;l<w[s];l++){Pos a{s,l};bool c0=s==0&&l==0,cl=s==7&&l==w[7]-1;int b=M[0][s][l],dd=0,u=P[0][s][l];
      if(!c0){Pos q=prev(a);int c=M[0][q.s][q.l]+abs(u-P[1][q.s][q.l]);if(c<b)b=c,dd=-1;}
      if(!cl){Pos q=next(a);int c=M[0][q.s][q.l]+abs(u-P[1][q.s][q.l]);if(c<b)b=c,dd=1;}
      b+=M[1][s][l];if(!any||b<bv||(b==bv&&run.w)){any=1;bv=b;bk=a;bd=dd;run=K{0,0};}
      run=mx(run,G[s][l]);}
    k=bk;h0=bd==0?bk:bd<0?prev(bk):next(bk);}
  // tolerated violations: info per half and side; the winner must be clean and strictly better than the lower bound of every other column
  struct Tl{int wall,reach,z;}; bool tl[2][2]; Tl ti[2][2];
  int col(Pos a){int c=a.l;for(int s=0;s<a.s;s++)c+=w[s];return c;}
  bool proof(){static int F0[NS][NL],G0[NS][NL];memcpy(F0,M[0],sizeof F0);memcpy(G0,M[1],sizeof G0);static int F0_[2][NS][NL];memcpy(F0_,M,sizeof F0_);static bool ec[2][NS][NL];
    for(int h=0;h<2;h++){memset(ec[h],0,sizeof ec[h]);for(int k=0;k<2;k++)if(tl[h][k])for(int s=0;s<NS;s++)for(int l=0;l<w[s];l++){int c=col({s,l}),W=ti[h][k].wall;bool in=ti[h][k].z>>s&1;if(c==W+(k?1:-1)||!in){ec[h][s][l]=1;M[h][s][l]=F0_[h][s][l]-max(Dl[h][0],Dl[h][1]);}}
      if(tl[h][0]||tl[h][1])for(int s=0;s<NS;s++)for(int l=0;l<w[s];l++){int c=col({s,l});if(ti[h][0].z>>s&1&&!ec[h][s][l])ec[h][s][l]=dc[h][s][l];(void)c;}}
    bool ok=1;int bc=1e9,bd=1e9;K run;bool rk=0;
    for(int s=0;s<NS;s++)for(int l=0;l<w[s];l++){Pos a{s,l};int u=P[0][s][l],b=M[0][s][l];int cc=1e9,cd=1e9;auto cn=[&](Pos q,int v){(ec[0][q.s][q.l]?cd:cc)=min(ec[0][q.s][q.l]?cd:cc,v);};cn(a,b);if(s||l){Pos q=prev(a);cn(q,M[0][q.s][q.l]+abs(u-P[1][q.s][q.l]));}if(!(s==7&&l==w[7]-1)){Pos q=next(a);cn(q,M[0][q.s][q.l]+abs(u-P[1][q.s][q.l]));}
      int T=min(cc,cd)+M[1][s][l];bool di=cd<=cc||ec[1][s][l];if(di){bd=min(bd,T);rk=1;}
      else{if(T<bc){bc=T;ok=1;rk=0;}else if(T==bc){if(rk)ok=0;}}
      if(tl[1][0]||tl[1][1])if(dk[s][l])rk=1;}
    if(bd<=bc)ok=0;if(!ok){int be=1e9;for(int s=0;s<NS;s++)for(int l=0;l<w[s];l++){bool x=ec[0][s][l]&&!(ti[0][0].z>>s&1&&tl[0][0]+tl[0][1]);(void)x;}(void)be;if(bd>bc)ft++;else if(bd<bc-max(max(Dl[0][0],Dl[0][1]),max(Dl[1][0],Dl[1][1])))fi++;else fd++;}memcpy(M[0],F0,sizeof F0);memcpy(M[1],G0,sizeof G0);return ok;}
  void trace(){Pos k,q;meet(k,q);d[63]=q;for(int i=63;i>0;i--){int o=ptr[i][q.s][q.l];q=o==0?q:o<0?prev(q):next(q);d[i-1]=q;}q=k;d[64]=q;for(int i=64;i<127;i++){int o=ptr[i][q.s][q.l];q=o==0?q:o<0?prev(q):next(q);d[i+1]=q;}
    int ch[2];for(int h=0;h<2;h++){int m=0;for(int n=0;n<63;n++){Pos a=h?d[64+n]:d[63-n],b=h?d[65+n]:d[62-n];if(a.s!=b.s||a.l/5!=b.l/5)m++;}ch[h]=24+6*m+!h;}
    btc=max(ch[0],ch[1]);bt+=btc;}
  int btc=0; long iss=0,wrc=0,idle=0,wstall=0;int wfm[2]={0,0};
  // ---------------------------------------------------------------- cycle model of the scan (fetch FSM of top.v)
  struct Row{int x=0;int8_t kl[8]={0},kr[8]={0};uint8_t vl=255,vr=255;uint32_t rb[10]={0};int n=0;vector<pair<int,uint32_t>> wr;int zm=0,h=0,first=0;bool ed=0;};   // ed: edge word written (shift passes with slabs 0 and 7)
  // lanes of slab s written back in a row whose seam pixel is D, shrinking slab t (w: widths after the removal); second: slab reserved
  bool wmask(Pos D,int t,int s,uint32_t&m,const int*wn){m=0;if(D.s<=t){if(s<D.s||s>t)return 0;for(int l=s==D.s?D.l:0;l<wn[s];l++)m|=1u<<l;return 1;}if(s<=t||s>D.s)return 0;for(int l=0;l<=(s==D.s?D.l:wn[s]-1);l++)m|=1u<<l;return 1;}
  int VL[2]={255,255},VR[2]={255,255},wsl[2]={255,255},wsr[2]={255,255};int rdl=0;
  void rows(int h,int zm,int t,vector<Row>&q,const int*wn,bool dp=1,int n0=0){for(int n=0;n<64;n++){int i=h?127-n:n;Row r;r.vl=wsl[h];r.vr=wsr[h];for(int s=0;s<8;s++)r.kl[s]=!SKU||wl[i][s].p1!=0,r.kr[s]=!SKU||wr[i][s].p0!=0;r.h=h;r.zm=dp?zm:0;r.ed=t>=0&&n>=n0&&(EDG==2?(zm>>7&1)&&((d[i].s==7&&d[i].l>=wn[7]+(t==7)-2)||(d[i].s==0&&d[i].l==0)):(zm&129)==129);if(EDG==1&&dp&&t>=0&&n>=n0&&d[i].s==7&&d[i].l==wn[7]-(t==7?0:1)&&(zm&1))r.x=1,r.rb[r.n++]=h?0xfffff0:0x0fffff,xops++;
      for(int s=0;s<NS;s++)if(zm>>s&1){uint32_t m;{uint32_t x=(1u<<(wn[s]+(s==t&&n>=n0)))-1,y=0;for(int l=0;l<NL;l++)if(x>>l&1)y|=1u<<(h?23-l:l);r.rb[r.n]=y;}if(t>=0&&n>=n0&&wmask(d[i],t,s,m,wn))r.wr.push_back({r.n,m});r.n++;}q.push_back(r);}}
  // macros (bit mask) of a record. side 0 = left / edge, 1 = right
  static int mac(int side,int s,int h){if(ORG==0)return 7;if(ORG==1)return side?0x38:7;
    int N=ORG,k=side?6+s:s,b=(h||!SAT)?3:2;if(N==4&&!side&&!s)b=2; // word number: 0 edge, 1..6 left, 7..12 right
    int m=0;for(int j=0;j<b;j++)m|=1<<((k*b+j+(side?(N==5?2:0):0))%N);return m;}
  int sched(vector<Row> q[2],bool cnt=1){int c=0,tm[2]={0,0},fc[2]={0,0},nx=0,bn=0,bo=0;size_t ix[2]={0,0};struct E{int c;uint32_t m;};deque<E> f[2];const Row*cur=0;uint32_t prb=0;int curh=0;(void)curh;
    const int R=64;static int rd[64],wadd[64][6],rel[64][2];memset(rd,0,sizeof rd);memset(wadd,0,sizeof wadd);memset(rel,0,sizeof rel);int pend[6]={0};static int rd2[64][2],wr2[64][2];memset(rd2,0,sizeof rd2);memset(wr2,0,sizeof wr2);deque<int> rq[2];int sl[10];
    while(ix[0]<q[0].size()||ix[1]<q[1].size()||bn){
      int p=c%R;fc[0]-=rel[p][0];fc[1]-=rel[p][1];rel[p][0]=rel[p][1]=0;
      bool is=0;
      if(bn){is=1;bo++;bn--;}
      else{int h=ix[nx]<q[nx].size()?nx:nx^1;
        for(int tr=0;tr<(ORDER?1:2)&&!is;tr++,h^=1){if(ix[h]>=q[h].size())continue;const Row&r=q[h][ix[h]];int need=r.wr.size(),pm=0;for(int k=0;k<6;k++)pm=max(pm,pend[k]);
          if(c<tm[h]||fc[h]+need>QD)continue;if(pm>THR){if(cnt)wstall++;continue;}
          is=1;cur=&r;bn=r.n-1;bo=0;tm[h]=c+SP[h];ix[h]++;fc[h]+=need;for(auto&x:r.wr)if(x.second)f[h].push_back({c+x.first+LAT,x.second});else rel[(c+x.first+LAT)%R][h]++;nx=h^1;}}
      if(is){ // wall accesses of this slab op: read 3 cycles later, edge write visible after 8, records after 13
        if(cnt)iss++;int k=0;if(cur->x)sl[k++]=-1;for(int s=0;s<8;s++)if(cur->zm>>s&1)sl[k++]=s;
        if(k&&sl[bo]<0){}else if(k&&ORG==2){int s=sl[bo],z=cur->zm;auto in=[&](int s){return s>=0&&s<8&&(z>>s&1);};int h=cur->h,T=ix[h]&1;
          if(s==0&&!in(7))rd2[(c+3)%R][T]++; // last pixel of the row; the first pixel is in the free lanes of slab 7
          auto rec=[&](int lat,int (*q)[2],bool key,int x){q[(c+lat)%R][0]++;q[(c+lat)%R][1]++;if(h&&key)q[(c+lat)%R][x]++;};
          if(s&&!in(s-1)&&!(L6&&s==6))rec(3,rd2,1,T);if(s<7&&!in(s+1))rec(3,rd2,1,T^1);
          if(s==7&&cur->ed&&(EDG!=1||cur->x))wr2[(c+8)%R][T]++;
          if(s&&in(s-1)&&(LA[h]>>s&1)&&(cur->vl>>s&1)&&!(L6&&s==6))rec(13,wr2,cur->kl[s],T);if(s<7&&in(s+1)&&(RB[h]>>s&1)&&(cur->vr>>s&1))rec(13,wr2,cur->kr[s],T^1);}
        else if(k){int s=sl[bo],z=cur->zm;auto in=[&](int s){return s>=0&&s<8&&(z>>s&1);};int h=cur->h;
          int m=0;if(s==0||(s==7&&!in(0)))m|=mac(0,0,h);if(s&&!in(s-1))m|=mac(0,s,h);if(s<7&&!in(s+1))m|=mac(1,s,h);rd[(c+3)%R]=m;
          auto add=[&](int lat,int mk){for(int j=0;j<6;j++)if(mk>>j&1)wadd[(c+lat)%R][j]++;};
          if(s==7&&cur->ed)add(8,mac(0,0,h));
          if(s&&in(s-1)&&(LA[h]>>s&1))add(13,mac(0,s,h));if(s<7&&in(s+1)&&(RB[h]>>s&1))add(13,mac(1,s,h));}}
      {uint32_t busy=0;if(is){busy=WB&&prb?prb:0xffffff;}prb=is?cur->rb[bo]:0;
        if(busy!=0xffffff){bool a=f[0].size()&&f[0].front().c<=c,b=f[1].size()&&f[1].front().c<=c;uint32_t ma=0,mb=0;if(a)ma=f[0].front().m;
        if(b)for(int l=0;l<NL;l++)if(f[1].front().m>>l&1)mb|=1u<<(23-l);auto G=[](uint32_t m){uint32_t r=0;for(int i=0;i<8;i++)if(m>>(3*i)&7)r|=7<<(3*i);return r;};if(!WB)ma=G(ma),mb=G(mb);bool clash=ma&mb;
        bool pa=a&&!(b&&clash&&nx)&&!(ma&busy),pb=b&&!(a&&clash&&!nx)&&!(mb&busy);if(pa)f[0].pop_front(),fc[0]--;if(pb)f[1].pop_front(),fc[1]--;if(cnt&&!is){if(pa||pb)wrc++;else idle++;}}}
      if(ORG==2)for(int j=0;j<2;j++){for(int k=0;k<rd2[p][j];k++)rq[j].push_back(c);rd2[p][j]=0;pend[j]+=wr2[p][j];wr2[p][j]=0;if(cnt)wfm[j]=max(wfm[j],pend[j]);if(rq[j].size()){if(cnt)rdl=max(rdl,c-rq[j].front());rq[j].pop_front();}else if(pend[j])pend[j]--;}
      else for(int j=0;j<6;j++){pend[j]+=wadd[p][j];wadd[p][j]=0;if(cnt){int&x=wfm[ORG==1&&j>=3];x=max(x,pend[j]);}if(pend[j]&&!(rd[p]>>j&1))pend[j]--;}
      rd[p]=0;c++;}
    return c;}
  void half(int h,int zm,int t,bool dp){Dl[h][0]=Dl[h][1]=0;for(int n=0;n<64;n++){uint32_t wm[NS];row(h,h?127-n:n,zm,t,dp,wm);}}
  static int sp(int a,int b){return ((2<<b)-1)&~((1<<a)-1);}
  // smallest legal mask that contains m: every interval has at least two slabs and ends at allowed walls. pr: preferred neighbour for a single slab (0 left, 1 right)
  int clo(int h,int m,int pr){for(bool ch=1;ch;){ch=0;for(int s=0;s<NS;s++)if(m>>s&1){bool l=s&&!(m>>(s-1)&1),r=s<7&&!(m>>(s+1)&1);
        if(MIN2&&(l||s==0)&&(r||s==7)){m|=1<<(s==0?1:s==7?6:pr?s+1:s-1);ch=1;continue;}
        if(l&&!(LA[h]&VL[h]&1<<s))m|=1<<(s-1),ch=1;if(r&&!(RB[h]&VR[h]&1<<s))m|=1<<(s+1),ch=1;}}return m;}
  int plan(int zm[2],bool&so){int raw[2],lo[2],hi[2],pr[2];bool full[2]={0,0};
      for(int h=0;h<2;h++){lo[h]=9;hi[h]=-1;Pos L{9,0},R{-1,0};for(int n=0;n<64;n++){Pos p=d[h?127-n:n];if(p.s<L.s||(p.s==L.s&&p.l<L.l))L=p;if(p.s>R.s||(p.s==R.s&&p.l>R.l))R=p;}
        lo[h]=L.s;hi[h]=R.s;if((L.s==0&&L.l==0)||(R.s==7&&R.l>=w[7]-(EDG?1:2)))full[h]=1;
        int cl=L.l,cr=R.l;for(int s=0;s<L.s;s++)cl+=w[s];for(int s=0;s<R.s;s++)cr+=w[s];int ml=ML,mr=MR;if(MSM>=0&&cr-cl<=SMX)ml=mr=MSM;if(hs[h][0])ml+=HB;if(hs[h][1])mr+=HB;if(!h)ml+=MF,mr+=MF;ml=max(ml,1);mr=max(mr,1);
        int a=L.s-(L.s&&L.l<2+ml),b=R.s+(R.s<7&&R.l>w[R.s]-3-mr);raw[h]=sp(a,b)|(full[h]?0x81:0);if(dirty[h]){int d=dirty[h],u=raw[h]|d;/* fill between */if(!(raw[h]&d)&&!(raw[h]<<1&d)&&!(raw[h]>>1&d)){int x=31-__builtin_clz(raw[h]),y=__builtin_ctz(d);if(y>x)u|=sp(x,y);else u|=sp(31-__builtin_clz(d),__builtin_ctz(raw[h]));}raw[h]=u;}
        if(sc[h]){if(raw[h]&st[h])raw[h]|=st[h],sc[h]--;else sc[h]=0;}
        pr[h]=L.l+R.l>=w[L.s]-1;}  // used for a single slab only: neighbour on the closer side
      auto zt=[&](int h,int s){return clo(h,raw[h]|sp(min(lo[h],s),max(hi[h],s)),pr[h]);};
      auto cst=[&](int t,bool&o){o=0;for(int i=0;i<H;i++){int k=d[i].s<=t?t-d[i].s+1:d[i].s-t;if(k>QD||k>2)o=1;}};
      int t=-1;
      if(TP==2){int best=1e9;for(int s=0;s<NS;s++){if(w[s]<=MINW)continue;bool o;cst(s,o);int c;if(o)c=100000+abs(s-d[63].s);else{int wn[8];memcpy(wn,w,sizeof wn);wn[s]--;vector<Row> q[2];for(int h=0;h<2;h++)rows(h,zt(h,s),s,q[h],wn);c=sched(q,0)*4+abs(2*s+1-d[63].s*2-(d[63].l>=HL));}if(c<best)best=c,t=s;}}
      else{for(int h=0;h<2;h++)zm[h]=clo(h,raw[h],pr[h]);int smin=min(lo[0],lo[1]),smax=max(hi[0],hi[1]),c=d[63].s,f=d[63].l<HL?-1:0;
        int cand[]={c+f,f?c:c-1,c+1,c-2,c+2,c-3,c+3,c-4,c+4,c-5,c+5,c-6,c+6,c-7,c+7};
        auto pick=[&](int need){for(int s:cand){if(s<0||s>7||w[s]<=MINW)continue;if(need<9&&(s<smax-2||s>smin+1))continue;if((need&1)&&!(need&8)&&!(zm[0]>>s&zm[1]>>s&1))continue;if((need&2)&&!(need&8)&&(s<smax-1||s>smin))continue;return s;}return -1;};
        if(TP==1){int o[]={3,2,1,0,9};for(int k=0;k<5&&t<0;k++)t=pick(o[k]);}   // prefer slabs that need one write per row
        else{int o[]={1,0,9};for(int k=0;k<3&&t<0;k++)t=pick(o[k]);}}
      assert(t>=0);cst(t,so);for(int h=0;h<2;h++)zm[h]=zt(h,t);
      if(OPP&&!so)for(int g=1;g;){g=0;for(int h=0;h<2;h++)if(__builtin_popcount(zm[0])+__builtin_popcount(zm[1])<OPP&&__builtin_popcount(zm[h])<=__builtin_popcount(zm[h^1])&&!full[h]){ // add a slab on the side with the smaller margin
            int a=__builtin_ctz(zm[h]),b=31-__builtin_clz(zm[h]);int L=1e9,R=1e9;if(a)for(int i=64*h;i<64*h+64;i++){int x=d[i].l;for(int s=a;s<d[i].s;s++)x+=w[s];L=min(L,x);}if(b<7)for(int i=64*h;i<64*h+64;i++){int x=w[d[i].s]-1-d[i].l;for(int s=d[i].s+1;s<=b;s++)x+=w[s];R=min(R,x);}
            if(min(L,R)>40)continue;zm[h]|=L<=R?1<<(a-1):1<<(b+1);g=1;}}
      return t;}
  void add(int c){scan+=c;cyc+=c;}
  void pass(bool cold){vector<Row> q[2];viol[0]=viol[1]=0;vside[0]=vside[1]=0;memset(Dl,0,sizeof Dl);memset(tl,0,sizeof tl);
    if(cold){vector<Row> cq[2];int cl=0;if(ORG==2){}half(0,255,-1,1);half(1,255,-1,1);rows(1,255,-1,cq[1],w);int x=sched(cq,0);cyc=KFIX;if(THR<99){int th=THR;THR=99;x-=sched(cq,0);THR=th;cyc+=x;}(void)cl;}
    else{int zm[2];bool so;int t=plan(zm,so);w[t]--;dirty[0]=dirty[1]=0;
      if(verbose)printf("  t %d F %02x G %02x%s",t,zm[0],zm[1],so?" SHIFTONLY":"");
      if(so){shiftonly++;int o=QD;QD=9;for(int h=0;h<2;h++)half(h,255,t,0),rows(h,255,t,q[h],w,0);add(sched(q)+KREP);QD=o;vector<Row> r[2];for(int h=0;h<2;h++)half(h,255,-1,1),rows(h,255,-1,r[h],w);add(sched(r)+KPASS);viol[0]=viol[1]=0;}
      else{if(ORA){static Sce T;for(int h=0;h<2;h++)for(;;){T=*this;T.half(h,zm[h],t,1);if(!T.viol[h])break;int z=zm[h];
            for(int s=0;s<8;s++)if(zm[h]>>s&1){if((T.vside[h]&1)&&s&&!(zm[h]>>(s-1)&1))z|=1<<(s-1);if((T.vside[h]&2)&&s<7&&!(zm[h]>>(s+1)&1))z|=1<<(s+1);}zm[h]=clo(h,z,0);}}
        for(int h=0;h<2;h++)for(int k=0;k<2;k++)if(hs[h][k])hs[h][k]--;
        // zone of a repeated half: one more slab on every violated side
        auto wid=[&](int h,int sd){int z=zm[h];for(int s=0;s<8;s++)if(zm[h]>>s&1){if((sd&1)&&s&&!(zm[h]>>(s-1)&1))z|=1<<(s-1);if((sd&2)&&s<7&&!(zm[h]>>(s+1)&1))z|=1<<(s+1);}
          for(int k=0;k<2;k++)if(sd>>k&1)hs[h][k]=HC;replays++;if(verbose)printf(" REPLAY%d %02x side %d",h,z,sd);z=clo(h,z,0);if(STK)st[h]=z,sc[h]=STK;return z;};memset(hs,0,HC?0:sizeof hs);
        for(int h=0;h<2;h++){wsl[h]=wsr[h]=255;if(ONE&&(ONE==1||(__builtin_popcount(zm[0])>=4&&__builtin_popcount(zm[1])>=4))){ // write only the side of an inner border that faces the slab of row 63 / 64
            for(int s=1;s<7;s+=2)if((zm[h]>>s&3)==3){int cs=0;for(int i=64*h;i<64*h+64;i++)cs+=d[i].s<=s?1:-1;if(cs>=0)wsl[h]&=~(1<<(s+1));else wsr[h]&=~(1<<s);}}}
        for(int h=0;h<2;h++)half(h,zm[h],t,1),rows(h,zm[h],t,q[h],w),winhist[__builtin_popcount(zm[h])]++;
        auto tolerate=[&](int h){if(!TOL||!viol[h])return;int nd=0;int z=zm[h],a=__builtin_ctz(z),b=31-__builtin_clz(z);int za=a,zb=b;bool two=z!=sp(a,b);if(two){for(zb=0;z>>(zb+1)&1;)zb++;for(za=7;z>>(za-1)&1;)za--;if(!(z&1)||!(z>>7)||z!=(sp(0,zb)|sp(za,7))||za-zb<2){early++;W3++;return;}a=za;b=zb;}
          for(int k=0;k<2;k++)if(vside[h]>>k&1){int s=k?b:a,W=col({s,k?w[s]-2:1}),r=64-vr[h][k];tl[h][k]=1;ti[h][0].z=ti[h][1].z=zm[h];ti[h][k].wall=W;ti[h][k].reach=r;
            for(int x=0;x<8;x++){int c=col({x,0});if(c<=W+r+3&&c+w[x]-1>=W-r-3)nd|=1<<x;}
            if(Dl[h][k]>=16384||(TWID&&__builtin_popcount(nd|z)>__builtin_popcount(z)+TWID+(vside[h]==3))){tl[h][0]=tl[h][1]=0;early++;return;}}
          dirty[h]=nd;viol[h]=0;};
        tolerate(0);tolerate(1);
        if(REPL==2)for(int h=0;h<2;h++){int done=0;while(viol[h]){int v=99;for(int k=0;k<2;k++)if(vside[h]>>k&1)v=min(v,vr[h][k]);v=min(63,v+DET);int sd=0;for(int k=0;k<2;k++)if((vside[h]>>k&1)&&vr[h][k]<=v)sd|=1<<k;
            q[h].resize(q[h].size()-63+v);done=max(done,v+1);zm[h]=wid(h,sd);viol[h]=0;vside[h]=0;half(h,zm[h],-1,1);rows(h,zm[h],t,q[h],w,1,done);}}
        {int cc=sched(q);add(cc+KPASS);int by=0;for(int h=0;h<2;h++)for(auto&r:q[h]){int z=r.zm,rc=0;for(int s=0;s<8;s++)if(z>>s&1){bool l=s&&(z>>(s-1)&1),r_=s<7&&(z>>(s+1)&1);if(s)rc+=l?LA[h]>>s&1:1;if(s<7)rc+=r_?RB[h]>>s&1:1;}int e=0;if((z&129)==1)e=1;if((z&129)==129)e=1;by+=rc*(h?3:2)+e;ops++;}byt+=by;lost+=max(0,(by+1)/2-cc);need2+=max(cc,(by+1)/2);}
        for(;;){
        while(viol[0]||viol[1]){vector<Row> r[2];for(int h=0;h<2;h++)if(viol[h]){zm[h]=wid(h,vside[h]);viol[h]=0;vside[h]=0;half(h,zm[h],-1,1);rows(h,zm[h],-1,r[h],w);}
          int c=sched(r)+KREP;rep+=c;add(c);}
          if(!dirty[0]&&!dirty[1])break;if(proof()){tol++;if(STK&&KT)for(int h=0;h<2;h++)if(dirty[h])st[h]=clo(h,zm[h]|dirty[h],0),sc[h]=STK;break;}tolfail++;add(20);for(int h=0;h<2;h++)if(dirty[h])viol[h]=1,dirty[h]=0,tl[h][0]=tl[h][1]=0;}}
      lz[0]=zm[0];lz[1]=zm[1];if(verbose)puts("");}
    if(!cold)for(int h=0;h<2;h++)for(int s=1;s<7;s+=2)if((lz[h]>>s&3)==3){VR[h]=(VR[h]&~(1<<s))|(wsr[h]&1<<s);VL[h]=(VL[h]&~(2<<s))|(wsl[h]&2<<s);}
    trace();cyc+=KJOIN+btc;}
  int lz[2];long xops=0,rep=0,byt=0,lost=0,need2=0,ops=0;
};
int main(int a,char**v){auto ls=[&](char*x,int*o,int n){int k=0;for(char*p=strtok(x,",");p;p=strtok(0,","))o[k++]=strtol(p,0,0);for(;k<n;k++)o[k]=o[k-1];};int bad=0,nf=0,quiet=0;double sum=0,ps=0,ns=0;int nn=0;int RL=0;long XO=0;long LB=0;long Q[3]={0,0,0},Z[4]={0,0,0,0};long rp=0,so=0,ws=0,rc=0;int fm[2]={0,0};map<int,long> hh;vector<string> fs;
 for(int i=1;i<a;i++){string s=v[i];auto I=[&]{return atoi(v[++i]);};if(s=="-v")verbose=1;else if(s=="-s")quiet=1;
   else if(s=="-LA")ls(v[++i],LA,2);else if(s=="-RB")ls(v[++i],RB,2);else if(s=="-m")ML=MR=I();else if(s=="-ml")ML=I();else if(s=="-mr")MR=I();else if(s=="-ms")MSM=I();else if(s=="-sx")SMX=I();
   else if(s=="-o")OPP=I();else if(s=="-t")TP=I();else if(s=="-c")HL=I();else if(s=="-w")MINW=I();else if(s=="-T")ls(v[++i],SP,2);else if(s=="-q")QD=I();else if(s=="-O")ORDER=I();else if(s=="-l")LAT=I();else if(s=="-W")ORG=I();else if(s=="-th")THR=I();else if(s=="-S")SAT=I();else if(s=="-2")MIN2=I();else if(s=="-ora")ORA=I();else if(s=="-wb")WB=I();else if(s=="-sku")SKU=I();else if(s=="-one")ONE=I();else if(s=="-l6")L6=I();else if(s=="-e")EDG=I();else if(s=="-k")STK=I();else if(s=="-kt")KT=I();else if(s=="-tol")TOL=I();else if(s=="-tw")TWID=I();else if(s=="-R")REPL=I();else if(s=="-D")DET=I();else if(s=="-hb")HB=I();else if(s=="-hc")HC=I();else if(s=="-mf")MF=I();
   else if(s=="-L"){ifstream f(v[++i]);string x;while(f>>x)fs.push_back(x);}else fs.push_back(s);}
 for(auto&fn:fs){vector<unsigned char>b(H*W0);FILE*F=fopen(fn.c_str(),"rb");if(!F||fread(b.data(),1,b.size(),F)!=b.size())return 1;fclose(F);
  VV p(H,V(W0));for(int i=0;i<H;i++)for(int j=0;j<W0;j++)p[i][j]=b[i*W0+j];
  static map<string,VV> dummy;VV out,g=gold(p,32,out);static Sce S;S=Sce();S.load(p);int err=0;
  for(int k=0;k<32;k++){S.pass(k==0);for(int i=0;i<H&&!err;i++){int c=S.d[i].l;for(int s=0;s<S.d[i].s;s++)c+=S.w[s];if(c!=g[k][i]){err=1;printf("%s seam %d row %d got %d want %d\n",fn.c_str(),k+1,i,c,g[k][i]);}}if(err)break;}
  bad+=err;nf++;sum+=S.cyc;if(fn.find("IMG0")!=string::npos)ps+=S.cyc;if(fn.find("nat")!=string::npos)ns+=S.cyc,nn++;Z[0]+=S.W3;LB+=S.lost;RL=max(RL,S.rdl);XO+=S.xops;Z[1]+=S.ft;Z[2]+=S.fi;Z[3]+=S.fd;Q[0]+=S.tol;Q[1]+=S.tolfail;Q[2]+=S.early;rp+=S.replays;so+=S.shiftonly;ws+=S.wstall;rc+=S.rep;for(int k=0;k<2;k++)fm[k]=max(fm[k],S.wfm[k]);for(auto&x:S.winhist)hh[x.first]+=x.second;
  if(!quiet){printf("%s total %ld scan %ld bt %ld iss %ld wr %ld idle %ld replays %ld (%ld) shiftonly %ld wfifo %d %d wstall %ld hist",fn.c_str(),S.cyc,S.scan,S.bt,S.iss,S.wrc,S.idle,S.replays,S.rep,S.shiftonly,S.wfm[0],S.wfm[1],S.wstall);for(auto&x:S.winhist)printf(" %d:%d",x.first,x.second);puts("");}}
 printf("tol %ld fail %ld early %ld | PAT2+5 %.0f | nat x2 %.0f | all x2 %.0f | bad %d/%d replays %ld (%.0f cyc/img) so %ld wfifo %d %d wstall %.0f/img hist",Q[0],Q[1],Q[2],ps,nn?2*ns/nn:0,2*sum/nf,bad,nf,rp,(double)rc/nf,so,fm[0],fm[1],(double)ws/nf);double t=0;for(auto&x:hh)t+=x.second;for(auto&x:hh)printf(" %d:%.0f%%",x.first,100*x.second/t);printf(" | read delay %d extra ops %ld",RL,XO);printf(" | 2-macro lower bound: lost %ld total",LB); printf(" | early3 %ld fail: tie %ld, below best-D %ld, within D %ld\n",Z[0],Z[1],Z[2],Z[3]);return bad!=0;}
