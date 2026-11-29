#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
VER=1.36.1
OUT="$HERE/out"
mkdir -p "$OUT"

docker run --rm -v "$OUT:/out" -w /build alpine:3.20 sh -eu -c '
  apk add --no-cache build-base linux-headers curl >/dev/null 2>&1
  curl -fsSL "https://busybox.net/downloads/busybox-'$VER'.tar.bz2" -o bb.tar.bz2
  echo "busybox_tarball_sha256,$(sha256sum bb.tar.bz2 | cut -d" " -f1)"
  echo "cc,$(cc --version | head -1)"
  tar xf bb.tar.bz2
  cd busybox-'$VER'
  make defconfig >/dev/null
  for O in O0 O1 O2 O3 Os; do
    make clean >/dev/null
    make -j"$(nproc)" HOSTCFLAGS="-$O" CFLAGS="-$O" LDFLAGS="-static" >/dev/null 2>&1
    cp busybox /out/busybox-$O
    echo "size_$O,$(stat -c%s /out/busybox-$O)"
  done
  make clean >/dev/null
  make -j"$(nproc)" HOSTCFLAGS="-O2" CFLAGS="-O2 -flto" LDFLAGS="-static -flto" >/dev/null 2>&1
  cp busybox /out/busybox-O2lto
  echo "size_O2lto,$(stat -c%s /out/busybox-O2lto)"
' | tee "$OUT/build_flags.txt"
echo "built into $OUT"
