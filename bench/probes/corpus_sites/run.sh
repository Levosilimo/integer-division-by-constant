#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$HERE"
IMAGE=refbench-scan:2.40

if [ ! -d "$HERE/image" ]; then
    echo "run: probes/corpus_sites/image is missing" >&2
    exit 2
fi
docker build -q -t "$IMAGE" "$HERE/image" >/dev/null

REFRESH=no
stripped=$IMAGE
[ "${1:-}" = "--refresh" ] && REFRESH=yes

if [ "$REFRESH" = yes ]; then
    ./harvest.sh alpine:3.20
    ./harvest.sh debian:bookworm-slim
    ./harvest.sh postgres:16
    ./harvest_arm.sh debian:bookworm-slim
fi

for name in alpine_3.20 debian_bookworm_slim postgres_16 arm64_debian_bookworm_slim; do
    [ -d "$HERE/work/$name/root" ] || {
        echo "measure: no harvest for $name; run ./measure.sh --refresh" >&2
        exit 3
    }
done

mkdir -p out
DIST=$HERE/inputs/distro_flags/out
PIN=$HERE/inputs/pinned_flags/out
{
    for name in alpine_3.20 debian_bookworm_slim postgres_16 arm64_debian_bookworm_slim; do
        docker run --rm -v "$HERE:/scan" -v "$HERE/work/$name/root:/rootfs:ro" "$IMAGE" \
            python3 /scan/scan.py "$name"
    done
} > out/constdiv_scan.csv

for spec in busybox-Os=$DIST/busybox-Os busybox-O2=$DIST/busybox-O2 \
            pinned-x86-Os=$PIN/x86_64/busybox-Os pinned-x86-O2=$PIN/x86_64/busybox-O2 \
            pinned-arm64-Os=$PIN/aarch64/busybox-Os pinned-arm64-O2=$PIN/aarch64/busybox-O2; do
    label=${spec%%=*}
    path=${spec#*=}
    docker run --rm -v "$HERE:/scan" -v "$(CDPATH= cd -- "$(dirname -- "$path")" && pwd):/bins:ro" "$IMAGE" \
        python3 /scan/scan.py --binary "$label=/bins/$(basename "$path")"
done >> out/constdiv_scan.csv

RUNSELF="$HERE/$(basename -- "$0")"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "out/$STAMP"
cp out/constdiv_scan.csv "out/$STAMP/constdiv_scan.csv"
{
    echo "run_sha256,$(sha256sum "$RUNSELF" | cut -d' ' -f1)"
    echo "run_path,run.sh"
    echo "probe,corpus_sites"
    echo "started,$STAMP"
    echo "scan_sha256,$(sha256sum out/constdiv_scan.csv | cut -d' ' -f1)"
    echo "site_rows,$(grep -c '^R,' out/constdiv_scan.csv)"
    grep '^D,.*tool_version' out/constdiv_scan.csv | cut -d, -f2,4 | sort -u | while IFS= read -r l; do
        echo "decoder,${l}"
    done
} > "out/$STAMP/passport.txt"

echo "wrote out/constdiv_scan.csv and out/$STAMP/passport.txt"
grep -c '^R,' out/constdiv_scan.csv | sed 's/^/  site rows: /'
grep '^D,.*tool_version' out/constdiv_scan.csv | cut -d, -f2,4 | sort -u | sed 's/^/  scanned by: /'
