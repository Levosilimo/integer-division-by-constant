# Does the even-divisor finding have practical weight in real code?

**The claim this instrument produces.** Of the division sites whose divisor is a constant, what share is even,
what share falls in the class LLVM compiles to `umulh`, and what share of *executed* divisions that amounts to.
Printed as table 18 of the article.

**How it answers.** `even_divisor.py` classifies constants by the magic-constant predicate in
`llvm/lib/Support/DivisionByConstantInfo.cpp`, cross-checks that predicate against the pinned `llc`'s own output,
then joins the classification against (a) the site census in `corpus_sites/out/constdiv_scan.csv` and (b) the
per-site execution counts in each `execution_profile` run directory. `--sites` gives the site weighting,
`--profile` the execution weighting.

**What makes a run valid.** The `C,` line: 411 divisors compiled through the pinned `llc` and compared with the
port, 0 mismatches. A share printed beside a failed control is not a measurement, and the script exits 3.

**What it cannot answer, and this is the important part.** It counts *what the compiler emitted*, not what it
could have emitted. A divide the compiler replaced by a multiply leaves no `div` instruction and is therefore
invisible to the site census — so the census is a census of *surviving* divides, and at `-Os` practically all
constant divides survive while at `-O2` practically none do. The two flag settings are not two samples of one
population; they are two different populations, and the share below must be read as a property of the build, not
of the source.

## The numbers

Site weighting, all four corpus images (`corpus_sites/out/constdiv_scan.csv`, 1192 constant-divisor sites):

| class | sites | share of 1192 |
|---|---|---|
| `wide64` — 64-bit divisor, out of scope (`AllowWiden` is i32-only) | 682 | 57.2% |
| `signed32` — signed i32 divide, emits `smull`, `umulh` never appears | 269 | 22.6% |
| `pow2` — power of two, a bare shift | 48 | 4.0% |
| `classic` — 32-bit magic, both compilers identical | 157 | 13.2% |
| `is_add`, odd — `umulh` from both compilers (cost-table question only) | 8 | 0.7% |
| **`even_is_add`** — **the class where GCC and LLVM actually disagree** | **17** | **1.4%** |
| in scope (unsigned i32 constant divisor) | 241 | 20.2% |

So **17 of 1192 constant-divisor sites (1.4%)** are in the class the compiler finding is about, and they are
**7.1% of the 241 sites the change could touch at all**. All 17 are even and all 17 are `is_add`.

Execution weighting, the two busybox builds that have a profile, in executions of the `even_is_add` class as a
share of **all** division executions:

| build | total div executions | `even_is_add` | share | `is_add` (odd+even) | share |
|---|---|---|---|---|---|
| pinned x86-64 `-Os` | 66 087 | 30 | **0.045%** | 44 236 | 66.9% |
| pinned aarch64 `-Os` | 64 589 | 30 | **0.046%** | 44 236 | 68.5% |
| pinned x86-64 `-O2` | 21 867 | 0 | 0.000% | 0 | 0.0% |
| pinned x86-64 `-O0` | 107 724 | 0 | 0.000% | 0 | 0.0% |
| pinned aarch64 `-O2` | 20 318 | 30 | **0.148%** | 0 | 0.0% |

The 30 executions are **one site**: `div32`/`udivw` by `1000000000` (x86) and by `51712` (aarch64) — the same
`strtoul`-style base-10 loop in both, 30 iterations. Two of the five pinned profiles execute that class
**zero times** (x86-64 `-O2` and `-O0`); the three that execute it do so 30 times each. An earlier
version of this sentence said "five of the six builds", which contradicted the table above it.

## What this establishes, and what it does not

**Does:** the class is real and it is tiny. On the only workload this project has a profile for, the even-divisor
disagreement accounts for **0.045% of executed divisions at `-Os` and 0% at `-O2`/`-O0` on x86-64, 0.148% and
0.046% on aarch64** — 30 executions, one loop, in a benchmark that performs ~66 000 divisions. Weighted by
sites rather than executions it is 1.4% of constant-divisor sites and 7.1% of the sites in scope. The site
number is the larger, more generous one; the execution number is the one that bears on time.

**Does not:** support a claim that the disagreement costs real programs anything measurable. 30 executions of a
7.00-cycle sequence against a 6.00-cycle one is 30 cycles, in a run of 66 087 divisions. A reviewer who says "so
it is a curiosity" is right about *this* workload, and the honest sentence must say so.

**The corollary that is worth more than the percentage:** the share is build-dependent by two orders of magnitude,
and for a structural reason rather than sampling noise. At `-O2` GCC and LLVM substitute almost every constant
divide and the surviving sites are the ones whose *remainder* is also needed (`idiv` survives, `div` does not);
at `-Os` both compilers decline to substitute and emit `udiv`/`div` with the constant loaded, which is why the
`-Os` row carries 66 947 of the 66 087 + 21 867 + 107 724 division executions in a build of the *same source*.
So any practical-weight claim has to name the optimisation level, and the level where the class is commonest is
the one where the compiler has not yet applied the optimisation the finding is about.

## Reproduce

```
cd bench/probes/execution_profile
python3 even_divisor.py --sites ../corpus_sites/out/constdiv_scan.csv \
  --profile out/20261113T141229Z --profile out/20261113T141146Z --profile out/20261113T141100Z \
  --profile out/20261113T141320Z --profile out/20261113T141609Z
# the control on its own, against the pinned llc:
LLC=~/code/compiler-models/build-llvm/bin/llc python3 even_divisor.py
# the one site that executes the class, both architectures:
objdump -d --no-show-raw-insn ../corpus_sites/inputs/pinned_flags/out/x86_64/busybox-Os | grep -A3 '
```
