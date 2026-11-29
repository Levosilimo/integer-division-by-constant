#ifndef RB_MEASURE_H
#define RB_MEASURE_H

#include <stdint.h>

#define RB_BARRIER(x) __asm__ __volatile__("" : "+r"(x))

#define ITERS_BASE      40000
#define ITERS_FORM      200000
#define ITERS_BASE_PRE  40000
#define SAMPLES         7
#define SAMPLES_PRE     7
#define TICKS_TARGET    2000000

#define WARMUP_DIVISOR        20
#define SIZE_PROBE_ITERATIONS 2000
#define ITERATION_ROUNDING    1000
#define ITERATION_CEILING     4000000
#define MARGIN_AGREEMENT_CYCLES 0.10

typedef void (*chain_fn)(uint32_t, int);
typedef void (*chain64_fn)(uint64_t, int);

extern double clock_units_per_cycle;

struct rb_magic_state { uint32_t c32; uint32_t shift2; uint64_t c64;
 uint32_t pre; uint32_t pml; uint32_t psh; uint64_t pml64; };
extern struct rb_magic_state magic_state;

extern volatile uint64_t g_sink64;

extern volatile uint32_t g_d;

struct rb_control_line { volatile uint32_t c; volatile uint32_t sink; };
extern struct rb_control_line control_line;
#define g_c    control_line.c
#define g_sink control_line.sink
extern volatile uint64_t g_d64;
extern volatile uint64_t g_add64;

double run_chain(chain_fn fn, uint32_t x, int n);
double run_best(chain_fn fn, uint32_t x, int n, int samples);
double run_best64(chain64_fn fn, uint64_t x, int n);
int size_chain(chain_fn fn, uint32_t x, int floor);
void calibrate(void);

void cell(const char *block_name, const char *label, int param, uint32_t q, uint32_t d);
void cell_form(const char *label, chain_fn fn, uint32_t x);
double cost_of_one_more_division(uint32_t x, int *width_out);

double fit_u32(chain_fn f4, chain_fn f8, chain_fn f16, uint32_t x, double *trace);
double fit_u64(chain64_fn f4, chain64_fn f8, chain64_fn f16, uint64_t x);

void ch_add(uint32_t x, int n);
uint32_t f_divider(uint32_t x);

#endif
