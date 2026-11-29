#include <stdio.h>
#include <stdint.h>
static inline uint64_t rd(void){uint64_t t;__asm__ volatile("mrs %0,cntvct_el0":"=r"(t));return t;}
volatile uint32_t sink;
#define N 200000
static inline uint32_t umull_form(uint32_t x){ uint32_t hi=(uint32_t)(((uint64_t)x*0x24924925ull)>>32);
 return (((x-hi)>>1)+hi)>>2; }
static inline uint32_t umulh_form(uint32_t x){
 return (uint32_t)(((__uint128_t)x*0x24924924a0000000ull)>>64); }
#define L(NAME,FN) __attribute__((noinline)) static void NAME(uint32_t x,int n){ \
 for(int i=0;i<n;i++) x=FN(x); sink=x; }
#define T(NAME,FN) __attribute__((noinline)) static void NAME(uint32_t x,int n){ \
 uint32_t a=x,b=x+1,c=x+2,d=x+3,e=x+4,f=x+5,g=x+6,h=x+7; \
 for(int i=0;i<n;i++){a=FN(a);b=FN(b);c=FN(c);d=FN(d);e=FN(e);f=FN(f);g=FN(g);h=FN(h);} \
 sink=a^b^c^d^e^f^g^h; }
L(l_u,umull_form) L(l_h,umulh_form) T(t_u,umull_form) T(t_h,umulh_form)
static double b1(void(*f)(uint32_t,int)){uint64_t b=~0ull; for(int r=0;r<21;r++){uint64_t t0=rd();f(7u<<20,N);uint64_t t1=rd();if(t1-t0<b)b=t1-t0;} return (double)b/N;}
static double b8(void(*f)(uint32_t,int)){uint64_t b=~0ull; for(int r=0;r<21;r++){uint64_t t0=rd();f(7u<<20,N);uint64_t t1=rd();if(t1-t0<b)b=t1-t0;} return (double)b/(8.0*N);}
int main(void){ printf("A72 cntvct ticks/div (19.2MHz, /24 ~= core cycles)\n");
 printf(" latency throughput\n");
 printf("umull (1994) %7.2f %7.2f\n",b1(l_u),b8(t_u));
 printf("umulh (2026, gcc17) %7.2f %7.2f\n",b1(l_h),b8(t_h));
 return 0;}
