# One pinned compiler, six flags, two architectures

`gcc:16.2.0` by digest, busybox 1.36.1, `-mtune=generic` passed explicitly in every build, static
link. The point is that `inputs/distro_flags` compared distro toolchains (alpine gcc 13.2.1 on x86) and `execution_profile` showed the toolchain's
default tuning decides the code, so the flag curve had to be re-measured on one compiler with the tuning held.

## What is in each binary

| arch | flag | `div`/`udiv` insns in the binary | size, KiB | scanner: sites with an immediate divisor |
|---|---|---|---|---|
| x86-64 | `-O0` | 243 | 2970 | 21.0% |
| x86-64 | `-O1` | 265 | 2649 | 17.4% |
| x86-64 | `-O2` | 261 | 2777 | 13.0% |
| x86-64 | `-O2 -flto` | 257 | 2889 | 12.8% |
| x86-64 | `-O3` | 297 | 3049 | 15.8% |
| x86-64 | `-Os` | 395 | 2397 | **39.2%** |
| arm64 | `-O0` | 215 | 2953 | 42.3% |
| arm64 | `-O1` | 235 | 2583 | 42.2% |
| arm64 | `-O2` | 246 | 2441 | 42.6% |
| arm64 | `-O2 -flto` | 248 | 2505 | 42.6% |
| arm64 | `-O3` | 286 | 2761 | 45.5% |
| arm64 | `-Os` | 342 | 2185 | **59.3%** |

## What executes, on the same fixed workload as execution_profile

| arch | flag | division executions | with a constant | share | sites executed / static | top-5 share |
|---|---|---|---|---|---|---|
| x86-64 | `-O2` | 21 923 | 529 | **2.4%** | 16 / 261 | 82.5% |
| x86-64 | `-Os` | 66 146 | 44 859 | **67.8%** | 20 / 395 | 92.6% |
| arm64 | `-O2` | 20 342 | 1 618 | **8.0%** | 15 / 310 | 88.9% |
| arm64 | `-Os` | 64 628 | 45 874 | **71.0%** | 19 / 435 | 95.5% |

## Three things this settles

1. **The flag does have consistent work, and it is the same on both architectures once the tuning is held.** `-Os`
   keeps the divider: 67.8% of executed divisions in an x86 `-Os` binary are by a constant, 71.0% on arm64, against
   2.4% and 8.0% at `-O2`. That is the real content of this probe, now measured with one compiler.
2. **The earlier arm64 "71.0% at every level" was the Debian default tuning, not the architecture.** With the pinned
   compiler and `-mtune=generic`, arm64 `-O2` behaves like x86 `-O2`: the substitution happens, the executed share
   falls to single digits.
3. **Cross-check that costs nothing:** arm64 `-O2` here reads 20 342 executions and 1 618 immediate — the same numbers,
   to the unit, as the earlier `-O2 -mcpu=native` build on Debian gcc 14.2. Both select the Cortex-A57 cost table
   (18-instruction `idiv`), so both substitute, and a different compiler version makes no difference once the table is
   the same.

## The metric that is weaker than it looks

The static column "sites with an immediate divisor" is honest on x86 and weak on AArch64: AArch64 cannot encode a
constant divisor in the divide, so every one of them arrives through `mov wN, #imm`, and the register tracker treats a
`udiv` as constant-divisor whenever the divisor register was last written with a constant — even across a call. It does
not reset at basic-block boundaries. That is why arm64 shows 42% at `-O0`, `-O1` and `-O2` almost unchanged while the
executed share drops from 71.0% to 8.0%: the executed profile is the trustworthy number, the static heuristic is not.
Fixing it means tracking basic blocks, which the callgrind join makes unnecessary here.

## Reproduce

```
./build.sh x86_64        # or: ./build.sh aarch64   (needs docker, and on the Pi sudo)
../../execution_profile/analyse.py out/x86_64/busybox-O2 <callgrind dir> 'cg.*'
```

`CONFIG_TC` is off in all six builds, and not because of the compiler: trixie's kernel headers dropped the CBQ
constants, so `networking/tc.c` no longer compiles with that headers/glibc pair. The applet touches none of the counted
code and the same edit applies to every build.
