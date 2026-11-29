#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#define N 4096
static uint32_t tab[N];
extern void s_div(const uint32_t*,int,uint64_t*);
extern void s_mix(const uint32_t*,int,uint64_t*);
extern void s_hp(const uint32_t*,int,uint64_t*);
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e3+t.tv_nsec/1e6;}
static int cmp(const void*a,const void*b){double x=*(const double*)a,y=*(const double*)b;return x<y?-1:x>y;}
static const char* prefix = "";
static void go(const char*n,void(*f)(const uint32_t*,int,uint64_t*),int r){
 enum{L=21}; double v[L]; uint64_t s=0; f(tab,r,&s);
 for(int i=0;i<L;i++){double t=now();f(tab,r,&s);v[i]=now()-t;}
 qsort(v,L,sizeof(double),cmp);
 printf("%-4s %8.3f ms sink=%llu\n",n,v[L/2],(unsigned long long)s);
 for(int i=0;i<L;i++) printf("%s%s %ld\n",prefix,n,(long)(v[i]*1000.0));
}
int main(int argc,char**argv){
 int raw = argc>1 && argv[1][0]=='r';
 if(raw) prefix="";
 for(int i=0;i<N;i++)tab[i]=(uint32_t)(i*2654435761u);
 go("div",s_div,100);go("mix",s_mix,100);go("hp",s_hp,60);return 0;}
