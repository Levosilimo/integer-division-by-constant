#!/usr/bin/env python3
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "corpus_sites"))
import scan  # noqa: E402  (corpus_sites owns the site definition; duplicating it here would let the two drift)

ENTRY = re.compile(r"^0x([0-9a-f]+)\s+\S+\s+(\d+)$")
DELTA = re.compile(r"^([+-]\d+)\s+\S+\s+(\d+)$")

def callgrind_counts(outdir, pat):
    total = {}
    files = sorted(glob.glob(os.path.join(outdir, pat)))
    for path in files:
        last = None
        for line in open(path, errors="ignore"):
            m = ENTRY.match(line)
            if m:
                last = int(m.group(1), 16)
                count = int(m.group(2))
                if count:
                    total[last] = total.get(last, 0) + count
                continue
            m = DELTA.match(line)
            if m and last is not None:
                last += int(m.group(1))
                count = int(m.group(2))
                if count:
                    total[last] = total.get(last, 0) + count
    return total, len(files)

def main(argv):
    if len(argv) < 3:
        print("usage: analyse.py <binary> <callgrind-out-dir> <glob>")
        return 2
    binary, outdir, pat = argv[1], argv[2], argv[3]
    counts, nfiles = callgrind_counts(outdir, pat)
    sites, _bad = scan.scan_elf(binary)
    rows, div_exec, imm_exec = [], 0, 0
    for mnem, divisor, addr in sites:
        n = counts.get(addr, 0)
        if n:
            rows.append((addr, mnem, 1 if divisor is not None else 0, n))
            div_exec += n
            if divisor is not None:
                imm_exec += n
    rows.sort(key=lambda r: -r[3])
    name = os.path.basename(binary)
    print(f"C,{name},processes,{nfiles}")
    for addr, mnem, imm, n in rows:
        print(f"R,{name},{addr:x},{mnem},{imm},{n}")
    distinct = len(rows)
    top5 = sum(r[3] for r in rows[:5])
    share = (100.0 * imm_exec / div_exec) if div_exec else 0.0
    top5pct = (100.0 * top5 / div_exec) if div_exec else 0.0
    print(f"S,{name},division_executions,{div_exec},immediate_executions,{imm_exec},"
          f"immediate_share,{share:.1f},distinct_sites_executed,{distinct},of_sites,{len(sites)},"
          f"top5_share,{top5pct:.1f}")
    if rows:
        print("# top 8:", ", ".join(f"{mnem}@{a:x}:{n}" for a, mnem, _i, n in rows[:8]))
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv))
