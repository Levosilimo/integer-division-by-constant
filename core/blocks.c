#include <math.h>
#include <unistd.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "params.h"
#include "refbench.h"

#include "emit.h"
#include "measure.h"
#include "clock.h"
#include "select.h"
#include "measure.h"

#define BARRIER(x) RB_BARRIER(x)

#define BASE_ADDEND       6u
#define FIRST_ADDEND      102u
#define ALT_ITERATIONS    20000
#define DIVIDEND_SHIFT    20
#define DIVISOR_UNDER_TEST 7u

static uint32_t form_divide_by_7(uint32_t x) { return x / 7u; }
static uint32_t form_divide_by_8(uint32_t x) { return x / 8u; }

static uint32_t multiply_high_half(uint32_t a, uint32_t b)
{
 return (uint32_t)(((uint64_t)a * (uint64_t)b) >> 32);
}

static uint32_t high_half_of_wide_product(uint32_t a)
{
#if RB_HAVE_INT128
 return (uint32_t)(((unsigned __int128)a * magic_state.pml64) >> 64);
#else
 uint32_t mhi = (uint32_t)(magic_state.pml64 >> 32);
 return (uint32_t)(((uint64_t)a * mhi) >> 32);
#endif
}

static uint32_t form_mulshift_memory(uint32_t x)
{
 uint32_t y = multiply_high_half(x, magic_state.c32);
 uint32_t t = ((x - y) >> 1) + y;
 return t >> magic_state.shift2;
}

static uint32_t form_mulshift_preshrunk(uint32_t x)
{
 return (uint32_t)(((uint64_t)(x >> magic_state.pre) * magic_state.pml) >> magic_state.psh);
}

static uint32_t form_fig42_muluh(uint32_t x)
{
 uint32_t a = x >> magic_state.pre;
 uint32_t tl = high_half_of_wide_product(a);
 return tl >> (magic_state.psh - 32);
}

static uint32_t form_magic64_div7(uint32_t x)
{
#if RB_HAVE_INT128
 unsigned __int128 p = (unsigned __int128)x * magic_state.c64;
 return (uint32_t)(p >> 64);
#else
 uint32_t mlo = (uint32_t)magic_state.c64, mhi = (uint32_t)(magic_state.c64 >> 32);
 uint64_t a = (uint64_t)x * mlo;
 uint64_t b = (uint64_t)x * mhi;
 uint64_t lo = a + ((b & 0xffffffffu) << 32);
 uint64_t carry = (lo < a) ? 1u : 0u;
 return (uint32_t)((b >> 32) + carry);
#endif
}

static int divisor_is_seven(void) { return divisor_under_test() == DIVISOR_UNDER_TEST; }

static uint32_t form_mulshift_inline(uint32_t x)
{
 uint32_t hi = (uint32_t)(((uint64_t)x * 0x24924925ull) >> 32);
 return (((x - hi) >> 1) + hi) >> 2;
}

static uint32_t form_li1985_div7_approx(uint32_t x)
{
 uint32_t v = x + 1u;
 uint32_t u = (v << 2) + (v >> 1);
 u = (u >> 6) + u;
 u = (u >> 12) + u;
 u = (u >> 24) + u;
 return u >> 5;
}

#define CHAIN(name, fn)                                                              \
 static void __attribute__((noinline)) name(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { BARRIER(x); x = fn(x) + g_c; BARRIER(x); } \
 g_sink = x; \
 }
CHAIN(chain_divider, f_divider)
CHAIN(chain_divide_by_7, form_divide_by_7)
CHAIN(chain_divide_by_8, form_divide_by_8)
CHAIN(chain_mulshift_memory, form_mulshift_memory)
CHAIN(chain_magic64_div7, form_magic64_div7)
CHAIN(chain_mulshift_preshrunk, form_mulshift_preshrunk)
CHAIN(chain_fig42_muluh, form_fig42_muluh)
CHAIN(chain_mulshift_inline, form_mulshift_inline)
CHAIN(chain_li1985_approx, form_li1985_div7_approx)

static volatile uint32_t g_addend_constant = FIRST_ADDEND;

static uint32_t dividend_then_divide(uint32_t x) { return x / g_d + g_c; }
static uint32_t add_only(uint32_t x) { return x + g_c; }
static uint32_t divide_then_recombine(uint32_t x)
{
 uint32_t q = x / g_d;
 BARRIER(q);
 return q * g_d + g_addend_constant;
}
static uint32_t multiply_by_one_then_add(uint32_t x) { return x * 1u + g_addend_constant; }
static uint32_t multiply_by_divisor_then_add(uint32_t x) { return x * g_d + g_addend_constant; }
static uint32_t add_only_after_zero_multiply(uint32_t x) { return x + g_addend_constant; }

#define GCHAIN(name, fn)                                                    \
 static void name(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { BARRIER(x); x = fn(x); BARRIER(x); } \
 g_sink = x; \
 }
GCHAIN(chain_divide_then_add, dividend_then_divide)
GCHAIN(chain_add_gated, add_only)
GCHAIN(chain_divide_recombine, divide_then_recombine)
GCHAIN(chain_multiply_by_one_add, multiply_by_one_then_add)
GCHAIN(chain_multiply_by_divisor_add, multiply_by_divisor_then_add)
GCHAIN(chain_add_zero_multiply, add_only_after_zero_multiply)

static void block_control_per_instruction(void)
{
 const uint32_t q = 1u << DIVIDEND_SHIFT;
 g_d = divisor_under_test();
 g_c = BASE_ADDEND * q;
 g_addend_constant = FIRST_ADDEND;
 uint32_t x = divisor_under_test() * q;
 struct { const char *name; void (*fn)(uint32_t, int); } rows[] = {
 {"div+add", chain_divide_then_add}, {"add", chain_add_gated},
 {"div+mul+add", chain_divide_recombine}, {"mul_by_1+add", chain_multiply_by_one_add},
 {"mul_by_d+add", chain_multiply_by_divisor_add}, {"add_only_same_shape", chain_add_zero_multiply},
 };
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 double best = 1e30;
 for (int k = 0; k < 5; k++) {
 double v = run_chain(rows[i].fn, x, 200000);
 if (v < best) best = v;
 }
 core_emit("control_estimator,%s,%d,%.4f,,\n", rows[i].name, 200000, best / clock_units_per_cycle);
 }
}

static uint32_t step_two_adds_after_divide(uint32_t x, uint32_t c2) { return x / g_d + c2; }
static uint32_t step_two_adds(uint32_t x, uint32_t c2) { return x + c2; }

#define HCHAIN2(name, fn)                                                        \
 static void name(uint32_t x, int n) \
 { \
 uint32_t c2 = g_c + g_c; \
 for (int i = 0; i < n; i++) { BARRIER(x); x = fn(x, c2); BARRIER(x); } \
 g_sink = x; \
 }
HCHAIN2(chain_divide_then_two_adds, step_two_adds_after_divide)
HCHAIN2(chain_two_adds, step_two_adds)

static void block_hidden_add(void)
{
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 struct { const char *n; void (*fn)(uint32_t, int); } rows[] = {
 {"div_plus_2add", chain_divide_then_two_adds},
 {"add_2add", chain_two_adds},
 };
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 double best = 1e30;
 for (int k = 0; k < 5; k++) {
 double v = run_chain(rows[i].fn, x, 200000);
 if (v < best) best = v;
 }
 core_emit("hidden_add,%s,200000,%.4f,,\n", rows[i].n, best / clock_units_per_cycle);
 }
}

#define REP1(X) X
#define REP2(X) X; X
#define REP4(X) REP2(X); REP2(X)
#define REP8(X) REP4(X); REP4(X)
#define REP16(X) REP8(X); REP8(X)

static inline uint32_t step_quotient_32(uint32_t x) { return x / g_d + g_c; }

#if RB_HAVE_MSUB
static inline uint32_t step_remainder_via_msub_32(uint32_t x)
{
 uint32_t d = g_d, d1 = g_d - 1u, q, r;
 __asm__ __volatile__("udiv %w0, %w3, %w2\n\tmsub %w1, %w0, %w4, %w3"
 : "=&r"(q), "=&r"(r) : "r"(d), "r"(x), "r"(d1));
 (void)q;
 return r + g_c;
}
static inline uint64_t step_remainder_via_msub_64(uint64_t x)
{
 uint64_t d = g_d64, d1 = g_d64 - 1u, q, r;
 __asm__ __volatile__("udiv %0, %3, %2\n\tmsub %1, %0, %4, %3"
 : "=&r"(q), "=&r"(r) : "r"(d), "r"(x), "r"(d1));
 (void)q;
 return r + g_add64;
}
#else
static inline uint32_t step_remainder_via_msub_32(uint32_t x)
{
 uint32_t q = x / g_d;
 return (x - q * (g_d - 1u)) + g_c;
}
static inline uint64_t step_remainder_via_msub_64(uint64_t x)
{
 uint64_t q = x / g_d64;
 return (x - q * (g_d64 - 1u)) + g_add64;
}
#endif
static inline uint32_t step_remainder_32(uint32_t x) { return x % g_d + g_c; }

static inline uint32_t step_add_32(uint32_t x) { return x + g_c; }
static inline uint64_t step_quotient_64(uint64_t x) { return x / g_d64 + g_add64; }
static inline uint64_t step_remainder_64(uint64_t x) { return x % g_d64 + g_add64; }
static inline uint64_t step_add_64(uint64_t x) { return x + g_add64; }

#define IDEF32(NAME, STEP, REP)                                                        \
 static void NAME(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { REP(x = (STEP)(x);) } \
 g_sink = x; \
 }
#define IDEF64(NAME, STEP, REP)                                                        \
 static void NAME(uint64_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { REP(x = (STEP)(x);) } \
 g_sink64 = x; \
 }
#define IDEF32F(NAME, STEP, REP)                                                       \
 static void NAME(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { REP(BARRIER(x); x = (STEP)(x); BARRIER(x);) } \
 g_sink = x; \
 }
#define IDEF64F(NAME, STEP, REP)                                                       \
 static void NAME(uint64_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { REP(BARRIER(x); x = (STEP)(x); BARRIER(x);) } \
 g_sink64 = x; \
 }

IDEF32(chain_quotient32_x1, step_quotient_32, REP1) IDEF32(chain_carry32_x4, step_remainder_via_msub_32, REP4) IDEF32(chain_carry32_x8, step_remainder_via_msub_32, REP8)
IDEF32(chain_carry32_x16, step_remainder_via_msub_32, REP16)
IDEF32(chain_remainder32_x1, step_remainder_32, REP1) IDEF32(chain_add32_x1, step_add_32, REP1)
IDEF32(chain_quotient32_x4, step_quotient_32, REP4) IDEF32(chain_quotient32_x8, step_quotient_32, REP8)
IDEF32(chain_quotient32_x16, step_quotient_32, REP16)
IDEF32(chain_remainder32_x4, step_remainder_32, REP4) IDEF32(chain_remainder32_x8, step_remainder_32, REP8)
IDEF32(chain_remainder32_x16, step_remainder_32, REP16)
IDEF32F(chain_add32_x4, step_add_32, REP4) IDEF32F(chain_add32_x8, step_add_32, REP8)
IDEF32F(chain_add32_x16, step_add_32, REP16)
IDEF64(chain_carry64_x4, step_remainder_via_msub_64, REP4) IDEF64(chain_carry64_x8, step_remainder_via_msub_64, REP8)
IDEF64(chain_carry64_x16, step_remainder_via_msub_64, REP16)
IDEF64(chain_quotient64_x4, step_quotient_64, REP4) IDEF64(chain_quotient64_x8, step_quotient_64, REP8)
IDEF64(chain_quotient64_x16, step_quotient_64, REP16)
IDEF64(chain_remainder64_x4, step_remainder_64, REP4) IDEF64(chain_remainder64_x8, step_remainder_64, REP8)
IDEF64(chain_remainder64_x16, step_remainder_64, REP16)
IDEF64F(chain_add64_x4, step_add_64, REP4) IDEF64F(chain_add64_x8, step_add_64, REP8)
IDEF64F(chain_add64_x16, step_add_64, REP16)

static void emit_two_outputs_collapsed(const char *name)
{
 core_emit("two_outputs,d32,quotient,%s,undecided,,the three unrollings landed on one iteration "
 "count and the fit collapsed, so this cell measures nothing\n", name);
 core_emit("two_outputs,d32,remainder,%s,undecided,,the fit collapsed (see the quotient row)\n", name);
 core_emit("two_outputs,d32,add,%s,undecided,,the fit collapsed (see the quotient row)\n", name);
 core_emit("two_outputs,d32,quotient-control,%s,undecided,,the fit collapsed (see the quotient row)\n", name);
}

static void emit_two_outputs_cells(const char *name, uint32_t quotient, uint32_t dividend,
 double add, double quotient_chain, double remainder_chain,
 double carry_chain)
{
 core_emit("two_outputs,d32,quotient,%s,%.4f,%.4f,settled=%u quotient=%u\n", name,
 (quotient_chain - add) / clock_units_per_cycle, add / clock_units_per_cycle,
 (unsigned)dividend, (unsigned)quotient);
 core_emit("two_outputs,d32,remainder,%s,%.4f,%.4f,settled=%u quotient=%u\n", name,
 (remainder_chain - add) / clock_units_per_cycle, add / clock_units_per_cycle,
 (unsigned)dividend, (unsigned)quotient);
 core_emit("two_outputs,d32,add,%s,%.4f,%.4f,control\n", name,
 add / clock_units_per_cycle, add / clock_units_per_cycle);
 core_emit("two_outputs,d32,quotient-control,%s,%.4f,%.4f,division then the remainder's second instruction on the quotient"
 "\n", name, (carry_chain - add) / clock_units_per_cycle, add / clock_units_per_cycle);
}

static void emit_two_outputs_alt(const char *name, uint32_t dividend, double add, double quotient_chain)
{
 struct rb_alt alt;
 rb_alt_measure(chain_quotient32_x16, dividend, ALT_ITERATIONS, &alt);
 if (!alt.have || alt.cycles == 0)
 {
 core_emit("# alt=%s unavailable at quotient=%s: this host has no second instrument "
 "or its counters refused to arm\n", alt.name, name);
 return;
 }
 double divisions = (double)ALT_ITERATIONS * 16.0;
 double busy = (double)alt.events / divisions;
 double wall = (double)alt.cycles / divisions;
 double latency = (quotient_chain - add) / clock_units_per_cycle;
 core_emit("# alt=%s busy_per_div=%.4f latency_per_div=%.4f overlap=%.2f wall_per_div=%.4f "
 "(single sample, not a measurement) at quotient=%s\n",
 alt.name, busy, latency, (busy > 0 ? latency / busy : 0.0), wall, name);
}

static void emit_two_outputs_d32(const char *name, uint32_t quotient, uint32_t dividend, uint32_t addend)
{
 g_c = addend;
 double add = fit_u32(chain_add32_x4, chain_add32_x8, chain_add32_x16, dividend, NULL);
 double quotient_chain = fit_u32(chain_quotient32_x4, chain_quotient32_x8, chain_quotient32_x16, dividend, NULL);
 double remainder_chain = fit_u32(chain_remainder32_x4, chain_remainder32_x8, chain_remainder32_x16, dividend, NULL);
 double carry_chain = fit_u32(chain_carry32_x4, chain_carry32_x8, chain_carry32_x16, dividend, NULL);
 if (add == 0.0 && quotient_chain == 0.0) { emit_two_outputs_collapsed(name); return; }
 emit_two_outputs_cells(name, quotient, dividend, add, quotient_chain, remainder_chain, carry_chain);
 emit_two_outputs_alt(name, dividend, add, quotient_chain);
}

static void emit_two_outputs_d64(const char *name, uint32_t q, uint64_t x64)
{
#if RB_HAVE_64BIT_DIV
 double a64 = fit_u64(chain_add64_x4, chain_add64_x8, chain_add64_x16, x64);
 double q64 = fit_u64(chain_quotient64_x4, chain_quotient64_x8, chain_quotient64_x16, x64);
 double r64 = fit_u64(chain_remainder64_x4, chain_remainder64_x8, chain_remainder64_x16, x64);
 double m64 = fit_u64(chain_carry64_x4, chain_carry64_x8, chain_carry64_x16, x64);
 core_emit("two_outputs,d64,quotient,%s,%.4f,%.4f,settled=%llu quotient=%u\n", name,
 (q64 - a64) / clock_units_per_cycle, a64 / clock_units_per_cycle, (unsigned long long)x64, (unsigned)q);
 core_emit("two_outputs,d64,remainder,%s,%.4f,%.4f,settled=%llu quotient=%u\n", name,
 (r64 - a64) / clock_units_per_cycle, a64 / clock_units_per_cycle, (unsigned long long)x64, (unsigned)q);
 core_emit("two_outputs,d64,add,%s,%.4f,%.4f,control\n", name, a64 / clock_units_per_cycle, a64 / clock_units_per_cycle);
 core_emit("two_outputs,d64,quotient-control,%s,%.4f,%.4f,division then the remainder's second instruction on the quotient"
 "\n", name, (m64 - a64) / clock_units_per_cycle, a64 / clock_units_per_cycle);
#else
 core_emit("# two_outputs,d64 skipped: this target has no 64-bit divide instruction (RB_HAVE_64BIT_DIV=0), so a 64-bit\n");
 core_emit("# cell would time the compiler's __udivdi3 library call and not a divider - refused, not zeroed\n");
#endif
}

static void block_two_outputs(void)
{
 static const struct { const char *name; uint32_t q; } qs[] = {
 {"large", 1u << 20},
 {"small", 1u},
 };
 const uint32_t d = divisor_under_test();
 g_d = d;
 g_d64 = d;
 for (unsigned i = 0; i < sizeof qs / sizeof qs[0]; i++) {
 uint32_t x = d * qs[i].q;
 uint32_t addend = (qs[i].q == 1u) ? d - 1u : (d - 1u) * qs[i].q;
 if ((uint32_t)(x / g_d) != qs[i].q || (uint32_t)(x / g_d + addend) != x) {
 core_emit("two_outputs,d32,quotient,%s,overflow,,the recurrence does not hold this point\n", qs[i].name);
 continue;
 }
 emit_two_outputs_d32(qs[i].name, qs[i].q, x, addend);
 g_add64 = addend;
 emit_two_outputs_d64(qs[i].name, qs[i].q, (uint64_t)d * qs[i].q);
 }
}

static uint32_t g_addend_shared;
#define DIVIDE_ONE_STEP(v) do { v = v / g_d + g_addend_shared; } while (0)

static void chains_division_1(uint32_t x, int n) { uint32_t a = x; for (int i = 0; i < n; i++) { DIVIDE_ONE_STEP(a); } g_sink = a; }
static void chains_division_2(uint32_t x, int n) { uint32_t a = x, b = x; for (int i = 0; i < n; i++) { DIVIDE_ONE_STEP(a); DIVIDE_ONE_STEP(b); } g_sink = a ^ b; }
static void chains_division_3(uint32_t x, int n) { uint32_t a = x, b = x, c = x; for (int i = 0; i < n; i++) { DIVIDE_ONE_STEP(a); DIVIDE_ONE_STEP(b); DIVIDE_ONE_STEP(c); } g_sink = a ^ b ^ c; }
static void chains_division_4(uint32_t x, int n) { uint32_t a = x, b = x, c = x, d = x; for (int i = 0; i < n; i++) { DIVIDE_ONE_STEP(a); DIVIDE_ONE_STEP(b); DIVIDE_ONE_STEP(c); DIVIDE_ONE_STEP(d); } g_sink = a ^ b ^ c ^ d; }
static void chains_division_6(uint32_t x, int n) { uint32_t a = x, b = x, c = x, d = x, e = x, f = x; for (int i = 0; i < n; i++) { DIVIDE_ONE_STEP(a); DIVIDE_ONE_STEP(b); DIVIDE_ONE_STEP(c); DIVIDE_ONE_STEP(d); DIVIDE_ONE_STEP(e); DIVIDE_ONE_STEP(f); } g_sink = a ^ b ^ c ^ d ^ e ^ f; }
static void chains_division_8(uint32_t x, int n) { uint32_t a = x, b = x, c = x, d = x, e = x, f = x, g = x, h = x; for (int i = 0; i < n; i++) { DIVIDE_ONE_STEP(a); DIVIDE_ONE_STEP(b); DIVIDE_ONE_STEP(c); DIVIDE_ONE_STEP(d); DIVIDE_ONE_STEP(e); DIVIDE_ONE_STEP(f); DIVIDE_ONE_STEP(g); DIVIDE_ONE_STEP(h); } g_sink = a ^ b ^ c ^ d ^ e ^ f ^ g ^ h; }

static uint32_t g_addend_dynamic;
#define ADD_ONE_STEP(v) do { BARRIER(v); v = v + g_addend_dynamic; BARRIER(v); } while (0)
static void chains_add_1(uint32_t x, int n) { uint32_t a = x; for (int i = 0; i < n; i++) { ADD_ONE_STEP(a); } g_sink = a; }
static void chains_add_2(uint32_t x, int n) { uint32_t a = x, b = x; for (int i = 0; i < n; i++) { ADD_ONE_STEP(a); ADD_ONE_STEP(b); } g_sink = a ^ b; }
static void chains_add_3(uint32_t x, int n) { uint32_t a = x, b = x, c = x; for (int i = 0; i < n; i++) { ADD_ONE_STEP(a); ADD_ONE_STEP(b); ADD_ONE_STEP(c); } g_sink = a ^ b ^ c; }
static void chains_add_4(uint32_t x, int n) { uint32_t a = x, b = x, c = x, d = x; for (int i = 0; i < n; i++) { ADD_ONE_STEP(a); ADD_ONE_STEP(b); ADD_ONE_STEP(c); ADD_ONE_STEP(d); } g_sink = a ^ b ^ c ^ d; }
static void chains_add_6(uint32_t x, int n) { uint32_t a = x, b = x, c = x, d = x, e = x, f = x; for (int i = 0; i < n; i++) { ADD_ONE_STEP(a); ADD_ONE_STEP(b); ADD_ONE_STEP(c); ADD_ONE_STEP(d); ADD_ONE_STEP(e); ADD_ONE_STEP(f); } g_sink = a ^ b ^ c ^ d ^ e ^ f; }
static void chains_add_8(uint32_t x, int n) { uint32_t a = x, b = x, c = x, d = x, e = x, f = x, g = x, h = x; for (int i = 0; i < n; i++) { ADD_ONE_STEP(a); ADD_ONE_STEP(b); ADD_ONE_STEP(c); ADD_ONE_STEP(d); ADD_ONE_STEP(e); ADD_ONE_STEP(f); ADD_ONE_STEP(g); ADD_ONE_STEP(h); } g_sink = a ^ b ^ c ^ d ^ e ^ f ^ g ^ h; }

#define FIXED_ADDEND (6u << 20)

#define VOLATILE_ADDEND (g_c)
static inline uint32_t divide_then_add(uint32_t x, uint32_t c) { return x / g_d + c; }

static void two_independent_divisions(uint32_t x, int n, uint32_t c0, int fence, int distinct, int volatile_c)
{
 uint32_t a0 = x, a1 = distinct ? (11u << 20) : x;
 for (int i = 0; i < n; i++) {
 uint32_t c = volatile_c ? VOLATILE_ADDEND : c0;
 if (fence) {
 BARRIER(a0); a0 = divide_then_add(a0, c); BARRIER(a0);
 BARRIER(a1); a1 = divide_then_add(a1, c); BARRIER(a1);
 } else {
 a0 = divide_then_add(a0, c);
 a1 = divide_then_add(a1, c);
 }
 }
 g_sink = a0 ^ a1;
}

static void two_div_fenced_volatile_distinct(uint32_t x, int n) { two_independent_divisions(x, n, FIXED_ADDEND, 1, 1, 1); }
static void two_div_fenced_volatile_same(uint32_t x, int n) { two_independent_divisions(x, n, FIXED_ADDEND, 1, 0, 1); }
static void two_div_fenced_constant_same(uint32_t x, int n) { two_independent_divisions(x, n, FIXED_ADDEND, 1, 0, 0); }
static void two_div_unfenced_volatile_same(uint32_t x, int n) { two_independent_divisions(x, n, FIXED_ADDEND, 0, 0, 1); }
static void two_div_unfenced_constant_same(uint32_t x, int n) { two_independent_divisions(x, n, FIXED_ADDEND, 0, 0, 0); }
static void two_div_unfenced_constant_distinct(uint32_t x, int n) { two_independent_divisions(x, n, FIXED_ADDEND, 0, 1, 0); }

static void block_kernel_variants(void)
{
 static const struct { const char *name; void (*fn)(uint32_t, int); } rows[] = {
 {"fence+volatile+distinct", two_div_fenced_volatile_distinct},
 {"fence+volatile+same", two_div_fenced_volatile_same},
 {"fence+constant+same", two_div_fenced_constant_same},
 {"nofence+volatile+same", two_div_unfenced_volatile_same},
 {"nofence+constant+same", two_div_unfenced_constant_same},
 {"nofence+constant+distinct", two_div_unfenced_constant_distinct},
 };
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 int iters = size_chain(rows[i].fn, x, 20000);
 double best = 1e30;
 for (int s = 0; s < SAMPLES; s++) {
 double v = run_chain(rows[i].fn, x, iters);
 if (v < best) best = v;
 }
 core_emit("kernel_variants,%s,2,%.4f,0.0000,per division at n=2, iters=%d\n", rows[i].name, best / 2.0 / clock_units_per_cycle, iters);
 }
}

static void block_in_flight(void)
{
 static const struct { int n; void (*fn)(uint32_t, int); void (*add)(uint32_t, int); } rows[] = {
 {1, chains_division_1, chains_add_1}, {2, chains_division_2, chains_add_2}, {3, chains_division_3, chains_add_3},
 {4, chains_division_4, chains_add_4}, {6, chains_division_6, chains_add_6}, {8, chains_division_8, chains_add_8},
 };
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 g_addend_shared = g_c;
 g_addend_dynamic = g_c;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 double best = 1e30;
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 int n = rows[i].n;
 int iters = size_chain(rows[i].fn, x, 20000);
 double t = run_best(rows[i].fn, x, iters, SAMPLES) / (double)n;
 double ta = run_best(rows[i].add, x, iters, SAMPLES) / (double)n;
 if (n > 1 && t < best) best = t;
 core_emit("in_flight,%d,%d,%.4f,%.4f,iters=%d\n", n, n, t / clock_units_per_cycle, ta / clock_units_per_cycle, iters);
 }
 core_emit("# in_flight plateau=%.4f\n", best / clock_units_per_cycle);
}

static inline uint32_t step_quotient_grid_32(uint32_t x) { return x / g_d + g_c; }
static inline uint32_t step_remainder_grid_32(uint32_t x) { return x % g_d + g_c; }
static inline uint32_t step_remainder_grid_via_msub_32(uint32_t x)
{
#if RB_HAVE_MSUB
 uint32_t d = g_d, d1 = g_d - 1u, q, r;
 __asm__ __volatile__("udiv %w0, %w3, %w2\n\tmsub %w1, %w0, %w4, %w3"
 : "=&r"(q), "=&r"(r) : "r"(d), "r"(x), "r"(d1));
 (void)q;
 return r + g_c;
#else
 uint32_t q = x / g_d;
 return (x - q * (g_d - 1u)) + g_c;
#endif
}
static inline uint32_t step_add_grid_32(uint32_t x) { return x + g_c; }
static inline uint64_t step_quotient_grid_64(uint64_t x) { return x / g_d64 + g_add64; }
static inline uint64_t step_remainder_grid_64(uint64_t x) { return x % g_d64 + g_add64; }
static inline uint64_t step_remainder_grid_via_msub_64(uint64_t x)
{
#if RB_HAVE_MSUB
 uint64_t d = g_d64, d1 = g_d64 - 1u, q, r;
 __asm__ __volatile__("udiv %0, %3, %2\n\tmsub %1, %0, %4, %3"
 : "=&r"(q), "=&r"(r) : "r"(d), "r"(x), "r"(d1));
 (void)q;
 return r + g_add64;
#else
 uint64_t q = x / g_d64;
 return (x - q * (g_d64 - 1u)) + g_add64;
#endif
}
static inline uint64_t step_add_grid_64(uint64_t x) { return x + g_add64; }

IDEF32(chain_grid_quotient32_x4, step_quotient_grid_32, REP4) IDEF32(chain_grid_quotient32_x8, step_quotient_grid_32, REP8) IDEF32(chain_grid_quotient32_x16, step_quotient_grid_32, REP16)
IDEF32(chain_grid_remainder32_x4, step_remainder_grid_32, REP4) IDEF32(chain_grid_remainder32_x8, step_remainder_grid_32, REP8) IDEF32(chain_grid_remainder32_x16, step_remainder_grid_32, REP16)
IDEF32(chain_grid_carry32_x4, step_remainder_grid_via_msub_32, REP4) IDEF32(chain_grid_carry32_x8, step_remainder_grid_via_msub_32, REP8) IDEF32(chain_grid_carry32_x16, step_remainder_grid_via_msub_32, REP16)
IDEF32F(chain_grid_add32_x4, step_add_grid_32, REP4) IDEF32F(chain_grid_add32_x8, step_add_grid_32, REP8) IDEF32F(chain_grid_add32_x16, step_add_grid_32, REP16)
IDEF64(chain_grid_quotient64_x4, step_quotient_grid_64, REP4) IDEF64(chain_grid_quotient64_x8, step_quotient_grid_64, REP8) IDEF64(chain_grid_quotient64_x16, step_quotient_grid_64, REP16)
IDEF64(chain_grid_remainder64_x4, step_remainder_grid_64, REP4) IDEF64(chain_grid_remainder64_x8, step_remainder_grid_64, REP8) IDEF64(chain_grid_remainder64_x16, step_remainder_grid_64, REP16)
IDEF64(chain_grid_carry64_x4, step_remainder_grid_via_msub_64, REP4) IDEF64(chain_grid_carry64_x8, step_remainder_grid_via_msub_64, REP8) IDEF64(chain_grid_carry64_x16, step_remainder_grid_via_msub_64, REP16)
IDEF64F(chain_grid_add64_x4, step_add_grid_64, REP4) IDEF64F(chain_grid_add64_x8, step_add_grid_64, REP8) IDEF64F(chain_grid_add64_x16, step_add_grid_64, REP16)

static int grid_row_64(uint64_t d, const char *qname, uint64_t q, uint64_t x, uint64_t c)
{
 if (x == 0 || x / d != q) {
 core_emit("divisor_quotient_grid,%llu,%s,64,overflow,,,,,x/d != q\n",
 (unsigned long long)d, qname);
 return 1;
 }
 if (!RB_HAVE_64BIT_DIV) {
 core_emit("divisor_quotient_grid,%llu,%s,64,skipped,,,,,this target has no 64-bit divide instruction\n",
 (unsigned long long)d, qname);
 return 1;
 }
 g_d64 = d;
 g_add64 = c;
 double a = fit_u64(chain_grid_add64_x4, chain_grid_add64_x8, chain_grid_add64_x16, x);
 double qc = fit_u64(chain_grid_quotient64_x4, chain_grid_quotient64_x8, chain_grid_quotient64_x16, x);
 double r = fit_u64(chain_grid_remainder64_x4, chain_grid_remainder64_x8, chain_grid_remainder64_x16, x);
 double m = fit_u64(chain_grid_carry64_x4, chain_grid_carry64_x8, chain_grid_carry64_x16, x);
 core_emit("divisor_quotient_grid,%llu,%s,64,%.4f,%.4f,%.4f,%.4f,%.4f,control=%.4f\n",
 (unsigned long long)d, qname,
 (qc - a) / clock_units_per_cycle, (r - a) / clock_units_per_cycle,
 (m - a) / clock_units_per_cycle, (r - qc) / clock_units_per_cycle,
 a / clock_units_per_cycle, a / clock_units_per_cycle);
 return 1;
}

static void grid_row_32(uint64_t d, const char *qname, uint64_t q, uint64_t x, uint64_t c)
{
 g_d = (uint32_t)d;
 g_c = (uint32_t)c;
 if ((uint32_t)(x / g_d) != q || (uint32_t)(x / g_d + g_c) != (uint32_t)x) {
 core_emit("divisor_quotient_grid,%llu,%s,32,overflow,,,,,the recurrence does not hold this point\n",
 (unsigned long long)d, qname);
 return;
 }
 double a = fit_u32(chain_grid_add32_x4, chain_grid_add32_x8, chain_grid_add32_x16, (uint32_t)x, NULL);
 double qc = fit_u32(chain_grid_quotient32_x4, chain_grid_quotient32_x8, chain_grid_quotient32_x16, (uint32_t)x, NULL);
 double r = fit_u32(chain_grid_remainder32_x4, chain_grid_remainder32_x8, chain_grid_remainder32_x16, (uint32_t)x, NULL);
 double m = fit_u32(chain_grid_carry32_x4, chain_grid_carry32_x8, chain_grid_carry32_x16, (uint32_t)x, NULL);
 core_emit("divisor_quotient_grid,%llu,%s,32,%.4f,%.4f,%.4f,%.4f,%.4f,control=%.4f\n",
 (unsigned long long)d, qname,
 (qc - a) / clock_units_per_cycle, (r - a) / clock_units_per_cycle,
 (m - a) / clock_units_per_cycle, (r - qc) / clock_units_per_cycle,
 a / clock_units_per_cycle, a / clock_units_per_cycle);
}

static void grid_point(uint64_t d, int bits, const char *qname)
{
 uint64_t q = (bits == 1) ? 1ull : (1ull << bits);
 uint64_t x = d * q;
 uint64_t c = (d - 1u) * q;
 if (d > 0xFFFFFFFFull || x > 0xFFFFFFFFull) { grid_row_64(d, qname, q, x, c); return; }
 grid_row_32(d, qname, q, x, c);
}

static void block_divisor_quotient_grid(void)
{
 static const uint64_t divisors[] = {3u, 7u, 4095u, 65537u, 0xFFFFFFF1u};
 static const struct { int bits; const char *name; } quotients[] = {
 {1, "1"}, {8, "2^8"}, {16, "2^16"}, {24, "2^24"}, {30, "2^30"},
 };
 for (unsigned di = 0; di < sizeof divisors / sizeof divisors[0]; di++)
 for (unsigned qi = 0; qi < sizeof quotients / sizeof quotients[0]; qi++)
 grid_point(divisors[di], quotients[qi].bits, quotients[qi].name);
}

static inline uint64_t step_quotient_operand(uint64_t x) { return x / g_d64 + g_add64; }
static inline uint64_t step_remainder_operand(uint64_t x) { return x % g_d64 + g_add64; }
static inline uint64_t step_add_operand(uint64_t x) { return x + g_add64; }

IDEF64(chain_operand_quotient_x4, step_quotient_operand, REP4) IDEF64(chain_operand_quotient_x8, step_quotient_operand, REP8) IDEF64(chain_operand_quotient_x16, step_quotient_operand, REP16)
IDEF64(chain_operand_remainder_x4, step_remainder_operand, REP4) IDEF64(chain_operand_remainder_x8, step_remainder_operand, REP8) IDEF64(chain_operand_remainder_x16, step_remainder_operand, REP16)
IDEF64F(chain_operand_add_x4, step_add_operand, REP4) IDEF64F(chain_operand_add_x8, step_add_operand, REP8) IDEF64F(chain_operand_add_x16, step_add_operand, REP16)

static void emit_operand_cell(const char *family, const char *label, uint64_t d, uint64_t q, uint64_t r)
{
 if (d == 0) {
 core_emit("edges_64bit,%s,%s,overflow,,,,,divisor is zero\n", family, label);
 return;
 }
 uint64_t x = q * d + r;

 if (x / d != q || x % d != r || x / d + (q * (d - 1u) + r) != x) {
 core_emit("edges_64bit,%s,%s,refused,,,,,the recurrence does not hold X = q*d + r (%llu/%llu)\n",
 family, label, (unsigned long long)x, (unsigned long long)d);
 return;
 }
 g_d64 = d;
 g_add64 = q * (d - 1u) + r;
 double a = fit_u64(chain_operand_add_x4, chain_operand_add_x8, chain_operand_add_x16, x);
 double qc = fit_u64(chain_operand_quotient_x4, chain_operand_quotient_x8, chain_operand_quotient_x16, x);
 double rc = fit_u64(chain_operand_remainder_x4, chain_operand_remainder_x8, chain_operand_remainder_x16, x);
 core_emit("edges_64bit,%s,%s,%.4f,%.4f,%.4f,%.4f,d=%.0f q=%.0f X=%llu\n", family, label,
 (qc - a) / clock_units_per_cycle, (rc - a) / clock_units_per_cycle, (rc - qc) / clock_units_per_cycle,
 a / clock_units_per_cycle, (double)d, (double)q, (unsigned long long)x);
}

static void edges_divisor_value(void)
{
emit_operand_cell("divisor_value", "d1", 1ull, 1ull, 0);
 emit_operand_cell("divisor_value", "d3", 3ull, 1ull, 0);
 emit_operand_cell("divisor_value", "d7", 7ull, 1ull, 0);
 emit_operand_cell("divisor_value", "d2p31", 1ull << 31, 1ull, 0);
 emit_operand_cell("divisor_value", "d2p32m1", (1ull << 32) - 1, 1ull, 0);
 emit_operand_cell("divisor_value", "d2p40", 1ull << 40, 1ull, 0);
 emit_operand_cell("divisor_value", "d2p63", 1ull << 63, 1ull, 0);
}

static void edges_quotient_value(void)
{
 emit_operand_cell("quotient_value", "q0", 7ull, 0ull, 0);
 emit_operand_cell("quotient_value", "q1", 7ull, 1ull, 0);
 emit_operand_cell("quotient_value", "q2", 7ull, 2ull, 0);
 emit_operand_cell("quotient_value", "q3", 7ull, 3ull, 0);
 emit_operand_cell("quotient_value", "q2p31", 7ull, 1ull << 31, 0);
 emit_operand_cell("quotient_value", "q2p60", 7ull, 1ull << 60, 0);
}

static void edges_remainder_div7(void)
{
 emit_operand_cell("remainder_div7", "r0", 7ull, 1ull << 20, 0);
 emit_operand_cell("remainder_div7", "r1", 7ull, 1ull << 20, 1);
 emit_operand_cell("remainder_div7", "r3", 7ull, 1ull << 20, 3);
 emit_operand_cell("remainder_div7", "r6", 7ull, 1ull << 20, 6);
}

static void edges_remainder_wide_d(void)
{
 emit_operand_cell("remainder_wide_d", "r0", (1ull << 32) - 1, 1ull << 20, 0);
 emit_operand_cell("remainder_wide_d", "r1", (1ull << 32) - 1, 1ull << 20, 1);
 emit_operand_cell("remainder_wide_d", "rmax", (1ull << 32) - 1, 1ull << 20, (1ull << 32) - 2);
}

static void edges_widest_dividend(void)
{
 emit_operand_cell("widest_dividend", "allones", UINT64_MAX, 1ull, 0);
}

static void block_edges_64bit(void)
{
 if (!RB_HAVE_64BIT_DIV) {
 core_emit("# edges_64bit skipped: every cell of this block is a 64-bit division and this target has no instruction for one\n");
 return;
 }
 edges_divisor_value();
 edges_quotient_value();
 edges_remainder_div7();
 edges_remainder_wide_d();
 edges_widest_dividend();
}

#if RB_HAVE_ASM_CHAINS
#define L_ADD (6u << 20)

static inline uint32_t step_quotient_with_lea(uint32_t x)
{
 __asm__ __volatile__("xorl %%edx,%%edx\n\tdivl %2\n\tleal %c1(%%rax),%%eax"
 : "+a"(x) : "i"(L_ADD), "r"(g_d) : "edx", "cc");
 return x;
}
static inline uint32_t step_quotient_through_ecx(uint32_t x)
{
 __asm__ __volatile__("xorl %%edx,%%edx\n\tdivl %2\n\tmovl %%eax,%%ecx\n\tleal %c1(%%rcx),%%eax"
 : "+a"(x) : "i"(L_ADD), "r"(g_d) : "ecx", "edx", "cc");
 return x;
}
static inline uint32_t step_remainder_with_lea(uint32_t x)
{
 __asm__ __volatile__("xorl %%edx,%%edx\n\tdivl %2\n\tleal %c1(%%rdx),%%eax"
 : "+a"(x) : "i"(L_ADD), "r"(g_d) : "edx", "cc");
 return x;
}
static inline uint32_t step_remainder_through_eax(uint32_t x)
{
 __asm__ __volatile__("xorl %%edx,%%edx\n\tdivl %2\n\tmovl %%edx,%%eax\n\taddl $%c1,%%eax"
 : "+a"(x) : "i"(L_ADD), "r"(g_d) : "edx", "cc");
 return x;
}
static inline uint32_t step_remainder_through_ecx(uint32_t x)
{
 __asm__ __volatile__("xorl %%edx,%%edx\n\tdivl %2\n\tmovl %%edx,%%eax\n\tleal %c1(%%rax),%%eax"
 : "+a"(x) : "i"(L_ADD), "r"(g_d) : "edx", "cc");
 return x;
}
static inline uint32_t step_add_immediate(uint32_t x)
{
 __asm__ __volatile__("addl $%c1,%0" : "+r"(x) : "i"(L_ADD));
 return x;
}

#define REP1(X) X
#define REP2(X) X; X
#define REP4(X) REP2(X); REP2(X)
#define REP8(X) REP4(X); REP4(X)
#define REP16(X) REP8(X); REP8(X)

#define LDEF(NAME, STEP, REP)                                                  \
 static void NAME(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { REP(x = (STEP)(x);) } \
 g_sink = x; \
 }

LDEF(chain_quotient_lea_x4, step_quotient_with_lea, REP4) LDEF(chain_quotient_lea_x8, step_quotient_with_lea, REP8) LDEF(chain_quotient_lea_x16, step_quotient_with_lea, REP16)
LDEF(chain_quotient_ecx_x4, step_quotient_through_ecx, REP4) LDEF(chain_quotient_ecx_x8, step_quotient_through_ecx, REP8) LDEF(chain_quotient_ecx_x16, step_quotient_through_ecx, REP16)
LDEF(chain_remainder_lea_x4, step_remainder_with_lea, REP4) LDEF(chain_remainder_lea_x8, step_remainder_with_lea, REP8) LDEF(chain_remainder_lea_x16, step_remainder_with_lea, REP16)
LDEF(chain_remainder_eax_x4, step_remainder_through_eax, REP4) LDEF(chain_remainder_eax_x8, step_remainder_through_eax, REP8) LDEF(chain_remainder_eax_x16, step_remainder_through_eax, REP16)
LDEF(chain_remainder_ecx_x4, step_remainder_through_ecx, REP4) LDEF(chain_remainder_ecx_x8, step_remainder_through_ecx, REP8) LDEF(chain_remainder_ecx_x16, step_remainder_through_ecx, REP16)
LDEF(chain_add_immediate_x4, step_add_immediate, REP4) LDEF(chain_add_immediate_x8, step_add_immediate, REP8) LDEF(chain_add_immediate_x16, step_add_immediate, REP16)

static void block_chain_shape(void)
{
 static const struct { const char *name; void (*f2)(uint32_t, int), (*f4)(uint32_t, int), (*f8)(uint32_t, int); } rows[] = {
 {"q_lea", chain_quotient_lea_x4, chain_quotient_lea_x8, chain_quotient_lea_x16},
 {"q_movlea", chain_quotient_ecx_x4, chain_quotient_ecx_x8, chain_quotient_ecx_x16},
 {"r_lea", chain_remainder_lea_x4, chain_remainder_lea_x8, chain_remainder_lea_x16},
 {"r_movadd", chain_remainder_eax_x4, chain_remainder_eax_x8, chain_remainder_eax_x16},
 {"r_movlea", chain_remainder_ecx_x4, chain_remainder_ecx_x8, chain_remainder_ecx_x16},
 };
 g_d = divisor_under_test();
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 double a = fit_u32(chain_add_immediate_x4, chain_add_immediate_x8, chain_add_immediate_x16, x, NULL);
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 double trace[3] = {0, 0, 0};
 double v = fit_u32(rows[i].f2, rows[i].f4, rows[i].f8, x, trace);
 core_emit("chain_shape,%s,1,%.4f,%.4f,minus the add chain of the same shape\n", rows[i].name, (v - a) / clock_units_per_cycle, a / clock_units_per_cycle);

 for (int k = 0; k < 3; k++)
 core_emit("chain_shape_trace,%s,%d,%.4f,%.4f,per iteration at k steps, before the add chain is subtracted\n",
 rows[i].name, 4 << k, trace[k] / clock_units_per_cycle, a / clock_units_per_cycle);
 }
 core_emit("chain_shape,add,1,%.4f,%.4f,calibration\n", a / clock_units_per_cycle, a / clock_units_per_cycle);
}
#else
static void block_chain_shape(void)
{
 core_emit("# chain_shape skipped: this ISA has no dependency-chain shapes in this file (RB_HAVE_ASM_CHAINS=0), so the price\n");
 core_emit("# of a second instruction on the path between two divisions has no cell here - and a zero would be a\n");
 core_emit("# claim, not an absence\n");
}
#endif

typedef void (*chain_fn)(uint32_t, int);

static int instructions_row(chain_fn f2, chain_fn f4, const char *name, uint32_t x, const char *instrument)
{
 int n_small = 1000, n_large = 4000;
 struct rb_inst a = {0, NULL, 0, 0}, b = {0, NULL, 0, 0};
 rb_inst_measure(f2, x, n_small, &a);
 rb_inst_measure(f4, x, n_large, &b);
 if (!a.have || !b.have) {
 core_emit("# instructions_per_chain %s: the counter did not answer for both windows\n", name);
 return 0;
 }
 double di = (double)b.inst - (double)a.inst;
 double dn = (double)n_large - (double)n_small;
 if (dn <= 0.0 || di <= 0.0) {
 core_emit("# instructions_per_chain %s: the counts do not grow with the window, so they are not a count\n", name);
 return 0;
 }
 core_emit("instructions_per_chain,%s,%.4f,%.4f,%s\n", name, di / dn,
 ((double)b.cycles - (double)a.cycles) / dn, instrument);
 return 1;
}

static void block_instructions_per_chain(void)
{
 static const struct { const char *name; chain_fn f2, f4, f8; } rows[] = {
 {"dependent_divu", chain_quotient32_x1, chain_quotient32_x1, chain_quotient32_x1},
 {"dependent_add", ch_add, ch_add, ch_add},
 };
 g_d = divisor_under_test();
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 struct rb_inst probe = {0, NULL, 0, 0};
 rb_inst_measure(rows[0].f2, x, 8, &probe);
 if (!probe.have) {
 core_emit("# instructions_per_chain skipped: this host cannot count retired instructions (%s)\n",
 probe.name ? probe.name : "no instrument");
 return;
 }
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++)
 instructions_row(rows[i].f2, rows[i].f4, rows[i].name, x, probe.name);
}

#if RB_HAVE_DIV_FORMS
static inline uint32_t step_riscv_divu(uint32_t x) { uint32_t q, r; __asm__("divu %0,%2,%3" : "=&r"(q), "=r"(r) : "r"(x), "r"(g_d)); (void)r; return q; }
static inline uint32_t step_riscv_remu(uint32_t x) { uint32_t q, r; __asm__("remu %0,%2,%3" : "=&r"(r), "=r"(q) : "r"(x), "r"(g_d)); (void)q; return r; }
static inline uint32_t step_riscv_div(uint32_t x) { int32_t a = (int32_t)x, b = (int32_t)g_d, q; __asm__("div %0,%1,%2" : "=&r"(q) : "r"(a), "r"(b)); return (uint32_t)q; }
static inline uint32_t step_riscv_div_negative(uint32_t x) { int32_t a = -(int32_t)x, b = (int32_t)g_d, q; __asm__("div %0,%1,%2" : "=&r"(q) : "r"(a), "r"(b)); return (uint32_t)q; }
static inline uint32_t step_riscv_rem(uint32_t x) { int32_t a = (int32_t)x, b = (int32_t)g_d, r; __asm__("rem %0,%1,%2" : "=&r"(r) : "r"(a), "r"(b)); return (uint32_t)r; }
static inline uint32_t step_riscv_mulhu(uint32_t x) { uint32_t hi; __asm__("mulhu %0,%1,%2" : "=r"(hi) : "r"(x), "r"(g_d)); return hi; }
static inline uint32_t step_riscv_mulhu_shift(uint32_t x) { uint32_t hi; __asm__("mulhu %0,%1,%2" : "=r"(hi) : "r"(x), "r"(g_d)); return hi >> 2; }

#define ONE_WAY_CHAIN(NAME, STEP)                                                   \
 static void NAME(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { BARRIER(x); x = STEP(x); BARRIER(x); } \
 g_sink = x; \
 }
ONE_WAY_CHAIN(chain_divu, step_riscv_divu)
ONE_WAY_CHAIN(chain_remu, step_riscv_remu)
ONE_WAY_CHAIN(chain_div, step_riscv_div)
ONE_WAY_CHAIN(chain_div_negative, step_riscv_div_negative)
ONE_WAY_CHAIN(chain_rem, step_riscv_rem)
ONE_WAY_CHAIN(chain_mulhu, step_riscv_mulhu)
ONE_WAY_CHAIN(chain_mulhu_shift, step_riscv_mulhu_shift)
ONE_WAY_CHAIN(chain_compiled_quotient, step_quotient_32)

static void block_isa_forms(void)
{
 static const struct { const char *name; const char *what; void (*f)(uint32_t, int); } rows[] = {
 {"divu", "unsigned divide, quotient", chain_divu},
 {"remu", "unsigned divide, remainder as a second instruction", chain_remu},
 {"div", "signed divide on positive operands", chain_div},
 {"div_negative", "signed divide, negative dividend", chain_div_negative},
 {"rem", "signed remainder on positive operands", chain_rem},
 {"mulhu", "the high 32 bits of a 32x32 product", chain_mulhu},
 {"c26_mulhu_shift", "mulhu and a shift: the 2026 listing without a fused opcode", chain_mulhu_shift},
 {"compiled_x_over_d", "what the compiler emits for x / d at -O2", chain_compiled_quotient},
 };
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 double add_t = run_best(ch_add, x, ITERS_FORM, SAMPLES);
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 double v = run_best(rows[i].f, x, ITERS_FORM, SAMPLES);
 core_emit("isa_forms,%s,1,%.4f,%.4f,%s; minus the add chain of the same shape\n",
 rows[i].name, (v - add_t) / clock_units_per_cycle, add_t / clock_units_per_cycle, rows[i].what);
 }
 core_emit("isa_forms,add,1,%.4f,%.4f,calibration\n", add_t / clock_units_per_cycle, add_t / clock_units_per_cycle);
}
#else
static void block_isa_forms(void)
{
 core_emit("# isa_forms skipped: this ISA's own division forms are not enumerated for this target\n");
 core_emit("# in this file, so what one division costs per instruction has no cell here\n");
}
#endif

#if RB_HAVE_ASM_CHAINS
static inline uint32_t step_mul1(uint32_t x)
{
 __asm__ __volatile__("imull %1,%0" : "+r"(x) : "r"(g_d));
 return x;
}
static inline uint32_t step_mul2_lo(uint32_t x)
{
 uint32_t hi;
 __asm__ __volatile__("imull %2" : "=a"(x), "=d"(hi) : "0"(x), "r"(g_d));
 (void)hi;
 return x;
}
static inline uint32_t mull_chain_in_edx(uint32_t x)
{
 uint32_t lo, hi;

 __asm__ __volatile__("mull %2" : "=a"(lo), "=d"(hi) : "r"(g_d), "0"(x));
 (void)lo;
 return hi;
}
static inline uint32_t mull_chain_in_eax(uint32_t x)
{
 uint32_t lo, hi;
 __asm__ __volatile__("mull %2" : "=a"(lo), "=d"(hi) : "r"(g_d), "0"(x));
 (void)lo;
 return hi;
}

LDEF(chain_two_mul_by_one, step_mul1, REP1)
LDEF(chain_two_mul2_low, step_mul2_lo, REP1)
LDEF(chain_two_mul2_high, mull_chain_in_edx, REP1)
LDEF(chain_two_mul_high_edx, mull_chain_in_eax, REP1)

static void block_two_destinations(void)
{
 static const struct { const char *name; void (*f)(uint32_t, int); } rows[] = {
 {"multiply_one_destination", chain_two_mul_by_one},
 {"multiply_two_destinations_low", chain_two_mul2_low},
 {"multiply_two_destinations_high", chain_two_mul2_high},
 {"multiply_one_destination_high_half", chain_two_mul_high_edx},
 };
 g_d = divisor_under_test();
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;

 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++) {
 double v = run_best(rows[i].f, x, ITERS_FORM, SAMPLES);
 core_emit("two_destinations,%s,1,%.4f,0.0000,raw: this chain is one multiply per iteration, nothing subtracted\n",
 rows[i].name, v / clock_units_per_cycle);
 }
 core_emit("two_destinations,add,1,%.4f,%.4f,calibration: the block's own add chain, measured the same way\n",
 run_best(ch_add, x, ITERS_FORM, SAMPLES) / clock_units_per_cycle, 0.0);
}
#else
static void block_two_destinations(void)
{
 core_emit("# two_destinations skipped: this ISA has no two-destination multiply in this file, so whether a\n");
 core_emit("# second destination costs a cycle has no cell here - and a zero would be a claim, not an absence\n");
}
#endif

static int pmu_run_and_read(int fd, void (*fn)(uint32_t, int), uint32_t x, int n, struct rb_busy_read *out)
{
 rb_pmu_begin_fd(fd);
 fn(x, n);
 return rb_pmu_read_fd(fd, out);
}

static int divider_count_open(const char *busy_word, const char *count_word, int *fd_busy, int *fd_count)
{
 if (!RB_HAVE_PMU()) {
 core_emit("# divider_count skipped: this host has no performance counters\n");
 return 0;
 }
 uint64_t busy_cfg = 0, count_cfg = 0;
 if (!word_hex(busy_word, &busy_cfg) || !word_hex(count_word, &count_cfg)) {
 core_emit("# divider_count skipped: an event word is not hex (busy=%s count=%s)\n", busy_word, count_word);
 return 0;
 }
 *fd_busy = rb_pmu_open_event_group(busy_cfg, -1);
 if (*fd_busy < 0) {
 core_emit("# divider_count skipped: the busy event did not open\n");
 return 0;
 }
 *fd_count = rb_pmu_open_event_group(count_cfg, -1);
 if (*fd_count < 0) {
 core_emit("# divider_count skipped: the count event did not open, and a column of ones is not a measurement\n");
 rb_pmu_close_fd(*fd_busy);
 return 0;
 }
 return 1;
}

static int divider_count_row(int fd_busy, int fd_count, const char *chain,
 void (*fn)(uint32_t, int), uint32_t x, int iters)
{
 struct rb_busy_read b = {0, 0, 0}, c = {0, 0, 0};
 for (int s = 0; s < 3; s++) {
 rb_pmu_begin_fd(fd_busy);
 rb_pmu_begin_fd(fd_count);
 fn(x, iters);
 if (!rb_pmu_read_group(fd_busy, &b, fd_count, &c)) continue;
 if (b.running < b.enabled || c.running < c.enabled) continue;
 float busy_per = (float)((double)b.value / (double)iters);
 float count_per = (float)((double)c.value / (double)iters);
 if (strcmp(chain, "add") != 0 && count_per <= 0.0) {
 core_emit("# divider_count %s: the count event reads zero on a chain that divides - the wrong word\n", chain);
 return 1;
 }
 core_emit("divider_count,%s,%.4f,%.4f,%.4f\n", chain, busy_per, count_per,
 count_per > 0.0 ? busy_per / count_per : 0.0);
 return 1;
 }
 core_emit("# divider_count %s: the pair could not be read without multiplexing\n", chain);
 return 1;
}

static void block_divider_count(const char *busy_word, const char *count_word)
{
 int fd_busy = -1, fd_count = -1;
 if (!divider_count_open(busy_word, count_word, &fd_busy, &fd_count)) return;
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 int iters = size_chain(chain_quotient32_x1, x, 20000);
 struct { const char *chain; void (*fn)(uint32_t, int); } rows[] = {
 {"quotient", chain_quotient32_x1}, {"remainder", chain_remainder32_x1}, {"add", chain_add32_x1},
 };
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++)
 divider_count_row(fd_busy, fd_count, rows[i].chain, rows[i].fn, x, iters);
 rb_pmu_close_fd(fd_count);
 rb_pmu_close_fd(fd_busy);
}

static int divider_busy_open(const char *word_text, uint64_t *config)
{
 if (!RB_HAVE_PMU()) {
 core_emit("# divider_busy skipped: this host has no performance counters, so there is no busy column\n");
 return 0;
 }
 char *end = NULL;
 const char *digits = (word_text[0] == '0' && (word_text[1] == 'x' || word_text[1] == 'X'))
 ? word_text + 2 : word_text;
 *config = strtoull(digits, &end, 16);
 if (end == digits || *end != '\0') {
 core_emit("# divider_busy divider_event=%s is not a hex word - no busy column\n", word_text);
 return 0;
 }
 return 1;
}

static void divider_busy_row(int fd, const char *chain, void (*fn)(uint32_t, int),
 uint32_t x, int iters, uint64_t config)
{
 struct rb_busy_read best[3];
 int got = -1;
 double lowest = 1e30;
 for (int s = 0; s < 3; s++) {
 struct rb_busy_read r;
 if (!pmu_run_and_read(fd, fn, x, iters, &r)) continue;
 double per = (double)r.value / (double)iters;
 if (per < lowest) { lowest = per; got = s; best[s] = r; }
 }
 if (got < 0) {
 core_emit("# divider_busy %s: the counter could not be read at all\n", chain);
 return;
 }
 double per = (double)best[got].value / (double)iters;
 if (best[got].value == 0 && strcmp(chain, "add") != 0) {
 core_emit("# divider_busy %s: the event reads zero on a chain that divides - 0x%llx is the wrong word for this part, "
 "and a zero here is not a measurement\n", chain, (unsigned long long)config);
 return;
 }
 double scale = best[got].running < best[got].enabled
 ? (double)best[got].enabled / (double)best[got].running : 1.0;
 core_emit("divider_busy,%s,%.4f,%.4f,%s\n", chain, per, scale,
 best[got].running < best[got].enabled ? "scaled" : "unscaled");
}

static void block_divider_busy(const char *word_text)
{
 uint64_t config = 0;
 if (!divider_busy_open(word_text, &config)) return;
 int fd = rb_pmu_open_event(config);
 if (fd < 0) {
 core_emit("# divider_busy divider_event=0x%llx did not open (%s) - no busy column, and no zero either\n",
 (unsigned long long)config, "refused");
 return;
 }
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 int iters = size_chain(chain_quotient32_x1, x, 20000);
 static const struct { const char *chain; void (*fn)(uint32_t, int); } rows[] = {
 {"quotient", chain_quotient32_x1}, {"remainder", chain_remainder32_x1}, {"add", chain_add32_x1},
 };
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++)
 divider_busy_row(fd, rows[i].chain, rows[i].fn, x, iters, config);
 rb_pmu_close_fd(fd);
}

static void verify_stride(const char *name, uint32_t (*fn)(uint32_t), uint32_t d, uint64_t stride)
{
 uint64_t bad = 0, first = 0;
 int have = 0;
 g_d = d;
 uint64_t checked = 0;
 for (uint64_t i = 0; i < 0x100000000ull; i += stride) {
 uint32_t x = (uint32_t)i;
 checked++;
 if (fn(x) == x / d) continue;
 bad++;
 if (have) continue;
 first = i;
 have = 1;
 }
 if (stride == 1) {
 core_emit("form_exactness,%s,%u,%llu,%llu,%s\n", name, d, (unsigned long long)bad, (unsigned long long)first,
 bad ? "wrong" : "exact");
 } else {

 core_emit("form_exactness,%s,%u,%llu,%llu,%s,checked=%llu of 4294967296 (every %llu)\n", name, d,
 (unsigned long long)bad, (unsigned long long)first, bad ? "wrong" : "exact on the sample",
 (unsigned long long)checked, (unsigned long long)stride);
 }
 rb_flush();
}

static uint32_t g_addend_throughput;

#define STEP_DIVIDE(v)    do { BARRIER(v); v = v / g_d + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_MULSHIFT_MEMORY(v)    do { BARRIER(v); v = form_mulshift_memory(v) + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_MULSHIFT_INLINE(v)    do { BARRIER(v); v = form_mulshift_inline(v) + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_MULSHIFT_PRESHRUNK(v) do { BARRIER(v); v = form_mulshift_preshrunk(v) + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_FIG42_MULUH(v) do { BARRIER(v); v = form_fig42_muluh(v) + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_MAGIC64_DIV7(v)     do { BARRIER(v); v = form_magic64_div7(v) + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_LI1985_APPROX(v)     do { BARRIER(v); v = form_li1985_div7_approx(v) + g_addend_throughput; BARRIER(v); } while (0)
#define STEP_ADD(v)    do { BARRIER(v); v = v + g_addend_throughput; BARRIER(v); } while (0)

#define EIGHT_WAY_CHAIN(name, STEP)                                                             \
 static void name(uint32_t x, int n) \
 { \
 uint32_t a = x, b = x, c = x, d = x, e = x, f = x, g = x, h = x; \
 for (int i = 0; i < n; i++) { \
 STEP(a); STEP(b); STEP(c); STEP(d); STEP(e); STEP(f); STEP(g); STEP(h); \
 } \
 g_sink = a ^ b ^ c ^ d ^ e ^ f ^ g ^ h; \
 }
EIGHT_WAY_CHAIN(eight_divider, STEP_DIVIDE)
EIGHT_WAY_CHAIN(eight_magic_in_memory, STEP_MULSHIFT_MEMORY)
EIGHT_WAY_CHAIN(eight_magic_inline, STEP_MULSHIFT_INLINE)
EIGHT_WAY_CHAIN(eight_mulshift_preshrunk, STEP_MULSHIFT_PRESHRUNK)
EIGHT_WAY_CHAIN(eight_fig42_muluh, STEP_FIG42_MULUH)
EIGHT_WAY_CHAIN(eight_magic64_div7, STEP_MAGIC64_DIV7)
EIGHT_WAY_CHAIN(eight_li1985_approx, STEP_LI1985_APPROX)
EIGHT_WAY_CHAIN(eight_add_control, STEP_ADD)

static void emit_throughput_row(const char *form, void (*fn)(uint32_t, int), uint32_t x, double add_per_op)
{
 int iters = size_chain(fn, x, 20000);

 double per_op = run_best(fn, x, iters, SAMPLES) / 8.0;

 core_emit("form_throughput,%s,8,%.4f,%.4f,eight independent accumulators, minus add control = %.4f, iters=%d\n",
 form, per_op / clock_units_per_cycle, add_per_op, per_op / clock_units_per_cycle - add_per_op, iters);
}

static void block_form_throughput(void)
{
 select_magic_for(divisor_under_test());
 g_d = divisor_under_test();
 g_addend_throughput = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 int iters = size_chain(eight_add_control, x, 20000);
 double add_per_op = run_best(eight_add_control, x, iters, SAMPLES) / 8.0 / clock_units_per_cycle;
 core_emit("# form_throughput control: eight add chains cost %.4f cycles per operation\n", add_per_op);
 emit_throughput_row("divider", eight_divider, x, add_per_op);
 emit_throughput_row("listing2_magic_in_memory", eight_magic_in_memory, x, add_per_op);
 if (!divisor_is_seven()) {
 core_emit("# form_throughput listing2_magic_inline,li1985 skipped: their bodies carry the constant for d=%u\n",
 DIVISOR_UNDER_TEST);
 }
 if (divisor_is_seven()) {
 emit_throughput_row("listing2_magic_inline", eight_magic_inline, x, add_per_op);
 }
 if (magic_state.pre) {
 emit_throughput_row("listing2_magic_preshrunk", eight_mulshift_preshrunk, x, add_per_op);
 emit_throughput_row("fig42_muluh", eight_fig42_muluh, x, add_per_op);
 }
 else
 core_emit("# form_throughput listing2_magic_preshrunk skipped: d=%u is odd, this form needs a "
 "pre-shift\n", divisor_under_test());
 emit_throughput_row("mitsunari2026_listing5", eight_magic64_div7, x, add_per_op);
 if (divisor_is_seven()) {
 emit_throughput_row("li1985", eight_li1985_approx, x, add_per_op);
 }
}

#define CROSS_CHAIN(name, STEP, BODY)                                                   \
 static void name(uint32_t x, int n) \
 { \
 uint32_t a = x, b = x, c = x, d = x, e = x, f = x, g = x, h = x; \
 for (int i = 0; i < n; i++) { BODY } \
 g_sink = a ^ b ^ c ^ d ^ e ^ f ^ g ^ h; \
 }

#define B1(S) S(a);
#define B2(S) S(a); S(b);
#define B3(S) S(a); S(b); S(c);
#define B4(S) S(a); S(b); S(c); S(d);
#define B6(S) S(a); S(b); S(c); S(d); S(e); S(f);
#define B8(S) S(a); S(b); S(c); S(d); S(e); S(f); S(g); S(h);

CROSS_CHAIN(cross_add_1, STEP_ADD, B1(STEP_ADD)) CROSS_CHAIN(cross_add_2, STEP_ADD, B2(STEP_ADD))
CROSS_CHAIN(cross_add_3, STEP_ADD, B3(STEP_ADD)) CROSS_CHAIN(cross_add_4, STEP_ADD, B4(STEP_ADD))
CROSS_CHAIN(cross_add_6, STEP_ADD, B6(STEP_ADD)) CROSS_CHAIN(cross_add_8, STEP_ADD, B8(STEP_ADD))
CROSS_CHAIN(cross_plain_1, STEP_MULSHIFT_MEMORY, B1(STEP_MULSHIFT_MEMORY))
CROSS_CHAIN(cross_plain_2, STEP_MULSHIFT_MEMORY, B2(STEP_MULSHIFT_MEMORY))
CROSS_CHAIN(cross_plain_3, STEP_MULSHIFT_MEMORY, B3(STEP_MULSHIFT_MEMORY))
CROSS_CHAIN(cross_plain_4, STEP_MULSHIFT_MEMORY, B4(STEP_MULSHIFT_MEMORY))
CROSS_CHAIN(cross_plain_6, STEP_MULSHIFT_MEMORY, B6(STEP_MULSHIFT_MEMORY))
CROSS_CHAIN(cross_plain_8, STEP_MULSHIFT_MEMORY, B8(STEP_MULSHIFT_MEMORY))
CROSS_CHAIN(cross_pre_1, STEP_MULSHIFT_PRESHRUNK, B1(STEP_MULSHIFT_PRESHRUNK))
CROSS_CHAIN(cross_pre_2, STEP_MULSHIFT_PRESHRUNK, B2(STEP_MULSHIFT_PRESHRUNK))
CROSS_CHAIN(cross_pre_3, STEP_MULSHIFT_PRESHRUNK, B3(STEP_MULSHIFT_PRESHRUNK))
CROSS_CHAIN(cross_pre_4, STEP_MULSHIFT_PRESHRUNK, B4(STEP_MULSHIFT_PRESHRUNK))
CROSS_CHAIN(cross_pre_6, STEP_MULSHIFT_PRESHRUNK, B6(STEP_MULSHIFT_PRESHRUNK))
CROSS_CHAIN(cross_pre_8, STEP_MULSHIFT_PRESHRUNK, B8(STEP_MULSHIFT_PRESHRUNK))
CROSS_CHAIN(cross_m64_1, STEP_MAGIC64_DIV7, B1(STEP_MAGIC64_DIV7))
CROSS_CHAIN(cross_m64_2, STEP_MAGIC64_DIV7, B2(STEP_MAGIC64_DIV7))
CROSS_CHAIN(cross_m64_3, STEP_MAGIC64_DIV7, B3(STEP_MAGIC64_DIV7))
CROSS_CHAIN(cross_m64_4, STEP_MAGIC64_DIV7, B4(STEP_MAGIC64_DIV7))
CROSS_CHAIN(cross_m64_6, STEP_MAGIC64_DIV7, B6(STEP_MAGIC64_DIV7))
CROSS_CHAIN(cross_m64_8, STEP_MAGIC64_DIV7, B8(STEP_MAGIC64_DIV7))

static void emit_crossover_row(int n, const char *plain_form, double plain_c, const char *pre_form,
 double pre_c, const char *m64_form, double m64_c, double add_c)
{
 core_emit("form_crossover,%s,%d,%.4f,%.4f,%.4f,%.4f,minus the add control of the same width, d=%u\n",
 plain_form, n, plain_c, pre_c, m64_c, add_c, divisor_under_test());
}

static const struct rb_cross_row {
 int n;
 void (*add)(uint32_t, int);
 void (*plain)(uint32_t, int);
 void (*pre)(uint32_t, int);
 void (*m64)(uint32_t, int);
} cross_rows[] = {
 {1, cross_add_1, cross_plain_1, cross_pre_1, cross_m64_1},
 {2, cross_add_2, cross_plain_2, cross_pre_2, cross_m64_2},
 {3, cross_add_3, cross_plain_3, cross_pre_3, cross_m64_3},
 {4, cross_add_4, cross_plain_4, cross_pre_4, cross_m64_4},
 {6, cross_add_6, cross_plain_6, cross_pre_6, cross_m64_6},
 {8, cross_add_8, cross_plain_8, cross_pre_8, cross_m64_8},
};

static double cross_cost(void (*fn)(uint32_t, int), uint32_t x, int n, double add_c)
{
 double best = 1e30;
 for (int i = 0; i < 3; i++) {
 const double v = run_best(fn, x, size_chain(fn, x, 20000), SAMPLES);
 if (v < best) best = v;
 }
 return best / n / clock_units_per_cycle - add_c;
}

static void block_form_crossover(void)
{
 select_magic_for(divisor_under_test());
 g_d = divisor_under_test();
 g_addend_throughput = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;

 for (unsigned i = 0; i < sizeof cross_rows / sizeof cross_rows[0]; i++) {
 const struct rb_cross_row *r = &cross_rows[i];
 const double add_c = cross_cost(r->add, x, r->n, 0.0);
 const double pre_c = magic_state.pre ? cross_cost(r->pre, x, r->n, add_c) : -1.0;
 emit_crossover_row(r->n, "listing2_magic_in_memory", cross_cost(r->plain, x, r->n, add_c),
 "listing2_magic_preshrunk", pre_c, "mitsunari2026_listing5",
 cross_cost(r->m64, x, r->n, add_c), add_c);
 }
}

#define CDIV_CHAIN(name, D)                                                        \
 static void name(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { BARRIER(x); x = x / D##u + g_c; BARRIER(x); } \
 g_sink = x; \
 }
CDIV_CHAIN(chain_divisor_3, 3)
CDIV_CHAIN(chain_divisor_7, 7)
CDIV_CHAIN(chain_divisor_11, 11)
CDIV_CHAIN(chain_divisor_100, 100)
CDIV_CHAIN(chain_divisor_365, 365)
CDIV_CHAIN(chain_divisor_1000, 1000)
CDIV_CHAIN(chain_divisor_4095, 4095)
CDIV_CHAIN(chain_divisor_65537, 65537)
CDIV_CHAIN(chain_divisor_1000003, 1000003)
CDIV_CHAIN(chain_divisor_2147483647, 2147483647)

static const char *constant_divisor_verdict(double ratio)
{
 if (ratio < 0.35) return "collapsed to a shift or folded; cheaper than any multiply form";
 if (ratio < 0.95) return "replaced by a multiply";
 return "the divider still runs";
}

static void constant_divisor_row(unsigned d, void (*fn)(uint32_t, int), uint32_t x, double add_t, double var)
{
 double t = run_best(fn, x, ITERS_FORM, SAMPLES);
 double q = (t - add_t) / clock_units_per_cycle;
 if (q <= 0.0) {
 core_emit("constant_divisor_survey,%u,%d,undecided,,this chain did not resolve above the control "
 "chain, so the cell says nothing about the compiler\n", d, bits_of(d));
 return;
 }
 core_emit("constant_divisor_survey,%u,%d,%.4f,%.4f,%s\n", d, bits_of(d), q, q / var, constant_divisor_verdict(q / var));
}

static void block_constant_divisor_survey(void)
{
 static const struct { unsigned d; void (*fn)(uint32_t, int); } rows[] = {
 {3u, chain_divisor_3}, {7u, chain_divisor_7}, {11u, chain_divisor_11}, {100u, chain_divisor_100}, {365u, chain_divisor_365},
 {1000u, chain_divisor_1000}, {4095u, chain_divisor_4095}, {65537u, chain_divisor_65537},
 {1000003u, chain_divisor_1000003}, {2147483647u, chain_divisor_2147483647},
 };
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 double add_t = run_best(ch_add, x, ITERS_FORM, SAMPLES);
 double var_t = run_best(chain_divider, x, ITERS_FORM, SAMPLES);
 double var = (var_t - add_t) / clock_units_per_cycle;
 core_emit("# constant_divisor_survey variable divisor = %.4f cycles per division\n", var);
 if (var <= 0.0) {
 core_emit("# constant_divisor_survey: the variable-divisor control chain reads 0.0000 on this target, so "
 "no row of this block is a measurement - the chains did not survive compilation here. "
 "Nothing in this block says anything about the compiler on this machine.\n");
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++)
 core_emit("constant_divisor_survey,%u,%d,undecided,,the block's own control chain did not resolve on "
 "this target\n", rows[i].d, bits_of(rows[i].d));
 return;
 }
 for (unsigned i = 0; i < sizeof rows / sizeof rows[0]; i++)
 constant_divisor_row(rows[i].d, rows[i].fn, x, add_t, var);
}

#define VALUE_LEAK_STREAM 1024
static uint32_t g_leak_narrow[VALUE_LEAK_STREAM];
static uint32_t g_leak_wide[VALUE_LEAK_STREAM];
static uint32_t g_leak_index;

static void fill_value_leak_streams(void)
{

 for (int i = 0; i < VALUE_LEAK_STREAM; i++) g_leak_narrow[i] = 365u * (uint32_t)(1 + (i % 7));

 for (int i = 0; i < VALUE_LEAK_STREAM; i++) {
 uint32_t q = (uint32_t)(1u << 24) + (uint32_t)(i * 7919u) % ((1u << 27) - (1u << 24));
 g_leak_wide[i] = 365u * q;
 }
}

static uint32_t leak_div_narrow(uint32_t x) { x = x + g_leak_narrow[g_leak_index++ & (VALUE_LEAK_STREAM - 1)]; return x / g_d; }
static uint32_t leak_div_wide(uint32_t x) { x = x + g_leak_wide[g_leak_index++ & (VALUE_LEAK_STREAM - 1)]; return x / g_d; }
static uint32_t leak_mul_narrow(uint32_t x) { x = x + g_leak_narrow[g_leak_index++ & (VALUE_LEAK_STREAM - 1)]; return form_mulshift_inline(x); }
static uint32_t leak_mul_wide(uint32_t x) { x = x + g_leak_wide[g_leak_index++ & (VALUE_LEAK_STREAM - 1)]; return form_mulshift_inline(x); }
static uint32_t leak_add_narrow(uint32_t x) { x = x + g_leak_narrow[g_leak_index++ & (VALUE_LEAK_STREAM - 1)]; return x; }
static uint32_t leak_add_wide(uint32_t x) { x = x + g_leak_wide[g_leak_index++ & (VALUE_LEAK_STREAM - 1)]; return x; }

#define LCHAIN(name, fn)                                                            \
 static void name(uint32_t x, int n) \
 { \
 for (int i = 0; i < n; i++) { BARRIER(x); x = fn(x); BARRIER(x); } \
 g_sink = x; \
 }
LCHAIN(chain_leak_div_narrow, leak_div_narrow)
LCHAIN(chain_leak_div_wide, leak_div_wide)
LCHAIN(chain_leak_mul_narrow, leak_mul_narrow)
LCHAIN(chain_leak_mul_wide, leak_mul_wide)
LCHAIN(chain_leak_add_narrow, leak_add_narrow)
LCHAIN(chain_leak_add_wide, leak_add_wide)

static void emit_value_leak_inline(uint32_t x, double add_n, double add_w)
{
 if (!divisor_is_seven()) {
 core_emit("# value_leak mulshift_inline rows skipped: that form carries the constant for d=%u\n",
 DIVISOR_UNDER_TEST);
 return;
 }
 g_leak_index = 0;
 double mul_n = (run_best(chain_leak_mul_narrow, x, ITERS_FORM, SAMPLES) - add_n) / clock_units_per_cycle;
 g_leak_index = 0;
 double mul_w = (run_best(chain_leak_mul_wide, x, ITERS_FORM, SAMPLES) - add_w) / clock_units_per_cycle;
 core_emit("value_leak,mulshift_inline,narrow,%.4f,1.0000,quotients up to 3 bits, the reference stream\n", mul_n);
 core_emit("value_leak,mulshift_inline,wide,%.4f,%.4f,quotients 24 to 28 bits\n", mul_w,
 mul_n > 0 ? mul_w / mul_n : 0.0);
 core_emit("value_leak,mulshift_inline,ratio,%.4f,,wide over narrow\n", mul_n > 0 ? mul_w / mul_n : 0.0);
}

static void block_value_leak(void)
{
 fill_value_leak_streams();

 g_d = divisor_under_test();
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 g_leak_index = 0;

 double add_n = run_best(chain_leak_add_narrow, x, ITERS_FORM, SAMPLES);
 g_leak_index = 0;
 double add_w = run_best(chain_leak_add_wide, x, ITERS_FORM, SAMPLES);
 g_leak_index = 0;
 double div_n = (run_best(chain_leak_div_narrow, x, ITERS_FORM, SAMPLES) - add_n) / clock_units_per_cycle;
 g_leak_index = 0;
 double div_w = (run_best(chain_leak_div_wide, x, ITERS_FORM, SAMPLES) - add_w) / clock_units_per_cycle;
 core_emit("# value_leak controls: add chain narrow %.4f, wide %.4f cycles per operation\n",
 add_n / clock_units_per_cycle, add_w / clock_units_per_cycle);
 core_emit("value_leak,divider,narrow,%.4f,1.0000,quotients up to 3 bits, the reference stream\n", div_n);
 core_emit("value_leak,divider,wide,%.4f,%.4f,quotients 24 to 28 bits\n", div_w,
 div_n > 0 ? div_w / div_n : 0.0);
 core_emit("value_leak,divider,ratio,%.4f,,wide over narrow\n", div_n > 0 ? div_w / div_n : 0.0);
 emit_value_leak_inline(x, add_n, add_w);
}

static void emit_header(void)
{
 core_emit("# refbench: constants derived by gm.py, forms proved over all 2^32 dividends\n");
 core_emit("# arch=%s\n", rb_arch());
 core_emit("# cpu_brand=%s\n", rb_cpu_id());
 rb_pin();
 rb_pmu_open();
 core_emit("# core_sha256=%s\n", RB_CORE_SHA256);
 core_emit("# code_digest=%s\n", RB_CODE_SHA256);
 core_emit("# divisor=%u\n", divisor_under_test());
 rb_flush();
 calibrate();
 core_emit("block,label,param,cycles,cycleadd_only,note\n");
 clock_settle();
 select_magic_for(divisor_under_test());
}

static void sweep_quotient_width(void)
{
 g_d = divisor_under_test();
 g_c = 0u;
 uint32_t x = 0u;
 double mz = cost_of_one_more_division(x, NULL);
 double dz = run_best(chain_divider, x, ITERS_BASE, SAMPLES);
 double az = run_best(ch_add, x, ITERS_BASE, SAMPLES);
 core_emit("quotient_width,quot_width,0,%.4f,%.4f,zero quotient: dividend below the divisor\n",
 mz < 0 ? 0.0 : mz / clock_units_per_cycle, (dz - az) / clock_units_per_cycle);
 for (int w = 2; w <= 30; w += 2) cell("quotient_width", "quot_width", w, (1u << w) + 1u, divisor_under_test());
}

static void sweep_widths(void)
{
 const uint32_t ds[] = {3u, 7u, 8u, 15u, 16u, 31u, 63u, 255u, 1023u, 4095u};
 for (unsigned i = 0; i < sizeof ds / sizeof ds[0]; i++)
 cell("divisor_width", "div_width", (int)ds[i], 1u << 20, ds[i]);
 cell("quotient_width", "quot_width", 30, (1u << 30) + 1u, 3u);
 for (int w = 4; w <= 31; w += 4) {
 uint32_t q = ((1u << w) - 1u) / divisor_under_test();
 cell("dividend_width", "divd_width", w, q, divisor_under_test());
 }
}

static void emit_the_forms(void)
{
 select_magic_for(divisor_under_test());
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 cell_form("divider", chain_divider, x);
 cell_form("listing2_magic_in_memory", chain_mulshift_memory, x);
 if (!divisor_is_seven()) {
 core_emit("# form_latency listing2_magic_inline,li1985 skipped: their bodies carry the derived constant for "
 "d=%u, so a row here would time d=%u's constant, not d=%u's\n",
 DIVISOR_UNDER_TEST, DIVISOR_UNDER_TEST, divisor_under_test());
 }
 if (divisor_is_seven()) {
 cell_form("listing2_magic_inline", chain_mulshift_inline, x);
 }
 if (magic_state.pre) {
 cell_form("listing2_magic_preshrunk", chain_mulshift_preshrunk, x);
 cell_form("fig42_muluh", chain_fig42_muluh, x);
 } else
 core_emit("# form_latency listing2_magic_preshrunk skipped: d=%u is odd, this form needs a "
 "pre-shift\n", divisor_under_test());
 cell_form("mitsunari2026_listing5", chain_magic64_div7, x);
 if (divisor_is_seven()) {
 cell_form("li1985", chain_li1985_approx, x);
 }
 cell_form("add_control", ch_add, x);
}

static void emit_compiler_choice(void)
{
 g_d = divisor_under_test();
 g_c = BASE_ADDEND << DIVIDEND_SHIFT;
 uint32_t x = divisor_under_test() << DIVIDEND_SHIFT;
 double add_t = run_best(ch_add, x, ITERS_FORM, SAMPLES);
 double var = run_best(chain_divider, x, ITERS_FORM, SAMPLES);
 double c7 = run_best(chain_divide_by_7, x, ITERS_FORM, SAMPLES);
 double c8 = run_best(chain_divide_by_8, x, ITERS_FORM, SAMPLES);
 core_emit("compiler_choice,%u,variable,%.4f,%.4f,the divisor is a variable, so the processor's divider runs\n",
 divisor_under_test(), (var - add_t) / clock_units_per_cycle, add_t / clock_units_per_cycle);
 core_emit("compiler_choice,7,literal,%.4f,%.4f,the divisor is the literal 7, so the compiler decides\n",
 (c7 - add_t) / clock_units_per_cycle, add_t / clock_units_per_cycle);
 core_emit("compiler_choice,8,literal,%.4f,%.4f,a power of two: a shift if the compiler is awake\n",
 (c8 - add_t) / clock_units_per_cycle, add_t / clock_units_per_cycle);
 if (divisor_is_seven())
 core_emit("# compiler_choice: literal/variable at 7 = %.2f (below 1.00 means the compiler replaced the "
 "divider)\n", var > 0 ? (c7 - add_t) / (var - add_t) : 0.0);
 else
 core_emit("# compiler_choice: the variable-divisor row is measured at d=%u, the literal rows at their own "
 "literal, so the ratio has no meaning here and is not printed\n", divisor_under_test());
}

static void all_pairs(void)
{
 clock_pair("hidden_add", block_hidden_add);
 clock_pair("control_estimator", block_control_per_instruction);
 clock_pair("two_outputs", block_two_outputs);
 clock_pair("form_throughput", block_form_throughput);
 clock_pair("form_crossover", block_form_crossover);
 clock_pair("constant_divisor_survey", block_constant_divisor_survey);
 clock_pair("value_leak", block_value_leak);
 clock_pair("in_flight", block_in_flight);
 clock_pair("kernel_variants", block_kernel_variants);
 clock_pair("chain_shape", block_chain_shape);
 clock_pair("two_destinations", block_two_destinations);
 clock_pair("isa_forms", block_isa_forms);
 clock_pair("divisor_quotient_grid", block_divisor_quotient_grid);
 clock_pair("edges_64bit", block_edges_64bit);
}

static void counted_blocks(const char *divider_event, const char *divider_count_event)
{
 if (divider_event && block_wanted("divider_busy")) block_divider_busy(divider_event);
 else if (divider_event) core_emit("# divider_busy skipped: not in --blocks=\n");
 else core_emit("# divider_busy skipped: no --divider-event= given, so the divider cannot be counted\n");
 if (block_wanted("instructions_per_chain")) block_instructions_per_chain();
 if (divider_event && divider_count_event && block_wanted("divider_count"))
 block_divider_count(divider_event, divider_count_event);
 else if (divider_event && divider_count_event) core_emit("# divider_count skipped: not in --blocks=\n");
 else if (divider_event) core_emit("# divider_count skipped: no --divider-count-event= given\n");
 else core_emit("# divider_count skipped: no --divider-event= or --divider-count-event= given\n");
}

static unsigned prove_anchor_forms(uint32_t d, uint64_t stride)
{
 if (d != DIVISOR_UNDER_TEST) return 0;
 verify_stride("listing2_magic_inline", form_mulshift_inline, d, stride);
 verify_stride("li1985", form_li1985_div7_approx, d, stride);
 return 1;
}

static void prove_the_forms(int do_verify)
{
 if (!do_verify) {
 core_emit("# form_exactness skipped by --no-verify: no form below is proved on this machine\n");
 return;
 }
 const uint64_t stride = RB_VERIFY_STRIDE;
 if (stride != 1)
 core_emit("# form_exactness samples every %llu-th dividend on this host: the exhaustion does not fit in one run here\n",
 (unsigned long long)stride);
 const uint32_t tested = divisor_under_test();
 unsigned proved = 0, li_proved = 0;
 for (unsigned row = 0; row < RB_GM_COUNT; row++) {
 const uint32_t d = rb_gm_table[row].divisor;
 select_magic_for(d);
 verify_stride("divider", f_divider, d, stride);
 verify_stride("listing2_magic_in_memory", form_mulshift_memory, d, stride);
 if (magic_state.pre) {
 verify_stride("listing2_magic_preshrunk", form_mulshift_preshrunk, d, stride);
 verify_stride("fig42_muluh", form_fig42_muluh, d, stride);
 }
 verify_stride("mitsunari2026_listing5", form_magic64_div7, d, stride);
 proved++;
 li_proved += prove_anchor_forms(d, stride);
 }
 select_magic_for(tested);
 core_emit("# form_exactness proved %u divisor(s) for the derived forms and %u for the Li 1985 routine, "
 "which holds for d=%u alone\n", proved, li_proved, DIVISOR_UNDER_TEST);
}

int rb_run(const struct rb_opts *opts)
{
 const int do_verify = opts ? opts->do_verify : 1;
 const char *divider_event = opts ? opts->divider_event : NULL;
 const char *divider_count_event = opts ? opts->divider_count_event : NULL;
 const uint32_t divisor = (opts && opts->divisor) ? opts->divisor : DIVISOR_UNDER_TEST;
 block_selection_set(opts ? opts->blocks : NULL);
 divisor_set(divisor);
 emit_header();
 sweep_quotient_width();
 sweep_widths();
 emit_the_forms();
 emit_compiler_choice();
 all_pairs();
 counted_blocks(divider_event, divider_count_event);
 prove_the_forms(do_verify);
 core_emit("# done\n");
 return 0;
}
