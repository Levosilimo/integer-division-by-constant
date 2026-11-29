#include <stdint.h>
#define N 4096
void s_div(const uint32_t* t,int r,uint64_t* o){uint64_t a=0;
 for(int k=0;k<r;k++)for(int i=0;i<N;i++){uint32_t x=t[i]|(uint32_t)i;
 a+=x/14u;a+=(x+1)/14u;a+=(x+2)/14u;a+=(x+3)/14u;a+=(x+4)/14u;a+=(x+5)/14u;a+=(x+6)/14u;a+=(x+7)/14u;}*o=a;}
void s_mix(const uint32_t* t,int r,uint64_t* o){uint64_t a=0;
 for(int k=0;k<r;k++)for(int i=0;i<N;i++){uint32_t x=t[i]|(uint32_t)i;
 a+=x/14u;a+=(x+1)/14u;a+=(x+2)/14u;a+=(x+3)/14u;a+=(x+4)/14u;a+=(x+5)/14u;a+=(x+6)/14u;a+=(x+7)/14u;
 a+=(x*3u)^(x*5u);a+=(x*7u)^(x*11u);a+=(x*13u)^(x*17u);a+=(x*19u)^(x*23u);
 a+=(x<<1)^(x>>3);a+=(x<<2)^(x>>5);a+=(x<<3)^(x>>7);a+=(x<<4)^(x>>9);
 a+=(x&0xff00ffu)+(x&0x00ff00u);a+=(x|0x5555u)+(x|0xaaaau);
 a+=(x*29u)^(x*31u);a+=(x*37u)^(x*41u);a+=(x*43u)^(x*47u);a+=(x*53u)^(x*59u);
 a+=(x*61u)^(x*67u);a+=(x*71u)^(x*73u);a+=(x*79u)^(x*83u);a+=(x*89u)^(x*97u);}*o=a;}
void s_hp(const uint32_t* t,int r,uint64_t* o){uint64_t acc=0;
 for(int k=0;k<r;k++)for(int i=0;i<N;i+=8){
 uint32_t x0=t[i]|(uint32_t)i,x1=t[i+1]|(uint32_t)i,x2=t[i+2]|(uint32_t)i,x3=t[i+3]|(uint32_t)i;
 uint32_t x4=t[i+4]|(uint32_t)i,x5=t[i+5]|(uint32_t)i,x6=t[i+6]|(uint32_t)i,x7=t[i+7]|(uint32_t)i;
 uint32_t q0=x0/14u,q1=x1/14u,q2=x2/14u,q3=x3/14u,q4=x4/14u,q5=x5/14u,q6=x6/14u,q7=x7/14u;
 acc+=q0+q1+q2+q3+q4+q5+q6+q7;
 acc+=(x0*3u)+(x1*5u)+(x2*7u)+(x3*11u);acc+=(x4*13u)+(x5*17u)+(x6*19u)+(x7*23u);
 acc+=(x0<<1)+(x1<<2)+(x2<<3)+(x3<<4);acc+=(x4<<5)+(x5<<6)+(x6<<7)+(x7<<8);
 acc+=(x0^0x5555u)+(x1^0xaaaau)+(x2^0xdeadu)+(x3^0xbeefu);acc+=(x4>>3)+(x5>>5)+(x6>>7)+(x7>>9);
 acc+=(x0&0xff00ffu)+(x1&0x00ff00u)+(x2|0x5555u)+(x3|0xaaaau);acc+=(x4*29u)+(x5*31u)+(x6*37u)+(x7*41u);}*o=acc;}
