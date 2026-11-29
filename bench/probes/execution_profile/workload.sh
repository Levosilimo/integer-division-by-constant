#!/bin/sh
BB=${BB:-$(command -v busybox)}
case "$BB" in /*) ;; *) BB=$(pwd)/$BB ;; esac
[ -x "$BB" ] || { echo "workload: no busybox binary to run (BB=$BB)" >&2; exit 2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1

i=0
while [ $i -lt 60 ]; do
  printf 'sample %s %s\n' "$i" "$((i * 7919))" > "f$i.txt"
  i=$((i + 1))
done
mkdir -p a/b/c
cp f1.txt f2.txt a/ && cp f3.txt a/b/ && cp f4.txt a/b/c/

date '+%Y-%m-%d %H:%M:%S' >/dev/null
"$BB" date -u '+%s' >/dev/null
i=0
while [ $i -lt 20 ]; do
  "$BB" date "+%T" >/dev/null
  i=$((i + 1))
done

s=0
i=1
while [ $i -lt 4000 ]; do
  s=$((s + i / 7 + i / 60 + i / 86400 + i % 97))
  i=$((i + 1))
done
printf '%s\n' "$s"

"$BB" du -sk a >/dev/null
"$BB" find a -type f | wc -l >/dev/null
"$BB" wc -l f*.txt | tail -1 >/dev/null
"$BB" md5sum f1.txt f30.txt >/dev/null
"$BB" sort -n f1.txt f2.txt f3.txt >/dev/null
"$BB" grep -c sample f*.txt | tail -1 >/dev/null

"$BB" awk 'BEGIN { t=0; for (i=1;i<3000;i++) t += int(i/13) + i/4; print t }'

i=0
while [ $i -lt 500 ]; do
  "$BB" printf '%d %05d\n' "$i" "$((i / 11))" >/dev/null
  i=$((i + 1))
done

echo workload-done
