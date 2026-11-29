#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
OUT="$HERE/bin"
IMAGE=gcc@sha256:07280eb2e744f1b7a2d8d4a3894c089ea07266c109758afc388a634bd098e4eb
mkdir -p "$OUT"
docker run --rm -v "$OUT:/out" -w /build "$IMAGE" sh -eu -c '
  curl -fsSL https://busybox.net/downloads/busybox-1.36.1.tar.bz2 -o bb.tar.bz2
  tar xf bb.tar.bz2 && cd busybox-1.36.1 && make defconfig >/dev/null
  for opt in CONFIG_TC CONFIG_TCENABLED; do sed -i "s/^$opt=y/# $opt is not set/" .config; done
  yes "" | make oldconfig >/dev/null 2>&1 || true
  build() { tag=$1; shift; make clean >/dev/null; make -j"$(nproc)" CFLAGS="$*" LDFLAGS="-static" >/dev/null 2>&1; cp busybox "/out/busybox-$tag"; echo "size_$tag,$(stat -c%s "/out/busybox-$tag")"; }
  build generic "-O2 -mtune=generic"
  build a72     "-O2 -mcpu=cortex-a72"
  build a53     "-O2 -mcpu=cortex-a53"
  build a53nofix "-O2 -mcpu=cortex-a53 -mno-fix-cortex-a53-843419 -mno-fix-cortex-a53-835769"
  build archcrc "-O2 -march=armv8-a+crc -mtune=cortex-a53"
  build tunea72only "-O2 -march=armv8-a -mtune=cortex-a72"
  echo "cc,$(gcc -dumpfullversion)"
' 2>&1 | grep -E "^(size_|cc)"
