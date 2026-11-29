#!/bin/bash
set -u
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export LC_ALL=C LANG=C LANGUAGE=C
export TERM=${TERM:-linux}
case "$TERM" in dumb|unknown|"") export TERM=linux ;; esac

BUNDLE=${BUNDLE:-/mnt/refbench/payload}
if [ ! -x "$BUNDLE/bin/refbench" ] && [ -x /opt/refbench/bin/refbench ]; then BUNDLE=/opt/refbench; fi
if [ ! -x "$BUNDLE/bin/refbench" ]; then
    echo "REFUSED: no payload at $BUNDLE (expected bin/refbench there)"
    echo "  the stick's REFBENCH partition must be mounted at /mnt/refbench with a payload/ directory on it"
    echo "  image:  $(cat /etc/refbench-units.sha256 2>/dev/null | tr '\n' ' ')"
    exit 1
fi
HOST=$(uname -n | cut -d. -f1)
STAMP=$(date -u +%Y%m%dT%H%M%SZ)

for _arg in $(cat /proc/cmdline 2>/dev/null); do
    case "$_arg" in
        refbench.menu=*)     export REFBENCH_MENU=${_arg#refbench.menu=} ;;
        refbench.offline=*)  REFBENCH_OFFLINE=${_arg#refbench.offline=} ;;
    esac
done

EARLY=$(mktemp -t refbench-live-early.XXXXXX)
LOG=""
exec > >(tee -a "$EARLY") 2>&1
say() { printf '\n== %s\n' "$*"; }

diag_session() {
    {
        echo "### session diagnostics $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "--- uname"; uname -a
        echo "--- hostname"; uname -n
        echo "--- cpu"; grep -m1 'model name' /proc/cpuinfo
        echo "--- cores"; nproc; grep -c ^processor /proc/cpuinfo
        echo "--- cmdline"; cat /proc/cmdline
        echo "--- memory"; free -m 2>/dev/null | head -2
        echo "--- payload"; cat "$BUNDLE/IMAGE" 2>/dev/null; cat "$BUNDLE/VERSION" 2>/dev/null
        echo "--- binary"; ls -l "$BUNDLE/bin/refbench" 2>/dev/null; python3 "$BUNDLE/tools/core_stamp.py" "$BUNDLE/core" 2>/dev/null
        echo "--- cpufreq"; ls /sys/devices/system/cpu/cpu0/cpufreq/ 2>/dev/null | tr '\n' ' '; echo
        cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null
        echo "--- thermal"; for z in /sys/class/thermal/thermal_zone*/temp; do [ -r "$z" ] && echo "$z $(cat "$z")"; done
        echo "--- pmu"; cat /proc/sys/kernel/perf_event_paranoid 2>/dev/null
        echo "--- mounts"; grep -E "casper|/opt/refbench|REFBENCH" /proc/mounts
        echo "--- block devices"; lsblk -o NAME,SIZE,LABEL,PARTLABEL 2>/dev/null
        echo "--- removable media and /cdrom"
        for d in /sys/block/sd* /sys/block/vd*; do
            [ -e "$d/removable" ] || continue
            printf '  %s removable=%s sectors=%s\n' "$(basename "$d")" "$(cat "$d/removable" 2>/dev/null)" "$(cat "$d/size" 2>/dev/null)"
        done
        printf '  /cdrom mounted: %s\n' "$(grep -c ' /cdrom ' /proc/mounts 2>/dev/null)"
        echo "--- dmesg (first 40 lines)"
        dmesg 2>/dev/null | head -40 | sed 's/^/  /'
        echo "--- secure boot"; od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk '{print "SecureBoot byte:", $NF}' || echo "no efi vars (BIOS boot or no efivarfs)"
        echo "--- lockdown"; cat /sys/kernel/security/lockdown 2>/dev/null || echo "no lockdown file"
        echo "### end session diagnostics"
    } >>"$1" 2>&1
}

say "refbench live"
cat "$BUNDLE/IMAGE" 2>/dev/null || echo "(no image stamp)"
say "host $HOST, kernel $(uname -r), $(nproc) CPU(s)"

try_out() {
    [ -n "${1:-}" ] || return 1
    mkdir -p "$1" 2>/dev/null || return 1
    touch "$1/.rw-test" 2>/dev/null || return 1
    rm -f "$1/.rw-test"
}

mountpoint_of() {
    awk -v d="$1" '$1 == d { print $2; exit }' /proc/mounts
}

OUT=""
tmp=$(blkid -L REFBENCH 2>/dev/null || true)
if [ -n "${tmp:-}" ]; then
    mp=$(mountpoint_of "$tmp")
    if [ -z "${mp:-}" ]; then
        mkdir -p /mnt/refbench
        mount -o rw "$tmp" /mnt/refbench 2>/dev/null && mp=/mnt/refbench
    fi
    if [ -n "${mp:-}" ] && try_out "$mp/refbench-results"; then OUT=$mp/refbench-results; fi
fi

if [ -z "$OUT" ]; then
    cw=$(blkid -L casper-rw 2>/dev/null || true)
    if [ -n "${cw:-}" ]; then
        mp=$(mountpoint_of "$cw")
        if [ -z "${mp:-}" ]; then
            mkdir -p /mnt/refbench
            mount -o rw "$cw" /mnt/refbench 2>/dev/null && mp=/mnt/refbench
        fi
        if [ -n "${mp:-}" ] && try_out "$mp/refbench-results"; then OUT=$mp/refbench-results; fi
    fi
fi

if [ -z "$OUT" ] && try_out "$BUNDLE/results"; then OUT=$BUNDLE/results; fi

if [ -z "$OUT" ]; then
    say "no writable place on the stick was found"
    cat <<'NOTE'
The capture has to go somewhere that survives the machine being switched off, and the only such place is the stick this
system booted from. No REFBENCH partition, no casper-rw partition and no writable overlay were found.

Nothing was measured. Press Enter for a shell.
NOTE
    read -r _ || true
    exit 1
fi
say "results go to $OUT (free: $(df -h "$OUT" | awk 'NR==2{print $4}'))"

LOG="$OUT/live-$HOST-$STAMP.log"
cp "$EARLY" "$LOG" 2>/dev/null || true
exec > >(tee -a "$LOG") 2>&1
rm -f "$EARLY"
NETLOG="$OUT/netmenu-$HOST-$STAMP.log"
DIAG="$OUT/diag-$HOST-$STAMP.txt"
: > "$NETLOG" 2>/dev/null || true
diag_session "$DIAG"
say "log: $LOG"
say "network log: $NETLOG"
say "diagnostics: $DIAG"

set -a; . "$BUNDLE/capture.env"; set +a
if [ "${REFBENCH_OFFLINE:-0}" = 1 ]; then
    net_rc=10
    say "network: skipped by refbench.offline=1 on the kernel command line"
    printf '%s netmenu offline: boot parameter refbench.offline=1; no scan was run\n' "$(date -u +%H:%M:%SZ)" >>"$NETLOG"
else
    NETLOG="$NETLOG" bash "$BUNDLE/netmenu.sh"; net_rc=$?
fi
say "network: $([ "$net_rc" -eq 0 ] && echo 'the collector answered' || echo 'no collector - the USB copy is the record')"

touch /run/casper-no-prompt 2>/dev/null || true

say "measuring: about two minutes, the screen stays quiet until it is done"
cd "$BUNDLE" || exit 1
export REFBENCH_RUN_DIR="$OUT/run"
mkdir -p "$REFBENCH_RUN_DIR"
sh scripts/capture_machine.sh --binary="$BUNDLE/bin/refbench" --token="${COLLECTOR_TOKEN:-}" --stamp="$STAMP" 2>&1
rc=$?

capture=$(ls -t "$REFBENCH_RUN_DIR"/*_refbench.csv 2>/dev/null | head -1)
if [ -z "$capture" ]; then
    say "no capture: the log above says why, and that log is on the USB too"
    read -r _ || true
    exit 1
fi
csv=$capture
core=$(grep -m1 '^# core_sha256=' "$csv" | cut -d= -f2)
prep=$(grep -m1 '^# machine_prep=' "$csv" | cut -d= -f2-)
pmu=$(grep -m1 '^# pmu=' "$csv" | cut -d= -f2)
rows=$(grep -vcE '^#|^$' "$csv" || true)

cat <<SUMMARY

  capture      $(basename "$csv")
  rows         $rows
  core         ${core:0:16}
  counters     ${pmu:-?}
  preparation  ${prep:-not recorded}
  exit         $rc

  The file is in refbench-results on this stick.
$( grep -q "collector: uploaded" "$LOG" 2>/dev/null && echo "  It also reached the collector." || echo "  It did NOT reach the collector: the USB copy is the record (see the logg above) - the stick is the only copy." )

  The machine will not switch itself off. Type p and Enter to shut down cleanly, or Enter alone for a shell.

SUMMARY
exec </dev/tty1 >/dev/tty1 2>&1
diag_session "$DIAG"
cat <<WHERE

  What to send back, in order of usefulness:
    ${DIAG##*/}          (the machine and the boot)
    ${NETLOG##*/}   (every scan, every dialogs choice, the radio and the firmware)
    ${LOG##*/}            (this screen, as text)
    ${HOST}_${STAMP}_refbench.csv   (the capture, if one was written)

WHERE
{
    echo "--- block sizes at shutdown $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    for d in /sys/block/sd* /sys/block/vd* /sys/block/nvme*n*; do
        [ -e "$d/size" ] || continue
        echo "  $(basename "$d") size_sectors=$(cat "$d/size" 2>/dev/null) bytes=$(( $(cat "$d/size" 2>/dev/null || echo 0) * 512 ))"
    done
    echo "--- dmesg tail"
    dmesg 2>/dev/null | tail -25 | sed 's/^/  /'
} >>"$DIAG" 2>&1
sync; sync
read -r _answer || _answer=""
case "${_answer:-}" in
    p|P|poweroff|shutdown)
        say "shutting down"
        sync; sync
        if mountpoint -q /mnt/refbench 2>/dev/null; then
            umount /mnt/refbench 2>/dev/null && echo "unmounted /mnt/refbench (the capture and this log are synced)"
        fi
        sync
        umount -l /cdrom 2>/dev/null && echo "unmounted /cdrom (nothing will eject the stick)" || true
        sync
        systemctl poweroff || poweroff
        ;;
esac
bash -i || true
