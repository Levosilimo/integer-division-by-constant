#!/bin/sh
CC1=${1:-$HOME/code/compiler-models/build-a64/gcc/cc1}
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

count() {
	list=$1 want=$2 tot=0 hit=0
	while read -r d; do
		sed "s/DIV/$d/" "$HERE/gcc-umulh-probe.c" > "$T/t.c"
		"$CC1" -quiet -O2 -mcpu=cortex-a72 -nostdinc "$T/t.c" -o "$T/t.s" 2>/dev/null
		grep -q umulh "$T/t.s" && hit=$((hit + 1))
		tot=$((tot + 1))
	done < "$list"
	echo "$want: $hit/$tot"
}

python3 - "$T" <<'PY'
import sys
t = sys.argv[1]
odd = [d for d in range(3, 602) if d % 2 and d & (d - 1) != 0]
even = [d for d in range(2, 582) if d % 2 == 0 and d & (d - 1) != 0]
open(f"{t}/odd.txt", "w").write("\n".join(map(str, odd)))
open(f"{t}/even.txt", "w").write("\n".join(map(str, even)))
PY

count "$T/odd.txt" odd
count "$T/even.txt" even
