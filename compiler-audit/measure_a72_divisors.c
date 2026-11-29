#include <stdio.h>
#include <stdint.h>
typedef uint32_t u32;
static inline uint64_t rd(void){uint64_t t;__asm__ volatile("mrs %0,cntvct_el0":"=r"(t));return t;}
volatile u32 sink;
#define N 200000

static inline u32 d7_h(u32 x){ return (u32)(((__uint128_t)x*0x24924924a0000000ull)>>64); }
static inline u32 d7_l(u32 x){ u32 hi=(u32)(((uint64_t)x*0x24924925ull)>>32); return (((x-hi)>>1) + hi) >> 2; }
static inline u32 d19_h(u32 x){ return (u32)(((__uint128_t)x*0x0d79435e50d79436ull)>>64); }
static inline u32 d19_l(u32 x){ u32 hi=(u32)(((uint64_t)x*0x86bca1afull)>>32); return (((x-hi)>>1) + hi) >> 4; }
static inline u32 d31_h(u32 x){ return (u32)(((__uint128_t)x*0x0842108421084211ull)>>64); }
static inline u32 d31_l(u32 x){ u32 hi=(u32)(((uint64_t)x*0x08421085ull)>>32); return (((x-hi)>>1) + hi) >> 4; }
static inline u32 d37_h(u32 x){ return (u32)(((__uint128_t)x*0x06eb3e45306eb3e5ull)>>64); }
static inline u32 d37_l(u32 x){ u32 hi=(u32)(((uint64_t)x*0xdd67c8a7ull)>>32); return (((x-hi)>>1) + hi) >> 5; }
static inline u32 d63_h(u32 x){ return (u32)(((__uint128_t)x*0x0410410410410411ull)>>64); }
static inline u32 d63_l(u32 x){ u32 hi=(u32)(((uint64_t)x*0x04104105ull)>>32); return (((x-hi)>>1) + hi) >> 5; }
static inline u32 d101_h(u32 x){ return (u32)(((__uint128_t)x*0x028859f9f028859full)>>64); }
static inline u32 d101_l(u32 x){ u32 hi=(u32)(((uint64_t)x*0xa3d70a4ull)>>32); return (((x-hi)>>1) + hi) >> 6; }

#define LATF(NAME,FN) \
__attribute__((noinline)) static void NAME(void){ \
 uint64_t b=~0ull; for(int r=0;r<15;r++){uint64_t t0=rd(); u32 v=7u<<20; \
 for(int i=0;i<N;i++) v=FN(v); sink=v; uint64_t t1=rd(); if(t1-t0<b)b=t1-t0;} \
 printf("%-12s %7.3f\n", #NAME, (double)b/N); }
#define THRF(NAME,FN) \
__attribute__((noinline)) static void NAME(void){ \
 uint64_t b=~0ull; for(int r=0;r<15;r++){uint64_t t0=rd(); \
 u32 a=7u<<20,c=a+1,d=a+2,e=a+3,f=a+4,g=a+5,h=a+6,k=a+7; \
 for(int i=0;i<N;i++){a=FN(a);c=FN(c);d=FN(d);e=FN(e);f=FN(f);g=FN(g);h=FN(h);k=FN(k);} \
 sink=a^c^d^e^f^g^h^k; uint64_t t1=rd(); if(t1-t0<b)b=t1-t0;} \
 printf("%-12s %7.3f\n", #NAME, (double)b/(8.0*N)); }

LATF(l7_h,d7_h) LATF(l7_l,d7_l) THRF(t7_h,d7_h) THRF(t7_l,d7_l)
LATF(l19_h,d19_h) LATF(l19_l,d19_l) THRF(t19_h,d19_h) THRF(t19_l,d19_l)
LATF(l31_h,d31_h) LATF(l31_l,d31_l) THRF(t31_h,d31_h) THRF(t31_l,d31_l)
LATF(l37_h,d37_h) LATF(l37_l,d37_l) THRF(t37_h,d37_h) THRF(t37_l,d37_l)
LATF(l63_h,d63_h) LATF(l63_l,d63_l) THRF(t63_h,d63_h) THRF(t63_l,d63_l)
LATF(l101_h,d101_h) LATF(l101_l,d101_l) THRF(t101_h,d101_h) THRF(t101_l,d101_l)

int main(void){ printf("l7_h\n"); l7_h(); printf("l7_l\n"); l7_l(); printf("t7_h\n"); t7_h(); printf("t7_l\n"); t7_l();
 printf("l19_h\n"); l19_h(); printf("l19_l\n"); l19_l(); printf("t19_h\n"); t19_h(); printf("t19_l\n"); t19_l();
 printf("l31_h\n"); l31_h(); printf("l31_l\n"); l31_l(); printf("t31_h\n"); t31_h(); printf("t31_l\n"); t31_l();
 printf("l37_h\n"); l37_h(); printf("l37_l\n"); l37_l(); printf("t37_h\n"); t37_h(); printf("t37_l\n"); t37_l();
 printf("l63_h\n"); l63_h(); printf("l63_l\n"); l63_l(); printf("t63_h\n"); t63_h(); printf("t63_l\n"); t63_l();
 printf("l101_h\n"); l101_h(); printf("l101_l\n"); l101_l(); printf("t101_h\n"); t101_h(); printf("t101_l\n"); t101_l();
 return 0; }
