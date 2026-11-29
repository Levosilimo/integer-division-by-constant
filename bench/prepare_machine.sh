#!/bin/sh
set -u

SYSFS=${BENCH_SYSFS_ROOT:-/sys}
CPU_DIR=$SYSFS/devices/system/cpu
ZONE_DIR=$SYSFS/class/thermal
RAPL_ROOT=$SYSFS/class/powercap
STATE=${TMPDIR:-/tmp}/bench-prepare-machine.$(id -u).state
TAB=$(printf '\t')

MODE=apply
OUT=""
CORE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --restore) MODE=restore ;;
        --state) MODE=state ;;
        --core)
            [ $# -ge 2 ] || { echo "--core needs a CPU number" >&2; exit 2; }
            CORE=$2; shift ;;
        --core=*) CORE=${1#--core=} ;;
        -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *) OUT=$1 ;;
    esac
    shift
done
case $CORE in
    ''|*[!0-9]*) echo "--core needs a CPU number, got '$CORE'" >&2; exit 2 ;;
esac

if [ "$MODE" = state ]; then
    printf '%s\n' "$STATE"
    exit 0
fi

if [ "$MODE" = apply ] && [ -n "$OUT" ]; then
    mkdir -p "$OUT" 2>/dev/null || { echo "cannot create $OUT" >&2; exit 1; }
    [ -d "$OUT" ] || { echo "$OUT is not a directory" >&2; exit 1; }
fi

TMPD=$(mktemp -d 2>/dev/null) || TMPD=/tmp/prepare_machine.$$
trap 'rm -rf "$TMPD"' EXIT

UID_NOW=$(id -u)
if [ "$UID_NOW" = 0 ]; then
    NEED_ROOT=""
else
    NEED_ROOT=" (needs root: run with sudo)"
fi

say() {
    printf '  %-22s %-14s %s\n' "$1" "$2" "${3:-}" | sed 's/[[:space:]]*$//'
}

kv() {
    printf '  %-22s %s\n' "$1" "${2:-n/a}"
}

section() {
    printf '\n== %s\n' "$1"
}

record() {
    grep -qF "$1$TAB" "$STATE" 2>/dev/null && return 0
    printf '%s\t%s\n' "$1" "$2" >> "$STATE" 2>/dev/null || \
        echo "  warning: cannot write $STATE; --restore will not know about this change" >&2
}

SV=absent; SV_WHY=""; SV_OLD=""; SV_DENIED=""

DENIED=""
denied_add() {
    case "$DENIED" in
        "") DENIED="$1" ;;
        *"$1"*) ;;
        *) DENIED="$DENIED+$1" ;;
    esac
}

sv_status() {
    if [ -n "$SV_DENIED" ]; then echo denied; else echo "not available"; fi
}

set_value() {
    p=$1; want=$2
    SV=absent; SV_WHY=""; SV_OLD=""; SV_DENIED=""
    if [ ! -e "$p" ]; then SV_WHY="no such node"; return 1; fi
    cur=$(cat "$p" 2>/dev/null) || cur=""
    SV_OLD=$cur
    if [ "$cur" = "$want" ]; then SV=already; return 0; fi
    if [ ! -w "$p" ]; then
        SV_WHY="$p is not writable by uid $UID_NOW$NEED_ROOT"; SV_DENIED=1; return 1
    fi
    if ! printf '%s\n' "$want" > "$p" 2>/dev/null; then
        SV_WHY="$p refused '$want'$NEED_ROOT"; SV_DENIED=1; return 1
    fi
    after=$(cat "$p" 2>/dev/null) || after=""
    if [ "$after" != "$want" ]; then
        SV_WHY="$p accepted '$want' and still reads '$after'"; return 1
    fi
    record "$p" "$cur"
    SV=changed
    return 0
}

apply_list() {
    label=$1; want=$2; shift 2
    nchg=0; nalr=0; nbad=0; nden=0; first_old=""; first_why=""
    for p in "$@"; do
        set_value "$p" "$want"
        case $SV in
            changed) nchg=$((nchg + 1)); [ -n "$first_old" ] || first_old=$SV_OLD ;;
            already) nalr=$((nalr + 1)) ;;
            *)       nbad=$((nbad + 1)); [ -n "$SV_DENIED" ] && nden=$((nden + 1));
                     [ -n "$first_why" ] || first_why=$SV_WHY ;;
        esac
    done
    if [ "$nbad" -gt 0 ]; then
        [ "$nden" -gt 0 ] && denied_add "$label"
        say "$label" "$(sv_status)" "$nbad of $# nodes: $first_why"
    elif [ "$nchg" -gt 0 ]; then
        say "$label" "changed" "$nchg of $# nodes, $first_old -> $want"
    else
        say "$label" "already" "$nalr of $# nodes at $want"
    fi
}

final_of() {
    : > "$TMPD/final"
    for p in "$@"; do
        [ -e "$p" ] || continue
        cat "$p" 2>/dev/null >> "$TMPD/final"
        echo >> "$TMPD/final"
    done
    grep -v '^[[:space:]]*$' "$TMPD/final" 2>/dev/null | sort -u | tr '\n' '+' | sed 's/+$//'
}

token_of() {
    v=$(final_of "$@")
    case $v in
        "") echo absent ;;
        *+*) echo mixed ;;
        *)  echo "$v" ;;
    esac
}

if [ "$MODE" = restore ]; then
    if [ ! -s "$STATE" ]; then
        echo "nothing to restore: $STATE does not exist or is empty."
        echo "That is also what a machine that was already in the wanted state has recorded."
        exit 0
    fi
    echo "== restore"
    bad=0; left=""
    for pass in online rest; do
        while IFS=$TAB read -r path old; do
            [ -n "$path" ] || continue
            case "$path" in
                */online) [ "$pass" = online ] || continue ;;
                *)        [ "$pass" = rest ]   || continue ;;
            esac
            if [ ! -e "$path" ]; then
                say "restore" "not available" "$path no longer exists"
                bad=$((bad + 1)); continue
            fi
            if ! printf '%s\n' "$old" > "$path" 2>/dev/null; then
                say "restore" "not available" "cannot write $path$NEED_ROOT"
                bad=$((bad + 1)); left="$left$path$TAB$old
"; continue
            fi
            now=$(cat "$path" 2>/dev/null) || now=""
            if [ "$now" = "$old" ]; then
                say "restore" "restored" "$path back to '$old'"
            else
                say "restore" "not available" "$path still reads '$now', not '$old'"
                bad=$((bad + 1)); left="$left$path$TAB$old
"
            fi
        done < "$STATE"
    done
    if [ "$bad" -eq 0 ]; then
        rm -f "$STATE"
        echo
        echo "the machine is back in the state it was in before; nothing left recorded"
        exit 0
    fi
    printf '%s' "$left" > "$STATE"
    echo
    echo "$bad node(s) could not be restored and are still recorded in $STATE"
    exit 1
fi

ci() {
    sed -n "s/^$1[[:space:]]*:[[:space:]]*//p" /proc/cpuinfo 2>/dev/null | head -1
}

section "cpu"
kv "model" "$(ci 'model name')"
kv "vendor" "$(ci vendor_id)"
FAM=$(ci 'cpu family'); MOD=$(ci model); STEP=$(ci stepping)
case "$FAM$MOD$STEP" in
    "") kv "family/model/step" "n/a (no such fields in /proc/cpuinfo)" ;;
    *[!0-9]*) kv "family/model/step" "family=$FAM model=$MOD stepping=$STEP (not numeric: not an x86 CPUID layout)" ;;
    *)
       HEX_FAM=$(printf '0x%02x(%s)' "$FAM" "$FAM")
       HEX_MOD=$(printf '0x%02x(%s)' "$MOD" "$MOD")
       kv "family/model/step" "$HEX_FAM model=$HEX_MOD stepping=$STEP" ;;
esac
NCPU=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 0)
kv "cpus visible" "$NCPU (online $(cat "$CPU_DIR/online" 2>/dev/null || echo n/a))"
kv "kernel" "$(uname -s 2>/dev/null) $(uname -r 2>/dev/null)"
kv "arch" "$(uname -m 2>/dev/null)"
if command -v systemd-detect-virt >/dev/null 2>&1; then
    kv "virtualisation" "$(systemd-detect-virt 2>/dev/null || echo none-detected)"
elif grep -q hypervisor /proc/cpuinfo 2>/dev/null; then
    kv "virtualisation" "hypervisor (cpuid flag only)"
else
    kv "virtualisation" "none-detected"
fi
if [ "$UID_NOW" = 0 ]; then
    kv "privileges" "uid 0 (root: every step below was attempted)"
else
    kv "privileges" "uid $UID_NOW (not root: steps that need privilege are named below, not skipped silently)"
fi
[ -n "${BENCH_SYSFS_ROOT:-}" ] && \
    kv "sysfs root" "SUBSTITUTED: $SYSFS (not the running kernel's /sys; the verdict says so)"

section "frequency policy"

governors=""
for p in "$CPU_DIR"/cpufreq/policy*/scaling_governor "$CPU_DIR"/cpu*/cpufreq/scaling_governor; do
    [ -e "$p" ] && governors="$governors $p"
done

if [ -z "$governors" ]; then
    say "governor" "not available" \
        "no $CPU_DIR/cpufreq/policy*/scaling_governor: this kernel exposes no cpufreq (a guest, or a driver that does not register one)"
else
    # shellcheck disable=SC2086 # a glob-expanded path list, never a filename with spaces
    apply_list "governor" performance $governors
fi

freq_nodes=""
for pol in "$CPU_DIR"/cpufreq/policy*; do
    [ -e "$pol/scaling_max_freq" ] || continue
    if [ -e "$pol/cpuinfo_max_freq" ]; then
        top=$(cat "$pol/cpuinfo_max_freq" 2>/dev/null) || continue
    else
        continue
    fi
    for node in "$pol/scaling_max_freq" "$pol/scaling_min_freq"; do
        [ -e "$node" ] && freq_nodes="$freq_nodes $node"
    done
done
if [ -z "$freq_nodes" ]; then
    say "frequency" "not available" "no scaling_max_freq/scaling_min_freq: this driver does not expose a frequency range"
else
    # shellcheck disable=SC2086
    apply_list "frequency" "$top" $freq_nodes 2>/dev/null || true
    for pol in "$CPU_DIR"/cpufreq/policy*; do
        [ -e "$pol/scaling_max_freq" ] || continue
        set_value "frequency" "$pol/scaling_max_freq" "$top"
        set_value "frequency" "$pol/scaling_min_freq" "$top"
    done
fi

epps=""
for p in "$CPU_DIR"/cpufreq/policy*/energy_performance_preference; do
    [ -e "$p" ] && epps="$epps $p"
done
if [ -z "$epps" ]; then
    say "epp" "not available" \
        "no energy_performance_preference: the driver offers no EPP knob (intel_pstate with HWP, or amd-pstate, would)"
else
    # shellcheck disable=SC2086
    apply_list "epp" performance $epps
fi

INTEL_TURBO=$CPU_DIR/intel_pstate/no_turbo
AMD_BOOST=$CPU_DIR/cpufreq/boost
TURBO_TOKEN=absent
if [ -e "$INTEL_TURBO" ]; then
    set_value "$INTEL_TURBO" 1
    case $SV in
        changed) say "turbo" "changed" "intel_pstate/no_turbo $SV_OLD -> 1" ;;
        already) say "turbo" "already" "intel_pstate/no_turbo is 1 (turbo off)" ;;
        *)       [ -n "$SV_DENIED" ] && denied_add turbo
                 say "turbo" "$(sv_status)" "$SV_WHY (intel_pstate/no_turbo)" ;;
    esac
    TURBO_TOKEN=$(cat "$INTEL_TURBO" 2>/dev/null || echo absent)
elif [ -e "$AMD_BOOST" ]; then
    set_value "$AMD_BOOST" 0
    case $SV in
        changed) say "turbo" "changed" "cpufreq/boost $SV_OLD -> 0 (boost off)" ;;
        already) say "turbo" "already" "cpufreq/boost is 0 (boost off)" ;;
        *)       [ -n "$SV_DENIED" ] && denied_add turbo
                 say "turbo" "$(sv_status)" "$SV_WHY (cpufreq/boost)" ;;
    esac
    b=$(cat "$AMD_BOOST" 2>/dev/null) || b=""
    case $b in
        0) TURBO_TOKEN=1 ;;
        1) TURBO_TOKEN=0 ;;
        *) TURBO_TOKEN=absent ;;
    esac
else
    say "turbo" "not available" \
        "neither intel_pstate/no_turbo nor cpufreq/boost exists: the frequency driver does not expose turbo control"
fi

section "core isolation"

SMT_TOKEN=not-available
SIB_LIST=""
if [ ! -r "$CPU_DIR/cpu$CORE/topology/thread_siblings_list" ]; then
    say "smt sibling" "not available" \
        "no $CPU_DIR/cpu$CORE/topology/thread_siblings_list: this kernel exposes no topology for CPU $CORE"
    [ -e "$CPU_DIR/cpu$CORE/online" ] || \
        say "cpu $CORE" "not available" "no $CPU_DIR/cpu$CORE/online: CPU $CORE is not a hotpluggable CPU"
else
    SIB=$(awk -v self="$CORE" -F, '{
        for (i = 1; i <= NF; i++) {
            n = split($i, r, "-")
            if (n == 2) { for (c = r[1] + 0; c <= r[2] + 0; c++) if (c != self) { print c; exit } }
            else if ($i + 0 != self) { print $i + 0; exit }
        }
    }' "$CPU_DIR/cpu$CORE/topology/thread_siblings_list" 2>/dev/null)
    if [ -z "$SIB" ]; then
        say "smt sibling" "already" \
            "CPU $CORE has no sibling in $(cat "$CPU_DIR/cpu$CORE/topology/thread_siblings_list" 2>/dev/null): \
SMT is off in firmware, or this is the last thread of its core"
        SMT_TOKEN=none
    elif [ ! -e "$CPU_DIR/cpu$SIB/online" ]; then
        say "smt sibling" "not available" \
            "CPU $CORE's sibling is CPU $SIB, which has no $CPU_DIR/cpu$SIB/online: the kernel does not allow CPU 0 \
to be taken offline"
    else
        set_value "$CPU_DIR/cpu$SIB/online" 0
        case $SV in
            changed) say "smt sibling" "changed" "CPU $SIB (the sibling of CPU $CORE) was ${SV_OLD} -> 0, offline for the run" ;;
            already) say "smt sibling" "already" "CPU $SIB (sibling of $CORE) is already offline" ;;
            *)       [ -n "$SV_DENIED" ] && denied_add smt
                     say "smt sibling" "$(sv_status)" "$SV_WHY" ;;
        esac
        SIB_NOW=$(cat "$CPU_DIR/cpu$SIB/online" 2>/dev/null)
        case $SIB_NOW in
            0) SMT_TOKEN="cpu$SIB=offline" ;;
            1) SMT_TOKEN="cpu$SIB=online" ;;
            *) SMT_TOKEN="cpu$SIB=unknown" ;;
        esac
    fi
    SIB_LIST=$(cat "$CPU_DIR/cpu$CORE/topology/thread_siblings_list" 2>/dev/null)
fi
[ -n "$SIB_LIST" ] && say "topology" "measured" "CPU $CORE siblings = $SIB_LIST, online CPUs = $(cat "$CPU_DIR/online" 2>/dev/null || echo n/a)"

section "pinning"
PIN=$CORE
PIN_TOKEN=none
if ! command -v taskset >/dev/null 2>&1; then
    say "pin" "not available" "taskset is not installed (util-linux); timings will include migration"
elif taskset -c "$PIN" true 2>/dev/null; then
    say "pin" "already" "taskset -c $PIN works; the calibration load below runs there"
    PIN_TOKEN=$PIN
else
    say "pin" "not available" \
        "taskset -c $PIN refused: this task may not run on CPU $PIN (check /sys/fs/cgroup cpuset or a container's --cpuset-cpus)"
fi
if [ "$PIN_TOKEN" != none ] && [ "$PIN" != 0 ]; then
    say "harness core" "note" \
        "the suite pins its own probe to CPU 0; run it as: TASKSET_CPU=$PIN NO_BUILD=1 bash scripts/run_all.sh"
fi

section "performance counters"
PARANOID_PATH=/proc/sys/kernel/perf_event_paranoid
PARANOID_TOKEN=absent
if [ -e "$PARANOID_PATH" ]; then
    set_value "$PARANOID_PATH" 1
    PARANOID_TOKEN=$(cat "$PARANOID_PATH" 2>/dev/null || echo absent)
    case $SV in
        changed) say "perf_event_paranoid" "changed" "$SV_OLD -> $PARANOID_TOKEN (raw PMU events readable without root)" ;;
        already) say "perf_event_paranoid" "already" "$PARANOID_TOKEN, permissive enough for user-space counters" ;;
        absent)  say "perf_event_paranoid" "not available" "no such sysctl on this kernel" ;;
        *)       say "perf_event_paranoid" "$(sv_status)" "$SV_WHY" ;;
    esac
else
    say "perf_event_paranoid" "not available" "$PARANOID_PATH does not exist"
fi

SETTLE_MAX_S=2
LOAD_S=3
SAMPLE_S=2

section "calibration (a ${LOAD_S}-second load on one core, sampled every 0.25 s)"

ZONE_PATH=""; ZONE_TYPE=""
for t in x86_pkg_temp cpu-thermal soc_thermal TCPU acpitz; do
    for z in "$ZONE_DIR"/thermal_zone*; do
        [ -e "$z/temp" ] || continue
        [ "$(cat "$z/type" 2>/dev/null)" = "$t" ] || continue
        ZONE_PATH=$z/temp; ZONE_TYPE=$t; break 2
    done
done
if [ -z "$ZONE_PATH" ]; then
    for z in "$ZONE_DIR"/thermal_zone*; do
        [ -e "$z/temp" ] || continue
        ZONE_PATH=$z/temp; ZONE_TYPE=$(cat "$z/type" 2>/dev/null); break
    done
fi

temp_c() {
    [ -n "$ZONE_PATH" ] || return 1
    m=$(cat "$ZONE_PATH" 2>/dev/null) || return 1
    [ -n "$m" ] || return 1
    echo $((m / 1000))
}

cpu_mhz() {
    m=$(awk -v n="$1" '
        /^processor[[:space:]]*:/ { p = $3 }
        p == n && /^cpu MHz/ { printf "%d\n", $4; exit }
    ' /proc/cpuinfo 2>/dev/null)
    if [ -n "$m" ]; then echo "$m"; return 0; fi
    k=$(cat "$CPU_DIR/cpu$1/cpufreq/scaling_cur_freq" 2>/dev/null) || return 1
    [ -n "$k" ] || return 1
    echo $((k / 1000))
}

MSR_FILE=/dev/cpu/$PIN/msr
MSR_SKIP=$((0x19c))
msr_read() {
    [ -r "$MSR_FILE" ] || return 1
    v=$(dd if="$MSR_FILE" bs=8 skip="$MSR_SKIP" count=1 2>/dev/null | od -An -tu8 2>/dev/null | tr -d ' \n')
    [ -n "$v" ] || return 1
    echo "$v"
}

msr_clear() {
    [ -e "$MSR_FILE" ] || return 1
    [ -w "$MSR_FILE" ] || return 2
    dd if=/dev/zero of="$MSR_FILE" bs=8 seek="$MSR_SKIP" count=1 conv=notrunc 2>/dev/null || return 1
    return 0
}

RAPL_P=""
for d in "$RAPL_ROOT"/intel-rapl:0 "$RAPL_ROOT"/*rapl*:0; do
    [ -e "$d/energy_uj" ] || continue
    RAPL_P=$d; break
done

PERF_EVENTS=""
if command -v perf >/dev/null 2>&1; then
    PERF_EVENTS=$(perf list 2>/dev/null | grep -oE '(core_throttle|package_throttle)' | sort -u | tr '\n' ',' | sed 's/,$//')
fi

now_ns() { date +%s%N 2>/dev/null; }

FREQ_NODE=$CPU_DIR/cpu$PIN/cpufreq/scaling_cur_freq
if [ -r "$FREQ_NODE" ]; then
    FREQ_SRC=scaling_cur_freq
else
    FREQ_NODE=""
    FREQ_SRC=/proc/cpuinfo
fi
freq_now() {
    if [ -n "$FREQ_NODE" ]; then
        k=$(cat "$FREQ_NODE" 2>/dev/null) || return 1
        [ -n "$k" ] || return 1
        echo $((k / 1000))
    else
        cpu_mhz "$PIN"
    fi
}

T_IDLE=$(temp_c) || T_IDLE=""
M_IDLE=$(freq_now) || M_IDLE=""
E_IDLE=$(cat "$RAPL_P/energy_uj" 2>/dev/null) || E_IDLE=""
FREQ_SAMPLES=$TMPD/freq_samples
: > "$FREQ_SAMPLES"

msr_clear
MSR_CLEAR_RC=$?
case $MSR_CLEAR_RC in
    0) say "msr 0x19c" "cleared" "latched throttle bits cleared before the load ($MSR_FILE)" ;;
    2) say "msr 0x19c" "not available" "$MSR_FILE is not writable by uid $UID_NOW$NEED_ROOT; this read is the latched state, which may predate the load" ;;
    *) say "msr 0x19c" "not available" "no $MSR_FILE: the msr module is not loaded (modprobe msr), or this kernel is a guest" ;;
esac

T0_NS=$(now_ns)
PERF_PID=""
if [ -n "$PERF_EVENTS" ]; then
    perf stat -e "$PERF_EVENTS" -a -o "$TMPD/perf.txt" sleep "$LOAD_S" >/dev/null 2>&1 &
    PERF_PID=$!
fi

if [ "$PIN_TOKEN" != none ]; then
    taskset -c "$PIN" sh -c 'while :; do :; done' >/dev/null 2>&1 &
else
    sh -c 'while :; do :; done' >/dev/null 2>&1 &
fi
LOAD_PID=$!

SETTLE_MS=0
SETTLE_ABORT=0
_prev=""; _agree=0
while :; do
    _f=$(freq_now) || _f=""
    if [ -n "$_f" ] && [ -n "$_prev" ]; then
        _d=$(( _f > _prev ? _f - _prev : _prev - _f ))
        if [ $(( _d * 100 )) -le "$_prev" ]; then _agree=$((_agree + 1)); else _agree=0; fi
        [ "$_agree" -ge 2 ] && break
    fi
    [ -n "$_f" ] && _prev=$_f
    [ "$SETTLE_MS" -ge $((SETTLE_MAX_S * 1000)) ] && { SETTLE_ABORT=1; break; }
    sleep 0.05
    SETTLE_MS=$((SETTLE_MS + 50))
done

FREQ_PID=""
(
    i=0
    while [ "$i" -lt 10 ]; do
        f=$(freq_now) && [ -n "$f" ] && printf '%s\n' "$f" >> "$FREQ_SAMPLES"
        i=$((i + 1))
        sleep 0.25
    done
) >/dev/null 2>&1 &
FREQ_PID=$!

sleep "$SAMPLE_S"
T_LOAD=$(temp_c) || T_LOAD=""
M_LOAD=$(cpu_mhz "$PIN") || M_LOAD=""
E_LOAD=$(cat "$RAPL_P/energy_uj" 2>/dev/null) || E_LOAD=""
MSR_LOAD=$(msr_read) || MSR_LOAD=""

_elapsed_ms=$(( SETTLE_MS + 2500 ))
if [ "$_elapsed_ms" -lt $(( (SAMPLE_S + LOAD_S) * 1000 )) ]; then _elapsed_ms=$(( (SAMPLE_S + LOAD_S) * 1000 )); fi
_now_ms=0
_until_ms=$(( _elapsed_ms ))
sleep 0.1
while [ "$_now_ms" -lt "$_until_ms" ] && [ -e /proc/uptime ]; do
    _now_ms=$(awk '{printf "%d", $1 * 1000}' /proc/uptime)
    _start_ms=${_start_ms:-$_now_ms}
    [ $(( _now_ms - _start_ms )) -ge "$_until_ms" ] && break
    sleep 0.2
done
T1_NS=$(now_ns)

kill "$LOAD_PID" 2>/dev/null
wait "$LOAD_PID" 2>/dev/null
[ -n "$PERF_PID" ] && wait "$PERF_PID" 2>/dev/null
kill "$FREQ_PID" 2>/dev/null
wait "$FREQ_PID" 2>/dev/null

ELAPSED_NS=""
case "$T0_NS$T1_NS" in
    *[!0-9]*|"") ELAPSED_NS="" ;;
    *) [ "$T1_NS" -gt "$T0_NS" ] && ELAPSED_NS=$((T1_NS - T0_NS)) ;;
esac

if [ -n "$ZONE_PATH" ]; then
    say "temperature" "measured" "zone $ZONE_TYPE: ${T_IDLE:-?}C idle, ${T_LOAD:-?}C under load"
else
    say "temperature" "not available" \
        "no $ZONE_DIR/thermal_zone*/temp: a guest, or a kernel with no thermal driver bound"
fi

if [ -n "$MSR_LOAD" ]; then
    say "msr 0x19c" "measured" "$(printf '0x%016x' "$MSR_LOAD") after the load (bit0 PROCHOT, bit1 thermal, bit3 power limit)"
elif [ -e "$MSR_FILE" ]; then
    say "msr 0x19c" "not available" "the register could not be read, so no latched throttle bit is known"
fi

RAPL_W_MW=""
PL1_MW=""
RAPL_WHY=""
if [ -n "$E_IDLE" ] && [ -n "$E_LOAD" ] && [ -n "$ELAPSED_NS" ]; then
    dE=$((E_LOAD - E_IDLE))
    if [ "$dE" -le 0 ]; then
        RAPL_WHY="the package counter read $E_IDLE uJ before the load and $E_LOAD uJ after: it wrapped, or it is not counting"
    else
        RAPL_W_MW=$((dE * 1000000 / ELAPSED_NS))
        PL1_UW=$(cat "$RAPL_P/constraint_0_power_limit_uw" 2>/dev/null) || PL1_UW=""
        [ -n "$PL1_UW" ] && PL1_MW=$((PL1_UW / 1000))
        if [ -n "$PL1_MW" ]; then
            say "rapl" "measured" "$((RAPL_W_MW / 1000)).$((RAPL_W_MW % 1000 / 100)) W over $((ELAPSED_NS / 1000000)) ms, limit ${PL1_MW} mW"
        else
            say "rapl" "measured" "$((RAPL_W_MW / 1000)).$((RAPL_W_MW % 1000 / 100)) W over $((ELAPSED_NS / 1000000)) ms, no power limit exposed"
        fi
    fi
fi
if [ -z "$RAPL_W_MW" ]; then
    say "rapl" "not available" "${RAPL_WHY:-no readable package energy counter (energy_uj), so average power is unknown}"
fi

if [ -n "$PERF_EVENTS" ] && [ -r "$TMPD/perf.txt" ]; then
    counts=$(grep -E 'core_throttle|package_throttle' "$TMPD/perf.txt" 2>/dev/null | awk '{print $1, $2}' | tr '\n' ' ')
    if [ -n "$counts" ]; then
        say "pmu throttle" "measured" "$counts"
    else
        say "pmu throttle" "not available" "perf ran but printed no throttle counter (perf_event_paranoid, or the counter was not counted)"
    fi
else
    say "pmu throttle" "not available" \
        "perf lists no core_throttle/package_throttle counter here; the verdict rests on the msr bits, the frequency and rapl"
fi

if [ -n "$M_IDLE" ] && [ -n "$M_LOAD" ]; then
    say "frequency" "measured" "$M_LOAD MHz under load against $M_IDLE MHz at idle (CPU $PIN)"
else
    say "frequency" "not available" "no cpu MHz line in /proc/cpuinfo and no scaling_cur_freq"
fi

FREQ_MIN=""; FREQ_MAX=""; FREQ_MED=""; HOLD_PCT=n/a; HOLD_VERDICT=not-available; NSAMP=0
FREQ_LOAD=$M_LOAD
NSAMP=$(grep -c '' "$FREQ_SAMPLES" 2>/dev/null)
[ -n "$NSAMP" ] || NSAMP=0
NONNUM=$(grep -c '[^0-9]' "$FREQ_SAMPLES" 2>/dev/null)
[ -n "$NONNUM" ] || NONNUM=0
if [ "$NSAMP" -ge 2 ] && [ "$NONNUM" = 0 ]; then
    stats=$(sort -n "$FREQ_SAMPLES" | awk '{v[NR] = $1} END {n = NR; printf "%d %d %d", v[1], v[n], v[int((n + 1) / 2)]}')
    FREQ_MIN=${stats%% *}
    rest=${stats#* }
    FREQ_MAX=${rest%% *}
    FREQ_MED=${rest#* }
    if [ "$FREQ_MED" -gt 0 ]; then
        HOLD_X100=$(((FREQ_MAX - FREQ_MIN) * 10000 / FREQ_MED))
        HOLD_PCT="$((HOLD_X100 / 100)).$(printf '%02d' $((HOLD_X100 % 100)))%"
        if [ "$HOLD_X100" -le 100 ]; then HOLD_VERDICT=held; else HOLD_VERDICT=unstable; fi
        FREQ_LOAD=$FREQ_MED
    fi
fi

case $HOLD_VERDICT in
    held)     say "frequency hold" "held after ${SETTLE_MS}ms settle" "$NSAMP samples of $FREQ_SRC on CPU $PIN: ${FREQ_MIN}..${FREQ_MAX} MHz, ${HOLD_PCT} peak-to-peak, inside the 1% this script asks for" ;;
    unstable) say "frequency hold" "NOT HELD after ${SETTLE_MS}ms settle" "$NSAMP samples of $FREQ_SRC on CPU $PIN: ${FREQ_MIN}..${FREQ_MAX} MHz, ${HOLD_PCT} peak-to-peak, more than 1%: the clock moved under load" ;;
    *)        say "frequency hold" "not available" "no usable sample of the clock during the load ($FREQ_SRC on CPU $PIN, $NSAMP samples): the machine may have moved and this script cannot tell" ;;
esac

THR=none
THR_WHY=""
STRONG=0
[ -n "$T_LOAD" ] && STRONG=1
[ -n "$MSR_LOAD" ] && STRONG=1
[ -n "$RAPL_W_MW" ] && STRONG=1
EVIDENCE=$STRONG
[ -n "$M_LOAD" ] && [ -n "$M_IDLE" ] && EVIDENCE=1

b0=""; b1=""; b3=""
if [ -n "$MSR_LOAD" ]; then
    b1=$(((MSR_LOAD >> 1) & 1)); b3=$(((MSR_LOAD >> 3) & 1)); b0=$((MSR_LOAD & 1))
    if [ "$b1" = 1 ]; then THR=therm; THR_WHY="the thermal status bit latched during the load"
    elif [ "$b3" = 1 ]; then THR=power; THR_WHY="the power-limit status bit latched during the load"
    elif [ "$b0" = 1 ]; then THR=prochot; THR_WHY="the PROCHOT status bit latched during the load"
    fi
fi

# shellcheck disable=SC2086 # a glob-expanded path list, never a filename with spaces
GOV_NOW=$(token_of $governors)
if [ "$THR" = none ] && [ -n "$M_IDLE" ] && [ -n "$M_LOAD" ] && [ "$M_IDLE" -gt 0 ]; then
    if [ "$GOV_NOW" = performance ]; then
        if [ $((M_LOAD * 10)) -lt $((M_IDLE * 9)) ]; then
            THR=freq
            THR_WHY="the core ran at $M_LOAD MHz under load against $M_IDLE MHz at idle with the governor at performance"
        fi
    elif [ -n "$M_LOAD" ] && [ $((M_LOAD * 10)) -lt $((M_IDLE * 9)) ]; then
        THR_WHY="the clock fell from $M_IDLE to $M_LOAD MHz, but the governor is '$GOV_NOW': that is a ramp, not a throttle"
    fi
fi

if [ "$THR" = none ] && [ -n "$RAPL_W_MW" ] && [ -n "$PL1_MW" ] && [ "$PL1_MW" -gt 0 ]; then
    if [ "$RAPL_W_MW" -ge $((PL1_MW * 98 / 100)) ]; then
        THR=power
        THR_WHY="the package drew $((RAPL_W_MW / 1000)) W against a ${PL1_MW} mW limit: it is power limited"
    fi
fi

if [ "$THR" = none ] && [ -n "$T_LOAD" ] && [ "$T_LOAD" -ge 95 ]; then
    THR=therm
    THR_WHY="the package reached ${T_LOAD}C"
fi

if [ "$THR" = none ] && [ "$EVIDENCE" = 0 ]; then
    THR=unknown
    THR_WHY="no instrument was readable: temperature, msr, rapl and the observed frequency are all absent"
elif [ "$THR" = none ] && [ "$STRONG" = 0 ]; then
    THR=unknown
    THR_WHY="only the reported clock was readable ($M_IDLE -> $M_LOAD MHz), and that is not evidence that nothing limited the core"
fi

case $THR in
    none) say "throttle" "none" "no limit was observed during the ${LOAD_S} s load$([ -n "$THR_WHY" ] && echo "; $THR_WHY")" ;;
    unknown) say "throttle" "unknown" "$THR_WHY" ;;
    *)    say "throttle" "DETECTED" "$THR: $THR_WHY" ;;
esac

PROCHOT_TOKEN=n/a
POWER_TOKEN=n/a
[ -n "$b0" ] && PROCHOT_TOKEN=$b0
[ -n "$b3" ] && POWER_TOKEN=$b3
say "verdict" "$HOLD_VERDICT" "frequency hold $HOLD_PCT (limit 1%), prochot=$PROCHOT_TOKEN, power_limit=$POWER_TOKEN, throttle=$THR"

EPP_TOKEN=absent
epps_exist=""
for p in "$CPU_DIR"/cpufreq/policy*/energy_performance_preference; do
    [ -e "$p" ] && epps_exist="$epps_exist $p"
done
# shellcheck disable=SC2086
[ -n "$epps_exist" ] && EPP_TOKEN=$(token_of $epps_exist)

PKG_C=n/a
[ -n "$T_LOAD" ] && PKG_C=$T_LOAD

ONLINE_CPUS=$(awk -F, '{n = 0; for (i = 1; i <= NF; i++) { split($i, r, "-"); n += (r[2] == "" ? 1 : r[2] - r[1] + 1) } print n}' \
    "$CPU_DIR/online" 2>/dev/null)
[ -n "$ONLINE_CPUS" ] || ONLINE_CPUS=n/a
[ -n "$FREQ_LOAD" ] || FREQ_LOAD=n/a

# shellcheck disable=SC2086
VERDICT="# machine_prep=perf_paranoid:${PARANOID_TOKEN},core:$CORE,cpus:$NCPU,online:$ONLINE_CPUS,smt:$SMT_TOKEN,gov:$GOV_NOW,no_turbo:$TURBO_TOKEN,epp:$EPP_TOKEN,pinned:$PIN_TOKEN,freq_idle:${M_IDLE:-n/a}MHz,freq_load:${FREQ_LOAD}MHz,hold:${HOLD_PCT},hold_verdict:$HOLD_VERDICT,package_c:$PKG_C,throttle:$THR,prochot:$PROCHOT_TOKEN,power_limit:$POWER_TOKEN"
[ "${SETTLE_MS:-0}" -gt 0 ] && VERDICT="$VERDICT,hold_settle:${SETTLE_MS}ms$([ "$SETTLE_ABORT" = 1 ] && echo ':capped')"
[ -n "$DENIED" ] && VERDICT="$VERDICT,denied:$DENIED"
[ -n "${BENCH_SYSFS_ROOT:-}" ] && VERDICT="$VERDICT,sysfs:override"

printf '\n%s\n' "$VERDICT"
if [ -n "$OUT" ]; then
    printf '%s\n' "$VERDICT" > "$OUT/machine_prep.txt"
    echo "written to $OUT/machine_prep.txt"
fi
if [ -s "$STATE" ]; then
    echo "changed nodes recorded in $STATE; 'sudo $0 --restore' puts them back"
fi
if [ -n "$DENIED" ]; then
    echo "denied knobs: $DENIED (the machine offers them; this uid could not set them)."
    echo "run_all.sh --prepare refuses on a denied knob, except the SMT sibling with --allow-denied=smt."
fi
