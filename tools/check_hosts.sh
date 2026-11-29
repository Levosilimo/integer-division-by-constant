#!/bin/sh
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
ROOT=$HERE
CORE=$HERE/core
cd "$CORE" || exit 2
fail=0
linked=0
skipped=0

say() { printf '   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=1; }

CC=${CC:-cc}
HOSTS_BUILD=$HERE/tools/build.py
cd "$HERE/core"
export CC
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

link_host() {
    file=$1; extra=$2; how=$3
    name=$(basename "$file" .c)
    case $how in
    native)
        if CC=$CC python3 "$HOSTS_BUILD" --cc . --host "$name" ${extra:+--define "$extra"} -- "$OUT/$name" 2>"$OUT/$name.err" | sh; then
            linked=$((linked + 1))
            say "links: $name (native)"
            return 0
        fi
        bad "$name does not link against the core:"
        sed 's/^/        /' "$OUT/$name.err" | head -6
        return 1
        ;;
    cross:*)
        tool=${how#cross:}
        if ! command -v "$tool" >/dev/null 2>&1; then
            skipped=$((skipped + 1))
            say "skipped: $name needs $tool, which this machine does not have"
            say "         not a pass - the host is unchecked here"
            return 0
        fi
        if CC=$tool python3 "$HOSTS_BUILD" --cc . --host "$name" ${extra:+--define "$extra"} -- "$OUT/$name" 2>"$OUT/$name.err" | sh; then
            linked=$((linked + 1))
            say "links: $name (cross: $tool)"
            return 0
        fi
        bad "$name does not link against the core under $tool:"
        sed 's/^/        /' "$OUT/$name.err" | head -6
        return 1
        ;;
    esac
}

link_host hosts/posix.c "" native
link_host hosts/riscv.c "RB_HAVE_64BIT_DIV=0" native
link_host hosts/xenon.c "" cross:powerpc64-linux-gnu-gcc

HOOKS=$(grep -oE '^(void|int|double|uint64_t|const char \*) +rb_[a-z_]+' refbench.h |
        awk '{print $2}' | grep -vE '^rb_(run|set_magic)$' | sort -u)
missing=$(
    for hook in $HOOKS; do
        grep -qE "\b$hook *\(" hosts/esp32/host_esp.c || echo "$hook"
    done
)
if [ -n "$missing" ]; then
    bad "hosts/esp32/host_esp.c does not implement: $(echo "$missing" | tr '\n' ' ')"
else
    say "hooks: hosts/esp32/host_esp.c implements every hook the contract declares"
fi

for f in hosts/*.c hosts/esp32/host_esp.c; do
    hits=$(grep -nE '^#if.*(defined\(__(riscv|xtensa|XTENSA|powerpc|x86|aarch64))' "$f" 2>/dev/null)
    if [ -n "$hits" ]; then
        echo "$hits" | while IFS= read -r line; do
            n=${line%%:*}
            if sed -n "${n},$((n + 3))p" "$f" | grep -q '#error'; then
                continue
            fi
            if sed -n "${n},$((n + 3))p" "$f" | grep -q 'define RB_[A-Z0-9_]*XLEN'; then
                continue
            fi
            if sed -n "${n},$((n + 4))p" "$f" | grep -qE '#undef|RB_[A-Z0-9_]+ 0'; then
                continue
            fi
            printf '   FAIL %s:%s chooses a hook by architecture, not by capability\n' "$f" "$n"
            printf '        %s\n' "$(echo "$line" | cut -d: -f2- | sed 's/^ *//')"
            echo x >> "$OUT/arch"
        done
    fi
done
[ -f "$OUT/arch" ] && fail=1

for f in hosts/*.c hosts/esp32/host_esp.c; do
    if sed -n '/^void rb_pmu_open(void)/,/^}/p' "$f" | grep -qE '^\s*\{\s*\}\s*$|^void rb_pmu_open\(void\) \{ \}'; then
        body=$(sed -n '/rb_pmu_open_event_group/,/^}/p' "$f")
        case $body in
        *"return -1"*) : ;;
        *) bad "$f declares no counter (rb_pmu_fd = -1) but its group open does not refuse" ;;
        esac
    fi
done

for name in $(grep -oE '^#define (RB_ALT|RB_INST|RB_CLOCK)_[A-Z0-9_]+' refbench.h | awk '{print $2}'); do
    case $name in
    *_NONE) continue ;;
    esac
    if ! grep -qE "(^|[^A-Za-z0-9_])$name([^A-Za-z0-9_]|$)" hosts/*.c hosts/esp32/host_esp.c \
         hosts/esp32/main/CMakeLists.txt 2>/dev/null; then
        bad "$name is declared in the contract and selected by no host"
    fi
done
grep -q 'RB_CLOCK == RB_CLOCK_TIMEBASE' hosts/xenon.c ||
    bad "hosts/xenon.c does not select its clock by capability"
grep -q 'RB_CLOCK_ESP' hosts/esp32/host_esp.c ||
    bad "hosts/esp32 does not select its clock by capability"

printf '   %s host(s) linked, %s skipped for a missing toolchain\n' "$linked" "$skipped"
if [ "$skipped" -gt 0 ]; then
    printf '   a skipped host is not a checked host; PORTABILITY.md must say so for each one\n'
fi
exit "$fail"
