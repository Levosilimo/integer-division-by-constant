#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <stdarg.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "params.h"
#include "refbench.h"

#include "events.h"

#if RB_CLOCK == RB_CLOCK_TSC
uint64_t rb_ticks(void)
{
 uint32_t lo, hi;
 __asm__ __volatile__("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
 return ((uint64_t)hi << 32) | lo;
}
#define RB_ARCH "x86-64"
#define RB_TICK_IS_CYCLE 1

#elif RB_CLOCK == RB_CLOCK_CNTVCT
#if !(defined(__aarch64__))
#error "refbench: RB_CLOCK=RB_CLOCK_CNTVCT was declared for a target that cannot encode its instruction in host_posix.c"
#endif
uint64_t rb_ticks(void)
{
 uint64_t t;
 __asm__ __volatile__("isb\n\tmrs %0, cntvct_el0" : "=r"(t) :: "memory");
 return t;
}
#define RB_ARCH "aarch64"
#define RB_TICK_IS_CYCLE 0

#elif RB_CLOCK == RB_CLOCK_RDCYCLE
#if !(defined(__riscv__))
#error "refbench: RB_CLOCK=RB_CLOCK_RDCYCLE was declared for a target that cannot encode its instruction in host_posix.c"
#endif
uint64_t rb_ticks(void)
{
 uint64_t v;
 __asm__ __volatile__("csrr %0, 0xc00" : "=r"(v) :: "memory");
 return v;
}
#define RB_ARCH "riscv"
#define RB_TICK_IS_CYCLE 1

#elif RB_CLOCK == RB_CLOCK_CSR
#if !(defined(__riscv__))
#error "refbench: RB_CLOCK=RB_CLOCK_CSR was declared for a target that cannot encode its instruction in host_posix.c"
#endif
uint64_t rb_ticks(void)
{
 uint32_t v;
 __asm__ __volatile__("csrr %0, %s1" : "=r"(v) : "i"(RB_CLOCK_CSR_NUMBER));
 return v;
}
#define RB_ARCH "riscv-csr"
#define RB_TICK_IS_CYCLE 1

#elif RB_CLOCK == RB_CLOCK_NONE

uint64_t rb_ticks(void)
{
 return 0;
}
#define RB_ARCH "no-clock"
#define RB_TICK_IS_CYCLE 0

#else
#error "refbench: RB_CLOCK names a clock this host does not know (see refbench.h)"
#endif

#if defined(__linux__)
#include <sched.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <linux/perf_event.h>

#define CPUID_BASE_FAMILY_MASK  0xfu
#define CPUID_BASE_MODEL_MASK   0xfu
#define CPUID_EXT_FAMILY_MASK   0xffu
#define CPUID_EXT_MODEL_MASK    0xfu
#define CPUID_FAMILY_6          0x6u
#define CPUID_EXTENDED_FAMILY   0xfu
#define THERMAL_ZONE_SLOTS      16
#define HWMON_SLOTS             8
#define HWMON_TEMP_SLOTS        8
#define MILLI_UNITS_PER_UNIT    1000.0

int rb_pmu_fd = -1;

void rb_pmu_open(void)
{
 struct perf_event_attr a;
 memset(&a, 0, sizeof a);
 a.type = PERF_TYPE_HARDWARE;
 a.config = PERF_COUNT_HW_CPU_CYCLES;
 a.size = sizeof a;
 a.disabled = 1;
 a.exclude_kernel = 1;
 a.exclude_hv = 1;
 rb_pmu_fd = (int)syscall(SYS_perf_event_open, &a, 0, -1, -1, 0);
 if (rb_pmu_fd < 0) {
 printf("# pmu=unavailable (%s) - the unit will be one control-chain iteration, not a cycle\n",
 strerror(errno));
 rb_pmu_fd = -1;
 } else {
 printf("# pmu=cycles (PERF_COUNT_HW_CPU_CYCLES, this process only)\n");
 }
}
#else
void rb_pmu_open(void) { printf("# pmu=unavailable on this target\n"); }
#endif

int rb_cpu = 0;

void rb_pin(void)
{
#if defined(__linux__)
 cpu_set_t set;
 CPU_ZERO(&set);
 CPU_SET(rb_cpu, &set);
 if (sched_setaffinity(0, sizeof set, &set) != 0) {
 printf("# pin=unavailable (cpu %d, %s) - a throughput below is one core's only if the scheduler cooperates\n",
 rb_cpu, strerror(errno));
 return;
 }
 printf("# pinned=cpu%d\n", rb_cpu);
#else
 printf("# pinned=no (this target has no sched_setaffinity)\n");
#endif
}

#if RB_ALT == RB_ALT_PERF

#ifndef RB_ALT_EVENT
#define RB_ALT_EVENT 0
#endif
#ifndef RB_ALT_EVENT_FROM_CPUID
#define RB_ALT_EVENT_FROM_CPUID 0
#endif

#if RB_ALT_EVENT_FROM_CPUID && !(defined(__x86_64__) || defined(__i386__))
#undef RB_ALT_EVENT_FROM_CPUID
#define RB_ALT_EVENT_FROM_CPUID 0
#define RB_ALT_CPUID_WRONG_ARCH 1
#endif
const char *rb_alt_name(void)
{
 static char buf[64];
 snprintf(buf, sizeof buf, "x86-perf:0x%llx", (unsigned long long)RB_ALT_EVENT);
 return buf;
}

static void cpuid_family_model(unsigned *family, unsigned *model)
{
 unsigned eax, ebx, ecx, edx;
 __asm__ __volatile__("cpuid" : "=a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx) : "a"(1u));
 unsigned base_family = (eax >> 8) & CPUID_BASE_FAMILY_MASK;
 *family = base_family;
 *model = (eax >> 4) & CPUID_BASE_MODEL_MASK;
 if (*family == CPUID_EXTENDED_FAMILY)
 *family += (eax >> 20) & CPUID_EXT_FAMILY_MASK;
 if (base_family == CPUID_FAMILY_6 || base_family == CPUID_EXTENDED_FAMILY)
 *model |= ((eax >> 16) & CPUID_EXT_MODEL_MASK) << 4;
}

static int alt_event_from_cpuid(uint64_t *config, const char **ev_name, int *raw)
{
 unsigned family = 0, model = 0;
 cpuid_family_model(&family, &model);
 const char *event_unit = NULL;
 if (!bench_divider_event(family, model, bench_core_type(), config, ev_name, &event_unit)) {
 printf("# alt=%s unavailable: this part (family 0x%x model 0x%x core 0x%x) has no divider-active event in the table\n",
 rb_alt_name(), family, model, bench_core_type());
 return 0;
 }
 *raw = 1;
 return 1;
}

static int alt_open(uint64_t config, int raw, int *fd)
{
 struct perf_event_attr a;
 memset(&a, 0, sizeof a);
 a.type = raw ? PERF_TYPE_RAW : PERF_TYPE_HARDWARE;
 a.config = config;
 a.size = sizeof a;
 a.disabled = 1;
 a.exclude_kernel = 1;
 a.exclude_hv = 1;
 *fd = (int)syscall(SYS_perf_event_open, &a, 0, -1, -1, 0);
 if (*fd < 0) {
 printf("# alt=%s unavailable (%s) - no cross-check row from this build\n",
 rb_alt_name(), strerror(errno));
 return 0;
 }
 return 1;
}

static int alt_window(int fd, void (*fn)(uint32_t, int), uint32_t x, int n, uint64_t *cnt, uint64_t *ticks)
{
 ioctl(fd, PERF_EVENT_IOC_RESET, 0);
 ioctl(fd, PERF_EVENT_IOC_ENABLE, 0);
 uint64_t t0 = rb_ticks();
 fn(x, n);
 uint64_t t1 = rb_ticks();
 ioctl(fd, PERF_EVENT_IOC_DISABLE, 0);
 ssize_t got = read(fd, cnt, sizeof *cnt);
 close(fd);
 if (got != (ssize_t)sizeof *cnt) return 0;
 *ticks = t1 - t0;
 return 1;
}

void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_alt *out)
{
 out->have = 0; out->name = rb_alt_name(); out->events = 0; out->cycles = 0;
 uint64_t config = RB_ALT_EVENT;
 int raw = (RB_ALT_EVENT_FROM_CPUID == 0);
 const char *ev_name = NULL;
#if RB_ALT_EVENT_FROM_CPUID
 if (!alt_event_from_cpuid(&config, &ev_name, &raw)) return;
 if (ev_name != NULL) out->name = ev_name;
#endif
 if (config == 0) {
#ifdef RB_ALT_CPUID_WRONG_ARCH
 printf("# alt=%s unavailable (the CPUID event table is x86-only and this build is not x86)\n", rb_alt_name());
#endif
 return;
 }
 int fd = -1;
 if (!alt_open(config, raw, &fd)) return;
 uint64_t cnt = 0, ticks = 0;
 if (!alt_window(fd, fn, x, n, &cnt, &ticks)) {
 out->have = 0;
 out->name = "x86-perf: the counter read failed";
 return;
 }
 out->have = 1;
 out->events = cnt;
 out->cycles = ticks;
}

#else

void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_alt *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = "none"; out->events = 0; out->cycles = 0;
}
#endif

#if RB_INST == RB_INST_PERF
void rb_inst_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_inst *out)
{
 out->have = 0; out->name = "x86-perf:instructions"; out->inst = 0; out->cycles = 0;
 struct perf_event_attr a;
 memset(&a, 0, sizeof a);
 a.type = PERF_TYPE_HARDWARE;
 a.config = PERF_COUNT_HW_INSTRUCTIONS;
 a.size = sizeof a;
 a.disabled = 1;
 a.exclude_kernel = 1;
 a.exclude_hv = 1;
 int fd = (int)syscall(SYS_perf_event_open, &a, 0, -1, -1, 0);

 if (fd < 0) { out->name = "x86-perf: perf_event_open failed for the instruction counter"; return; }
 uint64_t cnt = 0;
 ioctl(fd, PERF_EVENT_IOC_RESET, 0);
 ioctl(fd, PERF_EVENT_IOC_ENABLE, 0);
 uint64_t t0 = rb_ticks();
 fn(x, n);
 uint64_t t1 = rb_ticks();
 ioctl(fd, PERF_EVENT_IOC_DISABLE, 0);
 ssize_t got = read(fd, &cnt, sizeof cnt);
 close(fd);
 if (got != (ssize_t)sizeof cnt) { out->name = "x86-perf: the instruction counter read failed"; return; }
 out->have = 1;
 out->inst = cnt;
 out->cycles = (t1 - t0);
}
#else

void rb_inst_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_inst *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = "none"; out->inst = 0; out->cycles = 0;
}
#endif

const char *rb_arch(void) { return RB_ARCH; }

const double rb_cycles_per_tick = 1.0;
const int rb_clock_is_cycles = RB_TICK_IS_CYCLE;

void rb_flush(void) { fflush(stdout); }

void rb_pmu_begin(void)
{
 ioctl(rb_pmu_fd, PERF_EVENT_IOC_RESET, 0);
 ioctl(rb_pmu_fd, PERF_EVENT_IOC_ENABLE, 0);
}

double rb_pmu_per(int n)
{
 ioctl(rb_pmu_fd, PERF_EVENT_IOC_DISABLE, 0);
 uint64_t v = 0;
 if (read(rb_pmu_fd, &v, sizeof v) == (ssize_t)sizeof v && v > 0) return (double)v / (double)n;
 return -1.0;
}

void rb_pmu_begin_fd(int fd)
{
 ioctl(fd, PERF_EVENT_IOC_RESET, 0);
 ioctl(fd, PERF_EVENT_IOC_ENABLE, 0);
}

int rb_pmu_read_fd(int fd, struct rb_busy_read *out)
{
 ioctl(fd, PERF_EVENT_IOC_DISABLE, 0);
 return read(fd, out, sizeof *out) == (ssize_t)sizeof *out;
}

int rb_pmu_open_event_group(uint64_t config, int group_fd)
{
 struct perf_event_attr a;
 memset(&a, 0, sizeof a);
 a.type = PERF_TYPE_RAW;
 a.config = config;
 a.size = sizeof a;
 a.disabled = 1;
 a.exclude_kernel = 1;
 a.exclude_hv = 1;
 a.read_format = PERF_FORMAT_TOTAL_TIME_ENABLED | PERF_FORMAT_TOTAL_TIME_RUNNING;
 return (int)syscall(SYS_perf_event_open, &a, 0, -1, group_fd, 0);
}

int rb_pmu_open_event(uint64_t config) { return rb_pmu_open_event_group(config, -1); }

void rb_pmu_begin_group(int leader_fd) { rb_pmu_begin_fd(leader_fd); }
int rb_pmu_read_group(int leader_fd, struct rb_busy_read *out_a, int fd_b, struct rb_busy_read *out_b)
{
 int ok = rb_pmu_read_fd(leader_fd, out_a);
 if (fd_b >= 0) ok = rb_pmu_read_fd(fd_b, out_b) && ok;
 return ok;
}

void rb_pmu_close_fd(int fd) { close(fd); }

int rb_emit(const char *fmt, ...)
{
 va_list ap;
 va_start(ap, fmt);
 int n = vprintf(fmt, ap);
 va_end(ap);
 return n;
}

static int read_first_number(const char *path, double *out)
{
 FILE *f = fopen(path, "re");
 if (!f) return -1;
 int ok = (fscanf(f, "%lf", out) == 1);
 fclose(f);
 return ok ? 0 : -1;
}

static double mhz_from_cpuinfo(void)
{
 FILE *f = fopen("/proc/cpuinfo", "re");
 if (!f) return 0;
 char line[256];
 double v = 0;
 while (fgets(line, sizeof line, f)) {
 double m;
 if (sscanf(line, "cpu MHz : %lf", &m) == 1 || sscanf(line, "cpu MHz\t: %lf", &m) == 1) { v = m; break; }
 }
 fclose(f);
 return v;
}

static double mhz_of_cpu(int cpu)
{
 char path[256];
 double v = 0;
 snprintf(path, sizeof path, "/sys/devices/system/cpu/cpu%d/cpufreq/scaling_cur_freq", cpu);
 if (read_first_number(path, &v) == 0 && v > 0) return v / 1000.0;
 v = 0;
 snprintf(path, sizeof path, "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_cur_freq", cpu);
 if (read_first_number(path, &v) == 0 && v > 0) return v / 1000.0;
 return mhz_from_cpuinfo();
}

static double hottest_celsius(void)
{
 char path[256];
 double v = 0, hottest = 0;
 for (int z = 0; z < THERMAL_ZONE_SLOTS; z++) {
 snprintf(path, sizeof path, "/sys/class/thermal/thermal_zone%d/temp", z);
 if (read_first_number(path, &v) != 0) continue;
 if (v / 1000.0 > hottest) hottest = v / 1000.0;
 }
 if (hottest > 0) return hottest;
 for (int h = 0; h < HWMON_SLOTS; h++) {
 for (int t = 1; t <= HWMON_TEMP_SLOTS; t++) {
 snprintf(path, sizeof path, "/sys/class/hwmon/hwmon%d/temp%d_input", h, t);
 if (read_first_number(path, &v) == 0 && v / 1000.0 > hottest) hottest = v / 1000.0;
 }
 }
 return hottest;
}

void rb_clocks_now(struct rb_clocks *out)
{
 out->have = 0; out->mhz = 0; out->temp_c = 0;
 double mhz = mhz_of_cpu(rb_cpu);
 if (mhz <= 0) return;
 out->mhz = mhz;
 out->temp_c = hottest_celsius();
 out->have = 1;
}

static void read_brand(char *brand, size_t size)
{
 FILE *f = fopen("/proc/cpuinfo", "r");
 if (!f) return;
 char line[256];
 while (fgets(line, sizeof line, f)) {
 if (strncmp(line, "model name", 10) && strncmp(line, "Hardware", 8)
 && strncmp(line, "Model", 5)) continue;
 char *colon = strchr(line, ':');
 if (!colon) continue;
 size_t n = strcspn(colon + 2, "\n");
 if (n >= size) n = size - 1;
 memcpy(brand, colon + 2, n);
 brand[n] = 0;
 break;
 }
 fclose(f);
 if (brand[0]) return;
 FILE *dt = fopen("/proc/device-tree/model", "rb");
 if (!dt) return;
 size_t n = fread(brand, 1, size - 1, dt);
 fclose(dt);
 brand[n] = 0;
 while (n > 0 && (brand[n - 1] == '\n' || brand[n - 1] == '\0')) brand[--n] = 0;
}

const char *rb_cpu_id(void)
{
 static char brand[128];
 if (brand[0]) return brand;
 read_brand(brand, sizeof brand);
 return brand[0] ? brand : "unknown";
}

static int divisor_from_word(const char *text, uint32_t *out)
{
 char *end = NULL;
 unsigned long parsed = strtoul(text, &end, 10);
 if (end == text || *end != '\0' || parsed < 2 || parsed > 0xFFFFFFFFul) {
 fprintf(stderr, "--divisor=%s is not a divisor this bench can measure (a decimal 2..4294967295)\n", text);
 return 0;
 }
 *out = (uint32_t)parsed;
 return 1;
}

int main(int argc, char **argv)
{
 struct rb_opts opts = {1, NULL};
 for (int i = 1; i < argc; i++) {
 if (!strcmp(argv[i], "--divider-event-from-cpu")) {
 char buf[96];
 if (bench_divider_event_word(buf, sizeof buf)) printf("%s\n", buf);
 else printf("none\n");
 return 0;
 }
 if (!strcmp(argv[i], "--no-verify")) opts.do_verify = 0;
 else if (!strncmp(argv[i], "--divider-event=", 16)) opts.divider_event = argv[i] + 16;
 else if (!strncmp(argv[i], "--cpu=", 6)) rb_cpu = atoi(argv[i] + 6);
 else if (!strncmp(argv[i], "--blocks=", 9)) opts.blocks = argv[i] + 9;
 else if (!strncmp(argv[i], "--divisor=", 10)) {
 if (!divisor_from_word(argv[i] + 10, &opts.divisor)) return 2;
 }
 else if (!strncmp(argv[i], "--divider-count-event=", 22)) opts.divider_count_event = argv[i] + 22;
 else { fprintf(stderr, "unknown argument: %s\n", argv[i]); return 2; }
 }
 return rb_run(&opts);
}
