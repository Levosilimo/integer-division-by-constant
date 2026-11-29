
#include <stdio.h>
#include <stdint.h>

int main(void)
{
 unsigned d, k, sh;
 unsigned long long ml;
 int any_bad = 0;
 while (scanf("%u,%u,%llu,%u", &d, &k, &ml, &sh) == 4) {
 uint64_t wrong = 0, first = 0;
 for (uint64_t i = 0; i < 0x100000000ull; i++) {
 uint32_t x = (uint32_t)i;
 uint32_t q = (uint32_t)((((uint64_t)(x >> k)) * ml) >> sh);
 if (q == x / d) continue;
 wrong++;
 if (!first) first = i;
 }
 printf("preshrunk,%u,%u,%llu,%u,%lu,%lu,%lu\n", d, k, ml, sh, (unsigned long)wrong,
 (unsigned long)0x100000000ull, (unsigned long)first);
 if (wrong) any_bad = 1;
 }
 return any_bad;
}
