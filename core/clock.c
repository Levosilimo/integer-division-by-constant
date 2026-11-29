#include <math.h>
#include <string.h>
#include <unistd.h>

#include "refbench.h"
#include "emit.h"
#include "clock.h"

#define CLOCK_RETRY_MAX 3
#define THROTTLE_DRIFT_PCT (-1.0)
#define RAMP_DRIFT_PCT 5.0
#define STEADY_TOLERANCE_PCT 0.01
#define SETTLE_STEP_MS 100
#define SETTLE_LIMIT_MS 5000
#define SETTLE_CONFIRMATIONS 3

const char *drift_verdict(double drift)
{
 if (drift < THROTTLE_DRIFT_PCT) return "throttled";
 if (drift > RAMP_DRIFT_PCT) return "ramping";
 return "steady";
}

static void clock_report(const char *block, struct rb_clocks *before, struct rb_clocks *after,
 const char *verdict, double drift, int attempt)
{
 if (!strcmp(verdict, "unknown")) {
 core_emit("# clock block=%s unknown: this host cannot see its own clock\n", block);
 return;
 }
 core_emit("# clock block=%s start_mhz=%.1f end_mhz=%.1f drift_pct=%+.2f start_c=%.1f end_c=%.1f "
 "verdict=%s attempt=%d\n",
 block, before->mhz, after->mhz, drift, before->temp_c, after->temp_c, verdict, attempt);
}

void clock_settle(void)
{
 struct rb_clocks prev = {0, 0, 0}, now = {0, 0, 0};
 rb_clocks_now(&prev);
 if (!prev.have || prev.mhz <= 0.0) {
 core_emit("# clock settle: unknown, this host cannot see its own clock\n");
 return;
 }
 int stable = 0, waited = 0;
 while (waited < SETTLE_LIMIT_MS) {
 usleep(SETTLE_STEP_MS * 1000);
 waited += SETTLE_STEP_MS;
 rb_clocks_now(&now);
 if (!now.have || now.mhz <= 0.0) break;
 if (fabs(now.mhz - prev.mhz) <= STEADY_TOLERANCE_PCT * prev.mhz) { if (++stable >= SETTLE_CONFIRMATIONS) break; } else { stable = 0; }
 prev = now;
 }
 core_emit("# clock settle: %.1f MHz after %d ms (%s)\n", prev.mhz, waited,
 stable >= SETTLE_CONFIRMATIONS ? "settled" : "still moving when the wait ran out");
}

void clock_pair(const char *block, void (*fn)(void))
{
 struct rb_clocks before = {0, 0, 0}, after = {0, 0, 0};
 int attempt = 0;
 const char *verdict = "unknown";
 double drift = 0.0;

 for (attempt = 1; attempt <= CLOCK_RETRY_MAX; attempt++) {
 rb_clocks_now(&before);
 int measurable = before.have && before.mhz > 0.0;
 core_capture_begin();
 fn();
 core_capture_end();
 rb_clocks_now(&after);
 if (!measurable || !after.have || after.mhz <= 0.0) { verdict = "unknown"; break; }
 drift = 100.0 * (after.mhz - before.mhz) / before.mhz;
 verdict = drift_verdict(drift);
 if (!strcmp(verdict, "steady") || attempt == CLOCK_RETRY_MAX) break;
 core_emit("# retry block=%s attempt=%d drift_pct=%+.2f verdict=%s: the rows of this attempt are dropped\n",
 block, attempt, drift, verdict);
 core_capture_discard();
 }
 core_capture_flush();
 clock_report(block, &before, &after, verdict, drift, attempt);
}
