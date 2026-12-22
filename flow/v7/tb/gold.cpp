// golden for any 188x128 raw image: gold in.raw N in.dat out.dat   (words = 4 px, leftmost pixel in the MSB byte, hex, one per line)
// Same arithmetic as gold() in v7/model/arch.cpp / tools/model/sce.py (U,L,R tie order, leftmost minimum of the bottom row, wrapped L/R pixels).
#include <bits/stdc++.h>
using namespace std; const int H=128,W0=188;
int main(int a,char**v){
  if(a<5){fprintf(stderr,"usage: gold in.raw N in.dat out.dat\n");return 2;}
  int n=atoi(v[2]);vector<unsigned char>b(H*W0);FILE*F=fopen(v[1],"rb");if(!F||fread(b.data(),1,b.size(),F)!=b.size()){fprintf(stderr,"cannot read 188x128 raw %s\n",v[1]);return 1;}fclose(F);
  vector<vector<int>>p(H,vector<int>(W0));for(int i=0;i<H;i++)for(int j=0;j<W0;j++)p[i][j]=b[i*W0+j];
  auto wr=[&](const char*fn,vector<vector<int>>&q){FILE*o=fopen(fn,"w");vector<int>f;for(auto&r:q)for(int x:r)f.push_back(x);if(f.size()%4)exit(3);for(size_t k=0;k<f.size();k+=4)fprintf(o,"%02x%02x%02x%02x\n",f[k],f[k+1],f[k+2],f[k+3]);fclose(o);}; // words run across row ends
  wr(v[3],p);
  for(int q=0;q<n;q++){int w=p[0].size();vector<int>M(w,0);vector<vector<int>>D(H,vector<int>(w,0));
    for(int i=1;i<H;i++){vector<int>N(w);for(int j=0;j<w;j++){int L=p[i][(j+w-1)%w],R=p[i][(j+1)%w],U=p[i-1][j],cu=abs(R-L),bb=M[j]+cu,d=0;
      if(j){int c=M[j-1]+cu+abs(U-L);if(c<bb)bb=c,d=-1;}if(j<w-1){int c=M[j+1]+cu+abs(U-R);if(c<bb)bb=c,d=1;}N[j]=bb;D[i][j]=d;}M=N;}
    int j=min_element(M.begin(),M.end())-M.begin();vector<int>g(H);for(int i=H-1;i>=0;i--){g[i]=j;j+=D[i][j];}
    for(int i=0;i<H;i++)p[i].erase(p[i].begin()+g[i]);}
  wr(v[4],p);return 0;}
