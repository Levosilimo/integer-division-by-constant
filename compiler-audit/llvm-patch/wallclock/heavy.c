#include <stdint.h>
#define N 1024
void s_heavy(const uint32_t* t,int r,uint64_t* o){
 uint64_t a=0;
 for(int k=0;k<r;k++)
 for(int i=0;i<N;i+=8){
 uint32_t x0=t[i],x1=t[i+1],x2=t[i+2],x3=t[i+3],x4=t[i+4],x5=t[i+5],x6=t[i+6],x7=t[i+7];
 a+=x0/14u;a+=x1/14u;a+=x2/14u;a+=x3/14u;a+=x4/14u;a+=x5/14u;a+=x6/14u;a+=x7/14u;
 a+=(x0*3u)^(x1*5u);a+=(x2*7u)^(x3*11u);a+=(x4*13u)^(x5*17u);a+=(x6*19u)^(x7*23u);
 a+=(x0<<1)^(x1<<2);a+=(x2<<3)^(x3<<4);a+=(x4<<5)^(x5<<6);a+=(x6<<7)^(x7<<8);
 a+=(x0&0xff00ffu)+(x1&0xff00u);a+=(x2|0x5555u)+(x3|0xaaaau);
 a+=(x4>>3)+(x5>>5);a+=(x6>>7)+(x7>>9);
 a+=(x0*29u)^(x1*31u);a+=(x2*37u)^(x3*41u);a+=(x4*43u)^(x5*47u);a+=(x6*53u)^(x7*59u);
 a+=(x0*61u)^(x1*67u);a+=(x2*71u)^(x3*73u);a+=(x4*79u)^(x5*83u);a+=(x6*89u)^(x7*97u);
 a+=x0+x1+x2+x3+x4+x5+x6+x7;
 a+=t[i]^t[i+1];a+=t[i+2]^t[i+3];a+=t[i+4]^t[i+5];a+=t[i+6]^t[i+7];
 }
 *o=a;
}
