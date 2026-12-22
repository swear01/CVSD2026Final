// trace dumper: includes v7/model/arch.cpp unmodified (main renamed) and prints, per pass, the line the RTL prints under +define+DBG:
//   SEAM n t zf zg so : d0 d1 ... d127          n = 1..N (1-based), t = slab that shrinks (-1 on seam 1: cold pass, no shrink), zf/zg = zone masks (decimal), so = 0/1 shift-only,
//   d[i] = slab*32+lane of the seam in row i (decimal) = result of the pass (after join + backtrace; replays included).
// usage: dump_arch [-m 12] [other arch flags] [-n seams] img.raw ...   (default -m 12, -n 32)
#define main arch_main
#include "../model/arch.cpp"
#undef main
int main(int a,char**v){
  MARG=12;int N=32;vector<string> fs;
  for(int i=1;i<a;i++){string s=v[i];if(s=="-m")MARG=atoi(v[++i]);else if(s=="-n")N=atoi(v[++i]);else if(s=="-T")TMIN=atoi(v[++i]);else if(s=="-q")QD=atoi(v[++i]);else if(s=="-g")MERGE=atoi(v[++i]);else if(s=="-p")TPOL=atoi(v[++i]);else if(s=="-c")HL=atoi(v[++i]);else if(s=="-w")MINW=atoi(v[++i]);else fs.push_back(s);}
  for(auto&fn:fs){vector<unsigned char>b(H*W0);FILE*F=fopen(fn.c_str(),"rb");if(!F||fread(b.data(),1,b.size(),F)!=b.size()){fprintf(stderr,"cannot read %s\n",fn.c_str());return 1;}fclose(F);
    VV p(H,V(W0));for(int i=0;i<H;i++)for(int j=0;j<W0;j++)p[i][j]=b[i*W0+j];static Sce S;S=Sce();S.load(p);verbose=1;
    for(int k=0;k<N;k++){
      fflush(stdout);char tmpn[]="/var/tmp/v7/dumpXXXXXX";int fd=mkstemp(tmpn);int sv=dup(1);dup2(fd,1);
      S.pass(k==0);fflush(stdout);dup2(sv,1);close(sv);close(fd);
      int t=-1,zf=15,zg=15,so=0;FILE*q=fopen(tmpn,"r");char ln[4096];
      while(q&&fgets(ln,sizeof ln,q)){int tt;unsigned f,g;if(sscanf(ln," t %d F %x G %x",&tt,&f,&g)==3){t=tt;zf=f;zg=g;so=strstr(ln,"SHIFTONLY")!=0;}}
      if(q)fclose(q);remove(tmpn);
      printf("SEAM %d %d %d %d %d :",k+1,t,zf,zg,so);for(int i=0;i<H;i++)printf(" %d",S.d[i].s*32+S.d[i].l);printf("\n");}}
  return 0;}
