#include <stdio.h>
#include <stdint.h>
static inline uint64_t rd(void){uint32_t a,d;__asm__ volatile("rdtscp":"=a"(a),"=d"(d)::"rcx");return ((uint64_t)d<<32)|a;}
volatile uint32_t sink;
#define N 200000

static inline uint32_t gccf(uint32_t x){ uint32_t hi=(uint32_t)(((uint64_t)x*0x24924925ull)>>32);
 return (((x-hi)>>1)+hi)>>2; }

static inline uint32_t mitf(uint32_t x){ const uint64_t t=0x24924924a0000000ull;
 return (uint32_t)(((__uint128_t)x*t)>>64); }
static inline uint32_t addf(uint32_t x){ return x+0x600000u; }
#define L(NAME,FN) __attribute__((noinline)) static void NAME(uint32_t x,int n){ \
 for(int i=0;i<n;i++) x=FN(x); sink=x; }
#define T(NAME,FN) __attribute__((noinline)) static void NAME(uint32_t x,int n){ \
 uint32_t a=x,b=x+1,c=x+2,d=x+3,e=x+4,f=x+5,g=x+6,h=x+7; \
 for(int i=0;i<n;i++){ a=FN(a);b=FN(b);c=FN(c);d=FN(d);e=FN(e);f=FN(f);g=FN(g);h=FN(h);} \
 sink=a^b^c^d^e^f^g^h; }
L(l_gcc,gccf) L(l_mit,mitf) L(l_add,addf)
T(t_gcc,gccf) T(t_mit,mitf) T(t_add,addf)
static double lat(void(*f)(uint32_t,int)){ uint64_t b=~0ull;
 for(int r=0;r<21;r++){uint64_t t0=rd();f(7u<<20,N);uint64_t t1=rd();if(t1-t0<b)b=t1-t0;} return (double)b/N; }
static double thr(void(*f)(uint32_t,int)){ uint64_t b=~0ull;
 for(int r=0;r<21;r++){uint64_t t0=rd();f(7u<<20,N);uint64_t t1=rd();if(t1-t0<b)b=t1-t0;} return (double)b/((double)N*8); }
int main(void){
 double la=lat(l_add), ta=thr(t_add);
 printf(" latency throughput\n");
 printf("add control %7.4f %7.4f\n",la,ta);
 printf("gcc /7u form %7.4f %7.4f\n",lat(l_gcc),thr(t_gcc));
 printf("Mitsunari L5 %7.4f %7.4f\n",lat(l_mit),thr(t_mit));
 return 0; }
