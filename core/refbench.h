#ifndef REFBENCH_H
#define REFBENCH_H

#include <stdint.h>

struct rb_clocks {
 int have;
 double mhz;
 double temp_c;
};
void rb_clocks_now(struct rb_clocks *out);

struct rb_alt {
 int have;
 const char *name;
 uint64_t events;
 uint64_t cycles;
};
void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_alt *out);

struct rb_inst {
 int have;
 const char *name;
 uint64_t inst;
 uint64_t cycles;
};
void rb_inst_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_inst *out);

uint64_t rb_ticks(void);
extern const double rb_cycles_per_tick;

extern const int rb_clock_is_cycles;

extern int rb_pmu_fd;
#define RB_HAVE_PMU() (rb_pmu_fd >= 0)

int rb_emit(const char *fmt, ...);

void rb_pmu_open(void);
void rb_pmu_begin(void);
double rb_pmu_per(int n);
void rb_pmu_begin_fd(int fd);

struct rb_busy_read { uint64_t value; uint64_t enabled; uint64_t running; };
int rb_pmu_read_fd(int fd, struct rb_busy_read *out);
int rb_pmu_open_event(uint64_t config);

int rb_pmu_open_event_group(uint64_t config, int group_fd);
void rb_pmu_begin_group(int leader_fd);
int rb_pmu_read_group(int leader_fd, struct rb_busy_read *out_a, int fd_b, struct rb_busy_read *out_b);
void rb_flush(void);
void rb_pmu_close_fd(int fd);

void rb_pin(void);

const char *rb_cpu_id(void);

const char *rb_arch(void);
void rb_set_magic(uint32_t c32, uint32_t shift2, uint64_t c64);

#ifndef RB_HAVE_64BIT_DIV
#define RB_HAVE_64BIT_DIV 1
#endif
#ifndef RB_HAVE_INT128
#if defined(__SIZEOF_INT128__)
#define RB_HAVE_INT128 1
#else
#define RB_HAVE_INT128 0
#endif
#endif

#ifndef RB_VERIFY_STRIDE
#define RB_VERIFY_STRIDE 1
#endif
#ifndef RB_HAVE_ASM_CHAINS
#if defined(__x86_64__) || defined(__i386__)
#define RB_HAVE_ASM_CHAINS 1
#else
#define RB_HAVE_ASM_CHAINS 0
#endif
#endif
#ifndef RB_HAVE_MSUB
#if defined(__aarch64__)
#define RB_HAVE_MSUB 1
#else
#define RB_HAVE_MSUB 0
#endif
#endif
#ifndef RB_HAVE_DIV_FORMS
#if defined(__riscv) && __riscv_xlen == 32
#define RB_HAVE_DIV_FORMS 1
#else
#define RB_HAVE_DIV_FORMS 0
#endif
#endif

#define RB_CLOCK_NONE      0
#define RB_CLOCK_TSC       1
#define RB_CLOCK_CNTVCT    2
#define RB_CLOCK_RDCYCLE   3
#define RB_CLOCK_CSR       4
#define RB_CLOCK_ESP       5
#define RB_CLOCK_TIMEBASE  6

#ifndef RB_CLOCK
#if defined(__x86_64__) || defined(__i386__)
#define RB_CLOCK RB_CLOCK_TSC
#elif defined(__aarch64__)
#define RB_CLOCK RB_CLOCK_CNTVCT
#elif defined(__riscv)
#define RB_CLOCK RB_CLOCK_RDCYCLE
#elif defined(__powerpc__) || defined(__powerpc64__) || defined(__PPC__)
#define RB_CLOCK RB_CLOCK_TIMEBASE
#else
#define RB_CLOCK RB_CLOCK_NONE
#endif
#endif

#ifndef RB_CLOCK_CSR_NUMBER
#define RB_CLOCK_CSR_NUMBER 0x7e2
#endif

#define RB_ALT_NONE      0
#define RB_ALT_XTPERFMON 1
#define RB_ALT_PERF      2

#ifndef RB_ALT
#define RB_ALT RB_ALT_NONE
#endif

#define RB_INST_NONE   0
#define RB_INST_PERF   1
#define RB_INST_MPCER  2

#ifndef RB_INST
#define RB_INST RB_INST_NONE
#endif

#ifndef RB_CORE_SHA256
#define RB_CORE_SHA256 "unstamped"
#endif
#ifndef RB_CODE_SHA256
#define RB_CODE_SHA256 "none"
#endif

struct rb_opts {
 int do_verify;
 const char *divider_event;

 const char *divider_count_event;

 const char *blocks;

 uint32_t divisor;
};

int rb_run(const struct rb_opts *opts);

#endif
