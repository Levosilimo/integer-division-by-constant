
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#define NBITS 32
#define DOMAIN 0x100000000ull
#define POW2(n) ((unsigned __int128)1 << (n))

struct choice {
 unsigned __int128 m;
 int l;
 int shpost;
};

static struct choice choose_multiplier(uint32_t d, int prec)
{
 struct choice c;
 unsigned __int128 low, high;

 c.l = 0;
 while (POW2(c.l) < d)
 c.l++;
 c.shpost = c.l;
 low = POW2(NBITS + c.l) / d;
 high = (POW2(NBITS + c.l) + POW2(NBITS + c.l - prec)) / d;
 while ((low >> 1) < (high >> 1) && c.shpost > 0) {
 low >>= 1;
 high >>= 1;
 c.shpost--;
 }
 c.m = high;
 return c;
}

static int bits_of(unsigned __int128 v)
{
 int n = 0;
 while (POW2(n) <= v)
 n++;
 return n;
}

static unsigned __int128 ceil_div_pow2(int a, uint32_t d)
{
 return (POW2(a) + d - 1) / d;
}

enum arm { ARM_SHIFT, ARM_ADD, ARM_PLAIN };

static const char *arm_name(enum arm a)
{
 return a == ARM_SHIFT ? "shift" : a == ARM_ADD ? "add" : "plain";
}

struct fig42 {
 enum arm arm;
 uint32_t shpre;
 uint32_t mc;
 uint32_t shpost;
 int m_bits;
};

static struct fig42 figure42(uint32_t d)
{
 struct fig42 f;
 struct choice c = choose_multiplier(d, NBITS);

 if (c.m >= POW2(NBITS) && (d & 1) == 0) {
 uint32_t odd = d, e = 0;
 while ((odd & 1) == 0) {
 odd >>= 1;
 e++;
 }
 f.shpre = e;
 c = choose_multiplier(odd, NBITS - (int)e);
 } else {
 f.shpre = 0;
 }
 f.m_bits = bits_of(c.m);
 f.shpost = (uint32_t)c.shpost;
 if ((d & (d - 1)) == 0) {
 f.arm = ARM_SHIFT;
 f.mc = 0;
 f.shpost = bits_of(d) - 1;
 } else if (c.m > POW2(NBITS)) {
 f.arm = ARM_ADD;
 f.mc = (uint32_t)(c.m - POW2(NBITS));
 } else {
 f.arm = ARM_PLAIN;
 f.mc = (uint32_t)c.m;
 }
 return f;
}

static int control(void)
{
 struct choice c10 = choose_multiplier(10, NBITS);
 struct choice c7 = choose_multiplier(7, NBITS);
 struct choice c14 = choose_multiplier(14, NBITS);
 struct choice r14 = choose_multiplier(7, NBITS - 1);
 struct choice c3 = choose_multiplier(3, 31);
 int ok = 1;

 ok &= (c10.m == 0xcccccccdull && c10.shpost == 3 && c10.l == 4);
 ok &= (c7.m == 0x124924925ull && c7.m > POW2(NBITS));
 ok &= (c14.m == c7.m);
 ok &= (r14.m == 0x92492493ull && r14.shpost == 2);
 ok &= (c3.m == 0x55555556ull && c3.shpost == 0);
 printf("control,figure_6.2_transcription,%s\n", ok ? "reproduces_the_papers_examples" : "MISMATCH");
 return ok ? 0 : 1;
}

static int arm_table(void)
{
 static const uint32_t extra[] = {641, 1009, 65537, 274177, 1000000007u};
 const size_t nextra = sizeof extra / sizeof extra[0];
 int bad = control();
 size_t i;

 printf("# arm: plain = SRL(MULUH(m, SRL(n,shpre)), shpost); add = MULUH(m-2^N,n)+SRL(n-t1,1);"
 " shift = a power of two\n");
 printf("# m_bits is the significant width of the FINAL m, the multiplier register the form needs\n");
 printf("# odd34_bits is review 17's quantity, ceil(2^34 / reduced odd part), with no precision reduction\n");
 printf("d,arm,shpre,m,shpost,m_bits,odd34_bits,needs_32_bit_multiplier\n");
 for (i = 0; i < 199 + nextra; i++) {
 uint32_t d = i < 199 ? 2 + (uint32_t)i : extra[i - 199];
 struct fig42 f = figure42(d);
 uint32_t odd = d;
 while (odd % 2 == 0)
 odd /= 2;
 printf("%u,%s,%u,0x%llx,%u,%d,%d,%s\n", d, arm_name(f.arm), f.shpre,
 (unsigned long long)f.mc, f.shpost, f.m_bits, bits_of(ceil_div_pow2(34, odd)),
 f.m_bits <= 32 ? "no" : "yes");
 }
 return bad;
}

static int even_scan(uint32_t upto)
{
 uint32_t d, widest = 0, widest_at = 0;
 unsigned long long n = 0;
 int bad = 0;

 for (d = 2; d <= upto; d += 2) {
 struct fig42 f = figure42(d);
 n++;
 if (f.m_bits > widest) {
 widest = f.m_bits;
 widest_at = d;
 }
 if (f.m_bits > 32) {
 printf("even_scan,%u,arm=%s,m_bits=%d,REFUTES_THE_ARGUMENT\n", d, arm_name(f.arm), f.m_bits);
 bad++;
 }
 }
 printf("even_scan,checked,%llu,upto,%u,widest_m_bits,%u,at_d,%u,%s\n", n, upto, widest, widest_at,
 bad ? "FAIL" : "widest_ok");
 return bad != 0;
}

static void sweep_row(uint32_t d, const char *name, uint32_t mc, uint32_t pre, uint32_t post)
{
 uint64_t wrong = 0, first = 0, i;

 for (i = 0; i < DOMAIN; i++) {
 uint32_t x = (uint32_t)i;
 uint32_t q = (uint32_t)((((uint64_t)(x >> pre)) * mc) >> post);
 if (q == x / d)
 continue;
 wrong++;
 if (!first)
 first = i;
 }
 printf("sweep,%u,%s,0x%x,%u,%u,%llu,%llu,%llu\n", d, name, mc, pre, post,
 (unsigned long long)wrong, (unsigned long long)DOMAIN, (unsigned long long)first);
 fflush(stdout);
}

static int do_sweep(uint32_t d)
{
 struct fig42 f = figure42(d);
 uint32_t odd = d, e = 0;
 unsigned __int128 full;

 if (f.arm == ARM_SHIFT) {
 printf("sweep,%u,power_of_two_shift,0x0,%u,0,skip,skip,skip\n", d, f.shpost);
 return 0;
 }
 sweep_row(d, "figure42", f.mc, f.shpre, NBITS + f.shpost);
 while ((odd & 1) == 0) {
 odd >>= 1;
 e++;
 }
 full = ceil_div_pow2(34, odd);
 sweep_row(d, "review17", (uint32_t)(full & 0xffffffffu), e, 34);
 return 0;
}

int main(int argc, char **argv)
{
 int i;
 if (argc < 2)
 return arm_table();
 if (strcmp(argv[1], "--even-scan") == 0)
 return even_scan(argc > 2 ? (uint32_t)strtoul(argv[2], NULL, 0) : 1000000u);
 if (strcmp(argv[1], "--sweep") == 0) {
 for (i = 2; i < argc; i++)
 do_sweep((uint32_t)strtoul(argv[i], NULL, 0));
 return 0;
 }
 fprintf(stderr, "usage: %s [--sweep d ...]\n", argv[0]);
 return 2;
}
