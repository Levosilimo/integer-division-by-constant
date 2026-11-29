#!/bin/sh
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
BENCH=$(cd "$HERE/.." && pwd)
CORE=$(cd "$BENCH/../core" && pwd)
OUT=${1:?usage: make_payload.sh <outdir>}
ROOT="$OUT"
CORESHA=$(python3 "$CORE/../tools/build.py" --digest "$CORE")
STAMP=$(date -u +%Y%m%dT%H%M%SZ)

rm -rf "$OUT"
mkdir -p "$ROOT/opt/refbench/bin" "$ROOT/opt/refbench/scripts" "$ROOT/opt/refbench/core/hosts" \
         "$ROOT/opt/refbench/core/common" "$ROOT/opt/refbench/bench/captures"

python3 "$CORE/../tools/build.py" --cc "$CORE" --host posix --static \
   --define "RB_CORE_SHA256=\"$CORESHA\"" \
   --define RB_ALT=RB_ALT_PERF --define RB_ALT_EVENT_FROM_CPUID=1 --define RB_INST=RB_INST_PERF \
   -- "$ROOT/opt/refbench/bin/refbench" | sh
cp "$BENCH/capture_machine.sh" "$BENCH/run_refbench.sh" \
   "$BENCH/prepare_machine.sh" "$BENCH/publish_capture.sh" "$BENCH/http.sh" \
   "$ROOT/opt/refbench/scripts/"
cp "$CORE/blocks.c" "$CORE/measure.c" "$CORE/clock.c" "$CORE/emit.c" "$CORE/select.c" \
   "$CORE/refbench.h" "$CORE/params.h" "$CORE/measure.h" "$CORE/clock.h" "$CORE/emit.h" "$CORE/select.h" \
   "$ROOT/opt/refbench/core/"
cp "$CORE/hosts/posix.c" "$CORE/hosts/riscv.c" "$CORE/hosts/xenon.c" "$ROOT/opt/refbench/core/hosts/"
mkdir -p "$ROOT/opt/refbench/tools"
cp "$CORE/../tools/build.py" "$CORE/../tools/core_stamp.py" "$CORE/../tools/asm_hash.py" \
   "$ROOT/opt/refbench/tools/"
cp "$CORE/common/events.c" "$CORE/common/events.h" "$CORE/common/divider_events.h" \
   "$ROOT/opt/refbench/core/common/"
cp "$HERE/netmenu.sh" "$HERE/refbench-live.sh" "$ROOT/opt/refbench/"

commit=$(git -C "$BENCH" rev-parse --short HEAD 2>/dev/null || echo unknown)
if [ -n "$(git -C "$BENCH" status --porcelain --untracked-files=no 2>/dev/null)" ]; then dirty=1; else dirty=0; fi
toolchain=$(cc --version 2>/dev/null | head -1)
cat > "$ROOT/opt/refbench/VERSION" <<VER
commit=$commit
dirty=$dirty
core_sha256=$CORESHA
built=$STAMP
toolchain=$toolchain
VER
printf 'refbench live\ncore  %s\nstamp %s\n' "$CORESHA" "$STAMP" > "$ROOT/opt/refbench/IMAGE"

ENVF=${COLLECTOR_ENV:-}
if [ -z "$ENVF" ]; then
    for cand in "${HOME:-/root}/.config/arch-bench/collector.env" \
                "$(getent passwd "${SUDO_USER:-$(id -un)}" 2>/dev/null | cut -d: -f6)/.config/arch-bench/collector.env"; do
        if [ -n "$cand" ] && [ -f "$cand" ]; then ENVF=$cand; break; fi
    done
fi
[ -f "$ENVF" ] || { echo "no $ENVF: the payload would have no collector address" >&2; exit 1; }
install -m 600 "$ENVF" "$ROOT/opt/refbench/capture.env"

( cd "$ROOT/opt/refbench" && find . -type f ! -name MANIFEST.sha256 | LC_ALL=C sort | xargs sha256sum ) \
    > "$ROOT/opt/refbench/MANIFEST.sha256"

printf 'The payload is in %s\n  core   %s\n  stamp  %s\n' "$ROOT" "$CORE" "$STAMP"
