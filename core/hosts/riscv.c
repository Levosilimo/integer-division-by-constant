#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#if !defined(RB_CLOCK)
#if defined(RB_RV32_CSR)
#define RB_CLOCK RB_CLOCK_CSR
#elif defined(__riscv)
#define RB_CLOCK RB_CLOCK_RDCYCLE
#else
#define RB_CLOCK RB_CLOCK_NONE
#endif
#endif

#include "refbench.h"

#if defined(__riscv_xlen) && (__riscv_xlen == 64)
#define RB_RV_XLEN 64
#else
#define RB_RV_XLEN 32
#endif

#if defined(__riscv)
#if RB_RV_XLEN == 32 && RB_HAVE_64BIT_DIV
#error "RV32 has no 64-bit divide instruction: build with -DRB_HAVE_64BIT_DIV=0"
#endif
#if RB_RV_XLEN == 64 && !RB_HAVE_64BIT_DIV
#error "RV64 has a 64-bit divide instruction: -DRB_HAVE_64BIT_DIV=0 contradicts the target"
#endif
#endif

#if RB_CLOCK == RB_CLOCK_RDCYCLE
uint64_t rb_ticks(void)
{
 uint64_t v;

 __asm__ __volatile__("csrr %0, 0xc00" : "=r"(v) :: "memory");
 return v;
}
#define RB_RV_TICK_IS_CYCLE 1

#elif RB_CLOCK == RB_CLOCK_CSR
uint64_t rb_ticks(void)
{
 uint32_t v;
 __asm__ __volatile__("csrr %0, %s1" : "=r"(v) : "i"(RB_CLOCK_CSR_NUMBER));
 return v;
}
#define RB_RV_TICK_IS_CYCLE 1

#elif RB_CLOCK == RB_CLOCK_NONE
uint64_t rb_ticks(void)
{
 return 0;
}
#define RB_RV_TICK_IS_CYCLE 0

#else
#error "refbench: host_riscv.c knows RB_CLOCK_RDCYCLE, RB_CLOCK_CSR and RB_CLOCK_NONE"
#endif

#if RB_RV_XLEN == 64

const double rb_cycles_per_tick = 1.0;
const int rb_clock_is_cycles = RB_RV_TICK_IS_CYCLE;
#ifndef RB_HAVE_64BIT_DIV
#define RB_HAVE_64BIT_DIV 1
#endif
#else

const double rb_cycles_per_tick = 1.0;

const int rb_clock_is_cycles = RB_RV_TICK_IS_CYCLE;
#ifndef RB_HAVE_64BIT_DIV
#define RB_HAVE_64BIT_DIV 0
#endif
#endif

int rb_pmu_fd = -1;
void rb_pmu_open(void) { }
void rb_pmu_begin(void) { }
double rb_pmu_per(int n) { (void)n; return -1.0; }
void rb_pmu_begin_fd(int fd) { (void)fd; }
int rb_pmu_read_fd(int fd, struct rb_busy_read *out) { (void)fd; (void)out; return 0; }
int rb_pmu_open_event(uint64_t config) { (void)config; return -1; }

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

#if defined(__linux__)
 rb_emit("# pinned=unavailable (no affinity call in this host; a throughput below is one core's only by luck)\n");
#else
 rb_emit("# pinned=single-hart (bare metal, no scheduler)\n");
#endif
}

const char *rb_cpu_id(void)
{
#if RB_RV_XLEN == 64
 return "RISC-V RV64 (userspace; the ISA, not a model)";
#else
 return "RISC-V RV32 (no 64-bit divide instruction: libgcc's __udivdi3)";
#endif
}

void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_alt *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = "none"; out->events = 0; out->cycles = 0;
}

const char *rb_arch(void)
{
#if RB_RV_XLEN == 64
 return "riscv64";
#else
 return "riscv32";
#endif
}

int main(int argc, char **argv)
{
 struct rb_opts opts = {1, NULL};
 for (int i = 1; i < argc; i++) {
 if (!strcmp(argv[i], "--no-verify")) opts.do_verify = 0;
 else { fprintf(stderr, "unknown argument: %s\n", argv[i]); return 2; }
 }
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
