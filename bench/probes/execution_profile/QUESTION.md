# Which of the division sites in a binary actually execute?

**The claim this instrument produces.** For a given binary and a given workload, what share of the division
instructions the compiler emitted are executed, and how many times each. Printed as table 14 of the article.

**How it answers.** `run.sh <binary> <outdir> [arch]` runs the workload under callgrind *inside the pinned
image*, one process per applet, then sums the executed counts per site. A site that exists in the binary but
never runs is a different fact from a site that is not in the binary, and the instrument keeps them apart.

**What makes a run valid.** `passport.txt` beside the output states the binary's sha256, the workload's sha256,
the valgrind version and the image id. `control=PASS` means the sampled instructions-per-division agreed with
the static disassembly. A run whose control is not PASS did not happen.

**What it cannot answer.** Whether the divider is fast. This instrument counts executions; the reference bench
measures cycles. F215 is the record of a run of this instrument that measured the shell instead of the binary
because `--callgrind-out-file` was a relative path.

**What the run directory holds, and what it does not.** `passport.txt`, `site-rows.csv` and `valgrind.log` are
kept: they are the answered form, and `site-rows.csv` is what the table is generated from. The 539 `cg.<pid>`
files callgrind writes are **not** kept - they are 45 MB of raw simulation output per run and `site-rows.csv` is
their entire content, computed by `analyse.py`. A run directory therefore holds about 260 KB, and a bundle that
carries the probe carries the answer rather than the raw material.
