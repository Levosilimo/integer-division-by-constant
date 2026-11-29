#include <math.h>
#include <stdint.h>
#include <stdlib.h>

#include "params.h"
#include "refbench.h"
#include "emit.h"
#include "measure.h"

double clock_units_per_cycle = 1.0;
struct rb_magic_state magic_state;

volatile uint32_t g_d = 7;
struct rb_control_line control_line __attribute__((aligned(64)));
volatile uint64_t g_d64 = 7;
volatile uint64_t g_add64;

volatile uint64_t g_sink64;

uint32_t f_divider(uint32_t x) { return x / g_d; }

void ch_add(uint32_t x, int n)
{
 uint32_t c = control_line.c;
 for (int i = 0; i < n; i++) { RB_BARRIER(x); x = x + c; RB_BARRIER(x); }
 control_line.sink = x;
}

static void chain_variable_divisor(uint32_t x, int n)
{
 for (int i = 0; i < n; i++) { RB_BARRIER(x); x = f_divider(x) + control_line.c; RB_BARRIER(x); }
 control_line.sink = x;
}

static void divide_n_times_then_add(uint32_t x, int n, int divs)
{
 for (int i = 0; i < n; i++) {
 RB_BARRIER(x);
 for (int j = 0; j < divs; j++) x = x / g_d;
 x = x + control_line.c;
 RB_BARRIER(x);
 }
 control_line.sink = x;
}

static void chain_one_division(uint32_t x, int n) { divide_n_times_then_add(x, n, 1); }
static void chain_two_divisions(uint32_t x, int n) { divide_n_times_then_add(x, n, 2); }
static void chain_three_divisions(uint32_t x, int n) { divide_n_times_then_add(x, n, 3); }

double run_chain(chain_fn fn, uint32_t x, int n)
{
 fn(x, n / WARMUP_DIVISOR);
 if (RB_HAVE_PMU()) {
 rb_pmu_begin();
 fn(x, n);
 double per = rb_pmu_per(n);
 if (per > 0) return per;
 core_emit("# pmu: read failed mid-run, falling back to ticks\n");
 }
 uint64_t t0 = rb_ticks();
 fn(x, n);
 uint64_t t1 = rb_ticks();
 return (double)(t1 - t0) * rb_cycles_per_tick / (double)n;
}

double run_best(chain_fn fn, uint32_t x, int n, int samples)
{
 double best = 1e30;
 for (int i = 0; i < samples; i++) {
 double v = run_chain(fn, x, n);
 if (v < best) best = v;
 }
 return best;
}

int size_chain(chain_fn fn, uint32_t x, int floor)
{
 double t = run_chain(fn, x, SIZE_PROBE_ITERATIONS);
 if (t <= 0.0) return floor;
 double need = (double)TICKS_TARGET / t;
 int n = (int)(need / ITERATION_ROUNDING + 1.0) * ITERATION_ROUNDING;
 if (n < floor) n = floor;
 if (n > ITERATION_CEILING) n = ITERATION_CEILING;
 return n;
}

void calibrate(void)
{
 double best = 1e30;
 for (int i = 0; i < 5; i++) {
 double v = run_chain(ch_add, 0x10000u, ITERS_BASE);
 if (v < best) best = v;
 if (i == 0) core_emit("# time_base_first_sample=%.4f\n", v);
 }
 if (best <= 0.0) {
 core_emit("# FATAL the counter does not advance; no cell below is a measurement\n");
 exit(2);
 }
 if (RB_HAVE_PMU() || rb_clock_is_cycles) {
 clock_units_per_cycle = 1.0;
 core_emit("# control_chain=%.4f cycles per iteration of the add chain\n", best);
 core_emit("# unit=1.0000 (cycles: %s)\n", RB_HAVE_PMU() ? "the counter counts them" : "the clock counts them");
 } else {
 clock_units_per_cycle = best > 0 ? best : 1.0;
 core_emit("# control_chain=%.4f clock units per iteration\n", best);
 core_emit("# unit=%.4f clock units per cycle - this host's clock is not a cycle counter, so a cycle below is\n",
 clock_units_per_cycle);
 core_emit("# a control-chain iteration; multiply by this value to read it in clock units\n");
 }
}

void cell(const char *block_name, const char *label, int param, uint32_t q, uint32_t d)
{
 g_d = d;
 control_line.c = (d - 1u) * q;
 uint32_t x = d * q;
 if (d == 0 || (uint64_t)d * q > 0xffffffffull || (uint32_t)(x / g_d) != q) {
 core_emit("%s,%s,%d,overflow,,x/d != q, cell excluded\n", block_name, label, param);
 return;
 }
 double marg = cost_of_one_more_division(x, NULL);
 double div_t = run_best(chain_variable_divisor, x, ITERS_BASE, SAMPLES);
 double add_t = run_best(ch_add, x, ITERS_BASE, SAMPLES);
 if (marg < 0) {
 core_emit("%s,%s,%d,undecided,,the two margins disagree by more than 0.10\n", block_name, label, param);
 return;
 }
 core_emit("%s,%s,%d,%.4f,%.4f,settled=%u quotient=%u\n", block_name, label, param,
 marg / clock_units_per_cycle, (div_t - add_t) / clock_units_per_cycle,
 (unsigned)x, (unsigned)(x / g_d));
}

void cell_form(const char *label, chain_fn fn, uint32_t x)
{
 double best = 1e30;
 for (int i = 0; i < 3; i++) {
 double v = run_best(fn, x, ITERS_FORM, SAMPLES);
 if (v < best) best = v;
 }
 double add_t = run_best(ch_add, x, ITERS_FORM, SAMPLES);
 core_emit("form_latency,%s,%d,%.4f,%.4f,raw minus add chain\n", label, ITERS_FORM,
 (best - add_t) / clock_units_per_cycle, add_t / clock_units_per_cycle);
}

double cost_of_one_more_division(uint32_t x, int *width_out)
{
 double c1 = run_best(chain_one_division, x, ITERS_BASE_PRE, SAMPLES_PRE);
 double c2 = run_best(chain_two_divisions, x, ITERS_BASE_PRE, SAMPLES_PRE);
 double c3 = run_best(chain_three_divisions, x, ITERS_BASE_PRE, SAMPLES_PRE);
 if (width_out) *width_out = 0;
 if (fabs((c2 - c1) - (c3 - c2)) > MARGIN_AGREEMENT_CYCLES) return -1.0;
 return ((c2 - c1) + (c3 - c2)) / 2.0;
}

static int pmu_window64(chain64_fn fn, uint64_t x, int n, double *per_iter)
{
 if (!RB_HAVE_PMU()) return 0;
 rb_pmu_begin();
 fn(x, n);
 double got = rb_pmu_per(n);
 if (got <= 0) return 0;
 *per_iter = got;
 return 1;
}

double run_best64(chain64_fn fn, uint64_t x, int n)
{
 double best = 1e30;
 for (int s = 0; s < SAMPLES; s++) {
 double got = 0.0;
 if (pmu_window64(fn, x, n, &got)) { if (got < best) best = got; continue; }
 uint64_t t0 = rb_ticks();
 fn(x, n);
 uint64_t t1 = rb_ticks();
 double v = (double)(t1 - t0) * rb_cycles_per_tick / (double)n;
 if (v < best) best = v;
 }
 return best;
}

static double slope_over_unroll_factors(double *c)
{
 const double unroll[3] = {4.0, 8.0, 16.0};
 double sx = 0, sy = 0, sxx = 0, sxy = 0;
 for (int i = 0; i < 3; i++) { sx += unroll[i]; sy += c[i]; sxx += unroll[i]*unroll[i]; sxy += unroll[i]*c[i]; }
 double den = 3 * sxx - sx * sx;
 return den == 0 ? 0 : (3 * sxy - sx * sy) / den;
}

double fit_u32(chain_fn f4, chain_fn f8, chain_fn f16, uint32_t x, double *trace)
{
 chain_fn fns[3] = {f4, f8, f16};
 double c[3];
 for (int i = 0; i < 3; i++) {
 int iters = size_chain(fns[i], x, 20000);
 c[i] = run_best(fns[i], x, iters, SAMPLES);
 if (trace) trace[i] = c[i];
 }
 return slope_over_unroll_factors(c);
}

double fit_u64(chain64_fn f4, chain64_fn f8, chain64_fn f16, uint64_t x)
{
 chain64_fn fns[3] = {f4, f8, f16};
 double c[3];
 for (int i = 0; i < 3; i++) c[i] = run_best64(fns[i], x, 200000);
 return slope_over_unroll_factors(c);
}

void rb_set_magic(uint32_t c32, uint32_t shift2, uint64_t c64)
{
 magic_state.c32 = c32;
 magic_state.shift2 = shift2;
 magic_state.c64 = c64;
}
