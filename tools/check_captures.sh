#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CORE=$ROOT/core
CAPS=$ROOT/bench/captures
fail=0

say() { printf '   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=1; }

SHA=$(python3 "$ROOT/tools/build.py" --digest "$CORE")
say "the measurement code is $SHA"

if [ ! -d "$CAPS" ]; then
    bad "no captures directory at bench/captures"
    exit 1
fi

current=0
current_stale=0
archived=0
misfiled=0
unfinished=0

for f in $(find "$CAPS" -maxdepth 1 -name '*_refbench.csv' | sort); do
    current=$((current + 1))
    got=$(grep -m1 '^# core_sha256=' "$f" | cut -d= -f2)
    if [ "$got" != "$SHA" ]; then
        current_stale=$((current_stale + 1))
        say "stale: $(basename "$f") carries ${got%${got#???????}} and the tree is ${SHA%${SHA#???????}}"
    fi
    if ! grep -q '^# done' "$f"; then
        unfinished=$((unfinished + 1))
        say "unfinished: $(basename "$f") has no '# done' line, so it was captured or committed mid-run"
    fi
done

for f in $(find "$CAPS/incomplete" -mindepth 1 -name '*_refbench.csv' 2>/dev/null | sort); do
    if grep -q '^# done' "$f"; then
        misfiled=$((misfiled + 1))
        say "misfiled: $(basename "$f") sits in incomplete/ but carries a '# done' line"
    fi
done

for f in $(find "$CAPS/archive-previous-core" -mindepth 2 -name '*_refbench.csv' 2>/dev/null | sort); do
    archived=$((archived + 1))
    dir=$(basename "$(dirname "$f")")
    got=$(grep -m1 '^# core_sha256=' "$f" | cut -d= -f2)
    case "$got" in
        "$dir"*) ;;
        *)
            misfiled=$((misfiled + 1))
            say "misfiled: $(basename "$f") sits under $dir but carries ${got%${got#???????}}"
            ;;
    esac
done

say "$current capture(s) on this build, $current_stale stale, $unfinished unfinished; $archived archived, $misfiled misfiled"

if [ "$current" -eq 0 ]; then
    bad "no current capture at all: every number in the paper then comes from a build nothing re-tested"
fi
if [ "$current_stale" -gt 0 ]; then
    bad "a capture from another build is a number from another instrument: re-take it or archive it"
fi
if [ "$misfiled" -gt 0 ]; then
    bad "an archived capture must sit under the hash it carries"
fi
if [ "$unfinished" -gt 0 ]; then
    bad "a capture with no '# done' was read or committed before the run ended, so its last rows are missing"
fi
exit "$fail"
