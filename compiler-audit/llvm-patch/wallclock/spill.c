#include <stdint.h>
#define N 4096
void s_spill(const uint32_t* t,int r,uint64_t* o){
 uint64_t a=0;
 for(int k=0;k<r;k++)
 for(int i=0;i<N;i+=8){
 uint32_t x0=t[i],x1=t[i+1],x2=t[i+2],x3=t[i+3],x4=t[i+4],x5=t[i+5],x6=t[i+6],x7=t[i+7];

 uint32_t q0=x0/14u,q1=x1/14u,q2=x2/14u,q3=x3/14u,q4=x4/14u,q5=x5/14u,q6=x6/14u,q7=x7/14u;
 uint32_t r0=x0%14u,r1=x1%14u,r2=x2%14u,r3=x3%14u,r4=x4%14u,r5=x5%14u,r6=x6%14u,r7=x7%14u;
 a+=q0+q1+q2+q3+q4+q5+q6+q7;
 a+=r0+r1+r2+r3+r4+r5+r6+r7;
 a+=x0*x1+x2*x3+x4*x5+x6*x7;
 a+=(x0^x1)+(x2^x3)+(x4^x5)+(x6^x7);
 a+=(x0<<3)+(x1<<5)+(x2<<7)+(x3<<9)+(x4>>3)+(x5>>5)+(x6>>7)+(x7>>9);
 a+=(x0*3u)+(x1*5u)+(x2*7u)+(x3*11u)+(x4*13u)+(x5*17u)+(x6*19u)+(x7*23u);
 }
 *o=a;
}
