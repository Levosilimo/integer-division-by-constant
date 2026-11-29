# Changes

What changed in the bench and in the evidence, version by version. A capture's `core_sha256` names
the exact code that produced it, so this file answers a coarser question: which release a number
belongs to. Both are needed — the hash identifies a build, this says what the build was for.

## 1.0.0 — 2026-11-28

First release. The measurement this repository exists for:

- Four code sequences for `x / 14` measured on an ARM Cortex-A72 at 1.8 GHz, in three captures that
  agree to the third decimal. All four, as latency and cycles per division with eight in flight:
  GM Figure 4.2 as printed, 7.00 and 4.00; Mitsunari & Hoshino Listing 5, 6.00 and 4.00; GM
  Figure 4.1, 7.00 and 2.69; and Figure 4.2 realized with the widening multiply, 4.00 and 1.77. The
  last is the same arithmetic as the first, which is the whole finding: 3.00 cycles less latency and
  2.26× the throughput, purely from which multiply carries it. `tools/report.py` computes that
  difference from the captures rather than restating it.
- `tools/report.py` prints those rows from the captures, and fails when a repeat disagrees with
  another by more than the instrument resolves.

What the bench covers:

- Hosts: x86-64 (Zen 3, via `perf`), aarch64 (Cortex-A72, via the PMU cycle counter), RISC-V on
  ESP32-C3 and Xtensa on ESP32-S3, and PowerPC via a cross build that links here and is not run:
  `tools/check_hosts.sh` proves it compiles and implements the contract, and no capture in this
  tree came from it.
- Blocks: dependent-chain latency and independent-accumulator throughput for each of the four
  sequence families, a divider-busy counter cross-check where the part publishes one, exactness
  proofs over the full dividend range, and the clock's own drift check around every block.
- Where the two multiply instructions differ: on the Cortex-A72 the same even-divisor arithmetic
  costs 7.00 cycles carried by `umulh` and 4.00 carried by `umull`, a gap of 3.00 and a ratio of
  1.75. The Zen 3 is the only other measured machine where the pair differs at all, by 1.00 cycle
  and a ratio of 1.33, in the opposite direction - `two_destinations` in any x86 capture.
- Probes: a corpus scan over real binaries, a cycle profile, a wall-clock harness, and a foreign
  harness for checking the bench against an independent tool.

What it does not cover, and says so in every capture: arm64 publishes no divider-busy event, so the
cross-check is a refusal on that architecture rather than an approximation; the PowerPC host links
and is not measured; and the ESP32 parts cannot see their own clock at all, which their captures
state line by line (`clock block=... unknown: this host cannot see its own clock`) rather than
silently omitting the check the other hosts pass.

The compiler audit is here because the claim depends on it: GCC trunk at `b55cf3fda` emits the
pre-shifted even-divisor form and LLVM at `0373cbdfa` emits the widened high-half form for the same
`x / 14`. Both patches that supply the missing cost are in `compiler-audit/llvm-patch/`, with the
`.s` files behind every figure and `wallclock/` behind the timing.

The patch decides by reading the core's scheduling model rather than by listing CPU names, and the
wall clock it buys measures -24.5% on a division-dominated loop, -4.0% on a mixed one and -1.3%
under high register pressure on a Cortex-A72, from three shapes compiled by both `llc` builds. A
mixed loop can go either way, and the deciding quantity is not the multiply: when the loop spills, the
pre-shift's extra instruction costs more than the cheaper multiply saves.

Earlier builds — twelve of them, from `dca22c1a` (2026-11-16) through `ffd3bef8` (2026-11-23) — are
kept under `bench/captures/archive-previous-core/`. They are not results, and
`tools/check_captures.sh` treats them as an archive rather than as a claim.
