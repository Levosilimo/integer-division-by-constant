# Prediction before the run: the live-stick capture loses the divider block

## What is wrong

A capture taken on the live stick (`ubuntu_20261116T085019Z`, Tiger Lake i7-1165G7) carries

    # divider_event=none
    # divider_busy skipped: no --divider-event= given, so the divider cannot be counted
    # alt_instrument=x86-perf divider-active by CPUID (core/common/events.c)

with zero `# alt=` rows. The other three machines have them.

## Why, and what the fix does

`run_refbench.sh` compiled a second program beside the core to ask the event table for the word.
The live image has no compiler (`cc: not found` in its log, line 32), so the helper never ran.

After the fix the binary answers `--divider-event-from-cpu` itself, and the payload is built with
`-DRB_ALT=RB_ALT_PERF -DRB_INST=RB_INST_PERF` like the checkout does.

## Predicted, for the next capture taken on the stick

1. `# divider_event=0xd3` (or the part's own word), not `none`.
2. `divider_busy` and `divider_count` rows present.
3. `# alt=` rows present, one per quotient width.
4. `instructions_per_chain` no longer says "this host cannot count retired instructions".

If any of those four is still absent, the fix did not reach the stick and this file is wrong.
