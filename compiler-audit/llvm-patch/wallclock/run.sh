#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
llc_base=${LLC_BASE:?set LLC_BASE to an unpatched llc}
llc_patch=${LLC_PATCH:?set LLC_PATCH to the patched llc}
cc=${CC:-clang}
ccflags="--target=aarch64-linux-gnu -O2 -mcpu=cortex-a72 -fno-slp-vectorize -fno-vectorize"
host_cc=${HOST_CC:-aarch64-linux-gnu-gcc}
out=${OUT:-/tmp/wallclock}
mkdir -p "$out"

for shape in shapes spill heavy audit; do
    "$cc" $ccflags -emit-llvm -S "$here/$shape.c" -o "$out/$shape.ll"
    "$llc_base"  -mtriple=aarch64-linux-gnu -mcpu=cortex-a72 -O2 -filetype=obj \
        "$out/$shape.ll" -o "$out/${shape}_base.o"
    "$llc_patch" -mtriple=aarch64-linux-gnu -mcpu=cortex-a72 -O2 -filetype=obj \
        "$out/$shape.ll" -o "$out/${shape}_patch.o"
    for side in base patch; do
        printf '%-8s %-6s umulh=%s umull=%s\n' "$shape" "$side" \
            "$(${OBJDUMP:-aarch64-linux-gnu-objdump} -d "$out/${shape}_$side.o" | grep -c umulh || true)" \
            "$(${OBJDUMP:-aarch64-linux-gnu-objdump} -d "$out/${shape}_$side.o" | grep -c umull || true)"
    done
done

"$host_cc" -O2 -static -c "$here/h8.c" -o "$out/h8.o"
"$host_cc" -O2 -static "$out/h8.o" "$out/shapes_base.o" -o "$out/bench_base"
"$host_cc" -O2 -static "$out/h8.o" "$out/shapes_patch.o" -o "$out/bench_patch"
echo "built $out/bench_base and $out/bench_patch"
echo "copy both to the target and run:  taskset -c 2 ./bench_base"
