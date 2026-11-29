#!/bin/sh
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
DIST=$HERE/../dist
mkdir -p "$DIST"

ISO_REL=${ISO_REL:-24.04.5.1}
ISO_BASE=${ISO_BASE:-https://releases.ubuntu.com/$ISO_REL}
ISO_NAME=${ISO_NAME:-ubuntu-${ISO_REL}-desktop-amd64.iso}
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
PATCHED=$DIST/refbench-live-$STAMP.iso

if [ -n "${ISO:-}" ]; then
    ISO_SRC=$ISO
    echo "== using $ISO_SRC"
else
    ISO_SRC=$DIST/$ISO_NAME
    if [ ! -f "$ISO_SRC" ]; then
        echo "== fetching $ISO_BASE/$ISO_NAME and its SHA256SUMS"
        curl -fsSL -A "Mozilla/5.0" -o "$ISO_SRC" "$ISO_BASE/$ISO_NAME"
        curl -fsSL -A "Mozilla/5.0" -o "$DIST/SHA256SUMS" "$ISO_BASE/SHA256SUMS"
    fi
    echo "== verifying the download against Ubuntu's own SHA256SUMS"
    ( cd "$DIST" && grep " \*\?$ISO_NAME$" SHA256SUMS | sha256sum -c - ) || {
        echo "   REFUSED: $ISO_SRC does not match the published hash; delete it and run again" >&2
        exit 1; }
fi

WORK=$DIST/live-work
rm -rf "$WORK"; mkdir -p "$WORK"

echo "== extracting the boot configuration"
xorriso -osirrox on -indev "$ISO_SRC" -extract /boot/grub/grub.cfg "$WORK/grub.cfg" >/dev/null 2>&1

PARAMS="persistent systemd.unit=multi-user.target lockdown=none quiet"

patch_cfg() {
    awk -v p="$PARAMS" '
        !done && /^[[:space:]]*(linux|linuxefi)/ && index($0, "systemd.unit=multi-user.target") == 0 {
            print $0 " " p; done = 1; next
        }
        { print }' "$1" > "$1.new" && mv "$1.new" "$1"
    if ! grep -q "^set timeout=" "$1"; then
        printf 'set timeout=0\nset timeout_style=hidden\n' | cat - "$1" > "$1.new" && mv "$1.new" "$1"
    fi
}
patch_cfg "$WORK/grub.cfg"

cat > "$WORK/patch.sh" <<PATCH
set -e
xorriso -indev /src/$(basename "$ISO_SRC") -outdev /work/$(basename "$PATCHED") \\
    -map /work/grub.cfg /boot/grub/grub.cfg \\
    -boot_image any replay
PATCH

echo "== repacking (the signed shim, kernel and modules are carried over byte for byte)"
docker run --rm -v "$WORK:/work" -v "$DIST:/src" ubuntu@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852 bash -c \
    "apt-get update -qq && apt-get install -y -qq xorriso >/dev/null && sh /work/patch.sh" 2>&1 | tail -6

mv -f "$WORK/$(basename "$PATCHED")" "$PATCHED"

echo
echo "   ISO: $PATCHED"
echo "   next: sudo sh flash_usb.sh $PATCHED /dev/sdX"
