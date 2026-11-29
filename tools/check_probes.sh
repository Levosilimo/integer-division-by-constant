#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PROBES=$ROOT/bench/probes
fail=0

say() { printf '   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=1; }

if [ ! -d "$PROBES" ]; then bad "no bench/probes"; exit 1; fi

for d in "$PROBES"/*/; do
    name=$(basename "$d")
    for need in PIN QUESTION.md run.sh; do
        [ -e "$d/$need" ] || bad "$name has no $need"
    done
    if [ -f "$d/run.sh" ] && printf '%s' "$(cat "$d/run.sh" 2>/dev/null)" | grep -qE '\bexp[0-9]'; then
        bad "$name still names a numbered experiment directory"
    fi
    runs=$(ls -d "$d"/out/*/ 2>/dev/null | wc -l)
    say "$name: $runs run(s)"
    if [ "$runs" -eq 0 ]; then
        bad "$name has no run, so it is an instrument nobody has used since it moved"
    fi
done
exit "$fail"
