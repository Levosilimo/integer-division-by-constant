#ifndef REFBENCH_PARAMS_H
#define REFBENCH_PARAMS_H

#include <stdint.h>

struct rb_gm {
    uint32_t divisor;
    uint32_t multiplier_bits;
    uint64_t multiplier_64;
    uint32_t multiplier_32_shifted;
    uint32_t shift_twice;
    uint64_t multiplier_magic64;
    int      needs_correction;
    uint32_t pre_shift;
    uint32_t preshrunk_multiplier;
    uint32_t preshrunk_shift;
};

static const struct rb_gm rb_gm_table[] = {
    {3, 34, 0x155555556ULL, 0x55555556, 1, 0x5555555580000000ULL, 1, 0, 0x0, 0},  
    {5, 35, 0x19999999aULL, 0x9999999a, 2, 0x3333333340000000ULL, 1, 0, 0x0, 0},  
    {7, 35, 0x124924925ULL, 0x24924925, 2, 0x24924924a0000000ULL, 1, 0, 0x0, 0},  
    {9, 36, 0x1c71c71c8ULL, 0xc71c71c8, 3, 0x1c71c71c80000000ULL, 1, 0, 0x0, 0},  
    {11, 36, 0x1745d1746ULL, 0x745d1746, 3, 0x1745d17460000000ULL, 1, 0, 0x0, 0},  
    {13, 36, 0x13b13b13cULL, 0x3b13b13c, 3, 0x13b13b13c0000000ULL, 1, 0, 0x0, 0},  
    {14, 36, 0x124924925ULL, 0x24924925, 3, 0x1249249250000000ULL, 1, 1, 0x92492493, 34},  
    {19, 37, 0x1af286bcbULL, 0xaf286bcb, 4, 0x0d79435e58000000ULL, 1, 0, 0x0, 0},  
    {22, 37, 0x1745d1746ULL, 0x745d1746, 4, 0x0ba2e8ba30000000ULL, 1, 1, 0xba2e8ba3, 35},  
    {25, 37, 0x147ae147bULL, 0x47ae147b, 4, 0x0a3d70a3d8000000ULL, 1, 0, 0x0, 0},  
    {28, 37, 0x124924925ULL, 0x24924925, 4, 0x0924924928000000ULL, 1, 2, 0x4924924a, 33},  
    {107, 39, 0x1323e34a3ULL, 0x323e34a3, 6, 0x02647c6946000000ULL, 1, 0, 0x0, 0},  
    {1009, 42, 0x103ce4585ULL, 0x3ce4585, 9, 0x0040f39161400000ULL, 1, 0, 0x0, 0},  
};

#define RB_GM_COUNT (sizeof rb_gm_table / sizeof rb_gm_table[0])

#endif
