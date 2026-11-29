
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint32_t u32;
typedef uint64_t u64;

#define N 200000
#define REPS 15
#define WIDTH 8
#define MAXROWS 512

struct form {
 char name[32];
 u32 divisor;
 int wide;
 u64 magic;
 unsigned pre, post;
};

static struct form rows[MAXROWS];
static int nrows;

volatile u32 sink;

static inline u64 rd(void)
{
 u64 t;
 __asm__ volatile("mrs %0,cntvct_el0" : "=r"(t));
 return t;
}

static inline u32 apply(const struct form *f, u32 x)
{
 if (f->wide)
 return (u32)(((__uint128_t)x * (__uint128_t)f->magic) >> 64);
 if (f->divisor == 0)
 return x + 1u;
 if (f->magic == 0)
 return x >> f->post;
 return (u32)(((u64)(x >> f->pre) * f->magic) >> f->post);
}

static u64 prove(const struct form *f)
{
 u64 wrong = 0;
 for (u64 i = 0; i < 0x100000000ull; i++) {
 const u32 x = (u32)i;
 const u32 q = apply(f, x);
 if ((u64)q * f->divisor <= x && (u64)(q + 1u) * f->divisor > x)
 continue;
 wrong++;
 }
 return wrong;
}

static double time_latency(const struct form *f)
{
 u64 best = ~0ull;
 for (int r = 0; r < REPS; r++) {
 const u64 t0 = rd();
 u32 v = 7u << 20;
 for (int i = 0; i < N; i++)
 v = apply(f, v);
 sink = v;
 const u64 t1 = rd();
 if (t1 - t0 < best)
 best = t1 - t0;
 }
 return (double)best / N;
}

static double time_throughput(const struct form *f)
{
 u64 best = ~0ull;
 for (int r = 0; r < REPS; r++) {
 u32 v[WIDTH];
 for (int i = 0; i < WIDTH; i++)
 v[i] = (7u << 20) + (u32)i;
 const u64 t0 = rd();
 for (int i = 0; i < N; i++)
 for (int j = 0; j < WIDTH; j++)
 v[j] = apply(f, v[j]);
 for (int i = 0; i < WIDTH; i++)
 sink = v[i];
 const u64 t1 = rd();
 if (t1 - t0 < best)
 best = t1 - t0;
 }
 return (double)best / (WIDTH * (double)N);
}

static int load(const char *path)
{
 FILE *f = fopen(path, "r");
 if (!f) {
 perror(path);
 return -1;
 }
 char line[512];
 while (fgets(line, sizeof line, f)) {
 if (line[0] == '#' || line[0] == '\n')
 continue;
 struct form *r = &rows[nrows];
 char name[32] = { 0 };
 char *field[6];
 int nf = 0;
 for (char *tok = strtok(line, ", \t\r\n"); tok && nf < 6; tok = strtok(0, ", \t\r\n"))
 field[nf++] = tok;
 if (nf != 6) {
 fclose(f);
 return -1;
 }
 r->divisor = (u32)strtoul(field[0], 0, 0);
 r->wide = atoi(field[1]);
 r->magic = strtoull(field[2], 0, 0);
 r->pre = (unsigned)strtoul(field[3], 0, 0);
 r->post = (unsigned)strtoul(field[4], 0, 0);
 if (strcmp(field[5], "ctl_add") == 0)
 r->divisor = 0;
 snprintf(name, sizeof name, "%s", field[5]);
 snprintf(r->name, sizeof r->name, "%s", field[5]);
 if (++nrows == MAXROWS)
 break;
 }
 fclose(f);
 return 0;
}

int main(int argc, char **argv)
{
 if (argc < 2) {
 fprintf(stderr, "usage: %s rows.csv\n", argv[0]);
 return 2;
 }
 if (load(argv[1]) || !nrows)
 return 2;

 for (int i = 0; i < nrows; i++) {
 if (rows[i].divisor == 0)
 continue;
 printf("proof,%s,divisor,%u,wrong,%llu,checked,%llu\n", rows[i].name, rows[i].divisor,
 (unsigned long long)prove(&rows[i]), 4294967296ull);
 }

 printf("\n");
 for (int i = 0; i < nrows; i++)
 printf("%-16s lat %8.4f ticks thr %8.4f ticks\n", rows[i].name, time_latency(&rows[i]),
 time_throughput(&rows[i]));
 return 0;
}
