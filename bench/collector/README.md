# The collector

A Cloudflare Worker that accepts a capture with one shared token, for machines that hold no repository credential.
It is the second sink, not the first: the git commit is the durable, reviewable path, and this exists so a capture is
never lost when the push cannot happen (no write access, no GitHub reachable, or an author's commit still local).

```
POST /capture?name=<host>_<stamp>_refbench.csv   Authorization: Bearer <token>   body: the CSV
GET  /captures                                   → JSON list with each capture's header fields and sha256
GET  /capture/<name>                             → the CSV, byte for byte
GET  /health                                     → {"ok":true,"captures":N}
```

## Deploying it

```sh
cd bench/collector
wrangler kv namespace create CAPTURES      # paste the id into wrangler.toml
wrangler deploy --name arch-bench-collector
printf '%s' "$TOKEN" | wrangler secret put COLLECTOR_TOKEN --name arch-bench-collector
```

The usual way to hand the whole thing to somebody is the bundle, which needs no clone and no arguments on their side:

```sh
sh scripts/make_capture_bundle.sh --token=<the token>    # dist/arch-bench-capture-<UTC>.run, one file
```

It is self-extracting: the recipient runs `sh arch-bench-capture-*.run` and nothing else, and `capture.env` inside
already holds the token.

On a machine that has the checkout, one command supplies the token and the script stores it:

```sh
sh scripts/capture_machine.sh --token=<the token>
```

It writes `~/.config/arch-bench/collector.env` (mode 600, owned by the invoking user) with the address, which is not a
secret and is compiled into the script, and the token, which is. Every later capture on that machine needs no
arguments. Editing the file by hand still works; it is just not how anybody should have to do it.

The collector is the main path. The repository is private, so a borrowed machine has no access to it: the script
checks reachability and measures anyway, and the commit and push are off unless `--push` is given. `publish_capture.sh`
uploads when a token is configured and skips the upload when it is not, so the token is optional and its absence is not
an error. `scripts/collector_pull.py` brings anything missing into
`refbench/run/`.

## What it refuses, and why three of the refusals are copies

`400` for a body with no `# machine_prep=` line, for `# pmu=` that is not `cycles`, and for fewer than ten measured
rows; `409` when a different body is already stored under the same name; `401` without the token. The first two
duplicate the capturing script's own checks on purpose: a machine may be running an older client, and accepting a file
that says nothing about its clock - or one whose counters never opened - is worse than refusing it. The worker never
parses a cycle; it stores what it is given and reports what the header said.

## One deployment trap, in case the host starts answering 404

`*.workers.dev` can stop serving the production hostname after a redeploy while the version preview URL keeps working
(HTTP 404 / error 1042 on `<name>.<subdomain>.workers.dev` against 200 on `<version>-<name>.<subdomain>.workers.dev`).
`workers_dev = true` in the config does not bring it back - it is a known wrangler/edge defect (workers-sdk#16125).
Deleting and re-creating the Worker does, which is how this one was restored on 2026-11-09. The KV namespace survives
the delete; the secret does not, so re-put `COLLECTOR_TOKEN` afterwards.

## A token can be replaced by a test, and that is not hypothetical

`sudo` resets the environment, so a variable used only to point a test at a scratch file (`COLLECTOR_ENV`) disappears
on the re-exec, and the test then writes the real file. It did: a deliberately wrong token replaced a working one, and
the fix was two-part - pass the variable through the re-exec (`exec sudo COLLECTOR_ENV=... sh "$0" "$@"`), and rotate
the secret afterwards, because a token that has been written somewhere unexpected is a token that has leaked.
