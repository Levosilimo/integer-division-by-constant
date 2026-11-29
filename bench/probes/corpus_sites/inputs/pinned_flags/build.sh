#!/bin/sh
set -eu
ARCH=${1:-x86_64}
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
OUT="$HERE/out/$ARCH"
IMAGE=gcc@sha256:07280eb2e744f1b7a2d8d4a3894c089ea07266c109758afc388a634bd098e4eb
VER=1.36.1
mkdir -p "$OUT"

docker run --rm -v "$OUT:/out" -w /build "$IMAGE" sh -eu -c '
  set -x
  curl -fsSL "https://busybox.net/downloads/busybox-'$VER'.tar.bz2" -o bb.tar.bz2
  echo "tarball_sha256,$(sha256sum bb.tar.bz2 | cut -d" " -f1)"
  echo "cc,$(gcc -dumpfullversion) $(gcc -dumpmachine)"
  tar xf bb.tar.bz2 && cd busybox-'$VER' && make defconfig >/dev/null
  for opt in CONFIG_TC CONFIG_TCENABLED; do
    sed -i "s/^$opt=y/# $opt is not set/" .config
  done
  yes "" | make oldconfig >/dev/null 2>&1 || true
  build() {
    tag=$1; shift
    make clean >/dev/null
    make -j"$(nproc)" HOSTCFLAGS="$*" CFLAGS="$*" LDFLAGS="-static" >/dev/null 2>&1 || { echo "fail_$tag"; return 1; }
    cp busybox "/out/busybox-$tag"
    echo "size_$tag,$(stat -c%s "/out/busybox-$tag")"
  }
  for O in O0 O1 O2 O3 Os; do build "$O" "-$O -mtune=generic"; done
  build O2lto "-O2 -mtune=generic -flto"
' 2>&1 | grep -E "^(tarball_sha256|cc|size_|fail_)"
echo "built into $OUT"
