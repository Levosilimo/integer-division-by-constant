#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#include "refbench.h"
#include "emit.h"

static char capture_buf[16384];
static size_t capture_used;
static int capturing;

void core_capture_flush(void)
{
 capture_buf[capture_used < sizeof capture_buf ? capture_used : sizeof capture_buf - 1] = 0;
 if (capture_used) rb_emit("%s", capture_buf);
 capture_used = 0;
}

void core_capture_begin(void) { capturing = 1; }
void core_capture_end(void) { capturing = 0; }
void core_capture_discard(void) { capture_used = 0; }

void core_emit(const char *fmt, ...)
{
 static char line[512];
 va_list ap;
 va_start(ap, fmt);
 int written = vsnprintf(line, sizeof line, fmt, ap);
 va_end(ap);
 if (written < 0) return;
 if (!capturing) { rb_emit("%s", line); return; }
 if (capture_used + (size_t)written + 1 >= sizeof capture_buf) {
 core_capture_flush();
 capturing = 0;
 rb_emit("# FATAL the block's output overran %zu bytes; the rows below are unfiltered\n", sizeof capture_buf);
 }
 memcpy(capture_buf + capture_used, line, (size_t)written);
 capture_used += (size_t)written;
}
