#ifndef RB_SELECT_H
#define RB_SELECT_H

#include "params.h"

void block_selection_set(const char *comma_list);
int block_wanted(const char *name);
void select_magic_for(uint32_t d);
uint32_t divisor_under_test(void);
void divisor_set(uint32_t d);
int bits_of(unsigned v);
int word_hex(const char *text, uint64_t *out);

#endif
