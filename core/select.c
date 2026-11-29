#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "params.h"
#include "refbench.h"
#include "emit.h"
#include "measure.h"
#include "select.h"

static const char *g_block_filter;
static uint32_t g_divisor;

void divisor_set(uint32_t d) { g_divisor = d; }
uint32_t divisor_under_test(void) { return g_divisor; }

void block_selection_set(const char *comma_list) { g_block_filter = comma_list; }

int block_wanted(const char *name)
{
 if (!g_block_filter || !*g_block_filter) return 1;
 const char *cursor = g_block_filter;
 size_t wanted = strlen(name);
 while (*cursor) {
 const char *comma = strchr(cursor, ',');
 size_t segment = comma ? (size_t)(comma - cursor) : strlen(cursor);
 if (segment == wanted && !strncmp(cursor, name, wanted)) return 1;
 if (!comma) break;
 cursor = comma + 1;
 }
 return 0;
}

void select_magic_for(uint32_t d)
{
 g_divisor = d;
 for (unsigned row = 0; row < RB_GM_COUNT; row++) {
 if (rb_gm_table[row].divisor != d) continue;
 rb_set_magic(rb_gm_table[row].multiplier_32_shifted, rb_gm_table[row].shift_twice,
 rb_gm_table[row].multiplier_magic64);
 magic_state.pre = rb_gm_table[row].pre_shift;
 magic_state.pml = rb_gm_table[row].preshrunk_multiplier;
 magic_state.psh = rb_gm_table[row].preshrunk_shift;
 magic_state.pml64 = (uint64_t)rb_gm_table[row].preshrunk_multiplier << 32;
 return;
 }
 core_emit("# FATAL no derived constants for d=%u; add it to gen_params.py\n", d);
 exit(2);
}

int bits_of(unsigned value)
{
 int written = 0;
 while (value) { written++; value >>= 1; }
 return written;
}

int word_hex(const char *text, uint64_t *out)
{
 char *end = NULL;
 const char *digits = (text[0] == '0' && (text[1] == 'x' || text[1] == 'X')) ? text + 2 : text;
 unsigned long long parsed = strtoull(digits, &end, 16);
 if (end == digits || *end != '\0') return 0;
 *out = parsed;
 return 1;
}
