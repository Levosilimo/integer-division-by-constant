# The AArch64 patch: what it changes, and what it does not

## The gap it closes

`TargetLowering::BuildUDIV` decides between two sequences for an even divisor with a 33-bit magic
constant, and the decision rests on one question:

```cpp
// llvm/lib/CodeGen/SelectionDAG/TargetLowering.cpp
const bool AllowEvenToWiden = AllowWiden && isZExtFree(VT, WideSVT);
```

`isZExtFree` answers *whether the extension costs anything*. It says nothing about the multiply that
follows, and the widened path swaps a low-half multiply for a high-half one. On AArch64
`isZExtFree(i32, i64)` is unconditional, so the widened path is always taken — on every core, whatever
the price of `umulh`.

## What the patch does

Three parts, 46 production lines:

1. A new target hook `preferEvenDivisorPreShift` in `TargetLowering.h`, defaulting to false, with a
   comment stating that a free extension is necessary but not sufficient.
2. `BuildUDIV` honours it: `AllowEvenToWiden = AllowWiden && isZExtFree(...) &&
   !preferEvenDivisorPreShift(...)`.
3. `AArch64TargetLowering` overrides it and **reads the scheduling model** rather than listing CPU
   names: it asks what `UMADDL` (the `umull` form) and `UMULH` cost on this core and keeps the
   pre-shift when the high-half multiply is more than one cycle dearer. The shift the pre-shift adds
   is one cycle, so one cycle is the break-even.

The name list was the first version. It answers the same way on a72, but it is a fact asserted
rather than a price read: a core added to the model tomorrow inherits "widening is free" without
anyone choosing that, and a core whose prices change keeps the old answer silently. Reading the
schedule costs one lookup per division lowering and cannot go stale.

A test, `llvm/test/CodeGen/AArch64/udiv-even-const-preshift.ll` pins the answer. Prices come from
each core's own table, so the answers differ per core - which is the point of reading the table
rather than the name. `per-core.py` prints this table: the two latencies are measured from
`llvm-mca` by differencing a dependent chain at 50 and 150 instructions, so pipeline fill cancels,
and the last two columns compare the rule with what the built `llc` actually emits. The output is
committed as `per-core.txt`, and `check-per-core.py` runs in `make check` to prove the gaps add up,
the rule follows from them, and the table above is that file quoted verbatim — so a table edited by
hand fails the build even on a machine with no patched LLVM.

```
core            umulh  umull  gap  llc decides rule
cortex-a72          6      4    2  pre-shift  pre-shift
cortex-a57          6      3    3  pre-shift  pre-shift
cortex-a76          5      2    3  pre-shift  pre-shift
neoverse-n1         5      2    3  pre-shift  pre-shift
cortex-a53          3      3    0  widened    widened
cortex-a55          3      3    0  widened    widened
cortex-x1           3      2    1  widened    widened
neoverse-v2         3      2    1  widened    widened
```

The rule is `gap > 1`, and X1 is the row that shows why it is not `gap > 0`: the widening is a cycle
cheaper to issue there, and a cycle is exactly what the pre-shift costs, so the two tie on latency
and the pre-shift's extra instruction loses. The name list had no way to say that - it asked whether
the core was one of three names.

The name list answered 72/57/53 pre-shift and everything else widened. Reading the prices answers
76 and N1 pre-shift as well, and answers X1 and V2 widened because their gap is one cycle rather
than more.

**And on a real program, not a one-liner** — this is where the first version of the patch failed
silently. Built from `divbench.c`: a loop of eight independent `udiv i32 %x, 14` over a 16 KiB table,
IR from `clang`, then `llc`:

```
                     -mcpu=cortex-a72        -mcpu=cortex-a53
base      llc        8 x umulh               8 x umulh
patched   llc        8 x umull               8 x umulh
```

a53 is the right negative control now, not a76: with the schedule read, a76 prices `umulh` three
cycles above `umull` and is pre-shifted like a72. a53 prices them the same, so it keeps the
widening - which is a decision this patch makes on purpose rather than a decision it fails to
reach.

The CPU reaches this function along **two mutually exclusive routes, and each hides it from the
other**:

| how the CPU is given | `Subtarget->getCPU()` | `getTargetMachine()->getTargetCPU()` |
|---|---|---|
| `-mcpu=cortex-a72` on the command line | `"generic"` | `"cortex-a72"` |
| `"target-cpu"="cortex-a72"` module attribute | `"cortex-a72"` | `""` |

The first version of the patch compared `Subtarget->getProcFamily()` and therefore did nothing in
either case on a real program. The second version read the TargetMachine and fixed the command-line
path while leaving the attribute path blind — which is the path `clang -mcpu=... -emit-llvm` actually
produces. The hook now takes whichever of the two is specific.

Verified over both routes and against the controls, `x / 14u` unless stated:

```
                     -mcpu flag   IR attribute   gap   why
a72   base           umulh        umulh          -     -
a72   patched        umull        umull          2     pre-shift wins
a76   patched        umull        umull          3     pre-shift wins
a53   patched        umulh        umulh          0     prices the two the same
x1    patched        umulh        umulh          1     a cycle cheaper to widen
d=7, a72  patched    umulh        umulh          -     odd divisor, no pre-shift to keep
```

Both routes matter because a patch that reads one and not the other is the bug this table exists to
catch: `clang -mcpu=... -emit-llvm` writes the CPU into the module, while a bare `llc -mcpu=` puts it
on the command line, and the subtarget is only filled in for one of them at lowering time.

The patched sequence for `x / 14u` on a72:

```
lsr   w8, w0, #1
mov   w9, #9363            // =0x2493
movk  w9, #37449, lsl #16  // -> 0x92492493
umull x8, w8, w9
lsr   x8, x8, #34
```

Swept over all 2³² dividends against the hardware divider: **0 wrong**. The patch changes which exact
sequence is emitted, not whether the quotient is right.

## What this patch does NOT claim

- **It is not a speedup measured in a real program.** The measurement behind it is a bench: a
  dependent chain reads 7.00 cycles for fig 4.1 and 6.00 for the widened form, and at d=14 the
  pre-shifted form reads 4.00 against 6.00. A maintainer will ask whether an application gets faster,
  and that needs a workload dominated by independent divisions built both ways. Not done.
- **The three cores are chosen from vendor tables, not from our own measurement.** We measured
  Cortex-A72. For a57 and a53 the patch repeats ARM's published ratio; if the ratio is reversed on
  either, the patch makes that core slower and nobody has measured it.
- **The cost-model gap underneath is untouched.** LLVM has no divider resource in its A57 schedule
  (`AArch64SchedA57.td` prices `UMULHrr` at `A57Write_6cyc_1M`, latency 6, one per cycle) and
  Cortex-A72 has no schedule of its own at all — `ProcessorModel<"cortex-a72", CortexA57Model>` — so
  even the latency is a borrowed number. The right fix is a Cortex-A72 model; this patch is the
  smaller, checkable part.

## The second patch: a Cortex-A72 schedule

The first patch tells the cost model a price. The second gives it a model to be priced *in*, because
Cortex-A72 had none:

```
llvm/lib/Target/AArch64/AArch64Processors.td:1377
def : ProcessorModel<"cortex-a72", CortexA57Model, ProcessorFeatures.A53,
```

A57's table prices `UMULHrr` at `A57Write_6cyc_1M` — latency 6, **one per cycle**. ARM's guide says
Cortex-A72 issues it once per four.

`AArch64SchedA72.td` (246 lines) is a focused model, not an invented whole-core one: the eight
pipelines from the guide's §2.1, and write resources only for the instruction groups the guide
publishes a row for. `CompleteModel = 0`, deliberately.

What it changes, from `llvm-mca` at `-iterations=100`:

| sequence | A57's model (before) | A72's model (after) |
|---|---|---|
| pre-shift `lsr`/`umull`/`lsr` | RT 2.0 | RT 2.0 |
| widened `umulh` | RT 1.0 | **RT 4.0** |

The through-put column is the reproducible one and the only one to quote. Per instruction the A57 model
prices `umulh` at one per cycle; the A72 model prices it at one per four, which is ARM's own figure and
which the block check below confirms. Round-trip totals from `llvm-mca` depend on the exact sequence and
loop, so they are not quoted. RT 1.0 against RT 4.0 is the whole point, and it is measurable by
anyone from `a72-umulh-8x.s` and `a72-umull-8x.s` in this directory.

And the check against the vendor's own numbers:

```
8 x umulh : Block RThroughput 32.0   guide: 8 x 4 = 32   ✓
8 x umull : Block RThroughput 16.0   guide: 8 x 2 = 16   ✓
udiv w 12.00, sdiv x 20.00, mul w 1.00, madd x 3.00      ✓ against their rows
```

So the model reproduces the guide exactly on the rows the guide publishes, and the consequence is
that LLVM's own scheduler now sees the widened form as four times the throughput cost where it saw no
difference at all — which is what the bench measures (6.00 against 4.00 latency, 4.00 against 1.09
throughput).

**Caveat that travels with it:** the model is built from the guide, not from our measurement. Where
the guide is silent we set `CompleteModel = 0` and say so in the file rather than inventing rows. A
maintainer will ask for the rows we did not write, and that is the right question.

## Files

- `0001-aarch64-keep-even-divisor-preshift.patch` — applies cleanly to the pinned head
  `0373cbdfa`; verified with `git apply --check` against a stashed tree.
- `0002-aarch64-cortex-a72-schedule-model.patch` — the schedule change plus its wiring; applies on
  top of 0001.
- `AArch64SchedA72.td` — the model itself, for reading without applying.
- `udiv-even-const-preshift.ll` — the test for patch 1, passes against the patched `llc`.

## What the measurement says, re-measured

Three loop shapes, each compiled by both `llc` builds from the same IR at `-mcpu=cortex-a72 -O2`,
run on the Pi 400 at performance governor and pinned to core 2, 21 interleaved repetitions per
shape, median taken. `compiler-audit/evidence/timing-summary.py` prints this table from the log of
raw samples, `a72-wallclock-20261128.txt`, and these are its numbers rather than a transcription:

| loop | `umulh` | pre-shift (`umull`) | |
|---|---|---|---|
| 8 divisions, one per iteration | 7.29 ms | **5.50 ms** | **-24.5%** |
| 8 divisions + 32 arithmetic ops | 12.55 ms | **12.05 ms** | **-4.0%** |
| 8 divisions under register pressure | 0.76 ms | **0.74 ms** | **-1.3%** |

`wallclock/` holds six loop bodies across four files: `shapes.c` carries the three in the table, and
`spill.c`, `heavy.c` and `audit.c` carry one each - a shape that holds every input across its
quotient, one with forty arithmetic operations, and one written for the mixed loop. Those three are
not quoted, because `run.sh` drives `shapes.c` alone and a figure without a driver beside it is not
reproducible. The three above are.

A mixed loop can go either way, and the deciding variable is not the multiply. When the loop spills,
every extra instruction costs a cycle and the pre-shift's one instruction costs more than the cheaper
multiply saves. The compiler in use here does not produce that spill on the three shapes above, and
allocates better for the pre-shifted form under load.

What survives is the mechanism, not the sign. The pre-shift is one extra instruction and one extra
cycle of latency per division; the widening is a multiply that this core prices two cycles dearer.
Whichever dominates depends on the loop, and the loop is exactly what the compiler cannot see at the
point it chooses. That is why the hook reads a price rather than a name, and why the answer is a
number from the schedule rather than a rule about workloads.

## Exactness needs a run, not the default

The three d=14 captures in `bench/captures/` carry

    # form_exactness skipped by --no-verify: no form below is proved on this machine

and the verified captures in the tree predate the row that proves the pre-shifted form, so
`form_exactness,listing2_magic_preshrunk` appeared in no file at all.

The code is correct — `core/blocks.c` verifies the form, and a run of the bench with `VERIFY=1` prints
`form_exactness,listing2_magic_preshrunk,14,0,0,exact`. A proof is committed at
`compiler-audit/evidence/exactness-proof.txt`, a full bench run with verification enabled on the
current core hash: eleven divisors for the forms that apply to eleven, and one for the pre-shifted
form, because 14 is the only even divisor in the table.

`--no-verify` is the default in `core/run.sh` for speed, so a capture taken with the default is silent
on exactness rather than negative about it, and any exactness claim needs a run that was not taken
with the default flag.

## Reproducing the two compilers

The A/B needs one `llc` before the patch and one after, from the same revision:

```
git clone --filter=blob:none https://github.com/llvm/llvm-project && cd llvm-project
git checkout 0373cbdfa
cmake -S llvm -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DLLVM_TARGETS_TO_BUILD=AArch64 -DLLVM_ENABLE_ASSERTIONS=OFF
ninja -C build llc                                    # this is LLC_BASE
git apply ../0002-aarch64-cortex-a72-schedule-model.patch
git apply ../0001-aarch64-keep-even-divisor-preshift.patch
ninja -C build llc                                    # this is LLC_PATCH
```

Both patches are self-contained: `0002` creates `AArch64SchedA72.td` and its `llvm-mca` test as new
files, so nothing is copied by hand.

Then `LLC_BASE=... LLC_PATCH=... wallclock/run.sh`, which prints the multiply in each object and
builds a static aarch64 binary per side. Measure on the target with the governor pinned:

```
for c in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo performance > $c; done
taskset -c 2 ./bench_base ; taskset -c 2 ./bench_patch
```

The build is about twenty minutes for `llc` alone on twenty cores. The Cortex-A72 in a Pi 400 is
in-order, so the numbers are stable to about 1% between runs, and a 25% effect does not need many
repetitions to separate from that.
