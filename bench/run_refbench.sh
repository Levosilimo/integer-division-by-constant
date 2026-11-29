#!/bin/sh
set -eu
cd "$(dirname "$0")/.." || exit 1

host=$(uname -n | cut -d. -f1)
stamp=${REFBENCH_STAMP:-$(date -u +%Y%m%dT%H%M%SZ)}
run_dir=${REFBENCH_RUN_DIR:-bench/captures}
out="${run_dir%/}/${host}_${stamp}_refbench.csv"
n=0
while [ -e "$out" ]; do
    n=$((n + 1))
    out="${run_dir%/}/${host}_${stamp}_r${n}_refbench.csv"
done
mkdir -p "$run_dir"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/refbench.XXXXXXXX") || { echo "no scratch space" >&2; exit 1; }
trap 'rm -rf "$tmp"' EXIT
trap 'rm -rf "$tmp"' EXIT

word=""
count_word=""
alt_armed="none"
cpu=0
binary=""
prep=""
for arg in ${1+"$@"}; do
    case "$arg" in
        --cpu=*) cpu=${arg#--cpu=} ;;
        --binary=*) binary=${arg#--binary=} ;;
        --prep-verdict=*) prep=${arg#--prep-verdict=} ;;
        --divider-count-event=*) count_word=${arg#--divider-count-event=} ;;
    esac
done
prep=${prep#\# machine_prep=}
prep=${prep#\# }

echo "   building core/blocks.c + host_posix.c"
core_sha=$(python3 tools/build.py --digest core)
if [ -n "$binary" ]; then
    echo "   using the prebuilt $binary"
    got=$("$binary" --no-verify 2>/dev/null | grep -m1 '^# core_sha256=' | cut -d= -f2)
    if [ "$core_sha" != "$got" ]; then
        echo "   REFUSED: $binary reports core ${got:-unknown}, this tree is $core_sha" >&2
        exit 1
    fi
    cp "$binary" "$tmp/refbench"
    alt_armed="carried by the prebuilt binary"
else
    alt_armed="x86-perf divider-active by CPUID (RB_ALT=RB_ALT_PERF, RB_INST=RB_INST_PERF)"
    python3 tools/build.py --cc core --host posix \
       --define "RB_CORE_SHA256=\"$core_sha\"" \
       --define RB_ALT=RB_ALT_PERF --define "RB_ALT_EVENT_FROM_CPUID=${alt_cpuid:-1}" \
       --define RB_INST=RB_INST_PERF \
       -- "$tmp/refbench" | sh
fi

if [ -z "$word" ]; then
    asked=$("$tmp/refbench" --divider-event-from-cpu 2>/dev/null || echo none)
    if [ "$asked" != "none" ] && [ -n "$asked" ]; then
        word=${asked%% *}
        echo "   divider-busy event: $asked"
    else
        echo "   divider-busy event: this part has no row in core/common/events.c - the block is absent, not zero"
    fi
fi

echo "   running"
{
    printf '# hostname=%s\n' "$host"
    printf '# cpu_brand=%s\n' "$(grep -m1 'model name\|Hardware' /proc/cpuinfo 2>/dev/null | sed 's/.*: //')"
    printf '# arch=%s\n' "$(uname -m)"
    printf '# load_at_start=%s\n' "$(cut -d" " -f1-3 /proc/loadavg 2>/dev/null)"
    printf '# compiler=%s\n' "$(cc --version 2>/dev/null | head -1 || echo 'no compiler: prebuilt binary')"
    printf '# compile_flags=%s\n' "$(python3 tools/build.py --flags)"
    printf '# divider_event=%s\n' "${word:-none}"
    printf '# divider_count_event=%s\n' "${count_word:-none}"
    printf '# alt_instrument=%s\n' "${alt_armed:-none}"
    printf '# core_sha256=%s\n' "$core_sha"
    printf '# machine_prep=%s\n' "${prep:-not-prepared: the clock state of this machine is not in this capture}"
    printf '# started=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$out"
extra="--cpu=$cpu"
for a in "$@"; do
    case "$a" in
        --no-verify) extra="$extra --no-verify" ;;
        --divisor=*) extra="$extra $a" ;;
        --blocks=*)  extra="$extra $a"; probe=1 ;;
    esac
done
if [ -z "$prep" ]; then
    echo "   no --prep-verdict given: the capture will say the machine was not prepared, and a table that prints"
    echo "   throughput from it is printing a number whose clock state is unknown. collect_refbench.sh runs"
    echo "   prepare_machine.sh first and passes the verdict."
fi
# shellcheck disable=SC2086
if [ -n "${probe:-}" ]; then
    "$tmp/refbench" $extra ${word:+--divider-event=$word} ${count_word:+--divider-count-event=$count_word} > "$tmp/probe.csv" 2>&1
    cat "$tmp/probe.csv"
    echo "== probe: not filed in ../bench/captures/ (--blocks= was given)"
    exit 0
fi
"$tmp/refbench" $extra ${word:+--divider-event=$word} ${count_word:+--divider-count-event=$count_word} >> "$out"
printf '# finished=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$out"
echo "   wrote $out ($(wc -l < "$out") lines)"
