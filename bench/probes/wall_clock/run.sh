#!/bin/sh
set -eu
BB=${1:?usage: measure.sh <binary> <label>}
LABEL=${2:?usage: measure.sh <binary> <label>}
case "$BB" in /*) ;; *) BB=$(pwd)/$BB ;; esac
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TMPROOT=${TMPROOT:-/var/tmp}
WORK=$(mktemp -d -p "$TMPROOT")
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1

now_ns() { date +%s%N; }
median() { sort -n | awk '{v[NR]=$1} END{print (NR%2)?v[(NR+1)/2]:(v[NR/2]+v[NR/2+1])/2}'; }

"$BB" dd if=/dev/zero of=data.bin bs=1M count=5 status=none

run_arith() {
    i=0; while [ $i -lt 4000 ]; do : $((i / 7)) $((i / 60)) $((i % 97)) $((i * 7919 / 7)); i=$((i + 1)); done >/dev/null
}
run_work()  { BB="$BB" "$BB" sh "$HERE/workload.sh" >/dev/null 2>&1; }
run_md5()   { "$BB" md5sum data.bin >/dev/null; }

RUNSELF="$HERE/$(basename -- "$0")"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUTDIR="$HERE/out/$STAMP"
mkdir -p "$OUTDIR"
GOV=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo absent)
{
    echo "run_sha256,$(sha256sum "$RUNSELF" | cut -d' ' -f1)"
    echo "run_path,run.sh"
    echo "probe,wall_clock"
    echo "started,$STAMP"
    echo "binary,$(basename "$BB")"
    echo "binary_sha256,$(sha256sum "$BB" | cut -d' ' -f1)"
    echo "label,$LABEL"
    echo "governor,$GOV"
    echo "pin,cpu0"
    echo "repeats,5"
    echo "host,$(uname -m)"
} > "$OUTDIR/passport.txt"
[ "$GOV" = "performance" ] || echo "run: governor is '$GOV', not 'performance' - the cells are not comparable" >&2

for w in arith work md5; do
    ts=""
    for r in 1 2 3 4 5; do
        t0=$(now_ns)
        "run_$w"
        t1=$(now_ns)
        ts="$ts $(( (t1 - t0) / 1000000 ))"
    done
    med=$(printf '%s\n' $ts | median)
    echo "T,$LABEL,$w,$med,$(printf '%s' $ts | tr ' ' '/')"
done > "$OUTDIR/e48_tune_e2e.csv"

if ! command -v perf >/dev/null 2>&1 && command -v valgrind >/dev/null 2>&1; then
    vg_out="$OUTDIR/callgrind.$LABEL.out"
    TMPDIR="$OUTDIR" valgrind --tool=callgrind --vgdb=no --callgrind-out-file="$vg_out" \
        "$BB" md5sum data.bin >/dev/null 2>&1 || true
    icount=$(awk '/^summary:/ {print $2; exit}' "$vg_out" 2>/dev/null)
    vg_ver=$(valgrind --version 2>/dev/null | tr -d ' ')
    echo "counter,callgrind,$vg_ver" >> "$OUTDIR/passport.txt"
    if [ -n "${icount:-}" ]; then
        echo "I,$LABEL,md5,$icount"
    else
        echo "I,$LABEL,md5,skipped: callgrind produced no total"
    fi >> "$OUTDIR/e48_tune_e2e.csv"
    rm -f "$vg_out"
elif perf stat -e instructions true >/dev/null 2>&1; then
    echo "counter,perf,$(perf --version 2>/dev/null | awk '{print $3}')" >> "$OUTDIR/passport.txt"
    icount=$(perf stat -e instructions -x, "$BB" md5sum data.bin 2>&1 >/dev/null \
                | awk -F, '$3=="instructions"{print $1}' | tr -d ' ')
    if [ -n "${icount:-}" ]; then
        echo "I,$LABEL,md5,$icount" >> "$OUTDIR/e48_tune_e2e.csv"
    else
        echo "I,$LABEL,md5,skipped: perf reported no instruction count" >> "$OUTDIR/e48_tune_e2e.csv"
    fi
else
    echo "I,$LABEL,md5,skipped: neither perf nor valgrind is installed" >> "$OUTDIR/e48_tune_e2e.csv"
fi

cat "$OUTDIR/passport.txt"
echo "wrote $OUTDIR"
