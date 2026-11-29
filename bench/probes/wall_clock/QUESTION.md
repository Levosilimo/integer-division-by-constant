# How long does the program take, and does the tuning flag move that?

**The claim this instrument produces.** Elapsed wall time of the same three workloads under two builds of one
source that differ in one flag (`-mtune=generic` against `-mcpu=cortex-a72` on Arm, `-mtune=generic` against
`-march=native` on x86), five repeats, median reported. Printed as table 13 of the article.

**Why the three workloads are three and not one.** `arith` is a loop of shell arithmetic on divisions, which is
where a substituted constant division shows up; `work` is the fixed applet workload of `probes/execution_profile`,
real work with a few hot divisions in it; `md5` is 5 MB through `md5sum`, **chosen** as a control because its
hot loop contains no division at all.

**And the control moved by a factor of 2.7, which is the finding rather than a failure.** `md5sum` takes 25 ms in
the cortex-a72-tuned builds and 68 ms in the others, and the md5 block loop has no division in it - so the
difference cannot be the divider. Two builds a flag apart differ by 2.7x on code the flag should not touch, and
nothing here explains why; the disassembly of the two block loops side by side is the experiment that would.
Writing "the control must not move" into a specification would have hidden this: a control that is *asserted*
quiet is a control nobody reads. This instrument reports all three workloads and states what the third one did.

**How it answers.** `build_tuned.sh` produces every binary from one source into `bin/`, and a run writes `out/<stamp>/`, one flag apart, and prints both
sha256 so the reader can see they are genuinely different programs. `run.sh <binary> <label>` times a workload
from outside with the clock.

**What makes a run valid.** The CPU frequency governor has to be `performance` and the core pinned before
timing, because on a ramping governor a twenty per cent difference is indistinguishable from one core warming
up. `passport.txt` records the pin, the governor, the binary's sha256 and the repeats.

**What it cannot answer.** Whether the tuning changed *which* divisions execute. That is
`probes/execution_profile` - and the pair matters, because the tuning moves the executed share from 71.0% to
8.0% while the wall time barely moves. A probe that reported only wall time would be read as "tuning does not
matter", which is the opposite of what the two instruments together say.
