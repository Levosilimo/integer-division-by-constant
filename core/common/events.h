#ifndef BENCH_EVENTS_H
#define BENCH_EVENTS_H

#include <stdint.h>

char bench_divider_event_word(char *buf, unsigned cap);

#ifndef RB_HAVE_CPUID
#if defined(__x86_64__) || defined(__i386__)
#define RB_HAVE_CPUID 1
#else
#define RB_HAVE_CPUID 0
#endif
#endif

int bench_divider_event(unsigned family, unsigned model, unsigned core_type,
 uint64_t *config, const char **name, const char **unit);

unsigned bench_core_type(void);

int bench_cpu_identity(char *vendor, unsigned size,
 unsigned *family, unsigned *model, unsigned *stepping);
#endif
