#if !defined(__powerpc__) && !defined(__powerpc64__) && !defined(__PPC__) && !defined(_ARCH_PPC)
#error "hosts/xenon.c reads the PowerPC time base: build it for ppc64 with a powerpc64-linux-gnu toolchain"
#endif

#if !defined(RB_CLOCK)
#define RB_CLOCK RB_CLOCK_TIMEBASE
#endif

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "refbench.h"

#if RB_CLOCK == RB_CLOCK_TIMEBASE
uint64_t rb_ticks(void)
{

 uint32_t hi, lo, hi2;
 do {
 __asm__ __volatile__("mftbu %0" : "=r"(hi) :: "memory");
 __asm__ __volatile__("mftb %0" : "=r"(lo) :: "memory");
 __asm__ __volatile__("mftbu %0" : "=r"(hi2) :: "memory");
 } while (hi != hi2);
 return ((uint64_t)hi << 32) | lo;
}
#define RB_XN_TICK_IS_CYCLE 1

#elif RB_CLOCK == RB_CLOCK_NONE
uint64_t rb_ticks(void)
{
 return 0;
}
#define RB_XN_TICK_IS_CYCLE 0

#else
#error "refbench: host_xenon.c knows RB_CLOCK_TIMEBASE and RB_CLOCK_NONE"
#endif

const double rb_cycles_per_tick = 64.0;

const int rb_clock_is_cycles = RB_XN_TICK_IS_CYCLE;

int rb_pmu_fd = -1;

void rb_pmu_open(void) { }

void rb_pmu_begin(void) { }

double rb_pmu_per(int n)
{
 (void)n;
 return -1.0;
}

void rb_pmu_begin_fd(int fd) { (void)fd; }

int rb_pmu_read_fd(int fd, struct rb_busy_read *out)
{
 (void)fd;
 (void)out;
 return 0;
}

int rb_pmu_open_event(uint64_t config)
{
 (void)config;
 return -1;
}

int rb_pmu_open_event_group(uint64_t config, int group_fd) { (void)config; (void)group_fd; return -1; }
void rb_pmu_begin_group(int leader_fd) { (void)leader_fd; }
int rb_pmu_read_group(int leader_fd, struct rb_busy_read *out_a, int fd_b, struct rb_busy_read *out_b)
{ (void)leader_fd; (void)out_a; (void)fd_b; (void)out_b; return 0; }

void rb_pmu_close_fd(int fd) { (void)fd; }

int rb_emit(const char *fmt, ...)
{
 va_list ap;
 va_start(ap, fmt);
 int n = vprintf(fmt, ap);
 va_end(ap);
 return n;
}

void rb_flush(void) { fflush(stdout); }

void rb_pin(void)
{

 rb_emit("# pinned=xenon-thread (no affinity call; smt=uncontrolled)\n");
}

const char *rb_cpu_id(void)
{
 return "Xenon (Xbox 360, PPC64 big-endian, 3 cores x 2 threads)";
}

void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_alt *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = "none"; out->events = 0; out->cycles = 0;
}

const char *rb_arch(void) { return "ppc64-xenon"; }

int main(int argc, char **argv)
{
 struct rb_opts opts = {1, NULL};
 (void)argc;
 (void)argv;
 return rb_run(&opts);
}

void rb_clocks_now(struct rb_clocks *out)
{
 out->have = 0;
 out->mhz = 0;
 out->temp_c = 0;
}

void rb_inst_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_inst *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = "none"; out->inst = 0; out->cycles = 0;
}
