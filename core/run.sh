#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
HOST=${HOST:-posix}
BIN=${BIN:-$HERE/out/$HOST}
BUILD="python3 $HERE/../tools/build.py"
SHA=$($BUILD --digest "$HERE")
CODE_SHA=$(python3 "$HERE/../tools/asm_hash.py" "$HERE" 2>/dev/null || echo none)

case $HOST in
    posix)  ARCH=x86 ;;
    riscv)  ARCH=riscv ;;
    xenon)  ARCH=powerpc ;;
    esp32)  printf "esp32 builds through ESP-IDF: hosts/esp32, idf.py set-target\n" >&2; exit 2 ;;
    *)      printf 'no such host: %s (posix, riscv, xenon, esp32)\n' "$HOST" >&2; exit 2 ;;
esac

mkdir -p "$(dirname "$BIN")"
$BUILD --cc "$HERE" --host "$HOST" \
   --define "RB_CORE_SHA256=\"$SHA\"" --define "RB_CODE_SHA256=\"$CODE_SHA\"" \
   --define "RB_ALT=${ALT:-RB_ALT_PERF}" --define "RB_ALT_EVENT_FROM_CPUID=${ALT_CPUID:-1}" \
   --define "RB_INST=${INST:-RB_INST_PERF}" \
   -- "$BIN" | sh

OPTS=""
[ "${VERIFY:-0}" = "1" ] || OPTS="--no-verify"
[ -n "${BLOCKS:-}" ] && OPTS="$OPTS --blocks=$BLOCKS"
[ -n "${EVENT:-}" ] && OPTS="$OPTS --divider-event=$EVENT"
[ -n "${COUNT_EVENT:-}" ] && OPTS="$OPTS --divider-count-event=$COUNT_EVENT"

if [ -n "${OUT:-}" ]; then
    {
        printf '# hostname=%s\n' "$(uname -n)"
        printf '# load_at_start=%s\n' "$(cut -d" " -f1-3 /proc/loadavg 2>/dev/null)"
        printf '# compiler=%s\n' "$(cc --version | head -1)"
        printf '# compile_flags=%s\n' "$($BUILD --flags)"
        printf '# divider_event=%s\n' "${EVENT:-none}"
        printf '# divider_count_event=%s\n' "${COUNT_EVENT:-none}"
        printf '# started=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } > "$OUT"
    "$BIN" $OPTS >> "$OUT"
    printf '# finished=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$OUT"
else
    exec "$BIN" $OPTS
fi
