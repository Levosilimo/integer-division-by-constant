#include <stdio.h>
#include <stdint.h>
static inline uint64_t rd(void){uint64_t t;__asm__ volatile("mrs %0,cntvct_el0":"=r"(t));return t;}
volatile unsigned sink;
#define N 200000
#define L(NAME,FN) __attribute__((noinline)) static void NAME(unsigned x,int n){ for(int i=0;i<n;i++) x=FN(x); sink=x; }
#define T(NAME,FN) __attribute__((noinline)) static void NAME(unsigned x,int n){ \
 unsigned a=x,b=x+1,c=x+2,d=x+3,e=x+4,f=x+5,g=x+6,h=x+7; \
 for(int i=0;i<n;i++){a=FN(a);b=FN(b);c=FN(c);d=FN(d);e=FN(e);f=FN(f);g=FN(g);h=FN(h);} sink=a^b^c^d^e^f^g^h; }
static inline unsigned F1994(unsigned x){ unsigned hi=(unsigned)(((unsigned long long)x*0x24924925ull)>>32); return (((x-hi)>>1)+hi)>>2; }
static inline unsigned F2026(unsigned x){ return (unsigned)(((__uint128_t)x*0x24924924a0000000ull)>>64); }
L(l94,F1994) L(l26,F2026) T(t94,F1994) T(t26,F2026)
static double b1(void(*f)(unsigned,int)){uint64_t b=~0ull; for(int r=0;r<21;r++){uint64_t t0=rd();f(7u<<20,N);uint64_t t1=rd();if(t1-t0<b)b=t1-t0;} return (double)b/N*33.33;}
static double b8(void(*f)(unsigned,int)){uint64_t b=~0ull; for(int r=0;r<21;r++){uint64_t t0=rd();f(7u<<20,N);uint64_t t1=rd();if(t1-t0<b)b=t1-t0;} return (double)b/(8.0*N)*33.33;}
int main(void){ printf(" latency throughput\n");
 printf("1994 umull %6.2f %6.2f\n",b1(l94),b8(t94));
 printf("2026 umulh %6.2f %6.2f\n",b1(l26),b8(t26));
 return 0;}
