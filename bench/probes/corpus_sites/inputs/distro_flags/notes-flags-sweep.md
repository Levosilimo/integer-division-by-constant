# Sweep: one source, one compiler, six flags

busybox 1.36.1, `alpine:3.20`, gcc 13.2.1 (Alpine 13.2.1_git20240309), musl 1.2.5, static link, `make defconfig`.
Only the `-O` flag on the command line changes. Built by `build_flags.sh`, scanned by `probes/corpus_sites/scan.py`.

| flag | size, bytes | division sites | immediate divisor | share | need correction |
|---|---|---|---|---|---|
| `-O0` | 1992608 | 163 | 43 | 26.4% | 0 |
| `-O1` | 1509272 | 188 | 39 | 20.7% | 1 |
| `-O2` | 1660824 | 177 | 24 | 13.6% | 1 |
| `-O3` | 1902488 | 192 | 26 | 13.5% | 1 |
| `-Os` | 1341336 | 297 | 136 | 45.8% | 12 |
| `-O2 -flto` | 1750936 | 168 | 23 | 13.7% | 1 |

## What the curve says

The two-point claim was `-Os 45.8%` against `-O2 13.6%`. With six flags the shape is not a step but a plateau with
one outlier: `-O2`, `-O3` and `-O2 -flto` all land on 13.5-13.7%, `-O1` sits at 20.7%, and `-O0` at 26.4%. `-Os` is
the only flag above 46%. So the substitution is not "something -O2 does": it is something `-Os` deliberately does not
do (a `div` instruction is shorter than a multiply-shift-add sequence, and `-Os` optimises for size), while every
speed flag switches it on from `-O2` onward. LTO adds nothing over plain `-O2`.

Total division sites also move non-monotonically (163 to 297), which is code generation and inlining, not the
scorer: the same sites counted differently as the layout changes.

**Not pre-registered.** The six-flag sweep follows a prediction written for two flags only, so it is an observation:
The numbers are in out/, and nothing else cites them.

## Caveat that belongs with these numbers

`-O0` writes constants to the stack before dividing (`movl $7, -0x4(%rbp)`), so the divisor reaches the register
through memory and the register-only tracker cannot see it: its 26.4% is a lower bound for a different reason than
the others. All six counts are **static** sites in the binary - how often each one *executes* is a separate question
(profiling), and no such measurement exists for any of these builds.

## Reproduce

```
./build_flags.sh                       # needs docker
../../scan.py --binary O2=out/busybox-O2 ...
```
