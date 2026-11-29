#!/bin/sh
set -eu

DEV=${1:?usage: make_stick.sh /dev/sdX}
HERE=$(cd "$(dirname "$0")" && pwd)
BENCH=$(cd "$HERE/.." && pwd)
DIST=$BENCH/dist
LIVE=$HERE
ISO=${ISO:-$DIST/ubuntu-24.04.5.1-desktop-amd64.iso}
PAYLOAD=${PAYLOAD:-$DIST/live-payload}

[ "$(id -u)" = 0 ] || { echo "run as root: this writes partition tables and filesystems" >&2; exit 1; }
case "$DEV" in /dev/sd?|/dev/nvme?n?) : ;; *) echo "refusing $DEV: pass a whole disk" >&2; exit 1 ;; esac
[ -f "$ISO" ] || { echo "no ISO at $ISO" >&2; exit 1; }
[ -f "$PAYLOAD/opt/refbench/IMAGE" ] || { echo "no payload at $PAYLOAD - run make_payload.sh first" >&2; echo it 1; }
CORE=$(awk '/^core/ {print $2; exit}' "$PAYLOAD/opt/refbench/IMAGE")

echo "target  $DEV ($(blockdev --getsize64 "$DEV" | awk '{printf "%.0f GB", $1/1e9}'))"
echo "image   $ISO"
echo "payload core $CORE"
if [ "${YES:-0}" = 1 ]; then
    echo "   (YES=1: skipping the typed confirmation)"
else
    printf 'Everything on %s will be overwritten. Type the device name: ' "$DEV"
    read -r confirm </dev/tty
    [ "$confirm" = "$DEV" ] || { echo "aborted"; exit 1; }
fi

cleanup() {
    for m in ${ESP:-} ${CW:-} ${RES:-} ${MNT:-} ${LOOP:-}; do
        [ -n "$m" ] && mountpoint -q "$m" 2>/dev/null && umount "$m" 2>/dev/null
    done
    return 0
}
trap 'cleanup' EXIT INT TERM

echo "== partitioning"
udevadm lock --device="$DEV" sh -c "wipefs -a '$DEV' >/dev/null; dd if=/dev/zero of='$DEV' bs=1M count=4 status=none"
udevadm lock --device="$DEV" sfdisk -W always -- "$DEV" >/dev/null <<'TABLE'
label: gpt
size=2MiB,   type=21686148-6449-6E6F-744E-656564454649, name="BIOS boot"
size=512MiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="ESP"
size=8GiB,   type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="RBSPARE"
size=8GiB,   type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="REFBENCH"
type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="RBROOT"
TABLE
partprobe "$DEV" 2>/dev/null || true
udevadm settle
lsblk -o NAME,SIZE,PARTLABEL "$DEV" | sed 's/^/   /'

echo "== filesystems"
udevadm lock --device="${DEV}2" mkfs.fat -F32 -n RBEFI "${DEV}2" >/dev/null
udevadm lock --device="${DEV}3" mkfs.ext4 -q -F -L RBSPARE -m 0 "${DEV}3"
udevadm lock --device="${DEV}4" mkfs.ext4 -q -F -L REFBENCH -m 0 "${DEV}4"
udevadm lock --device="${DEV}5" mkfs.ext4 -q -F -L RBROOT -m 1 "${DEV}5"

echo "== copying the ISO contents (about six gigabytes)"
MNT=$(mktemp -d); LOOP=$(mktemp -d)
mount -o ro,loop "$ISO" "$LOOP"
mount "${DEV}5" "$MNT"
cp -a "$LOOP/." "$MNT/"
umount "$LOOP"; rmdir "$LOOP"
echo "$CORE" > "$MNT/casper/core_sha256"

echo "== installing GRUB"
ESP=$(mktemp -d); mount "${DEV}2" "$ESP"
if ! g_out=$(grub-install --target=x86_64-efi --efi-directory="$ESP" --boot-directory="$MNT/boot" \
        --removable --uefi-secure-boot --no-nvram \
        --modules="part_gpt part_msdos ext2 fat normal linux search search_label search_fs_uuid all_video echo" 2>&1); then
    echo "$g_out" | tail -5 >&2
    echo "   REFUSED: grub-install for UEFI failed" >&2
    exit 1
fi
echo "   UEFI: $(echo "$g_out" | tail -1)"

root_uuid=$(blkid -s UUID -o value "${DEV}5" 2>/dev/null || true)
cat > "$ESP/EFI/BOOT/grub.cfg" <<EFIGRUB
# Built by bench/live/make_stick.sh - do not edit the hint device here: there is none, by design.
search --no-floppy --label RBROOT --set=root
if [ "\$root" = "" ]; then
    search --no-floppy --fs-uuid ${root_uuid} --set=root
fi
if [ "\$root" != "" ] && [ -f (\$root)/boot/grub/grub.cfg ]; then
    set prefix=(\$root)/boot/grub
    configfile \$prefix/grub.cfg
fi
# Last resort: ask every partition GRUB can read.
for d in hd0 hd1 hd2 hd3 hd4 hd5 hd6 hd7; do
    for p in 1 2 3 4 5 6 7 8; do
        if [ -f (\$d,gpt\$p)/boot/grub/grub.cfg ]; then
            set root=(\$d,gpt\$p)
            set prefix=(\$root)/boot/grub
            configfile \$prefix/grub.cfg
        fi
        if [ -f (\$d,msdos\$p)/boot/grub/grub.cfg ]; then
            set root=(\$d,msdos\$p)
            set prefix=(\$root)/boot/grub
            configfile \$prefix/grub.cfg
        fi
    done
done
echo "refbench: no partition on this machine carried /boot/grub/grub.cfg"
sleep 5
EFIGRUB
echo "   UEFI: EFI/BOOT/grub.cfg written to search by label RBROOT (uuid ${root_uuid:-unknown})"
if ! g_out=$(grub-install --target=i386-pc --boot-directory="$MNT/boot" --recheck "$DEV" \
        --modules="part_gpt part_msdos ext2 fat normal linux search search_label search_fs_uuid search_fs_file all_video echo" 2>&1); then
    echo "$g_out" | tail -5 >&2
    echo "   REFUSED: grub-install for BIOS failed" >&2
    exit 1
fi
echo "   BIOS: $(echo "$g_out" | tail -1)"

cat > "$MNT/boot/grub/grub.cfg" <<'GRUB'
# Built by bench/live/make_stick.sh.
# NO `persistent`: without it casper keeps its writable overlay in RAM, so from the moment the machine boots the stick
# is read-only except the results partition. That is the whole point. With `persistent` every write the live system
# makes - journald, logs, caches - landed on the stick, and on shutdown the two met badly: the kernel answered
# "access beyond end of device" on the first sector of every partition (the block device reports no capacity once the
# USB stack is being torn down) while ext4 still had journal writes queued, aborted the journal and remounted
# read-only. Twice out of two. A read-only medium cannot lose a write it never receives.
# The payload therefore lives in the RBROOT filesystem, which is part of the read-only root, not in an overlay.
# multi-user.target skips a desktop that measures nothing;
# lockdown=none keeps perf_event_open usable under Secure Boot (with lockdown the counters are refused even to root and
# the harness falls back to TSC time - numbers that look normal and are not the divider's price);
# There is deliberately no live-media= here: `live-media=LABEL=RBROOT` makes casper answer "Unable to find a medium
# containing a live file system", because the label form is not what its parser expects. Letting casper scan works and
# is what was verified; on a machine with another casper install the scan could pick the wrong one, and
# live-media=/dev/disk/by-label/RBROOT is the next thing to try if that ever happens.
set timeout=0
set timeout_style=hidden
set default=0

menuentry "refbench live capture" --class ubuntu {
    insmod all_video
    set gfxpayload=keep
    linux /casper/vmlinuz boot=casper noprompt systemd.unit=multi-user.target lockdown=none quiet ---
    initrd /casper/initrd
}

menuentry "refbench live capture (verbose)" {
    insmod all_video
    linux /casper/vmlinuz boot=casper noprompt systemd.unit=multi-user.target lockdown=none verbose ---
    initrd /casper/initrd
}
GRUB
umount "$ESP"; rmdir "$ESP"
umount "$MNT"; rmdir "$MNT"

echo "== units into the live layer"
LAYER="$MNT/casper/minimal.standard.live.squashfs"
[ -f "$LAYER" ] || { echo "   REFUSED: no $LAYER in the image" >&2; exit 1; }
LR=$(mktemp -d)
unsquashfs -d "$LR" -no-progress "$LAYER" >/dev/null
UD="$LR/etc/systemd/system"
mkdir -p "$UD/multi-user.target.wants"
cp "$LIVE/refbench-live.service" "$LIVE/mnt-refbench.mount" "$UD/"
ln -sf /etc/systemd/system/refbench-live.service "$UD/multi-user.target.wants/refbench-live.service"
ln -sf /etc/systemd/system/mnt-refbench.mount "$UD/multi-user.target.wants/mnt-refbench.mount"
ln -sf /dev/null "$UD/getty@tty1.service"
ln -sf /dev/null "$UD/casper.service"
ln -sf /dev/null "$UD/cdrom.mount"
ln -sf /dev/null "$UD/cdrom.target"
( cd "$LIVE" && sha256sum refbench-live.service mnt-refbench.mount ) > "$LR/etc/refbench-units.sha256"
mksquashfs "$LR" "$LAYER.new" -comp xz -b 131072 -noappend -no-progress >/dev/null
mv "$LAYER" "$LAYER.orig"
mv "$LAYER.new" "$LAYER"
rm -rf "$LR"
echo "   packed $(basename "$LAYER"); the previous layer is kept beside it as .orig"
sync

RES=$(mktemp -d); mount "${DEV}4" "$RES"
mkdir -p "$RES/refbench-results"
rm -rf "$RES/payload"
cp -a "$PAYLOAD/opt/refbench" "$RES/payload"
chmod 600 "$RES/payload/capture.env" 2>/dev/null || true
echo "   payload: $RES/payload ($(du -sh "$RES/payload" | cut -f1))"
cat > "$RES/README.txt" <<'EOF'
This partition holds captures. One file per run, <host>_<UTC stamp>_refbench.csv, plain text - `cat` is enough to read
one. Nothing here is packed, and nothing needs this stick: a card reader on any Linux mounts it.
EOF
umount "$RES"; rmdir "$RES"

echo "== checking"
blockdev --rereadpt "$DEV" 2>/dev/null || true; udevadm settle
lsblk -o NAME,SIZE,LABEL "$DEV" | sed 's/^/   /'
MNT=$(mktemp -d); mount -o ro "${DEV}5" "$MNT"
for f in casper/vmlinuz casper/initrd casper/minimal.squashfs boot/grub/i386-pc/core.img; do
    [ -e "$MNT/$f" ] || { echo "   REFUSED: $f missing from the root partition" >&2; exit 1; }
done
echo "   root: vmlinuz, initrd, the base squashfs and the BIOS core image are in place"
umount "$MNT"
MNT=$(mktemp -d); mount -o ro "${DEV}2" "$MNT"; ls "$MNT/EFI/BOOT" | sed 's/^/   EFI: /'; umount "$MNT"; rmdir "$MNT"
MNT=$(mktemp -d); mount -o ro "${DEV}3" "$MNT"
got=$(python3 "$MNT/opt/refbench/tools/core_stamp.py" "$MNT/opt/refbench/core")
umount "$MNT"; rmdir "$MNT"
[ "$got" = "$CORE" ] || { echo "   REFUSED: the payload's binary does not match the blocks.c beside it" >&2; exit 1; }
echo "   payload: core $CORE matches blocks.c"
echo
echo "ready. Secure Boot stays on: the ESP carries Canonical's signed shim ($(dpkg -W -f='${Version}' shim-signed 2>/dev/null))."
