#!/bin/sh
set -e

TARGET="${1:-esp32c3}"
case "$TARGET" in
    esp32c3) PORT_DEFAULT=/dev/ttyACM1 ;;
    esp32s3) PORT_DEFAULT=/dev/ttyACM0 ;;
    *) echo "usage: $0 <esp32c3|esp32s3> [--port /dev/ttyACMn]" >&2; exit 2 ;;
esac
PORT="$PORT_DEFAULT"
if [ "${2:-}" = "--port" ]; then PORT="$3"; fi

HERE=$(cd "$(dirname "$0")/.." && pwd)
IMAGE="${IDF_IMAGE:-9a0d68e87032}"
BUILD="build-$TARGET"
LOG="$HERE/core/hosts/esp32/capture-$TARGET.log"
NAME="refbench-monitor-$TARGET"
now() { date +%s; }

t0=$(now)
echo "== $TARGET: build directory $BUILD"
rm -f "$HERE/core/hosts/esp32/sdkconfig" "$HERE/core/hosts/esp32/sdkconfig.old"
extra=""
[ -n "${ONLY:-}" ] && extra="-DCMAKE_C_FLAGS=-DRB_ONLY_BLOCKS=$ONLY"
cmd="idf.py $extra -B $BUILD set-target $TARGET && idf.py $extra -B $BUILD build"
build_log=$(mktemp); trap 'rm -f "$build_log"' EXIT
docker run --rm -v "$HERE:/project" -w /project/core/hosts/esp32 "$IMAGE" \
    bash -lc "$cmd" > "$build_log" 2>&1
if ! grep -q "Project build complete" "$build_log"; then
    echo "REFUSED: the build failed; nothing is flashed, so the board keeps the previous image" >&2
    grep -E "error:|undefined reference|ninja: build stopped" "$build_log" | head -5 >&2
    echo "         full log: $HERE/../core/hosts/esp32/$BUILD/log/" >&2
    exit 3
fi
grep -E "error:|Generated .*refbench_esp.bin" "$build_log" | tail -2
t1=$(now)

echo "== $TARGET: flash on $PORT"
docker run --rm --device="$PORT" -v "$HERE:/project" -w /project/core/hosts/esp32 "$IMAGE" \
    bash -lc "idf.py -B $BUILD -p $PORT flash" 2>&1 | grep -E "Hash of data verified|error" | tail -1
t2=$(now)

echo "== $TARGET: capture (stops when the run prints its last line)"
: > "$LOG"
docker rm -f "$NAME" >/dev/null 2>&1 || true
ONLY=${ONLY:-}
docker run --rm --name "$NAME" --device="$PORT" -v "$HERE:/project" -w /project/core/hosts/esp32 \
    "$IMAGE" bash -lc "timeout 1500 idf.py -B $BUILD -p $PORT monitor" >> "$LOG" 2>&1 &
waited=0
while [ "$waited" -lt 1500 ]; do
    sleep 2; waited=$((waited + 2))
    grep -q '^# done' "$LOG" && { sleep 2; break; }
    docker inspect -f '{{.State.Running}}' "$NAME" 2>/dev/null | grep -q true || break
done
docker rm -f "$NAME" >/dev/null 2>&1 || true
t3=$(now)

want=$(python3 "$HERE/tools/core_stamp.py" "$HERE/core")
got=$(grep -m1 '^# core_sha256=' "$LOG" | sed 's/^# core_sha256=//' | tr -d '\r\n ')
if [ "$got" != "$want" ]; then
    echo "REFUSED: the capture reports core_sha256=$got, the tree has $want" >&2
    echo "         the build directory was not reconfigured; remove $HERE/core/hosts/esp32/$BUILD and run again" >&2
    exit 3
fi
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUT="$HERE/bench/captures/${TARGET}_${STAMP}_refbench.csv"
if grep -q 'Guru Meditation\|panicked\|Stack protection fault' "$LOG"; then
    echo "REFUSED: the board reported a crash; the log carries a fault, not a measurement" >&2
    exit 3
fi
if ! grep -q '^# done' "$LOG"; then
    echo "REFUSED: the capture has no completion line; the run did not finish" >&2
    exit 3
fi
if [ -n "${ONLY:-}" ]; then
    rm -f "$OUT"
    echo "== $TARGET: PROBE of blocks '$ONLY' - not filed in refbench/run/, the log is $LOG"
    echo "== $TARGET: build $((t1 - t0)) s, flash $((t2 - t1)) s, capture $((t3 - t2)) s, total $((t3 - t0)) s"
    exit 0
fi
tr -d '\r' < "$LOG" > "$OUT"
rows=$(grep -cE '^(quotient_width|divisor_width|dividend_width|form_latency|form_exactness|control_estimator|hidden_add|two_outputs|in_flight|divider_busy|chain_shape|chain_shape_trace|kernel_variants|divisor_quotient_grid|edges_64bit|compiler_choice),' "$LOG" || true)
echo "== $TARGET: capture filed as $(basename "$OUT")"
echo "== $TARGET: $(grep -c '^# done' "$LOG" || true) completion line(s), $rows measured rows, log $LOG"
echo "== $TARGET: build $((t1 - t0)) s, flash $((t2 - t1)) s, capture $((t3 - t2)) s, total $((t3 - t0)) s"
