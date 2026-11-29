
#include <stdio.h>

volatile unsigned long long a = 123456789012345ULL, b = 43210987654321ULL;
volatile unsigned long long k1 = 3, k2 = 7;

unsigned long long by_const(void) { return a / 3ULL + b / 7ULL + a / 1000ULL + b / 60ULL; }
unsigned long long by_value(void) { return a / k1 + b / k2; }

int main(void)
{
 unsigned long long s = 0;
 for (int i = 0; i < 100; i++)
 s += by_const() + by_value();
 printf("%llu\n", s);
 return 0;
}
