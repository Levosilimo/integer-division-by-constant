#include <stdio.h>
#include <stdint.h>
typedef uint32_t u32; typedef uint64_t u64;
static inline uint64_t rd(void){uint64_t t;__asm__ volatile("mrs %0,cntvct_el0":"=r"(t));return t;}
volatile u32 sink;
#define N 200000

static inline u32 gcc14(u32 x){ return (u32)(((u64)(x>>1)*0x92492493ull)>>34); }

static inline u32 llvm14(u32 x){ return (u32)(((__uint128_t)x*0x1249249250000000ull)>>64); }
static inline u32 add1(u32 x){ return x+1u; }
#define LATF(NAME,FN) __attribute__((noinline)) static void NAME(void){ \
 uint64_t b=~0ull; for(int r=0;r<15;r++){uint64_t t0=rd(); u32 v=7u<<20; \
 for(int i=0;i<N;i++) v=FN(v); sink=v; uint64_t t1=rd(); if(t1-t0<b)b=t1-t0;} \
 printf("%-10s %8.4f ticks\n", #NAME, (double)b/N); }
#define THRF(NAME,FN) __attribute__((noinline)) static void NAME(void){ \
 uint64_t b=~0ull; for(int r=0;r<15;r++){uint64_t t0=rd(); \
 u32 a=7u<<20,c=a+1,d=a+2,e=a+3,f=a+4,g=a+5,h=a+6,k=a+7; \
 for(int i=0;i<N;i++){a=FN(a);c=FN(c);d=FN(d);e=FN(e);f=FN(f);g=FN(g);h=FN(h);k=FN(k);} \
 sink=a^c^d^e^f^g^h^k; uint64_t t1=rd(); if(t1-t0<b)b=t1-t0;} \
 printf("%-10s %8.4f ticks\n", #NAME, (double)b/(8.0*N)); }
LATF(ctl_add,add1) LATF(gcc_d14,gcc14) LATF(llvm_d14,llvm14)
THRF(ctl_add8,add1) THRF(gcc_d14_8,gcc14) THRF(llvm_d14_8,llvm14)
int main(void){
 long bg=0,bl=0; for(u64 i=0;i<0x100000000ull;i++){ u32 q=(u32)(i/14);
 if(gcc14((u32)i)!=q) bg++; if(llvm14((u32)i)!=q) bl++; }
 printf("correctness/2^32: gcc wrong=%ld llvm wrong=%ld\n\n", bg, bl);
 ctl_add(); gcc_d14(); llvm_d14(); ctl_add8(); gcc_d14_8(); llvm_d14_8(); return 0; }
