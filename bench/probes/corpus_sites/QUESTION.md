# How many division sites are in a binary, and how many of them divide by a constant?

**The claim this instrument produces.** For a given root filesystem, how many division instructions the compiler
emitted, how many of those divide by an immediate constant, which constants recur, and for each constant whether
the Granlund–Montgomery magic multiply reproduces the quotient. Printed as table 11 of the article.

**How it answers.** `run.sh` disassembles every ELF in a harvested rootfs *inside the pinned image* and counts
`div`/`idiv`/`udiv`/`sdiv` sites, joining each against its operand. `harvest.sh <image>` and
`harvest_arm.sh <image>` produce the rootfs; `--refresh` re-harvests before scanning.

**What makes a run valid.** Every `D,` row names the tool, its version, the image digest and the rootfs sha256.
A scan whose digest does not match the `PIN` beside this file did not happen.

**What it cannot answer, and this is the important part.** *Which* of those sites execute. That is a different
instrument - `probes/execution_profile` - and the two numbers are not interchangeable: a corpus can be 71% constant
divisors by site count and 8% by execution count, and both are correct about different questions (F215).

**Why a rebuild is not what makes the distro rows comparable.** The distro binaries are unattributable by
construction - they carry no compiler provenance. The rows built here are the attributable half, and the two are
never subtracted from one another.
