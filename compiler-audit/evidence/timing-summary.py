#!/usr/bin/env python3
import pathlib
import statistics
import sys

HERE = pathlib.Path(__file__).resolve().parent
CURRENT = "a72-wallclock-20261128.txt"

SHAPES = (
    ("div8", "division-dominated loop, 8 divisions by 14:"),
    ("mix32", "the same 8 divisions plus 32 arithmetic operations:"),
    ("hp8", "8 divisions under high register pressure:"),
)

def load(name):
    runs = {}
    path = HERE / name
    if not path.exists():
        return runs
    for line in path.read_text().splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].isdigit():
            runs.setdefault(parts[0], []).append(int(parts[1]))
    return runs

def clean(values, factor=1.15):
    limit = min(values) * factor
    return [v for v in values if v <= limit]

def report(title, runs, base_key, patched_key):
    if base_key not in runs or patched_key not in runs:
        print(f"{title}: no data for {base_key}/{patched_key}")
        return
    b = clean(runs[base_key])
    p = clean(runs[patched_key])
    mb = statistics.median(b) / 1000
    mp = statistics.median(p) / 1000
    print(title)
    print(f"  {base_key:16} n={len(b):3} median={mb:8.2f} ms")
    print(f"  {patched_key:16} n={len(p):3} median={mp:8.2f} ms")
    print(f"  change {((mp - mb) / mb) * 100:+.2f}%")

def main():
    if not (HERE / CURRENT).exists():
        print(f"no measurement at {CURRENT}", file=sys.stderr)
        return 1
    runs = load(CURRENT)
    for shape, label in SHAPES:
        report(label, runs, f"{shape}-base", f"{shape}-patch")
    return 0

if __name__ == "__main__":
    sys.exit(main())
