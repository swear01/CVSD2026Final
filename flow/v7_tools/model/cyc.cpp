// Cycle study copy of arch.cpp (slab-granular windows, RTL-calibrated scheduler, options: see main). State arrays are the physical ones; checked against a plain golden model.
// g++ -O2 -std=c++17 arch.cpp -o arch && ./arch [-v] [-m margin] img.raw...
#include <bits/stdc++.h>
using namespace std;
const int H=128,W0=188,NS=8,NL=24; typedef vector<int> V; typedef vector<V> VV;
int LA[2]={0x54,0x54},RB[2]={0x2a,0x2a}; // allowed left-start / right-end slabs per half (0 and 7 are free)
int ML[2][4]={{12,12,12,12},{12,12,12,12}},MR[2][4]={{12,12,12,12},{12,12,12,12}}; // margin [half][16-row band, 0 = start of the half]
int REPL=0,DRNJ=0,SPECBT=0,PLANO=0,F127=0,WPORT=1,GRP3=1,NPOL=0,BTM=6,V2=1,OVHX=-1,GT=6;int MARG=12,MINW=6,TMIN=6,QD=2,verbose=0,MERGE=1,TPOL=1,HL=12;
// ---------- golden ----------
VV gold(VV p,int n,VV&out){VV s;for(int q=0;q<n;q++){int w=p[0].size();V M(w,0);VV D(H,V(w,0));for(int i=1;i<H;i++){V N(w);for(int j=0;j<w;j++){int L=p[i][(j+w-1)%w],R=p[i][(j+1)%w],U=p[i-1][j],cu=abs(R-L),b=M[j]+cu,d=0;if(j){int c=M[j-1]+cu+abs(U-L);if(c<b)b=c,d=-1;}if(j<w-1){int c=M[j+1]+cu+abs(U-R);if(c<b)b=c,d=1;}N[j]=b;D[i][j]=d;}M=N;}
  int j=min_element(M.begin(),M.end())-M.begin();V g(H);for(int i=H-1;i>=0;i--){g[i]=j;j+=D[i][j];}for(int i=0;i<H;i++)p[i].erase(p[i].begin()+g[i]);s.push_back(g);}out=p;return s;}
// ---------- keys: {merge row, win}, win=1: right one better; max by row, tie -> the right operand ----------
struct K{int r=0,w=0;bool operator==(const K&o)const{return r==o.r&&w==o.w;}}; K mx(K a,K b){return b.r>=a.r?b:a;} const K SENT{128,0};
struct Rec{int M=0,p0=0,p1=0;K k;}; // wall record: M(wall lane), pointers of (lane0,lane1) or (w-2,w-1), selected key
struct Pos{int s,l;};
struct Sce{
  int img[H][NS][NL]; int8_t ptr[H][NS][NL]; Rec wl[H][8],wr[H][8]; int e0[H],e1[H],e2[H]; // wl[z]: lane 1 of slab 2z; wr[z]: lane w-2 of slab 2z+1; edges first,last,last-1
  int M[2][NS][NL],P[2][NS][NL];K G[NS][NL]; int w[NS]; Pos d[H]; bool viol[2];int vside[2],vrow[2];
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
    int pl=e1[i];if(t>=0&&D.s==7&&D.l==wo[7]-1)pl=e2[i]; // last pixel for column 0
    if(t>=0){
      for(int s=min(D.s,t);s<=max(D.s,t);s++)assert(in(s));
      if(D.s<=t)for(int s=D.s;s<=t;s++){for(int l=(s==D.s?D.l:0);l<wo[s];l++){x[s][l]=l==wo[s]-1?(s<t?img[i][s+1][0]:0):img[i][s][l+1];if(l<wn[s])wm[s]|=1u<<l;}}
      else for(int s=t+1;s<=D.s;s++)for(int l=0;l<=(s==D.s?D.l:wo[s]-1);l++){x[s][l]=l?img[i][s][l-1]:img[i][s-1][wo[s-1]-1];wm[s]|=1u<<l;}
      for(int s=0;s<NS;s++)if(wm[s]){memcpy(img[i][s],x[s],sizeof x[s]);nw++;}
    }
    if(f0&&f3){int l7=wn[7]-1;e0[i]=x[0][0];e1[i]=x[7][l7];e2[i]=x[7][l7-1];} // edge pixels are kept in every pass, shift-only ones too
    if(!dp)return nw;
    // DP over the window, all reads from the previous-row state
    int nM[NS][NL];int8_t nd[NS][NL];K nG[NS][NL];
    auto X=[&](Pos a){return x[a.s][a.l];};
    auto rdM=[&](Pos a){return M[h][a.s][a.l];};auto rdK=[&](Pos a){return G[a.s][a.l];};
    
    // keys seen by the row (exterior gap replaced by the record key where the wall pointer needs it)
    K hold[NS];if(h&&!first)for(int s=0;s<NS;s++){if(LW(s)&&wl[i][s].p1==-1)hold[s]=G[s][0],G[s][0]=wl[i][s].k;if(RW(s)&&wr[i][s].p0==1)hold[s]=G[s][wn[s]-2],G[s][wn[s]-2]=wr[i][s].k;}
    auto V_=[&](bool lw){if(!viol[h])vrow[h]=h?127-i:i;viol[h]=1;vside[h]|=lw?1:2;};
    int newp0=f0?x[0][0]:0;
    for(int s=0;s<NS;s++)if(in(s))for(int l=0;l<wn[s];l++){Pos a{s,l};
      bool lw=LW(s)&&l==1,le=LW(s)&&l==0,rw=RW(s)&&l==wn[s]-2,re=RW(s)&&l==wn[s]-1;Rec&L=wl[i][s],&R=wr[i][s];
      if(le||re)continue;
      bool c0=s==0&&l==0,cl=s==7&&l==wn[7]-1;
      int pL=c0?pl:X(prev(a)),pR=cl?(f0?newp0:e0[i]):X(next(a)),pU=P[h][s][l],cu=abs(pL-pR);
      if(first){nM[s][l]=h?cu:0;nd[s][l]=0;
        if(lw||rw){Rec&q=lw?L:R;if(q.M!=nM[s][l])V_(lw);} continue;}
      int mU=rdM(a),mL=c0?0:rdM(prev(a))+abs(pU-pL),mR=cl?0:rdM(next(a))+abs(pU-pR);
      K kl=c0?K():rdK(prev(a)),kr=rdK(a),k2=mx(kl,kr); // gaps (j-1,j), (j,j+1)
      if(lw||rw){ // wall cell: only the inner candidate is recomputed
        Rec&q=lw?L:R;int inn=lw?1:-1,o=lw?q.p1:q.p0,c=(lw?mR:mL)+cu;bool bad;
        if(o==inn)bad=c!=q.M||(h&&!((lw?kr:kl)==q.k));
        else if(!h)bad=lw?c<q.M:(o==0?c<q.M:c<=q.M);
        else{K z=o==0?(lw?kr:kl):k2;bool innerwins=lw?z.w==1:z.w==0;bad=c<q.M||(c==q.M&&innerwins);}
        if(bad)V_(lw);nM[s][l]=q.M;nd[s][l]=o;continue;}
      int b=mU,dd=0;
      if(!h){if(!c0&&mL<b)b=mL,dd=-1;if(!cl&&mR<b)b=mR,dd=1;}
      else{bool LU=!c0&&(mL<mU||(mL==mU&&!kl.w)),RU=!cl&&(mR<mU||(mR==mU&&kr.w)),RL=!cl&&(c0||mR<mL||(mR==mL&&k2.w));
        if(LU&&!RL)b=mL,dd=-1;else if(RU&&(RL||!LU))b=mR,dd=1;}
      nM[s][l]=b+cu;nd[s][l]=dd;if(nM[s][l]>=16384){if(!viol[h]){puts("OVF");exit(3);}nM[s][l]&=16383;}}
    for(int s=0;s<NS;s++){if(LW(s))nd[s][0]=wl[i][s].p0;if(RW(s))nd[s][wn[s]-1]=wr[i][s].p1;}
    if(h)for(int s=0;s<NS;s++)if(in(s))for(int l=0;l<wn[s];l++){Pos a{s,l};
      bool ex=(LW(s)&&l==0)||(RW(s)&&l>=wn[s]-2);if(ex)continue;
      if(first||(s==7&&l==wn[7]-1)){nG[s][l]=SENT;continue;}
      Pos b=next(a);int c1=nd[s][l],c2=nd[b.s][b.l],df=1+c2-c1;if(df<0||(int)b.s>=NS){if(!viol[h]){puts("CROSS");exit(3);}df=1;}
      if(df==0)nG[s][l]=K{i+1,c1==1};
      else{Pos g=c1<0?prev(a):c1?b:a;K k=rdK(g);for(int q=1;q<df;q++){g=next(g);k=mx(k,rdK(g));}nG[s][l]=k;}}
    // wall records of interior boundaries, selected key of row i+1
    auto selk=[&](Pos a){int o=nd[a.s][a.l];return first?K():o<0?rdK(prev(a)):o>0?rdK(a):K();};
    for(int s=0;s<NS;s++)if(in(s)){
      if(s&&in(s-1)){Pos a{s,1};wl[i][s]=Rec{nM[s][1],nd[s][0],nd[s][1],selk(a)};}
      if(s<7&&in(s+1)){Pos a{s,wn[s]-2};wr[i][s]=Rec{nM[s][a.l],nd[s][a.l],nd[s][a.l+1],selk(a)};}}
    // restore the held exterior keys, then commit
    if(h&&!first)for(int s=0;s<NS;s++){if(LW(s)&&wl[i][s].p1==-1)G[s][0]=hold[s];if(RW(s)&&wr[i][s].p0==1)G[s][wn[s]-2]=hold[s];}
    if(first&&t>=0&&RW(t)){int q=wn[t];M[h][t][q-1]=M[h][t][q];if(h){G[t][q-2]=G[t][q-1];G[t][q-1]=G[t][q];}}
    for(int s=0;s<NS;s++)if(in(s))for(int l=0;l<wn[s];l++){P[h][s][l]=x[s][l];ptr[i][s][l]=nd[s][l];
      bool e=(LW(s)&&l==0)||(RW(s)&&l==wn[s]-1);if(!e)M[h][s][l]=nM[s][l];
      if(h&&!(e||(RW(s)&&l==wn[s]-2)))G[s][l]=nG[s][l];}
    return nw;}
  // join: F row 64 without CU + G64, order by keys; returns k (row 64) and h (row 63)
  void meet(Pos&k,Pos&h0){int bv=1e9;Pos bk{0,0};int bd=0;K run;bool any=0;
    for(int s=0;s<NS;s++)for(int l=0;l<w[s];l++){Pos a{s,l};bool c0=s==0&&l==0,cl=s==7&&l==w[7]-1;int b=M[0][s][l],dd=0,u=P[0][s][l];
      if(!c0){Pos q=prev(a);int c=M[0][q.s][q.l]+abs(u-P[1][q.s][q.l]);if(c<b)b=c,dd=-1;}
      if(!cl){Pos q=next(a);int c=M[0][q.s][q.l]+abs(u-P[1][q.s][q.l]);if(c<b)b=c,dd=1;}
      b+=M[1][s][l];if(!any||b<bv||(b==bv&&run.w)){any=1;bv=b;bk=a;bd=dd;run=K{0,0};}
      run=mx(run,G[s][l]);}
    k=bk;h0=bd==0?bk:bd<0?prev(bk):next(bk);}
  void trace(){Pos k,q;meet(k,q);d[63]=q;for(int i=63;i>0;i--){int o=ptr[i][q.s][q.l];q=o==0?q:o<0?prev(q):next(q);d[i-1]=q;}q=k;d[64]=q;for(int i=64;i<127;i++){int o=ptr[i][q.s][q.l];q=o==0?q:o<0?prev(q):next(q);d[i+1]=q;}
    int ch[2];for(int h=0;h<2;h++){int m=0;for(int n=0;n<63;n++){Pos a=h?d[64+n]:d[63-n],b=h?d[65+n]:d[62-n];if(a.s!=b.s||a.l/5!=b.l/5)m++;}ch[h]=24+BTM*m+!h;miss+=m;}
    btc=(F127&&!npass)?49+ch[0]+ch[1]-48:max(ch[0],ch[1]);bt+=btc;}
  long miss=0;int btc=0,npass=0;
  // scan cycles: fetch FSM. n[h]: burst length, wq: per row slab masks
  struct Row{int n;vector<pair<int,uint32_t>> wr;int wrd=0,wwr=0;};
  long iss=0,wrc=0,idle=0;
  // cycle-level copy of the fetch FSM of top.v: strict alternation, 2-entry queues with reservation, 6-cycle row spacing, 3-lane bank groups
  int sched(vector<Row> q[2]){int c=0,tm[2]={0,0},fc[2]={0,0},nx=0,bn=0,bw=0;size_t ix[2]={0,0};struct E{int c;uint32_t m;};deque<E> f[2];double wb=0;bool prd=1;const int LW6=V2==1?7:V2==2?7:6;int lastiss=0;
    vector<array<int,2>> rel;
    while(ix[0]<q[0].size()||ix[1]<q[1].size()||bn){
      for(auto&r:rel)if(r[0]==c)fc[r[1]]--;
      bool rd=0;if(bn){bn--;rd=1;}else{int h=ix[nx]<q[nx].size()?nx:nx^1;auto&r=q[h][ix[h]];int need=r.wr.size();
        if(c>=tm[h]&&fc[h]+need<=QD&&!(WPORT&&wb>4)){rd=1;bn=r.n-1;tm[h]=c+(h?GT:TMIN);ix[h]++;fc[h]+=need;if(WPORT)wb+=r.wrd+r.wwr;for(auto&x:r.wr)if(x.second)f[h].push_back({c+x.first+LW6,x.second});else rel.push_back({c+x.first+LW6,h});nx=h^1;}}
      if(wb>0)wb-=1; 
      if(rd)iss++,lastiss=c;if(V2==1?!prd:!rd){bool a=f[0].size()&&f[0].front().c<=c&&!(V2==1&&prd),b=f[1].size()&&f[1].front().c<=c&&!(V2==1&&prd);bool clash=0;
        if(a&&b){uint32_t ma=f[0].front().m,mb=0;for(int l=0;l<NL;l++)if(f[1].front().m>>l&1)mb|=1u<<(23-l);if(GRP3){auto G=[](uint32_t m){uint32_t r=0;for(int i=0;i<8;i++)if(m>>(3*i)&7)r|=1<<i;return r;};clash=G(ma)&G(mb);}else clash=ma&mb;}
        bool pa=a&&!(b&&clash&&nx),pb=b&&!(a&&clash&&!nx);if(pa)f[0].pop_front(),fc[0]--;if(pb)f[1].pop_front(),fc[1]--;if(pa||pb)wrc++;else idle++;}
      prd=rd;c++;}
    return c;}
  void half(int h,int zm,int t,bool dp,vector<Row>&q){for(int n=0;n<64;n++){int i=h?127-n:n;uint32_t wm[NS];row(h,i,zm,t,dp,wm);Row r;r.n=0;for(int s=0;s<NS;s++)if(zm>>s&1){bool sh=t>=0&&((d[i].s<=s&&s<=t)||(t<s&&s<=d[i].s));if(sh)r.wr.push_back({r.n,wm[s]});r.n++;
        bool l0=s&&!(zm>>(s-1)&1),r0=s<7&&!(zm>>(s+1)&1);r.wrd+=(l0||r0||s==0||(s==7&&!(zm&1)));r.wwr+=(s==7&&(zm&1));if(s&&!l0&&(LA[h]>>s&1))r.wwr++;if(s<7&&!r0&&(RB[h]>>s&1))r.wwr++;}q.push_back(r);}}
  // close a slab mask to the allowed wall positions
  int clo(int h,int m){for(bool ch=1;ch;){ch=0;for(int s=0;s<NS;s++)if(m>>s&1){if(s&&!(m>>(s-1)&1)&&!(LA[h]>>s&1))m|=1<<(s-1),ch=1;if(s<7&&!(m>>(s+1)&1)&&!(RB[h]>>s&1))m|=1<<(s+1),ch=1;}}return m;}
  static int sp(int a,int b){return ((2<<b)-1)&~((1<<a)-1);}
  int plan(int zm[2],bool&so,int lo[2],int hi[2]){int raw[2];bool full[2]={0,0};
      for(int h=0;h<2;h++){lo[h]=9;hi[h]=-1;int a=9,b=-1;for(int n=0;n<64;n++){Pos p=d[h?127-n:n];int bd=n/16;lo[h]=min(lo[h],p.s);hi[h]=max(hi[h],p.s);
          a=min(a,p.s-(p.s&&p.l<2+ML[h][bd]));b=max(b,p.s+(p.s<7&&p.l>w[p.s]-3-MR[h][bd]));if((p.s==0&&p.l==0)||(p.s==7&&p.l>=w[7]-2))full[h]=1;}
        raw[h]=sp(a,b);zm[h]=clo(h,raw[h]|(full[h]?0x81:0));}
      auto zt=[&](int h,int s){return clo(h,raw[h]|sp(min(lo[h],s),max(hi[h],s))|(full[h]?0x81:0));};
      int t=-1;
      if(NPOL){int best=1e9;for(int s=0;s<NS;s++){if(w[s]<=MINW)continue;int c=0;for(int h=0;h<2;h++){c+=64*__builtin_popcount(zt(h,s));if(NPOL==1)for(int i=64*h;i<64*h+64;i++)c+=64*max(0,abs(d[i].s-s)-2+(d[i].s<=s));}
            if(NPOL==1)for(int n=0;n<64;n++){int e=0;uint32_t m[2]={0,0};for(int h=0;h<2;h++){Pos a=d[h?127-n:n];int k=a.s<=s?s-a.s+1:a.s-s;e+=k;if(k==1)for(int l=0;l<w[a.s];l++)if(a.s==s?l>=a.l&&l<w[s]-1:l<=a.l)m[h]|=1u<<(h?23-l:l);}if(m[0]&&m[1]&&!(m[0]&m[1]))e--;c+=e;}
            else{int k0=min(lo[0],lo[1]),k1=max(hi[0],hi[1]);if(s<k1-2||s>k0+1)c+=100000; // hardware form: window sizes, then distance to the centre slab
              int cc=d[63].s*2+(d[63].l>=HL);c+=NW*abs(2*s+1-cc);}
            if(c<best)best=c,t=s;}}
      else{int smin=min(lo[0],lo[1]),smax=max(hi[0],hi[1]),c=d[63].s,f=d[63].l<HL?-1:0;
        int cand[]={c+f,f?c:c-1,c+1,c-2,c+2,c-3,c+3,c-4,c+4,c-5,c+5,c-6,c+6,c-7,c+7};
        for(int rd=0;rd<3&&t<0;rd++)for(int s:cand){if(s<0||s>7||w[s]<=MINW)continue;
          if(rd<2&&(s<smax-2||s>smin+1))continue;if(rd<1&&!(zm[0]&zm[1]&(1<<s)))continue;t=s;break;}}
      assert(t>=0);so=0;for(int h=0;h<2;h++){zm[h]=zt(h,t);for(int i=64*h;i<64*h+64;i++){int k=d[i].s<=t?t-d[i].s+1:d[i].s-t;if(k>2)so=1;}}
      return t;}
  int NW=8;long ov=0,spec=0;
  void pass(bool cold){vector<Row> q[2];viol[0]=viol[1]=0;vside[0]=vside[1]=0;int last=7;
    if(cold){vector<Row> f;half(0,255,-1,1,f);half(1,255,-1,1,q[1]);long a=iss;int c=F127?5:sched(q)+4;iss=a;scan+=c;cyc+=c;}
    else{int zm[2],lo[2],hi[2];bool so;int t=plan(zm,so,lo,hi);if(F127&&npass==1)zm[1]=255;w[t]--;
      if(verbose)printf("  t %d F %02x G %02x%s",t,zm[0],zm[1],so?" SHIFTONLY":"");
      last=0;for(int s=0;s<8;s++)if((zm[0]|zm[1])>>s&1)last=s;
      if(so){shiftonly++;int o=QD;QD=9;for(int h=0;h<2;h++)half(h,255,t,0,q[h]),viol[h]=1;int c=sched(q)+20;QD=o;scan+=c;cyc+=c;zm[0]=zm[1]=255;last=7;
        vector<Row> r[2];for(int h=0;h<2;h++)viol[h]=0,half(h,255,-1,1,r[h]);c=sched(r);scan+=c;cyc+=c;}
      else{for(int h=0;h<2;h++){half(h,zm[h],t,1,q[h]);winhist[__builtin_popcount(zm[h])]++;}
        vector<Row> r[2];bool ab=0;
        if(REPL==2)for(int h=0;h<2;h++)while(viol[h]){ // abort the half at the violating row, restart it with a wider window while the other half goes on
            replays++;ab=1;int z=zm[h],v=min(63,vrow[h]+3);for(int s=0;s<8;s++)if(zm[h]>>s&1){if((vside[h]&1)&&s&&!(zm[h]>>(s-1)&1))z|=1<<(s-1);if((vside[h]&2)&&s<7&&!(zm[h]>>(s+1)&1))z|=1<<(s+1);}
            z=clo(h,z);for(int s=0;s<8;s++)if(z>>s&1)last=max(last,s);viol[h]=0;vside[h]=0;vector<Row> x;half(h,z,-1,1,x);
            // rows after the abort still carry their write-backs
            size_t base=q[h].size()-64;for(int n=v+1;n<64;n++){auto&y=q[h][base+n];int add=__builtin_popcount(z&(( 1<<__builtin_ctz(zm[h]))-1));x[n].wr=y.wr;for(auto&u:x[n].wr)u.first+=add;}
            q[h].resize(base+v+1);for(auto&y:x)q[h].push_back(y);zm[h]=z;}
        int c=sched(q);scan+=c;cyc+=c;
        while(viol[0]||viol[1]){vector<Row> r[2];for(int h=0;h<2;h++)if(viol[h]){replays++;int z=zm[h];
              if(REPL==1){for(int s=0;s<8;s++)if(zm[h]>>s&1){if((vside[h]&1)&&s&&!(zm[h]>>(s-1)&1))z|=1<<(s-1);if((vside[h]&2)&&s<7&&!(zm[h]>>(s+1)&1))z|=1<<(s+1);}z=clo(h,z);}else z=255;
              if(verbose)printf(" REPLAY%d side %d row %d",h,vside[h],vrow[h]);viol[h]=0;vside[h]=0;half(h,z,-1,1,r[h]);zm[h]=z;for(int s=0;s<8;s++)if(z>>s&1)last=max(last,s);}
          int c=sched(r)+14;scan+=c;cyc+=c;}}
      if(verbose)puts("");}
    trace();npass++;int e=OVH-(DRNJ?8:0)-PLANO; // fixed part: drain 12, join 8, meet 11, plan 2, backtrace pipe
    if(SPECBT){ // backtrace starts on the best column of slabs 0..last, restarted when a later slab wins
      if(d[64].s<=last){e-=(V2?2:1)*(7-last);spec++;}}
    cyc+=e+btc;ov+=e;join+=8;}
  int OVH=OVHX>=0?OVHX:V2?53:46;
};
int main(int a,char**v){auto ls=[&](char*x,int*o,int n){int k=0;for(char*p=strtok(x,",");p;p=strtok(0,","))o[k++]=strtol(p,0,0);for(;k<n;k++)o[k]=o[k-1];};int NWv=8;int bad=0,nf=0;double sum=0;vector<string> fs;for(int i=1;i<a;i++){string s=v[i];if(s=="-v")verbose=1;
   else if(s=="-LA")ls(v[++i],LA,2);else if(s=="-RB")ls(v[++i],RB,2); // wall sets F,G
   else if(s=="-ml"){int o[4];ls(v[++i],o,4);for(int h=0;h<2;h++)for(int b=0;b<4;b++)ML[h][b]=o[b];}else if(s=="-mr"){int o[4];ls(v[++i],o,4);for(int h=0;h<2;h++)for(int b=0;b<4;b++)MR[h][b]=o[b];}
   else if(s=="-mf"||s=="-mg"){int o[4];int h=s=="-mg";ls(v[++i],o,4);for(int b=0;b<4;b++)ML[h][b]=MR[h][b]=o[b];}
   else if(s=="-R")REPL=atoi(v[++i]);else if(s=="-J")DRNJ=atoi(v[++i]);else if(s=="-S")SPECBT=atoi(v[++i]);else if(s=="-P")PLANO=atoi(v[++i]);else if(s=="-F")F127=atoi(v[++i]);else if(s=="-W")WPORT=atoi(v[++i]);else if(s=="-G3")GRP3=atoi(v[++i]);else if(s=="-t")NPOL=atoi(v[++i]);else if(s=="-nw")NWv=atoi(v[++i]);else if(s=="-m"){MARG=max(0,atoi(v[++i]));for(int h=0;h<2;h++)for(int b=0;b<4;b++)ML[h][b]=MR[h][b]=MARG;}else if(s=="-T")TMIN=GT=atoi(v[++i]);else if(s=="-V")V2=atoi(v[++i]);else if(s=="-B")BTM=atoi(v[++i]);else if(s=="-q")QD=atoi(v[++i]);else if(s=="-g")MERGE=atoi(v[++i]);else if(s=="-p")TPOL=atoi(v[++i]);else if(s=="-c")HL=atoi(v[++i]);else if(s=="-w")MINW=atoi(v[++i]);else fs.push_back(s);}
 for(auto&fn:fs){vector<unsigned char>b(H*W0);FILE*F=fopen(fn.c_str(),"rb");if(!F||fread(b.data(),1,b.size(),F)!=b.size())return 1;fclose(F);
  VV p(H,V(W0));for(int i=0;i<H;i++)for(int j=0;j<W0;j++)p[i][j]=b[i*W0+j];VV out,g=gold(p,32,out);static Sce S;S=Sce();S.NW=NWv;S.load(p);int err=0;
  for(int k=0;k<32;k++){S.pass(k==0);for(int i=0;i<H&&!err;i++){int c=S.d[i].l;for(int s=0;s<S.d[i].s;s++)c+=S.w[s];if(c!=g[k][i]){err=1;printf("%s seam %d row %d got %d want %d\n",fn.c_str(),k+1,i,c,g[k][i]);}}if(err)break;}
  bad+=err;nf++;long tot=S.cyc+6017+(V2?5005:5001);sum+=tot;printf("%s total %ld scan %ld bt %ld iss %ld wr %ld idle %ld miss %ld replays %ld shiftonly %ld hist",fn.c_str(),tot,S.scan,S.bt,S.iss,S.wrc,S.idle,S.miss,S.replays,S.shiftonly);for(auto&x:S.winhist)printf(" %d:%d",x.first,x.second);puts("");}
 printf("files %d bad %d mean %.1f\n",nf,bad,sum/nf);return bad!=0;}
