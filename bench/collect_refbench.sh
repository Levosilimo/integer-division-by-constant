#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
bench=$here
root=$(dirname "$bench")

target=${1:-}
case "$target" in
    ""|-*)
        echo "usage: sh bench/collect_refbench.sh <ssh-target> [--no-verify] [--divisor=N]" >&2
        echo "  e.g. sh bench/collect_refbench.sh pi --divisor=14" >&2
        exit 2
        ;;
esac
shift || true
mode=""
divisor_arg=""
for arg in "$@"; do
    case "$arg" in
        --no-verify) mode="--no-verify" ;;
        --divisor=*) divisor_arg="$divisor_arg --divisor=${arg#--divisor=}" ;;
        --divisor) shift; divisor_arg="$divisor_arg --divisor=${1:-7}" ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done

remote=rb-refbench
echo "== $target: copying the reference benchmark"
ssh "$target" "mkdir -p $remote/core/common $remote/core/hosts $remote/scripts $remote/tools"
scp -q "$root/core/blocks.c" "$root/core/measure.c" "$root/core/clock.c" \
       "$root/core/emit.c" "$root/core/select.c" \
       "$root/core/refbench.h" "$root/core/params.h" "$root/core/measure.h" \
       "$root/core/clock.h" "$root/core/emit.h" "$root/core/select.h" "$target:$remote/core/"
scp -q "$root/core/hosts/posix.c" "$root/core/hosts/riscv.c" "$root/core/hosts/xenon.c" \
    "$target:$remote/core/hosts/"
scp -q "$root/core/common/events.c" "$root/core/common/events.h" \
       "$root/core/common/divider_events.h" "$target:$remote/core/common/"

scp -q "$bench/run_refbench.sh" "$bench/prepare_machine.sh" "$target:$remote/scripts/"
scp -q "$root/tools/build.py" "$root/tools/core_stamp.py" "$root/tools/asm_hash.py" \
    "$target:$remote/tools/"

prepared=""
cleanup() {
    if [ -n "$prepared" ]; then
        echo "== $target: putting the machine back"
        if [ -n "${REFBENCH_SUDO_PASS:-}" ]; then
            printf '%s\n' "$REFBENCH_SUDO_PASS" | \
                ssh "$target" "cd $remote && sudo -S -p '' sh scripts/prepare_machine.sh --restore" 2>&1 | tail -2
        else
            ssh "$target" "cd $remote && sudo -n sh scripts/prepare_machine.sh --restore" 2>&1 | tail -2
        fi || \
            ssh "$target" "cd $remote && sh scripts/prepare_machine.sh --restore" 2>&1 | tail -2 || \
            echo "   could not restore: run 'cd $remote && sh scripts/prepare_machine.sh --restore' by hand"
    fi
}
trap cleanup EXIT INT TERM

echo "== $target: preparing the machine"
if [ -n "${REFBENCH_SUDO_PASS:-}" ]; then
    prep_out=$(printf '%s\n' "$REFBENCH_SUDO_PASS" | \
        ssh "$target" "cd $remote && sudo -S -p '' sh scripts/prepare_machine.sh" 2>&1)
else
    prep_out=$(ssh "$target" "cd $remote && { sudo -n sh scripts/prepare_machine.sh 2>&1 || sh scripts/prepare_machine.sh 2>&1; }" 2>&1)
fi
prepared=yes
verdict=$(printf '%s\n' "$prep_out" | grep -m1 '^# machine_prep=' || true)
denied=$(printf '%s\n' "$prep_out" | grep -m1 '^denied knobs:' || true)
if [ -z "$verdict" ]; then
    echo "   REFUSED: prepare_machine.sh printed no verdict - without it the capture says nothing about the clock" >&2
    exit 1
fi
printf '%s\n' "$verdict" | sed 's/^# /   /'
if [ -n "$denied" ]; then printf '   %s\n' "$denied"; fi
if ! printf '%s' "$verdict" | grep -q 'hold_verdict:held'; then
    echo "   REFUSED: the clock did not hold (${verdict##*hold_verdict:}) - every time-derived cell from this machine" >&2
    echo "   would describe the firmware's reaction to load rather than the divider" >&2
    exit 1
fi

echo "== $target: building and running"
out=$(ssh "$target" "cd $remote && sh scripts/run_refbench.sh ${mode} --prep-verdict='$verdict' ${divisor_arg}" 2>&1 | tail -3)
printf '%s\n' "$out"

capture=$(printf '%s\n' "$out" | sed -n 's/.*wrote \(.*_refbench\.csv\).*/\1/p' | tail -1)
if [ -z "$capture" ]; then
    echo "   the run printed no capture name - nothing copied back" >&2
    exit 1
fi

local_name=$(printf '%s' "$capture" | sed 's/.*\///')
mkdir -p "$bench/captures"
scp -q "$target:$remote/bench/captures/$local_name" "$bench/captures/$local_name"

file="$bench/captures/$local_name"
for block in two_outputs in_flight form_latency form_throughput constant_divisor_survey control_estimator \
             divisor_quotient_grid quotient_width divisor_width dividend_width; do
    if ! grep -q "^$block," "$file"; then
        echo "   REFUSED: $local_name has no $block rows - the binary ran but the block did not" >&2
        exit 1
    fi
done
for block in two_destinations chain_shape isa_forms edges_64bit; do
    if ! grep -q "^$block," "$file" && ! grep -q "^# $block skipped" "$file"; then
        echo "   REFUSED: $local_name has neither $block rows nor its skip line - absence must be stated" >&2
        exit 1
    fi
done
if ! grep -q '^# machine_prep=' "$file"; then
    echo "   REFUSED: $local_name carries no machine_prep verdict - the file does not say what clock it was taken on" >&2
    exit 1
fi
control=$(awk -F, '$1=="two_outputs" && $3=="add" && $4=="large" {print $5; exit}' "$file")
if [ -z "$control" ]; then
    echo "   REFUSED: $local_name has no add control - a capture with no calibration cannot be subtracted from" >&2
    exit 1
fi
brand=$(sed -n 's/^# cpu_brand=//p' "$file" | head -1)
if ! python3 "$root/tools/tolerances.py" --check "$control:$brand"; then
    echo "   REFUSED: the add control reads $control on $brand, not what one add costs there - the chain is not one add per step" >&2
    exit 1
fi

design=$(python3 - "$bench" "$local_name" <<'PY'
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(sys.argv[1]), "tools"))
import refbench_sources as ref
print(ref.design_of(sys.argv[2].split("_")[0]))
PY
)
if [ "$mode" = "--no-verify" ]; then
    echo "   wrote bench/captures/$local_name  (design: $design) - a PROBE: no correctness strip, so commit it only as"
    echo "         a probe, and take the capture that feeds the article without --no-verify"
else
    echo "   wrote bench/captures/$local_name  (design: $design)"
fi
echo "   note: if this was the first run after prepare_machine.sh, take a second one - the low-n add control reads"
echo "         twice its settled value on the first run in a prepared state (F160), and the division chains agree"
echo "   next: python3 tools/report.py prints the rows this capture feeds, and fails if a repeat disagrees"
