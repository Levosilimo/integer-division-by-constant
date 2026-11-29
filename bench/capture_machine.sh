#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$HERE/.." || exit 1

export GIT_TERMINAL_PROMPT=0
export GIT_ASKPASS=/bin/false

case " $* " in
    *" -h "*|*" --help "*)
        sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'
        exit 0 ;;
esac

if [ "$(id -u)" -ne 0 ]; then
    if [ "${ALLOW_UNPRIVILEGED:-0}" = 1 ]; then
        echo "   running unprivileged by request: the frequency policy and perf_event_paranoid stay as they are"
    elif command -v sudo >/dev/null 2>&1; then
        echo "== asking for sudo once: the frequency policy and kernel.perf_event_paranoid need root"
        exec sudo COLLECTOR_ENV="${COLLECTOR_ENV:-}" sh "$0" "$@"
    else
        echo "   no sudo and not root: run as root, or set ALLOW_UNPRIVILEGED=1 to measure anyway" >&2
        exit 2
    fi
fi

push=no
warmup=yes
repeat=1
divisor_arg=""

token=""
binary=""
while [ $# -gt 0 ]; do
    case "$1" in
        --push|--git-push) push=yes ;;
        --no-push) push=no ;;
        --no-warmup) warmup=no ;;
        --stamp=*) REFBENCH_STAMP=${1#--stamp=}; export REFBENCH_STAMP ;;
        --stamp) shift; REFBENCH_STAMP=${1:-}; export REFBENCH_STAMP ;;
        --binary=*) binary=${1#--binary=} ;;
        --repeat=*) repeat=${1#--repeat=} ;;
        --repeat) shift; repeat=${1:-1} ;;
        --divisor=*) divisor_arg="$divisor_arg --divisor=${1#--divisor=}" ;;
        --divisor) shift; divisor_arg="$divisor_arg --divisor=${1:-7}" ;;
        --token=*) token=${1#--token=} ;;
        --token) shift; token=${1:-} ;;
        *) echo "unknown argument: $1 (try --help)" >&2; exit 2 ;;
    esac
    shift
done

if [ ! -f core/blocks.c ] || [ ! -f core/measure.c ] || [ ! -f core/clock.c ] \
   || [ ! -f core/emit.c ] || [ ! -f core/select.c ] || [ ! -f core/hosts/posix.c ]; then
    cat >&2 <<'MSG'
   this must run from a checkout of the project, because the measurement is a file in it:

       git clone <this repository> && cd <it> && sh bench/capture_machine.sh

   What has to exist beside this script: the five files of the core (blocks, measure, clock, emit,
   select) and core/hosts/posix.c are what gets built
   and measured, and bench/captures/ is where the result lands.
MSG
    exit 2
fi

host=$(uname -n | cut -d. -f1)
stamp=$(date -u +%Y%m%dT%H%M%SZ)
echo "== machine: $host ($(uname -m)), $stamp"

pull_quiet() {
    if command -v gh >/dev/null 2>&1 && gh auth status -h github.com >/dev/null 2>&1; then
        if git -c credential.helper= -c credential.helper="!gh auth git-credential" pull --ff-only --quiet; then
            return 0
        fi
        echo "   the gh credential did not work for the pull; trying the configured credentials"
    fi
    git pull --ff-only --quiet
}

if [ ! -d .git ]; then
    echo "== bundle mode: no repository here, so nothing to pull and the capture goes to the collector only"
fi
if [ -d .git ]; then
    if git ls-remote --exit-code --quiet origin HEAD >/dev/null 2>&1; then
        echo "== updating the benchmark"
        if ! pull_quiet 2>/dev/null; then
            echo "   could not pull (offline, or local commits): measuring with what is here"
            echo "   HEAD: $(git rev-parse --short HEAD) $(git log -1 --format=%s | cut -c1-60)"
        fi
    else
        echo "== no access to the repository from here (private, or no credentials): measuring with what is here"
        echo "   HEAD: $(git rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
    fi
fi

SUDO=""
OWNER=${SUDO_USER:-${USER:-}}
COLLECTOR_URL=${COLLECTOR_URL:-https://arch-bench-collector.silin-lev.workers.dev}
ENV_FILE=${COLLECTOR_ENV:-}

if [ -n "$token" ]; then
    home=$( [ -n "${SUDO_USER:-}" ] && getent passwd "$SUDO_USER" | cut -d: -f6 || echo "${HOME:-/root}" )
    home=${home:-${HOME:-/root}}
    ENV_FILE=${COLLECTOR_ENV:-$home/.config/arch-bench/collector.env}
    mkdir -p "$(dirname "$ENV_FILE")"
    printf 'COLLECTOR_URL=%s\nCOLLECTOR_TOKEN=%s\n' "$COLLECTOR_URL" "$token" > "$ENV_FILE"
    chmod 600 "$ENV_FILE"
    [ -n "${SUDO_USER:-}" ] && chown -R "$SUDO_USER" "$(dirname "$ENV_FILE")" 2>/dev/null || true
    echo "== collector token stored in $ENV_FILE (mode 600, owner ${SUDO_USER:-$USER})"
elif [ -z "${COLLECTOR_TOKEN:-}" ]; then
    home=$( [ -n "${SUDO_USER:-}" ] && getent passwd "$SUDO_USER" | cut -d: -f6 || echo "${HOME:-/root}" )
    ENV_FILE=${COLLECTOR_ENV:-${home:-${HOME:-/root}}/.config/arch-bench/collector.env}
    if [ -f "$ENV_FILE" ]; then
        echo "== using the collector token in $ENV_FILE"
    else
        echo "== no collector token: the capture will go to git only (add --token=<token> to also upload it)"
    fi
fi

if [ -f "$ENV_FILE" ] && [ "$push" = yes ]; then
    code=$(sh "$(dirname "$0")/http.sh" --get "$(sed -n 's/^COLLECTOR_URL=//p' "$ENV_FILE" | head -1)/captures" \
        --timeout 15 --body /dev/null 2>/dev/null || echo 000)
    case "$code" in
        200) echo "   collector: reachable, token accepted" ;;
        401|403) echo "   collector: the token was REFUSED ($code) - the capture will go to git only" >&2 ;;
        000) echo "   collector: no answer (or no HTTP client in this image - see scripts/http.sh)" >&2 ;;
        *) echo "   collector: answered $code; continuing" >&2 ;;
    esac
fi

binary_arg=""
[ -n "${binary:-}" ] && binary_arg="--binary=$binary"

log=$(mktemp)
restore() {
    echo "== putting the machine back"
    sh "$HERE/prepare_machine.sh" --restore 2>&1 | tail -2 || true
    rm -f "$log"
}
trap restore EXIT INT TERM HUP

echo "== preparing the machine"
sh "$HERE/prepare_machine.sh" >"$log" 2>&1 || true
verdict=$(grep -m1 '^# machine_prep=' "$log" || true)
if [ -z "$verdict" ]; then
    echo "   REFUSED: prepare_machine.sh printed no verdict, so the capture would not say what clock it was taken on" >&2
    tail -5 "$log" >&2 || true
    exit 1
fi
printf '%s\n' "$verdict" | sed 's/^# /   /'
denied=$(grep -m1 '^denied knobs:' "$log" || true)
if [ -n "$denied" ]; then printf '   %s\n' "$denied"; fi
if ! printf '%s' "$verdict" | grep -q 'hold_verdict:held'; then
    echo "   WARNING: the clock did not hold in the preparation window ($(printf '%s' "$verdict" | sed -n 's/.*hold_verdict:\([^,]*\).*/\1/p'))" >&2
    echo "            the capture is taken anyway: its header records the verdict, and the block-level clock check" >&2
    echo "            decides per block whether each cell describes the divider or the firmware." >&2
fi
paranoid=$(printf '%s' "$verdict" | sed -n 's/.*perf_paranoid:\([^,]*\),.*/\1/p')
case "$paranoid" in
    ""|absent)
        echo "   REFUSED: the verdict names no perf_event_paranoid, so there is no evidence the counters opened" >&2
        exit 1 ;;
    *)
        if [ "$paranoid" -gt 2 ] 2>/dev/null; then
            echo "   REFUSED: perf_event_paranoid is $paranoid - perf_event_open is denied to an unprivileged process," >&2
            echo "   so every cycle count would come from a fallback clock rather than from the PMU" >&2
            exit 1
        fi ;;
esac

if [ "$warmup" = yes ]; then
    echo "== warm-up run (discarded: the first run in a prepared state reads the low-n control twice too high, F160)"
    keep=$(mktemp)
    ls "${REFBENCH_RUN_DIR:-bench/captures}"/*_refbench.csv 2>/dev/null > "$keep" || true
    sh "$HERE/run_refbench.sh" $binary_arg $divisor_arg --no-verify --prep-verdict="$verdict" >/dev/null 2>&1 || \
        echo "   warm-up failed; the capture below still decides" >&2
    for f in "${REFBENCH_RUN_DIR:-bench/captures}"/*_refbench.csv; do
        [ -e "$f" ] || continue
        grep -qxF "$f" "$keep" || rm -f "$f"
    done
    rm -f "$keep"
fi

case "$repeat" in
    ''|*[!0-9]*) echo "   --repeat needs a number, not '$repeat'" >&2; exit 2 ;;
esac
[ "$repeat" -lt 1 ] && repeat=1
echo "== capture (× $repeat)"
files=""
for i in $(seq 1 "$repeat"); do
    [ "$repeat" -gt 1 ] && echo "   capture $i of $repeat"
    out=$(sh "$HERE/run_refbench.sh" $binary_arg $divisor_arg --prep-verdict="$verdict" 2>&1 | tail -3)
    printf '%s\n' "$out"
    one=$(printf '%s\n' "$out" | sed -n 's/.*wrote \([^ ]*\.csv\).*/\1/p' | tail -1)
    if [ -z "$one" ] || [ ! -f "$one" ]; then
        echo "   REFUSED: capture $i wrote no file" >&2
        exit 1
    fi
    files="$files $one"
done
file=$(echo "$files" | tr ' ' '\n' | grep -v '^$' | tail -1)
if [ -z "$file" ] || [ ! -f "$file" ]; then
    echo "   REFUSED: the run wrote no capture" >&2
    exit 1
fi

for block in two_outputs form_latency constant_divisor_survey; do
    if ! grep -q "^$block," "$file"; then
        echo "   REFUSED: $file has no $block rows - the binary ran but the block did not" >&2
        exit 1
    fi
done
if ! grep -q '^# machine_prep=.*core:' "$file"; then
    echo "   REFUSED: $file carries no machine_prep verdict" >&2
    exit 1
fi
if ! grep -q '^# pmu=cycles' "$file"; then
    echo "   REFUSED: the counters did not open in $file ($(grep -m1 '^# pmu=' "$file" || echo 'no pmu line'))" >&2
    exit 1
fi
control=$(awk -F, '$1=="two_outputs" && $3=="add" && $4=="large" {print $5; exit}' "$file")
brand=$(sed -n 's/^# cpu_brand=//p' "$file" | head -1)
expect=$(python3 "$HERE/../tools/tolerances.py" --control "$brand")
band=$(python3 "$HERE/../tools/tolerances.py" --loudness "$brand")
if [ "$expect" = "none" ]; then
    echo "   note: $brand has no expected add cost, so the absolute calibration is not checked - the design median is"
elif ! python3 "$HERE/../tools/tolerances.py" --check "${control:-0}:$brand"; then
    echo "   REFUSED: the add control reads $control on $brand, expected $expect +/- $band - the chain is not one add per step here" >&2
    exit 1
fi
bad_control=$(awk -F, -v c="${expect:-1}" -v t="${band:-0.02}" '
    $0 !~ /^#/ { for (i = 1; i <= NF; i++) if ($i ~ /^control=/) { v = substr($i, 9) + 0; d = v - c; if (d < 0) d = -d; if (d > t) { print NR": "v; exit } } }
' "$file")
if [ -n "$bad_control" ]; then
    echo "   REFUSED: an add-only control reads $bad_control, not 1.000 - the capture is not usable and is not published" >&2
    exit 1
fi
rows=$(grep -vcE '^#|^$' "$file")
echo "   $file: $rows measured rows, add control $control"

if [ -n "$OWNER" ] && [ "$OWNER" != "root" ]; then
    chown "$OWNER" $files "$(dirname "$file")" 2>/dev/null || true
fi

echo "== publishing the capture"
CAPTURE_GIT_PUSH=$push
export CAPTURE_GIT_PUSH
echo "== publishing"
for file in $files; do
    [ -f "$file" ] || continue
    if [ -n "$OWNER" ] && [ "$OWNER" != "root" ]; then
        owner_home=$(getent passwd "$OWNER" 2>/dev/null | cut -d: -f6 || true)
        su -s /bin/sh "$OWNER" -c "cd '$PWD' && HOME='${owner_home:-${HOME:-/root}}' CAPTURE_OWNER='$OWNER' \
            sh '$HERE/publish_capture.sh' '$file' '$host' '$stamp'"
    else
        sh "$HERE/publish_capture.sh" "$file" "$host" "$stamp"
    fi
done

cat <<'MSG'
== done
   The machine is back in its previous state. On our side the capture shows up in the run directory and the tables that
   print it are regenerated with `sh scripts/make_tables.sh`; a new capture that moves a printed cell is a finding,
   not an edit.
MSG
