// frontier state before every join, same format as tb/mon_state.v (debug aid)
#define main arch_main
#include "../model/arch.cpp"
#undef main
int main(int a,char**v){MARG=12;vector<unsigned char>b(H*W0);FILE*F=fopen(v[1],"rb");if(!F||fread(b.data(),1,b.size(),F)!=b.size())return 1;VV p(H,V(W0));for(int i=0;i<H;i++)for(int j=0;j<W0;j++)p[i][j]=b[i*W0+j];static Sce S;S.load(p);
 for(int k=0;k<32;k++){S.pass(k==0);for(int s=0;s<NS;s++)for(int l=0;l<S.w[s];l++)printf("%d %d %d %d %d %d %d %d %d\n",k+1,s,l,S.P[0][s][l],S.P[1][s][l],S.M[0][s][l],S.M[1][s][l],S.G[s][l].r-65,S.G[s][l].w);
  for(int i=0;i<H;i++)for(int s=0;s<NS;s++){unsigned h=0;for(int l=0;l<S.w[s];l++)h=h*31+S.img[i][s][l];printf("I %d %d %d %u\n",k+1,i,s,h);if(i&&s<NS){printf("P %d %d %d ",k+1,i,s);for(int l=0;l<S.w[s];l++)printf("%d",(S.ptr[i][s][l]<0?1:S.ptr[i][s][l]*2));puts("");}}for(int i=0;i<H;i++)for(int z=0;z<4;z++){if(z)printf("L %d %d %d %d %d %d %d %d\n",k+1,i,z,S.wl[i][z].M,(S.wl[i][z].p0<0?1:S.wl[i][z].p0*2),(S.wl[i][z].p1<0?1:S.wl[i][z].p1*2),S.wl[i][z].k.r,S.wl[i][z].k.w);if(z<3)printf("L %d %d %d %d %d %d %d %d\n",k+1,i,z+4,S.wr[i][z].M,(S.wr[i][z].p0<0?1:S.wr[i][z].p0*2),(S.wr[i][z].p1<0?1:S.wr[i][z].p1*2),S.wr[i][z].k.r,S.wr[i][z].k.w);}}}
