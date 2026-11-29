#!/bin/sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 2
fail=0

say() { printf '   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=1; }

CORES="blocks.c measure.c clock.c emit.c select.c"
HEADERS="refbench.h params.h measure.h clock.h emit.h select.h"
COMMON="events.c events.h divider_events.h"
HOSTS="posix.c riscv.c xenon.c"

for f in $CORES $HEADERS; do [ -f "core/$f" ] || bad "core/$f is missing"; done
for f in $COMMON; do [ -f "core/common/$f" ] || bad "core/common/$f is missing"; done
for f in $HOSTS; do [ -f "core/hosts/$f" ] || bad "core/hosts/$f is missing"; done

for script in bench/live/make_payload.sh bench/collect_refbench.sh bench/esp_capture.sh; do
    [ -f "$script" ] || { bad "$script is missing"; continue; }
    if grep -q '\-v "\$HERE:/project"' "$script"; then
        say "transfers by mounting the project: $script"
        continue
    fi
    missing=""
    for name in $COMMON; do
        grep -q "common/$name" "$script" || missing="$missing common/$name"
    done
    for name in $CORES $HEADERS; do
        grep -q "\$CORE/$name\|\$root/core/$name\|core/$name" "$script" || missing="$missing core/$name"
    done
    for name in $HOSTS; do
        grep -q "hosts/$name" "$script" || missing="$missing core/hosts/$name"
    done
    for helper in tools/build.py tools/core_stamp.py tools/asm_hash.py; do
        grep -q "$helper" "$script" || missing="$missing $helper"
    done
    if [ -n "$missing" ]; then
        bad "$script does not transfer:$missing"
        say "     a file the core includes that does not travel is a compile error on the remote machine,"
        say "     which reads as a broken target rather than a broken copy"
    else
        say "transfers everything: $script"
    fi
done

for script in $(ls bench/*.sh bench/*/*.sh core/*.sh tools/*.sh 2>/dev/null); do
    code=$(sed 's/#.*//' "$script")
    if printf '%s\n' "$code" | grep -q "sha256sum" \
       && printf '%s\n' "$code" | grep -q "blocks\.c" \
       && ! printf '%s\n' "$code" | grep -q "core_stamp\.py"; then
        bad "$script computes the stamp itself instead of asking tools/core_stamp.py"
    fi
done

[ "$fail" = 0 ] && say "every transfer list covers the core" || true
exit "$fail"
