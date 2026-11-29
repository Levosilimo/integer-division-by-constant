#!/usr/bin/env python3
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
DECLARED = HERE / "line-count.txt"

classifier = {
    "mechanism-hook": ("0001-aarch64-keep-even-divisor-preshift.patch", None),
    "processor-model-entry": ("0002-aarch64-cortex-a72-schedule-model.patch",
                              "AArch64SchedA72.td"),
}

def added_without_comments(path, exclude):
    total = 0
    current = None
    for line in path.read_text().splitlines():
        if line.startswith("diff --git"):
            current = line.split(" b/")[-1]
        elif line.startswith("+") and not line.startswith("+++"):
            body = line[1:].strip()
            if not body or body.startswith("//"):
                continue
            if current and "/test/" in current:
                continue
            if exclude and current and current.endswith(exclude):
                continue
            total += 1
    return total

def main():
    declared = {}
    for line in DECLARED.read_text().splitlines():
        if line.startswith("#") or not line.strip():
            continue
        parts = line.split()
        if len(parts) == 2 and parts[1].isdigit():
            declared[parts[0]] = int(parts[1])
    failures = []
    counted = {}
    for name, (patch, exclude) in classifier.items():
        counted[name] = added_without_comments(HERE / patch, exclude)
        if name not in declared:
            failures.append(f"{name}: counted {counted[name]} but line-count.txt has no such row")
        elif declared[name] != counted[name]:
            failures.append(f"{name}: counted {counted[name]}, line-count.txt says {declared[name]}")
    total = sum(counted.values())
    if declared.get("total") != total:
        failures.append(f"total: counted {total}, line-count.txt says {declared.get('total')}")
    if failures:
        for f in failures:
            print(f"FAIL {f}", file=sys.stderr)
        return 1
    print(f"   {total} added source line(s): " +
          ", ".join(f"{name} {count}" for name, count in counted.items()))
    return 0

if __name__ == "__main__":
    sys.exit(main())
