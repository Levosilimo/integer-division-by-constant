#!/bin/sh
set -eu

ISO=${1:?usage: flash_usb.sh <patched.iso> /dev/sdX}
DEV=${2:?usage: flash_usb.sh <patched.iso> /dev/sdX}
PAYLOAD=${PAYLOAD:-$(cd "$(dirname "$0")/../dist" && pwd)/live-payload/upper}

[ "$(id -u)" = 0 ] || { echo "run as root: the write goes to a block device" >&2; exit 1; }
[ -b "$DEV" ] || { echo "$DEV is not a block device" >&2; exit 1; }
[ -f "$ISO" ] || { echo "$ISO does not exist" >&2; exit 1; }
case "$DEV" in
    /dev/sd?|/dev/nvme?n?) : ;;
    *) echo "refusing: $DEV does not look like a whole disk (partition numbers are not allowed here)" >&2; exit 1 ;;
esac

if grep -q "^$DEV" /proc/mounts; then
    echo "refusing: $DEV or one of its partitions is mounted" >&2; exit 1
fi

SIZE=$(blockdev --getsize64 "$DEV")
echo "target  $DEV  ($((SIZE / 1000000000)) GB)"
echo "image   $ISO  ($(stat -c %s "$ISO") bytes)"
[ -f "$PAYLOAD/opt/refbench/IMAGE" ] || { echo "no payload at $PAYLOAD - run make_payload.sh first" >&2; exit 1; }
if [ "${YES:-0}" = 1 ]; then
    echo "   (YES=1: skipping the typed confirmation)"
else
    printf 'Everything on %s will be overwritten. Type the device name to continue: ' "$DEV"
    read -r confirm </dev/tty
    [ "$confirm" = "$DEV" ] || { echo "aborted"; exit 1; }
fi

echo "== 1. writing the image"
dd if="$ISO" of="$DEV" bs=4M conv=fsync status=progress
sync

echo "== 2. moving the GPT's backup header to the end of the stick"
sgdisk -e "$DEV" >/dev/null

echo "== 3. adding the persistence partition"
TABLE=$(sfdisk -d "$DEV" 2>/dev/null)
START=$(printf '%s\n' "$TABLE" | awk '
    /^\/dev\// {
        s = 0; z = 0
        if (match($0, /start=[ ]*[0-9]+/)) { t = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", t); s = t + 0 }
        if (match($0, /size=[ ]*[0-9]+/))  { t = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", t); z = t + 0 }
        if (s + z > m) m = s + z
    }
    END { print m }')
START=$(( (START + 2047) / 2048 * 2048 ))
LASTLBA=$(printf '%s\n' "$TABLE" | awk '/last-lba:/ { gsub(/[^0-9]/, "", $2); print $2 + 0 }')
[ -n "$START" ] && [ -n "$LASTLBA" ] || { echo "could not read the partition table back" >&2; exit 1; }
COUNT=$((LASTLBA - START))
echo "   partition 4: start=$START size=$COUNT"
sfdisk --append --no-reread "$DEV" <<TABLE
$DEV\4 : start=$START, size=$COUNT, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="casper-rw"
TABLE

echo "== 4. restoring the isohybrid boot code in the first 440 bytes"
dd if="$ISO" of="$DEV" bs=440 count=1 conv=notrunc status=none

blockdev --rereadpt "$DEV" 2>/dev/null || true
udevadm settle 2>/dev/null || true

PART=${DEV}4
echo "== 5. formatting $PART"
mkfs.ext4 -q -F -L casper-rw "$PART"

echo "== 6. copying the payload"
MNT=$(mktemp -d)
mount "$PART" "$MNT"
cp -a "$PAYLOAD/." "$MNT/"
mkdir -p "$MNT/upper"
cp -a "$PAYLOAD/." "$MNT/upper/"
sync
umount "$MNT"
rmdir "$MNT"

echo "== checking what was written"
blockdev --rereadpt "$DEV" 2>/dev/null || true
udevadm settle 2>/dev/null || true
blkid "$PART" | sed 's/^/   /' || { echo "   the persistence partition is not readable" >&2; exit 1; }
MNT=$(mktemp -d); mount -o ro "$PART" "$MNT"
want=$(awk "/^core/ {print $2; exit}" "$MNT/opt/refbench/IMAGE")
got=$(python3 "$MNT/opt/refbench/tools/core_stamp.py" "$MNT/opt/refbench/core")
umount "$MNT"; rmdir "$MNT"
echo "   payload core $got"
[ "$want" = "$got" ] || { echo "   REFUSED: the payload's binary was not built from the blocks.c beside it" >&2; exit 1; }

MNT=$(mktemp -d); mount -o ro "${DEV}1" "$MNT" 2>/dev/null || mount -o ro "${DEV}1" "$MNT"
[ -f "$MNT/casper/filesystem.squashfs" ] || { echo "   REFUSED: no casper/filesystem.squashfs in the ISO partition" >&2; umount "$MNT"; exit 1; }
grep -c "systemd.unit=multi-user.target" "$MNT/boot/grub/grub.cfg" | sed 's/^/   boot entries carrying the session: /'
umount "$MNT"; rmdir "$MNT"

echo
echo "ready. Boot it on the target machine with Secure Boot ON; the session starts by itself."
echo "the result lands in /refbench-results on the casper-rw partition, and in the collector when the network answers."
