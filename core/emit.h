#ifndef RB_EMIT_H
#define RB_EMIT_H

void core_emit(const char *fmt, ...);

void core_capture_begin(void);
void core_capture_end(void);
void core_capture_discard(void);
void core_capture_flush(void);

#endif
