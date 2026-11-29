# The live capture stick

One stick, one boot, one capture. The person plugs it in, boots the machine with Secure Boot on, picks their Wi-Fi from
a menu, and hands the stick back.

## Layout

Built by `make_stick.sh`. The ISO is never written with `dd` and then bolted onto: see the two decisions below.

| partition | size | filesystem | what |
|---|---|---|---|
`p1` | 2 MiB | none | BIOS boot: GRUB's i386-pc core image, so a BIOS machine can boot the same stick |
`p2` | 512 MiB | fat32, `RBEFI` | shim + signed GRUB from this host's `shim-signed` package, not from the ISO |
`p3` | 8 GiB | ext4, `casper-rw` | casper's writable layer; the payload is at `/opt/refbench` here |
`p4` | 8 GiB | ext4, `REFBENCH` | results only — a plain filesystem, so a capture is a file and not an overlay to unpack |
`p5` | rest | ext4, `RBROOT` | the ISO's contents, copied |

Two decisions worth the words:

* **The ISO is not written with `dd`.** An isohybrid image owns sector 0, its GPT is sized for the ISO rather than for
  the stick, and every later edit needs a raw copy of 440 bytes to undo the damage. Both projects that do this for a
  living avoid it: `jnoliv/mkusb-part` builds a fresh table and copies the ISO contents into an ext4 root;
  `laurent85v/archuseriso` writes its own table and keeps its raw-`dd` mode as a separate, persistence-less option.
* **The payload is in the overlay, the results are not.** The payload is read-only and needed at boot — what an overlay
  is for. A result is written once and must be readable with `cat` on any machine, which an overlay's `upper/` is not.

Every partition and filesystem write runs under `udevadm lock` (borrowed from `archuseriso`): without it udev and the
script can describe the same device at once, which is how a partition "disappears" a second after it is created.

## The image

Ubuntu 24.04.5.1 desktop has **no** `casper/filesystem.squashfs`. It is a layered image: `minimal.squashfs` (2.2 GB)
plus `minimal.standard.*.squashfs` and `minimal.standard.live.squashfs`, described by `casper/install-sources.yaml`
(`type: fsimage-layered`). So "patch the squashfs and bake the payload in" is not one file, and the payload has to live
in the overlay — which is where it is.

## Rebuilding

    sh make_payload.sh ../dist/live-payload      # payload from this repository
    sudo YES=1 sh make_stick.sh /dev/sdX         # whole stick in about ten minutes (six of them copying the ISO)

Changing a script in the payload afterwards: mount `p3`, copy `live-payload/upper/.` into both its root and its
`upper/` directory. Changing the menu: mount `p5` and edit `boot/grub/grub.cfg` — that is the point of not using `dd`.

## Verified

In QEMU (UEFI, no network): GRUB reads the menu, casper finds the live filesystem on the ext4 partition, the payload
arrives through the overlay, the unit runs on tty1, the session finds a writable place, and the **network menu is on
screen**. That is the chain up to the first human choice.

Not verified, and not claimed: **Secure Boot enforcement** (the secure-boot OVMF in this environment either never
initialises the display or dies in SMM — `KVM: entry failed, hardware error 0xffffffff`), the measurement on real
hardware, and BIOS boot (the core image is installed and checked on disk, nothing more).

## Traps

1. `sfdisk /dev/sdX` with one partition line **replaces the whole table**. It must be `sfdisk --append`, or a full table.
2. The partition that grows has to be **last**: sfdisk gives the remaining space to the entry without a size, so a
   growing partition in the middle leaves the fixed ones with nothing (`No enough free sectors`).
3. `sgdisk -e` and `sfdisk` rewrite the protective MBR, and on an isohybrid image the BIOS boot code lives there. The
   first 440 bytes have to be copied back.
4. A stick that has held a hybrid ISO still carries an ISO9660 signature at offset 32768; `grub-install` then refuses to
   embed because the disk has "multiple partition labels". `wipefs -a` first.
5. A default i386-pc core image does not fit in 1 MiB of BIOS boot partition: `Embedding is not possible … will not
   proceed with blocklists`. Two MiB, and an explicit `--modules=` list.
6. `grub-install … | tail` returns **tail's** status, so a failed installation looks like success until the file it was
   supposed to write turns out to be missing. Output is captured and checked. (dash has no `pipefail`.)
7. `NAME` is not a safe variable name: this environment exports `NAME` (the hostname), so `ISO_NAME=${NAME:-default}`
   silently used `User-PC` as a file name.
8. casper mounts the persistence partition as `/dev/vda4`, not `/dev/disk/by-label/casper-rw`, so looking for the
   string "casper-rw" in `/proc/mounts` finds nothing. `blkid -L casper-rw` plus a lookup by device works.
9. `live-media=LABEL=RBROOT` on the kernel command line makes casper answer "Unable to find a medium containing a live
   file system". Without it, casper scans and finds the ext4 copy.

## Updating the payload

`sh bench/scripts/update_stick.sh` puts the current tree onto the stick: it finds the stick by its labels, compares
versions, builds and verifies the payload, installs it as a transaction and keeps the previous one for `--rollback`.
The scope, the refusals and the acceptance criteria are in `UPDATE-SPEC.md` beside this file.

## When the person says "it didn't work"

The session writes four files beside the capture, in `refbench-results` on the stick, and asks for them on screen
before it ends:

| file | what it answers |
|---|---|
`diag-<host>-<stamp>.txt` | the machine, the boot, Secure Boot, lockdown, cpufreq, thermal, the payload's hashes |
`netmenu-<host>-<stamp>.log` | every scan with nmcli's raw answer, the radio, rfkill, the driver, the firmware, every menu choice |
`live-<host>-<stamp>.log` | the whole screen as text, from the first line |
`<host>_<stamp>_refbench.csv` | the capture, if one was taken |

An empty Wi-Fi list has four different causes and the log distinguishes them: `WIFI-HW missing` with no wireless
device means the driver or the firmware is absent; a wireless device with `Soft blocked: yes` means rfkill; a device
present and unblocked with an empty scan means the scan had not finished (the menu now retries twelve times, two
seconds apart); `nmcli is NOT installed` speaks for itself.

Two boot parameters exist for diagnosing the image, neither of which changes what is measured:
`refbench.menu=plain` forces the numbered menu when a console makes whiptail unusable, and `refbench.offline=1` skips
the network step so an emulator boot with no radio can be checked end to end.

`evidence/` holds the logs of the runs behind the traps below, and `screens/` the screenshots of those
boots. They are evidence for findings F192 and F193 in the vendor manuals, not measurements.

## The image must stay writable-free, and three other traps

**The image must contain no `casper-rw` label and no `persistent`.** casper mounts a partition labelled `casper-rw`
read-write at `/var/log` and `/var/crash` even when `persistent` is absent, so journald writes to the stick until the
device is torn down at shutdown - that is where `access beyond end of device` and the aborted journal came from. The
partition is now `RBSPARE`. Proof it is gone: 2037626 free blocks and 524078 inodes on it, identical before and after a
full boot, capture and shutdown (while the label stood, one boot cost 311 blocks and 87 inodes).

**A `.mount` unit's name must be its escaped mount point.** `mnt-refbench-out.mount` with `Where=/mnt/refbench-out` is
refused ("Where= setting doesn't match unit name"), the dependency is silently dropped, and the session never starts -
the screen just sits on `ldconfig`, which reads like a hung boot. The mount point is `/mnt/refbench`, the unit
`mnt-refbench.mount`.

**The units live in the image, the payload lives on the stick.** Units are needed before the payload is mounted and the
root is read-only, so `make_stick.sh` packs them into `casper/minimal.standard.live.squashfs` (unsquashfs + mksquashfs,
about 25 s). The payload is at `REFBENCH/payload`, so editing a script is copying a file, and `update_stick.sh` says
which unit set the image carries (`/etc/refbench-units.sha256`) instead of pretending it can install into a read-only
root.

**Driving a live run in QEMU** needs a key path that does not fight the menu: `refbench.menu=plain` on the command line
gives the numbered menu, then `sendkey 2` + `sendkey ret` chooses "Stay offline". The emulator has no performance
counters, so `capture_machine.sh` correctly refuses the capture (`# pmu=unavailable`) - a QEMU boot proves the chain,
never a measurement.

**A hardcoded payload path is a network bug.** `netmenu.sh` called `/opt/refbench/scripts/http.sh`, which stopped existing
when the payload moved to `REFBENCH/payload`, so the collector check could not run and the log said "no answer" - the
same line a broken network produces. The menu now derives its own directory and prints which layer failed: the name, the
address it resolved to, or the contents of `/etc/resolv.conf`. One retry through 1.1.1.1 separates "this network has no
DNS" from "the collector is down", and says in the log that it borrowed a resolver.
