#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
IDF=${IDF_IMAGE:-espressif/idf@sha256:9a0d68e8703290b80a3ccacaf800ae05af59ab667013e8cfef909dc9997d8db6}
BOARDS=${BOARDS:-esp32c3 esp32s3}
fail=0

say() { printf '   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=1; }

if ! command -v docker >/dev/null 2>&1; then
    say "docker is not here, so no board is built; this is a skip, not a pass"
    exit 2
fi
if ! docker image inspect "$IDF" >/dev/null 2>&1; then
    say "image $IDF is not local; not pulling it here, because a build gate must not need the network"
    exit 2
fi

for board in $BOARDS; do
    out=$(docker run --rm -v "$ROOT:/proj" -w /proj/core/hosts/esp32 "$IDF" \
          bash -c "rm -rf build build-$board sdkconfig; idf.py set-target $board >/dev/null 2>&1; idf.py build 2>&1" || true)
    if printf '%s' "$out" | grep -q "Project build complete"; then
        say "$board builds"
    else
        bad "$board does not build:"
        printf '%s\n' "$out" | grep -E "error:|FAILED" | head -5
    fi
    docker run --rm -v "$ROOT:/proj" "$IDF" bash -c 'rm -rf /proj/core/hosts/esp32/build* /proj/core/hosts/esp32/sdkconfig' >/dev/null 2>&1 || true
done
exit "$fail"
