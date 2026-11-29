#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
VER=1.36.1
IMG=alpine:3.20
OUT="$HERE/out"
mkdir -p "$OUT"

docker run --rm -v "$OUT:/out" -w /build "$IMG" sh -eu -c '
  apk add --no-cache build-base linux-headers curl >/dev/null
  curl -fsSL "https://busybox.net/downloads/busybox-'$VER'.tar.bz2" -o bb.tar.bz2
  echo "busybox_tarball_sha256,$(sha256sum bb.tar.bz2 | cut -d" " -f1)"
  tar xf bb.tar.bz2
  cd busybox-'$VER'
  make defconfig >/dev/null
  echo "cc,$(cc --version | head -1)"
  echo "musl,$(apk info -v musl | head -1)"
  make -j"$(nproc)" HOSTCFLAGS="-Os" CFLAGS="-Os" LDFLAGS="-static" >/dev/null 2>&1
  cp busybox /out/busybox-Os
  echo "size_Os,$(stat -c%s /out/busybox-Os)"
  make clean >/dev/null
  make -j"$(nproc)" HOSTCFLAGS="-O2" CFLAGS="-O2" LDFLAGS="-static" >/dev/null 2>&1
  cp busybox /out/busybox-O2
  echo "size_O2,$(stat -c%s /out/busybox-O2)"
' | tee "$OUT/build.txt"
echo "built into $OUT"
