#!/bin/sh
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
NB=${NANOBENCH:-$HERE/nanoBench}
PIN="$HERE/PIN"

die() { echo "run: $*" >&2; exit 2; }

if [ "$(id -u)" -eq 0 ]; then
    as_root() { "$@"; }
else
    as_root() { sudo -n "$@"; }
fi

[ -d "$NB" ] || die "no nanoBench checkout at $NB; clone https://github.com/andreas-abel/nanoBench and re-run"
[ -f "$NB/kernel-nanoBench.sh" ] || die "$NB does not look like nanoBench (no kernel-nanoBench.sh)"

want_commit=$(sed -n 's/^nanobench_commit=//p' "$PIN")
want_kernel=$(sed -n 's/^nanobench_kernel_sha256=//p' "$PIN")
got_commit=$(git -C "$NB" rev-parse HEAD 2>/dev/null || echo unknown)
got_kernel=$(sha256sum "$NB/kernel/nb_km.c" | cut -d' ' -f1)

[ "$got_commit" = "$want_commit" ] || die "nanoBench is at $got_commit, PIN says $want_commit"
[ "$got_kernel" = "$want_kernel" ] || die "nb_km.c sha256 is $got_kernel, PIN says $want_kernel"

lsmod 2>/dev/null | grep -q '^nb ' || die "the nb kernel module is not loaded; sudo insmod $NB/kernel/nb.ko"

mkdir -p "$HERE/out"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
OUTDIR="$HERE/out/$STAMP"
mkdir -p "$OUTDIR"

INIT="MOV EAX, 0x700000; MOV ECX, 7; MOV EDX, 0"
CFG=configs/cfg_TigerLake_common.txt
[ -f "$NB/$CFG" ] || die "$CFG is missing from $NB"

run() {
    name=$1; asm=$2
    v=$(cd "$NB" && as_root ./kernel-nanoBench.sh -asm "$asm" -asm_init "$INIT" -config "$CFG" 2>/dev/null \
        | awk -F': ' '/^CORE_CYCLES/{print $2}')
    echo "nb,$name,${v:-skipped: no CORE_CYCLES line},$asm"
}

{
    run control_add      "ADD EAX, 0x600000"
    run control_mov      "MOV EAX, EDX"
    run control_mov_add  "MOV EAX, EDX; ADD EAX, 0x600000"
    run q_xor_after      "DIV ECX; ADD EAX, 0x600000; XOR EDX, EDX"
    run q_xor_before     "XOR EDX, EDX; DIV ECX; ADD EAX, 0x600000"
    run r_xor_after      "DIV ECX; MOV EAX, EDX; ADD EAX, 0x600000; XOR EDX, EDX"
    run r_xor_before     "XOR EDX, EDX; DIV ECX; MOV EAX, EDX; ADD EAX, 0x600000"
} > "$OUTDIR/e49_nanobench_gap.csv"

CFG_ALL=configs/cfg_TigerLake_all_core.txt
if [ -f "$NB/$CFG_ALL" ]; then
    {
        echo "# The same six kernels under two configurations of the pinned Tiger Lake machine."
        echo "# cfg=cfg_TigerLake_common.txt carries no divider counter; cfg=cfg_TigerLake_all_core.txt carries"
        echo "# 14.09.CMSK=1 ARITH.DIVIDER_ACTIVE. Both are reported, because the table's claim is that the two"
        echo "# configurations give the same cycles, so the counter is read off the same measurement."
        echo "# nanoBench commit $got_commit, nb_km.c sha256 $got_kernel."
        echo "config,kernel,asm,cycles,arith_divider_active,inst_retired"
        for cfg in configs/cfg_TigerLake_common.txt configs/cfg_TigerLake_all_core.txt; do
            label=$([ "$(basename "$cfg")" = "$(basename "$CFG_ALL")" ] && echo all_core || echo common)
            for spec in "control_add|ADD EAX, 0x600000" \
                        "control_mov|MOV EAX, EDX" \
                        "q_xor_before|XOR EDX, EDX; DIV ECX; ADD EAX, 0x600000" \
                        "r_xor_before|XOR EDX, EDX; DIV ECX; MOV EAX, EDX; ADD EAX, 0x600000" \
                        "q_xor_after|DIV ECX; ADD EAX, 0x600000; XOR EDX, EDX" \
                        "r_xor_after|DIV ECX; MOV EAX, EDX; ADD EAX, 0x600000; XOR EDX, EDX"; do
                kn=${spec%%|*}; ka=${spec#*|}
                raw=$(cd "$NB" && as_root ./kernel-nanoBench.sh -asm "$ka" -asm_init "$INIT" -config "$cfg" 2>/dev/null)
                cyc=$(printf '%s\n' "$raw" | awk -F': ' '/^CORE_CYCLES|^CPU_CLK_UNHALTED.THREAD_P/{print $2; exit}')
                div=$(printf '%s\n' "$raw" | awk -F': ' '/^ARITH.DIVIDER_ACTIVE/{print $2; exit}')
                ins=$(printf '%s\n' "$raw" | awk -F': ' '/^INST_RETIRED.ANY_P|^INST_RETIRED:/{print $2; exit}')
                echo "$label,$kn,\"$ka\",${cyc:-},${div:-},${ins:-}"
            done
        done
    } > "$OUTDIR/e49b_divider_counter.csv"
    echo "divider_counter,written" >> /dev/null
else
    echo "divider_counter,skipped: $CFG_ALL is not in this checkout" >&2
fi

{
    echo "run_sha256,$(sha256sum "$HERE/run.sh" | cut -d' ' -f1)"
    echo "run_path,run.sh"
    echo "probe,foreign_harness"
    echo "started,$STAMP"
    echo "harness,nanoBench"
    echo "harness_commit,$got_commit"
    echo "kernel_sha256,$got_kernel"
    echo "config,$CFG"
    echo "machine,Tiger Lake (i7-1165G7)"
    echo "architecture,$(uname -m)"
    echo "kernels,$(grep -c '^nb,' "$OUTDIR/e49_nanobench_gap.csv")"
    echo "divider_counter,$([ -f "$OUTDIR/e49b_divider_counter.csv" ] && grep -c -v '^config,' "$OUTDIR/e49b_divider_counter.csv" || echo 0)"
    echo "skipped,$(grep -c 'skipped' "$OUTDIR/e49_nanobench_gap.csv" || true)"
    echo "hyperthreading,$(lscpu 2>/dev/null | awk -F: '/Thread\(s\) per core/{gsub(/ /,"",$2); print ($2>1)?"enabled":"disabled"}' || echo unknown)"
} > "$OUTDIR/passport.txt"

echo "wrote $OUTDIR"
cut -d, -f1-3 "$OUTDIR/e49_nanobench_gap.csv" | sed 's/^/  /'
