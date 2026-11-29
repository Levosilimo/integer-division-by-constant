#!/bin/sh
set -eu
IMG=${1:-debian:bookworm-slim}
NAME="arm64_$(printf '%s' "$IMG" | tr -c 'a-zA-Z0-9.\n' '_')"
OUT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/work/$NAME

rm -rf "$OUT"
mkdir -p "$OUT/root"

docker pull --quiet --platform linux/arm64 "$IMG" >/dev/null
DIGEST=$(docker image inspect --format '{{index .RepoDigests 0}}' "$IMG")
CONFIG=$(docker image inspect --format '{{.Id}}' "$IMG" | cut -c8-19)
CID=$(docker create --platform linux/arm64 "$IMG")
docker export "$CID" > "$OUT/rootfs.tar"
docker rm "$CID" >/dev/null
tar -xf "$OUT/rootfs.tar" -C "$OUT/root"

{
  echo "image,$IMG"
  echo "arch,arm64"
  echo "digest,arm64@sha256:$CONFIG"
  echo "rootfs_sha256,$(sha256sum "$OUT/rootfs.tar" | cut -d' ' -f1)"
  echo "rootfs_bytes,$(wc -c < "$OUT/rootfs.tar")"
  echo "image_id,$(docker image inspect --platform linux/arm64 --format '{{.Id}}' "$IMG")"
  echo "files,$(find "$OUT/root" -type f | wc -l)"
} > "$OUT/meta.txt"
cat "$OUT/meta.txt"
echo "harvested into $OUT"
