// corpus LIST: one line per image: name event event ...   (events of all 31 windowed passes, from the instrumented copy of arch.cpp)
#include "fuzz.cpp"
int main(int,char**v){ ifstream f(v[1]); string x; while(f>>x){ VV p;
  if(x.size()>4&&x.substr(x.size()-4)==".raw"){ vector<unsigned char>b(H*W0); FILE*q=fopen(x.c_str(),"rb"); if(!q||fread(b.data(),1,b.size(),q)!=b.size()) continue; fclose(q); p.assign(H,V(W0)); for(int i=0;i<H;i++)for(int j=0;j<W0;j++)p[i][j]=b[i*W0+j]; }
  else p=generate(stoul(x));
  MARG=12; auto s=make_unique<Sce>(); s->load(p); set<string> e; char t[99]; auto E=[&](const char*fm,...){ va_list a; va_start(a,fm); vsnprintf(t,99,fm,a); va_end(a); e.insert(t); };
  for(int k=0;k<32;k++){ Pos d[H]; copy(s->d,s->d+H,d); ev_v=0; ev_c[0]=ev_c[1]=0; int w0[8]; copy(s->w,s->w+8,w0); s->pass(k==0); if(!k) continue;
    if(!ev_so) for(int h=0;h<2;h++) if(ev_c[h]){ E("cause%d_%d",h,ev_c[h]); }   // wall check causes of this pass: 1 inner M, 2 inner key only, 4 cheaper, 8/16 tie at a left/right wall; a power of two = the only cause
    E("win%x%x_so%d_v%d",ev_f,ev_g,ev_so,ev_v); E("t%d_so%d_v%d",ev_t,ev_so,ev_v); E("t%d_f%x",ev_t,ev_f); E("t%d_g%x",ev_t,ev_g); E("t%d_w%d",ev_t,s->w[ev_t]<9?s->w[ev_t]:s->w[ev_t]<14?9:14);
    int mn=0; for(int q=0;q<8;q++) mn+=s->w[q]==MINW; E("nmin%d",min(mn,2)); if(w0[d[63].s]==MINW) E("centre_slab_min"); if(w0[7]==MINW) E("w7min");
    E("kd%d_cross%d",d[63].s*32+d[63].l-(d[64].s*32+d[64].l)>0?1:d[63].s==d[64].s&&d[63].l==d[64].l?0:-1,d[63].s!=d[64].s);
    for(int i=0;i<H;i++){ int h=i/64,sl=d[i].s,l=d[i].l,w=w0[sl]; int dist=sl<=ev_t?ev_t-sl+1:-(sl-ev_t); E("h%d_dist%d_so%d",h,dist,ev_so);
      if(sl==0&&l==0) E("h%d_first_so%d",h,ev_so); if(sl==7&&l>=w-2) E("h%d_last%d_so%d",h,w-1-l,ev_so); if(i%64==0||i%64==63) { if((l<2&&!(sl&1))||(l>=w-2&&(sl&1))) E("row%d_wall%d_%d",i,sl,l<2?l:w-1-l); }
      if(!(sl&1)&&l<2) E("h%d_wl%d_%d",h,sl,l); if((sl&1)&&l>=w-2) E("h%d_wr%d_%d",h,sl,w-1-l); if(i%64&&d[i-1].s!=sl) E("h%d_cr%d%d_%s",h,d[i-1].s,sl,w<=8?"n":"w");
      if(ev_v>>h&1&&((sl==0&&l==0)||(sl==7&&l==w-1))) E("h%d_edge_replay",h); } }
  printf("%s",x.c_str()); for(auto&q:e) printf(" %s",q.c_str()); puts(""); fflush(stdout); } }
