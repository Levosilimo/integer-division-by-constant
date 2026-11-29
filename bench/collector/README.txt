Collector: receiving results without publishing the repository
==============================================================

Two ways to receive submissions, and the choice is about who you trust with what.

1. One JSON file per person (no infrastructure at all)
   Friends run ./scripts/submit.sh --via file and send you one file. You run
   ./scripts/collect.sh <files>. This needs nothing to be deployed and is the
   right default for a handful of people.

2. A Worker endpoint (nobody needs an account, the repository stays private)
   Deploy collector/worker.js as described in collector/DEPLOY.txt, step by step.
   The storage is Workers KV, chosen because R2 requires a payment method on file
   even for its free tier and KV does not. The handler is covered by collector/test.js
   (node test.js), which checks twelve behaviours without deploying anything.
   Friends run
   ./scripts/submit.sh --via http --url ... --token ... and never see a repository.
   The endpoint can only write to one bucket and cannot list or read it back.

3. A private repository with a fine-grained token
   ./scripts/submit.sh --via git --remote ... --token ... pushes a branch per
   submission. This works today without deploying anything, but it hands whoever
   holds the token write access to that repository, so use a token scoped to that
   single repository and rotate it afterwards.

What the collector refuses, and why
-----------------------------------
  no envreport.csv        a number without a machine passport cannot be judged
  no arch/os fields       the run predates the portable work and is not comparable
  fewer than three files  that is not a full run
  different code hash     filed aside as ..._othercode, not mixed into the tables

The last check is the important one: a submission from a different version of the
code is still useful, but only if it is kept apart, because the tables must never
average two different programs.
