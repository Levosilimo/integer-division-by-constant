#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$HERE/../core" && pwd)
REPEATS=${REPEATS:-3}
DEST=${DEST:-$HERE/captures}
mkdir -p "$DEST"
host=$(uname -n | cut -d. -f1)
for i in $(seq 1 "$REPEATS"); do
    stamp=$(date -u +%Y%m%dT%H%M%SZ)
    out=$DEST/${host}_${stamp}_refbench.csv
    VERIFY=1 EVENT=${EVENT:-} COUNT_EVENT=${COUNT_EVENT:-} OUT=$out sh "$CORE/run.sh"
    printf '%s\n' "$(basename "$out")"
    sleep 2
done
