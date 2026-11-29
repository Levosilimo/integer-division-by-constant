#!/bin/sh
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
BENCH=$(cd "$HERE/.." && pwd)
LIVE="$BENCH/live"
CORE=$(cd "$BENCH/../core" && pwd)
MARKER_NAME=".stick-id"

dry=0; rollback=0; allow_dirty=0; force=0; dev=""; payload=""
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) dry=1 ;;
        --rollback) rollback=1 ;;
        --allow-dirty) allow_dirty=1 ;;
        --force) force=1 ;;
        --dev) dev=${2:?--dev needs a device}; shift ;;
        --dev=*) dev=${1#--dev=} ;;
        --payload) payload=${2:?--payload needs a directory}; shift ;;
        --payload=*) payload=${1#--payload=} ;;
        -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

say() { echo "== $*"; }
die() { code=$1; shift; echo "REFUSED ($code): $*" >&2; exit "$code"; }
short() { printf '%s' "${1%${1#????????}}"; }

SUDO=""
if [ "$(id -u)" = 0 ]; then SUDO=""
elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then SUDO="sudo -n"
elif [ "$dry" = 1 ] || [ "$rollback" = 1 ] && [ "$dry" = 1 ]; then SUDO=""
else die 2 "this needs root to mount the stick: sudo sh bench/live/update_stick.sh"; fi

core=$(python3 "$CORE/../tools/build.py" --digest "$CORE")
commit=$(git -C "$(cd "$BENCH/.." && pwd)" rev-parse --short HEAD 2>/dev/null || echo unknown)
if [ -n "$(git -C "$(cd "$BENCH/.." && pwd)" status --porcelain --untracked-files=no 2>/dev/null)" ]; then dirty=1; else dirty=0; fi
if [ "$dirty" = 1 ] && [ "$allow_dirty" = 0 ] && [ "$rollback" = 0 ]; then
    git -C "$(cd "$BENCH/.." && pwd)" status --short --untracked-files=no | sed 's/^/   /' >&2
    die 3 "the tree has uncommitted changes, so its core is not a version; commit them or pass --allow-dirty"
fi
say "tree: commit=$commit dirty=$dirty core=$(short "$core")"

if [ -z "${COLLECTOR_ENV:-}" ]; then
    for cand in "${HOME:-/root}/.config/arch-bench/collector.env" \
                "$(getent passwd "${SUDO_USER:-$(id -un)}" 2>/dev/null | cut -d: -f6)/.config/arch-bench/collector.env"; do
        if [ -n "$cand" ] && [ -f "$cand" ]; then COLLECTOR_ENV=$cand; export COLLECTOR_ENV; break; fi
    done
fi

if [ -z "$dev" ]; then
    disks=""
    for label in RBEFI RBROOT REFBENCH; do
        link=$(readlink -f "/dev/disk/by-label/$label" 2>/dev/null || true)
        [ -n "$link" ] || die 2 "no stick found: /dev/disk/by-label/$label does not exist"
        parent=$(lsblk -no PKNAME "$link" 2>/dev/null | head -1)
        [ -n "$parent" ] || die 2 "$label is on no disk table"
        disks="$disks
/dev/$parent"
    done
    dev=$(printf '%s\n' "$disks" | grep -v '^$' | sort -u)
    count=$(printf '%s\n' "$dev" | grep -c . || true)
    [ "$count" -eq 1 ] || die 2 "the three labels sit on $count disks ($(echo $dev)); refusing to guess, pass --dev"
fi
[ -b "$dev" ] || die 2 "$dev is not a block device"
parts=$(lsblk -nlo NAME,PARTLABEL "$dev" 2>/dev/null || lsblk -no NAME,PARTLABEL "$dev" | sed "s/[^A-Za-z0-9 ]//g")
sbdev=$(printf '%s\n' "$parts" | awk '$2=="RBROOT"{print "/dev/"$1}')
spare=$(printf '%s\n' "$parts" | awk '$2=="RBSPARE"{print "/dev/"$1}')
legacy_spare=$(printf '%s\n' "$parts" | awk '$2=="casper-rw"{print "/dev/"$1}')
outdev=$(printf '%s\n' "$parts" | awk '$2=="REFBENCH"{print "/dev/"$1}')
[ -n "$sbdev" ] || die 2 "$dev carries no RBROOT partition (it is what casper boots from)"
[ -n "$outdev" ] || die 2 "$dev carries no REFBENCH partition"
say "stick: $dev (RBROOT=$(basename "$sbdev"), REFBENCH=$(basename "$outdev")${spare:+, unused casper-rw=$(basename "$spare")})"

outmnt=$(mktemp -d); sbmnt=$(mktemp -d); paydir=""
cleanup() {
    $SUDO umount "$sbmnt" 2>/dev/null || true
    $SUDO umount "$outmnt" 2>/dev/null || true
    [ -n "$paydir" ] && [ "$payload" = "" ] && rm -rf "$paydir"
    rmdir "$outmnt" "$sbmnt" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

have_commit=""; have_dirty=""; have_core=""
if [ "$dry" = 0 ]; then
    $SUDO mount "$outdev" "$outmnt"
    if [ -f "$outmnt/$MARKER_NAME" ]; then say "marker: $(head -1 "$outmnt/$MARKER_NAME")"
    else say "marker: absent - written when this install succeeds"; fi
    if [ -f "$outmnt/versions/current/VERSION" ]; then
        have_commit=$(sed -n 's/^commit=//p' "$outmnt/versions/current/VERSION")
        have_dirty=$(sed -n 's/^dirty=//p' "$outmnt/versions/current/VERSION")
        have_core=$(sed -n 's/^core_sha256=//p' "$outmnt/versions/current/VERSION")
        say "stick: commit=$have_commit dirty=$have_dirty core=$(short "$have_core")"
    else
        say "stick: no version record (built before this tool)"
    fi
    if [ -f "$outmnt/payload/VERSION" ]; then
        pay_stick=$(sed -n 's/^core_sha256=//p' "$outmnt/payload/VERSION")
        say "payload on the stick: core=$(short "$pay_stick")"
    else
        say "payload on the stick: none"
    fi
    $SUDO mount -o ro "$sbdev" "$sbmnt" 2>/dev/null || true
    layer=$(ls "$sbmnt"/casper/minimal.standard.live.squashfs 2>/dev/null | head -1)
    if [ -n "$layer" ] && command -v unsquashfs >/dev/null 2>&1; then
        img_units=$(unsquashfs -cat "$layer" etc/refbench-units.sha256 2>/dev/null | sha256sum | cut -d' ' -f1)
        repo_units=$( ( cd "$LIVE" && sha256sum refbench-live.service mnt-refbench.mount ) | sha256sum | cut -d' ' -f1)
        if [ -n "$img_units" ] && [ "$img_units" = "$repo_units" ]; then
            say "image units: current (the layer carries the unit set this tree has)"
        else
            say "note: the image's systemd units differ from this tree's - rebuilding the image (live/make_stick.sh) is
   what installs them; an update only moves the payload"
        fi
    else
        say "image units: cannot read the layer (unsquashfs missing, or no layer at '${layer:-nothing mounted}')"
    fi
    $SUDO umount "$sbmnt" 2>/dev/null || true
    fi

if [ "$rollback" = 1 ]; then
    [ "$dry" = 1 ] && die 2 "--rollback cannot be a dry run"
    ok=1
    if [ -d "$outmnt/payload.prev" ]; then
        $SUDO mv "$outmnt/payload" "$outmnt/payload.tmp"
        $SUDO mv "$outmnt/payload.prev" "$outmnt/payload"
        $SUDO mv "$outmnt/payload.tmp" "$outmnt/payload.prev"
        say "rolled back the payload"
    else
        echo "   no payload.prev on REFBENCH" >&2; ok=0
    fi
    $SUDO sync
    if [ "$ok" = 1 ]; then
        restored=$(sed -n 's/^core_sha256=//p' "$outmnt/payload/VERSION" 2>/dev/null || true)
        if [ -n "$restored" ]; then
            $SUDO rm -rf "$outmnt/versions/current"
            $SUDO mkdir -p "$outmnt/versions/current"
            $SUDO cp -a "$outmnt/payload/VERSION" "$outmnt/versions/current/VERSION"
            say "rollback done; the stick is back to core $(short "$restored")"
        else
            $SUDO rm -rf "$outmnt/versions/current"
            say "rollback done; the restored payload has no VERSION (it predates this tool), so the version record was cleared"
        fi
        $SUDO sync
        exit 0
    fi
    die 7 "nothing to roll back to"
fi

if [ -n "$payload" ]; then
    paydir=$payload
    [ -d "$paydir" ] || die 4 "$paydir is not a directory"
    say "payload: using $paydir"
else
    paydir=$(mktemp -d)
    say "payload: building"
    sh "$BENCH/live/make_payload.sh" "$paydir" >/dev/null || die 4 "make_payload.sh failed"
fi
root="$paydir/opt/refbench"
[ -x "$root/bin/refbench" ] || die 4 "the payload has no bin/refbench - the build produced no binary"
[ -f "$root/MANIFEST.sha256" ] || die 4 "the payload has no MANIFEST.sha256"
[ -f "$root/VERSION" ] || die 4 "the payload has no VERSION"
pay_core=$(sed -n 's/^core_sha256=//p' "$root/VERSION")
[ -n "$pay_core" ] || die 4 "the payload VERSION names no core_sha256"
[ "$pay_core" = "$core" ] || die 4 "the payload was built from core $(short "$pay_core"), the tree has $(short "$core")"

( cd "$root" && sha256sum -c --quiet MANIFEST.sha256 ) || die 4 "the payload disagrees with its own manifest"
say "rung 1: $(wc -l < "$root/MANIFEST.sha256") files match the manifest"

smoke=$("$root/bin/refbench" --no-verify --cpu=0 2>/dev/null | grep -E '^# core_sha256=|^two_outputs,d32,quotient,large' || true)
reported=$(printf '%s\n' "$smoke" | sed -n 's/^# core_sha256=//p' | head -1)
[ -n "$reported" ] || die 4 "the binary printed no core_sha256 - it is not the reference bench"
[ "$reported" = "$pay_core" ] || die 4 "the binary reports core $(short "$reported"), the payload says $(short "$pay_core")"
printf '%s\n' "$smoke" | grep -q '^two_outputs,d32,quotient,large' || die 4 "the binary printed no measurement rows"
say "rung 2: the binary reports core $(short "$reported") and a cell"

if [ "$dry" = 0 ]; then
    if [ -n "$have_core" ] && [ "$have_core" = "$pay_core" ] && [ "$have_commit" = "$commit" ] \
       && [ "$have_dirty" = "$dirty" ] && [ "$force" = 0 ]; then
        say "already at commit=$commit dirty=$dirty core=$(short "$pay_core") - nothing to do"
        exit 0
    fi
    if [ -n "$have_core" ] && [ "$have_core" != "$pay_core" ] && [ "$force" = 0 ]; then
        newer=$(git -C "$(cd "$BENCH/.." && pwd)" cat-file -e "$have_commit" 2>/dev/null && echo reachable || echo unknown)
        [ "$newer" = reachable ] || say "note: the stick's commit $have_commit is not in this tree's history"
    fi
fi

if [ "$dry" = 1 ]; then
    say "dry run: payload verified for core=$(short "$pay_core"), the stick was not mounted"
    exit 0
fi

if $SUDO mount -o ro "$sbdev" "$sbmnt" 2>/dev/null; then
    if [ -f "$sbmnt/boot/grub/grub.cfg" ] && grep -q 'persistent' "$sbmnt/boot/grub/grub.cfg"; then
        $SUDO mount -o remount,rw "$sbmnt" 2>/dev/null || true
        $SUDO sed -i 's/ *persistent//g' "$sbmnt/boot/grub/grub.cfg"
        $SUDO sync
        say "removed 'persistent' from the kernel command line: the live overlay belongs in RAM, not on this stick"
    fi
    $SUDO umount "$sbmnt" 2>/dev/null || true
fi

$SUDO rm -rf "$outmnt/payload.new"
$SUDO mkdir -p "$outmnt/payload.new"
$SUDO cp -a "$root/." "$outmnt/payload.new/"
$SUDO chmod 600 "$outmnt/payload.new/capture.env" 2>/dev/null || true
say "copied to payload.new on REFBENCH"

( cd "$outmnt/payload.new" && $SUDO sha256sum -c --quiet MANIFEST.sha256 ) || {
    $SUDO rm -rf "$outmnt/payload.new"
    $SUDO sync
    die 5 "the copy on the stick disagrees with the payload; the previous payload was left untouched"
}
say "rung 1 on the stick: the copy matches file for file"

$SUDO rm -rf "$outmnt/payload.prev"
[ -d "$outmnt/payload" ] && $SUDO mv "$outmnt/payload" "$outmnt/payload.prev"
$SUDO mv "$outmnt/payload.new" "$outmnt/payload"
say "swapped; the previous payload is kept at payload.prev on REFBENCH"

if [ -n "$legacy_spare" ]; then
    cw=$(mktemp -d)
    if $SUDO mount "$legacy_spare" "$cw" 2>/dev/null; then
        if [ -e "$cw/opt/refbench" ] || [ -e "$cw/upper" ]; then
            $SUDO rm -rf "$cw/opt/refbench" "$cw/upper" "$cw/etc"
            $SUDO sync
            say "removed the superseded payload from the overlay partition"
        fi
        $SUDO umount "$cw"
    fi
    rmdir "$cw" 2>/dev/null || true
    spare=$legacy_spare
fi
if [ -n "$spare" ]; then
    cur=$(blkid -s LABEL -o value "$spare" 2>/dev/null || true)
    if [ "$cur" = casper-rw ]; then
        $SUDO e2label "$spare" RBSPARE
        say "relabelled $spare casper-rw -> RBSPARE: casper was mounting it rw at /var/log and /var/crash"
    fi
fi

$SUDO sync
$SUDO umount "$sbmnt" 2>/dev/null || true
if ! $SUDO fsck -n "$sbdev" 2>&1 | tail -1 | grep -q clean; then
    echo "REFUSED (6): $(basename "$sbdev") is not clean after the write; opt/refbench.prev holds the previous payload" >&2
    echo "         roll back with: sh bench/live/update_stick.sh --rollback" >&2
    exit 6
fi
say "fsck: $( $SUDO fsck -n "$sbdev" 2>&1 | tail -1 | sed 's/^.*: //' )"

stamp=$(sed -n 's/^built=//p' "$root/VERSION")
$SUDO rm -rf "$outmnt/versions/.current.tmp"
$SUDO mkdir -p "$outmnt/versions/.current.tmp"
$SUDO cp -a "$root/VERSION" "$outmnt/versions/.current.tmp/VERSION"
$SUDO rm -rf "$outmnt/versions/current"
$SUDO mv "$outmnt/versions/.current.tmp" "$outmnt/versions/current"
$SUDO mkdir -p "$outmnt/versions/$stamp"
$SUDO cp -a "$root/VERSION" "$outmnt/versions/$stamp/VERSION"
if [ ! -f "$outmnt/$MARKER_NAME" ]; then
    uuid=$(cat /proc/sys/kernel/random/uuid)
    printf '%s\n%s\n' "$uuid" "$stamp" | $SUDO tee "$outmnt/$MARKER_NAME" >/dev/null
    say "marker written: $uuid"
fi
$SUDO sync
$SUDO umount "$outmnt"
if ! $SUDO fsck -n "$outdev" 2>&1 | tail -1 | grep -q clean; then
    echo "REFUSED (6): $(basename "$outdev") is not clean after the version record was written" >&2
    exit 6
fi

say "done: commit=$commit dirty=$dirty core=$(short "$pay_core")"
say "the previous payload is at opt/refbench.prev; undo with: sh bench/live/update_stick.sh --rollback"
