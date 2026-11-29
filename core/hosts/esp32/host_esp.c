
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "esp_cpu.h"
#include "esp_system.h"
#include "sdkconfig.h"

#include "refbench.h"

#if RB_CLOCK != RB_CLOCK_ESP
#error "hosts/esp32 declares RB_CLOCK_ESP; a build that selects another clock here has no code for it"
#endif

__attribute__((noinline))
uint64_t rb_ticks(void)
{
 uint32_t cycles = esp_cpu_get_cycle_count();
 __asm__ __volatile__("" ::: "memory");
 return (uint64_t)cycles;
}

const double rb_cycles_per_tick = 1.0;
const int rb_clock_is_cycles = 1;

#if RB_HAVE_64BIT_DIV
#error "this host has no 64-bit divide instruction; RB_HAVE_64BIT_DIV=0 belongs in the build flags, not here"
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

#if RB_ALT == RB_ALT_XTPERFMON
#include "esp_err.h"
#include "xtensa_perfmon_access.h"
#include "xtensa/xt_perf_consts.h"

static int alt_config(int id, uint16_t select, uint16_t mask)
{
 if (xtensa_perfmon_init(id, select, mask, 0, 0) != ESP_OK)
 return 0;

 xtensa_perfmon_reset(id);
 return 1;
}

static double alt_window(int id, void (*fn)(uint32_t, int), uint32_t x, int iters)
{
 xtensa_perfmon_reset(id);
 xtensa_perfmon_start();
 fn(x, iters);
 xtensa_perfmon_stop();
 uint32_t value = xtensa_perfmon_value(id);
 if (xtensa_perfmon_overflow(id) != ESP_OK)
 rb_emit("# alt: counter %d reports a wrap; this window is not usable\n", id);
 return iters > 0 ? (double)value / (double)iters : 0;
}

static int s_alt_ready = -1;

static int alt_ready(void)
{
 if (s_alt_ready < 0) {

 s_alt_ready = alt_config(0, XTPERF_CNT_CYCLES, XTPERF_MASK_CYCLES) &&
 alt_config(1, XTPERF_CNT_I_STALL, XTPERF_MASK_I_STALL_ITERATIVE_DIV);
 if (!s_alt_ready)
 rb_emit("# alt: the perfmon counters refused to initialise; no independent measurement this run\n");
 }
 return s_alt_ready;
}

static volatile uint32_t s_mul_d = 3;
static volatile uint32_t s_mul_c = 7;
static void mul_chain(uint32_t x, int n)
{
 for (int i = 0; i < n; i++) x = x * s_mul_d + s_mul_c;
 __asm__ __volatile__("" ::: "memory");
}

const char *rb_alt_name(void);

void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int iters, struct rb_alt *out)
{
 out->have = 0; out->name = rb_alt_name(); out->events = 0; out->cycles = 0;
 if (!alt_ready())
 return;

 uint64_t t0 = rb_ticks();
 fn(x, iters);
 uint64_t t1 = rb_ticks();
 double ccount = iters > 0 ? (double)(t1 - t0) / (double)iters : 0.0;

 double cycles = alt_window(0, fn, x, iters);
 double events = alt_window(1, fn, x, iters);
 out->have = 1;
 out->events = (uint64_t)(events * iters + 0.5);
 out->cycles = (uint64_t)(cycles * iters + 0.5);

 double mul_cycles = alt_window(0, mul_chain, x, iters);
 double mul_events = alt_window(1, mul_chain, x, iters);
 rb_emit("# alt-check %s: ccount_per_iter=%.4f perfmon_cycles_per_iter=%.4f (delta %+.4f) | mul control: "
 "ccount-free perfmon=%.4f stall=%.4f\n",
 out->name, ccount, cycles, cycles - ccount, mul_cycles, mul_events);
}

const char *rb_alt_name(void) { return "xtensa-perfmon:iterative-div-stall"; }
#define RB_ALT_XTENSA 1
#endif

#ifndef RB_ALT_XTENSA

const char *rb_alt_name(void) { return "none"; }

void rb_alt_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_alt *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = rb_alt_name(); out->events = 0; out->cycles = 0;
}
#endif

#if RB_INST == RB_INST_MPCER

static uint64_t mpccr_window(uint32_t event, void (*fn)(uint32_t, int), uint32_t x, int n)
{
 uint32_t a, b;
 __asm__ __volatile__("csrw 0x7e0, %0" :: "r"(event));
 __asm__ __volatile__("csrw 0x7e1, %0" :: "r"(1u));
 __asm__ __volatile__("csrr %0, 0x7e2" : "=r"(a));
 fn(x, n);
 __asm__ __volatile__("csrr %0, 0x7e2" : "=r"(b));
 __asm__ __volatile__("csrw 0x7e0, %0" :: "r"(1u << 0));
 return (uint64_t)(b - a);
}

void rb_inst_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_inst *out)
{
 out->have = 1;
 out->name = "riscv-mpcer:INST";
 out->cycles = mpccr_window(1u << 0, fn, x, n);
 out->inst = mpccr_window(1u << 1, fn, x, n);
}
#else
void rb_inst_measure(void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_inst *out)
{
 (void)fn; (void)x; (void)n;
 out->have = 0; out->name = "none"; out->inst = 0; out->cycles = 0;
}
#endif

void rb_pin(void)
{
 rb_emit("# pinned=esp-single-core (uniprocessor, no scheduler contention to remove)\n");
}

const char *rb_cpu_id(void)
{
#if CONFIG_IDF_TARGET_ESP32C3
 return "ESP32-C3 (RISC-V RV32IMC, 160 MHz)";
#elif CONFIG_IDF_TARGET_ESP32S3
 return "ESP32-S3 (Xtensa LX7, 240 MHz)";
#else
 return CONFIG_IDF_TARGET;
#endif
}

const char *rb_arch(void)
{
#if CONFIG_IDF_TARGET_ESP32C3
 return "riscv32-esp32c3";
#elif CONFIG_IDF_TARGET_ESP32S3
 return "xtensa-esp32s3";
#else
 return CONFIG_IDF_TARGET;
#endif
}

void rb_clocks_now(struct rb_clocks *out)
{
 out->have = 0;
 out->mhz = 0;
 out->temp_c = 0;
}
