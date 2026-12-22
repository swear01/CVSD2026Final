// selftest golden: selftest IN.(raw|dat) SEAMS [OUT_golden.dat SEAM_golden.dat]  -> prints a hash of the output, checks against official files
#define NOSV
#include "ver_dpi.cpp"
int main(int a,char**v){ if(!ver::load(v[1])) return 2; int n=atoi(v[2]); ver::golden(n);
  if(a>3){ FILE*f=fopen(v[3],"r"); unsigned x; for(size_t i=0;i<ver::outpix.size()/4;i++) if(fscanf(f,"%x",&x)!=1||x!=ver::word(&ver::outpix[4*i])){ printf("OUT differs at %zu\n",i); return 1; } if(fscanf(f,"%x",&x)==1){ puts("golden file longer"); return 1; }
    f=fopen(v[4],"r"); char ln[256]; int k=0; while(fgets(ln,256,f)){ char*p=strstr(ln,"(column "); if(!p) continue; if(atoi(p+8)!=ver::cols[k/H][k%H]){ printf("SEAM differs at %d\n",k); return 1; } k++; } if(k!=n*H){ printf("seam count %d\n",k); return 1; } }
  for(int x:ver::outpix) putchar(a>3?0:x); fprintf(stderr,"ok\n"); return 0; }
