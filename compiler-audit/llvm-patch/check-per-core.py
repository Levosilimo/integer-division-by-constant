#!/usr/bin/env python3
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
TABLE = HERE / "per-core.txt"
README = HERE / "README.md"

PRESHIFT_ABOVE = 1

ROW = re.compile(r"^(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\S+)$")

def rows(text):
    for line in text.splitlines():
        m = ROW.match(line)
        if m:
            core, hi, lo, gap, decided, rule = m.groups()
            yield core, int(hi), int(lo), int(gap), decided, rule

def main():
    if not TABLE.exists():
        print(f"no per-core table at {TABLE.name}", file=sys.stderr)
        return 1
    failures = []
    seen = 0
    for core, hi, lo, gap, decided, rule in rows(TABLE.read_text()):
        seen += 1
        if hi - lo != gap:
            failures.append(f"{core}: umulh {hi} - umull {lo} is {hi - lo}, not {gap}")
        expected = "pre-shift" if gap > PRESHIFT_ABOVE else "widened"
        if rule != expected:
            failures.append(f"{core}: gap {gap} should read {expected}, table says {rule}")
        if decided != rule:
            failures.append(f"{core}: llc chose {decided}, the rule says {rule}")
    if seen == 0:
        failures.append(f"{TABLE.name} has no rows")
    readme = README.read_text()
    for core, hi, lo, gap, decided, rule in rows(TABLE.read_text()):
        row = f"{core:<14} {hi:>6} {lo:>6} {gap:>4}  {decided:<10} {rule}"
        if row not in readme:
            failures.append(f"{core}: the table's row is not in README.md verbatim")
    if failures:
        for f in failures:
            print(f"FAIL {f}", file=sys.stderr)
        return 1
    print(f"   {seen} core(s); every gap, rule and llc decision agrees, and each row is quoted")
    return 0

if __name__ == "__main__":
    sys.exit(main())
