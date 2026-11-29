#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BENCH=$(CDPATH= cd -- "$HERE/.." && pwd)
BIN=${1:?usage: run_profile.sh <binary> <outdir>}
OUT=${2:?usage: run_profile.sh <binary> <outdir>}
IMAGE=${IMAGE:-refbench-valgrind:3.19.0}

[ -f "$BIN" ] || { echo "run_profile: no such binary: $BIN" >&2; exit 2; }
BIN=$(CDPATH= cd -- "$(dirname -- "$BIN")" && pwd)/$(basename -- "$BIN")
mkdir -p "$OUT"
OUT=$(CDPATH= cd -- "$OUT" && pwd)

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "run_profile: building $IMAGE from probes/execution_profile/image" >&2
    docker build -q -t "$IMAGE" "$HERE/image" >/dev/null
fi

IMGDIG=$(docker image inspect "$IMAGE" --format '{{.Id}}')
SHA=$(sha256sum "$BIN" | cut -d' ' -f1)
VGS=$(docker run --rm --entrypoint /bin/sh "$IMAGE" -c 'valgrind --version' 2>/dev/null | head -1)

RUNSELF=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")

ARCHV=$(file -b "$BIN" | sed -n 's/.*\(x86-64\|aarch64\|ARM aarch64\).*/\1/p' | head -1)
case "$ARCHV" in
    x86-64) ARCH=x86-64 ;;
    aarch64|"ARM aarch64") ARCH=arm64 ;;
    *) ARCH=unknown ;;
esac

{ echo "run_sha256,$(sha256sum "$RUNSELF" | cut -d' ' -f1)"
  echo "run_path,${RUNSELF#$HERE/}"
  echo "arch,$ARCH"
  echo "elf,$ARCHV"
  echo "binary,$(basename "$BIN")"
  echo "binary_sha256,$SHA"
  echo "binary_bytes,$(wc -c < "$BIN")"
  echo "workload_sha256,$(sha256sum "$HERE/workload.sh" | cut -d' ' -f1)"
  echo "analyse_sha256,$(sha256sum "$HERE/analyse.py" | cut -d' ' -f1)"
  echo "valgrind,$VGS"
  echo "image,$IMAGE"
  echo "image_id,$IMGDIG"
  echo "started,$(date -u +%Y%m%dT%H%M%SZ)"
} > "$OUT/passport.txt"

docker run --rm \
    --ulimit nofile=4096:4096 \
    -v "$HERE:/e41:ro" \
    -v "$(dirname "$BIN"):/bins:ro" \
    -v "$OUT:/out" \
    --entrypoint /bin/sh "$IMAGE" -c \
    "export BB=/bins/$(basename "$BIN"); valgrind --tool=callgrind --dump-instr=yes --trace-children=yes \
     --callgrind-out-file=/out/cg.%p \"\$BB\" sh workload.sh" > "$OUT/valgrind.log" 2>&1 || true

N=$(ls "$OUT"/cg.* 2>/dev/null | wc -l)
echo "processes,$N" >> "$OUT/passport.txt"
[ "$N" -gt 100 ] || { echo "run_profile: only $N process files - the output path went missing again" >&2; exit 3; }

python3 "$HERE/analyse.py" "$BIN" "$OUT" 'cg.*' > "$OUT/site-rows.csv"
grep '^S,' "$OUT/site-rows.csv" | sed 's/^S,[^,]*,//' >> "$OUT/passport.txt"
cat "$OUT/passport.txt"
