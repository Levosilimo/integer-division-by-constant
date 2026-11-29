
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DOMAIN (1ull << 32)
#define MAXSPEC 65536

enum form { FORM_UMULH, FORM_UMULL, FORM_LSR };

struct spec {
 uint32_t divisor;
 enum form form;
 uint64_t magic;
 unsigned pre, post;
 uint64_t wrong;
 uint64_t first_wrong;
 int have_first_wrong;
};

static struct spec specs[MAXSPEC];
static int nspecs;
static int nthreads;

static struct spec *next_spec = specs;
static pthread_mutex_t spec_lock = PTHREAD_MUTEX_INITIALIZER;

static uint32_t eval(const struct spec *s, uint32_t x)
{
 if (s->form == FORM_UMULH) {
 unsigned __int128 p = (unsigned __int128)x * (unsigned __int128)s->magic;
 return (uint32_t)(p >> 64);
 }
 if (s->form == FORM_LSR)
 return x >> s->post;
 uint64_t v = (uint64_t)(x >> s->pre) * s->magic;
 return (uint32_t)(v >> s->post);
}

static void *worker(void *arg)
{
 const uint64_t id = (uint64_t)(uintptr_t)arg;
 const uint64_t lo = DOMAIN * id / (uint64_t)nthreads;
 const uint64_t hi = DOMAIN * (id + 1) / (uint64_t)nthreads;
 for (;;) {
 pthread_mutex_lock(&spec_lock);
 struct spec *s = next_spec;
 if (s < specs + nspecs)
 next_spec = s + 1;
 pthread_mutex_unlock(&spec_lock);
 if (s >= specs + nspecs)
 return 0;
 uint64_t wrong = 0, first = 0;
 int have_first = 0;
 const uint64_t d = s->divisor;
 for (uint64_t i = lo; i < hi; i++) {
 const uint32_t x = (uint32_t)i;
 const uint32_t q = eval(s, x);

 if ((uint64_t)q * d <= x && (uint64_t)(q + 1u) * d > x)
 continue;
 wrong++;
 if (!have_first) {
 first = i;
 have_first = 1;
 }
 }
 if (wrong) {
 s->wrong += wrong;
 if (have_first && (!s->have_first_wrong || first < s->first_wrong)) {
 s->first_wrong = first;
 s->have_first_wrong = 1;
 }
 }
 }
}

static int read_specs(const char *path)
{
 FILE *f = fopen(path, "r");
 if (!f) {
 perror(path);
 return -1;
 }
 char line[512];
 while (fgets(line, sizeof line, f)) {
 char *p = line;
 while (*p == ' ' || *p == '\t')
 p++;
 if (*p == '#' || *p == '\n' || !*p)
 continue;
 char *field[5];
 int nfield = 0;
 for (char *tok = strtok(p, ", \t\r\n"); tok && nfield < 5; tok = strtok(0, ", \t\r\n"))
 field[nfield++] = tok;
 if (nfield != 5 || nspecs == MAXSPEC) {
 fprintf(stderr, "bad spec line: %s", line);
 fclose(f);
 return -1;
 }
 struct spec *s = &specs[nspecs++];
 s->divisor = (uint32_t)strtoul(field[0], 0, 0);
 s->form = strcmp(field[1], "umulh") == 0 ? FORM_UMULH
 : strcmp(field[1], "lsr") == 0 ? FORM_LSR
 : FORM_UMULL;
 s->magic = strtoull(field[2], 0, 0);
 s->pre = (unsigned)strtoul(field[3], 0, 0);
 s->post = (unsigned)strtoul(field[4], 0, 0);
 }
 fclose(f);
 return 0;
}

int main(int argc, char **argv)
{
 if (argc < 2) {
 fprintf(stderr, "usage: %s specs.csv [threads]\n", argv[0]);
 return 2;
 }
 if (read_specs(argv[1]) || !nspecs)
 return 2;
 nthreads = argc > 2 ? atoi(argv[2]) : 1;
 if (nthreads < 1)
 nthreads = 1;
 pthread_t th[256];
 if (nthreads > 256)
 nthreads = 256;
 for (int i = 1; i < nthreads; i++)
 pthread_create(&th[i], 0, worker, (void *)(uintptr_t)i);
 worker(0);
 for (int i = 1; i < nthreads; i++)
 pthread_join(th[i], 0);

 int bad = 0;
 for (int i = 0; i < nspecs; i++) {
 struct spec *s = &specs[i];
 char first[32] = "none";
 if (s->have_first_wrong)
 snprintf(first, sizeof first, "%llu", (unsigned long long)s->first_wrong);
 printf("exact,%u,%s,wrong,%llu,checked,%llu,first_wrong,%s\n", s->divisor,
 s->form == FORM_UMULH ? "umulh" : s->form == FORM_LSR ? "lsr" : "umull",
 (unsigned long long)s->wrong,
 (unsigned long long)DOMAIN, first);
 bad += s->wrong != 0;
 }
 return bad ? 1 : 0;
}
