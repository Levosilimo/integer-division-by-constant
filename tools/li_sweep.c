
#include <stdio.h>
#include <stdint.h>

#define FLOOR ((uint64_t)2 * (1ull << 31) / 5)

static uint32_t as_printed(uint32_t x)
{
 uint32_t v = x + 1u;
 uint32_t u = (v << 2) + (v >> 1);
 u = (u >> 6) + u;
 u = (u >> 24) + u;
 return u >> 5;
}

static uint32_t corrected(uint32_t x)
{
 uint32_t v = x + 1u;
 uint32_t u = (v << 2) + (v >> 1);
 u = (u >> 6) + u;
 u = (u >> 12) + u;
 u = (u >> 24) + u;
 return u >> 5;
}

static int overflows(uint32_t x)
{
 uint64_t v = (uint64_t)x + 1u;
 uint64_t u = 4u * v + (v >> 1);
 u = u + (u >> 6);
 u = u + (u >> 12);
 u = u + (u >> 24);
 return u > 0xffffffffull;
}

static void sweep(const char *name, uint32_t (*fn)(uint32_t))
{
 uint64_t first_wrong = 0, wrong = 0, checked = 0, first_ovf = 0;
 int have_wrong = 0, have_ovf = 0, exact_in_floor = 1;

 for (uint64_t i = 0; i < 0x100000000ull; i++) {
 uint32_t x = (uint32_t)i;
 checked++;
 if (!have_ovf && overflows(x)) {
 first_ovf = i;
 have_ovf = 1;
 }
 if (fn(x) == x / 7u) continue;
 wrong++;
 if (i <= FLOOR) exact_in_floor = 0;
 if (have_wrong) continue;
 first_wrong = i;
 have_wrong = 1;
 }
 printf("sweep,%s,wrong_first,%llu,wrong_count,%llu,checked,%llu\n", name,
 (unsigned long long)first_wrong, (unsigned long long)wrong,
 (unsigned long long)checked);
 if (have_ovf)
 printf("sweep,%s,overflow_first,%llu\n", name, (unsigned long long)first_ovf);
 else
 printf("sweep,%s,overflow_first,none\n", name);
 printf("sweep,row,%s,documented_floor,%llu,exact_inside_floor,%s\n", name,
 (unsigned long long)FLOOR, exact_in_floor ? "yes" : "no");
}

int main(void)
{
 sweep("as_printed", as_printed);
 sweep("corrected", corrected);
 return 0;
}
