#ifndef RB_CLOCK_H
#define RB_CLOCK_H

const char *drift_verdict(double drift);
void clock_settle(void);
void clock_pair(const char *block, void (*fn)(void));

#endif
