# Does the gap between the two outputs survive a second, foreign instrument?

**The claim this instrument produces.** The quotient and the remainder of one division cost different amounts.
Ours says 11.00 against 15.00 on Tiger Lake, a gap of +4.00. nanoBench - Abel and Reineke's tool, which uops.info
stands on and which shares none of our code - says 11.00 against 16.00, a gap of +5.00. Printed as table 16 of
the article.

**Why a foreign instrument is the only thing that can answer it.** Every number this project prints comes from
one harness that we wrote. A bug in that harness is invisible to every other table, because they all rest on it.
nanoBench has its own code generator, its own overhead removal (it runs the kernel with `unrollCount` and with
`2*unrollCount` copies and reports the difference) and its own PMU programming. Agreement between the two is
evidence about the divider; agreement with ourselves would only be evidence about our code.

**What the two instruments disagree about, and why that is the useful part.** They agree on the quotient exactly
and differ on the remainder by one cycle. The remainder chain in nanoBench needs `MOV EAX, EDX` to carry the
remainder into the next dividend, and that move is a real instruction with a real cost; after removing it, both
read the same. So the disagreement is bookkeeping that can be accounted for, not a disagreement about the
divider. An instrument that had agreed to the hundredth would have been the suspicious outcome.

**What makes a run valid.** The nanoBench commit, the sha256 of the kernel module source that programs the PMU,
and the config are all in `passport.txt`. A number from a different `nb_km.c` is a number from a different
instrument, and the hash is what makes that visible.

**What it cannot answer.** Whether the gap is 4 or 5 cycles in the divider itself: the difference is the
surrounding instruction, and separating that is what the "comparable" column is for, not what the harness does.
