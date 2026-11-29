#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#include "events.h"
#include "divider_events.h"

int bench_divider_event(unsigned family, unsigned model, unsigned core_type,
 uint64_t *config, const char **name, const char **unit)
{
 for (size_t i = 0; i < RB_DIVIDER_EVENTS_COUNT; i++) {
 if (rb_divider_events[i].family != family || rb_divider_events[i].model != model) continue;
 if (rb_divider_events[i].core_type && rb_divider_events[i].core_type != core_type) continue;
 *config = ((uint64_t)rb_divider_events[i].cmask << 24) |
 ((uint64_t)rb_divider_events[i].umask << 8) |
 (uint64_t)rb_divider_events[i].event;
 *name = rb_divider_events[i].name;
 *unit = "cycles";
 return 1;
 }
 for (size_t i = 0; i < RB_DIVIDER_EVENTS_COUNT; i++) {
 if (rb_divider_events[i].family != family || rb_divider_events[i].model != model) continue;
 if (rb_divider_events[i].core_type == 0) continue;
 *config = ((uint64_t)rb_divider_events[i].cmask << 24) |
 ((uint64_t)rb_divider_events[i].umask << 8) |
 (uint64_t)rb_divider_events[i].event;
 *name = rb_divider_events[i].name;
 *unit = "cycles";
 return 1;
 }

 for (size_t i = 0; i < RB_AMD_DIVIDER_EVENTS_COUNT; i++) {
 if (rb_amd_divider_events[i].family != family) continue;
 *config = rb_amd_divider_events[i].event;
 *name = "EX_DIV_BUSY";
 *unit = "cycles";
 return 1;
 }
 return 0;
}

int bench_cpu_identity(char *vendor, unsigned cap,
 unsigned *family, unsigned *model, unsigned *stepping)
{
#if !RB_HAVE_CPUID
 (void)vendor; (void)cap; (void)family; (void)model; (void)stepping;
 return 0;
#else
 unsigned int r[4];
 __asm__ __volatile__("cpuid" : "=a"(r[0]), "=b"(r[1]), "=c"(r[2]), "=d"(r[3]) : "a"(0u));
 unsigned max_leaf = r[0];
 unsigned char name[13];
 for (int i = 0; i < 4; i++) name[i] = (unsigned char)(r[1] >> (8 * i));
 for (int i = 0; i < 4; i++) name[4 + i] = (unsigned char)(r[3] >> (8 * i));
 for (int i = 0; i < 4; i++) name[8 + i] = (unsigned char)(r[2] >> (8 * i));
 name[12] = 0;
 for (unsigned i = 0; i < cap; i++) {
 vendor[i] = (char)name[i < 12 ? i : 12];
 if (vendor[i] == 0) break;
 }
 *family = *model = *stepping = 0;
 if (max_leaf < 1u) return 1;
 __asm__ __volatile__("cpuid" : "=a"(r[0]), "=b"(r[1]), "=c"(r[2]), "=d"(r[3]) : "a"(1u));
 unsigned base_family = (r[0] >> 8) & 0x0Fu;
 unsigned ext_family = (r[0] >> 20) & 0xFFu;
 unsigned base_model = (r[0] >> 4) & 0x0Fu;
 unsigned ext_model = (r[0] >> 16) & 0x0Fu;
 *family = (base_family == 0x0Fu) ? base_family + ext_family : base_family;
 *model = (base_family == 6u || base_family == 0x0Fu) ? base_model | (ext_model << 4) : base_model;
 *stepping = r[0] & 0x0Fu;
 return 1;
#endif
}

unsigned bench_core_type(void)
{
#if !RB_HAVE_CPUID
 return 0;
#else
 unsigned a, b, c, d;
 __asm__ __volatile__("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(0u));
 if (a < 0x1Au) return 0;
 __asm__ __volatile__("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(0x1Au));
 return (a >> 24) & 0xFFu;
#endif
}

char bench_divider_event_word(char *buf, unsigned cap)
{
 unsigned family = 0, model = 0, stepping = 0;
 char vendor[32];
 uint64_t config = 0;
 const char *name = NULL, *unit = NULL;
 if (!bench_cpu_identity(vendor, sizeof vendor, &family, &model, &stepping)) return 0;
 if (!bench_divider_event(family, model, bench_core_type(), &config, &name, &unit)) return 0;
 snprintf(buf, cap, "0x%llx %s %s", (unsigned long long)config, name, unit);
 return 1;
}
