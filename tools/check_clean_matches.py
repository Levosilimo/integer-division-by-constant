#!/usr/bin/env python3
import csv
import os
import subprocess
import sys

def build(bench, tree, host_file, core_dir):
    core = os.path.join(tree, core_dir, "blocks.c")
    out = os.path.join(tree, "out", "gate")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    sha = subprocess.run(["sha256sum", core], capture_output=True, text=True).stdout.split()[0]
    cmd = [
        "cc", "-O2", "-std=gnu11",
        "-I" + os.path.join(tree, core_dir),
        "-I" + os.path.join(tree, "common"),
        "-I" + os.path.join(bench, "common"),
        '-DRB_CORE_SHA256="%s"' % sha,
        "-DRB_ALT=RB_ALT_PERF", "-DRB_ALT_EVENT_FROM_CPUID=1", "-DRB_INST=RB_INST_PERF",
        "-mtune=generic", "-Wformat", "-Werror=format",
        "-o", out, core, os.path.join(tree, host_file),
        own_events(tree) or os.path.join(bench, "common", "events.c"), "-lm",
    ]
    got = subprocess.run(cmd, capture_output=True, text=True)
    return (out, "") if got.returncode == 0 else (None, got.stderr)

def own_events(tree):
    path = os.path.join(tree, "common", "events.c")
    return path if os.path.isfile(path) else None

def cells(text):
    out = {}
    for row in csv.reader(text.splitlines()):
        if not row or row[0].startswith("#") or row[0] == "block":
            continue
        for index, field in enumerate(row[3:], start=3):
            try:
                value = float(field)
            except ValueError:
                continue
            out[tuple(row[:3]) + (index,)] = value
    return out

def key_name(key):
    block, label, param, index = key
    return f"{block},{label},{param} field {index}"

def quiet():
    try:
        load, _two, _three = open("/proc/loadavg").read().split()[:3]
    except OSError:
        return False, float("nan")
    cpus = os.cpu_count() or 1
    return float(load) < 0.5 * cpus, float(load)

def main():
    if len(sys.argv) < 4:
        raise SystemExit("usage: check_clean_matches.py BENCH TOL BLOCKS")
    bench, tol, blocks = sys.argv[1], float(sys.argv[2]), sys.argv[3]
    trees = {"clean": (os.path.join(bench, "clean"), os.path.join("hosts", "posix.c"), "core"),
             "refbench": (os.path.join(bench, "refbench"), "host_posix.c", ".")}

    binaries = {}
    for name, (tree, host, core_dir) in trees.items():
        if not os.path.isfile(os.path.join(tree, core_dir, "blocks.c")):
            print(f"   {name}: no {core_dir}/blocks.c in {tree}, skipped")
            continue
        path, err = build(bench, tree, host, core_dir)
        if path is None:
            print(f"   {name} did not build:")
            print("\n".join("      " + line for line in err.splitlines()[:10]))
            return 1
        binaries[name] = path

    for name in trees:
        if name not in binaries:
            print(f"   {name} is not there, so there is nothing to compare")
            return 2

    ok, load = quiet()
    if not ok:
        print(f"   load average {load:.2f} on {os.cpu_count()} CPUs: the machine is busy, so a difference")
        print("   between two builds would measure the load and not the code - not compared")
        return 2

    REPEATS = int(os.environ.get("REPEATS", "6"))
    got = {}
    for name, path in binaries.items():
        per_cell = {}
        for _ in range(REPEATS):
            run = subprocess.run([path, "--no-verify", "--blocks=" + blocks],
                                 capture_output=True, text=True, timeout=900)
            for key, value in cells(run.stdout).items():
                per_cell.setdefault(key, []).append(value)
        got[name] = {k: sorted(v)[len(v) // 2] for k, v in per_cell.items()}
        span = {k: (min(v), max(v)) for k, v in per_cell.items()}
        if name == "clean":
            span_clean = span
        else:
            span_ref = span

    common = [key for key in got["clean"] if key in got["refbench"]]
    if not common:
        print(f"   no common cell: clean printed {len(got['clean'])}, refbench {len(got['refbench'])}")
        return 2

    differ = []
    for key in common:
        a, b = got["clean"][key], got["refbench"][key]
        ca, cb = span_clean.get(key, (a, a)), span_ref.get(key, (b, b))
        floor = max(ca[1] - ca[0], cb[1] - cb[0])
        if abs(a - b) > max(tol, floor):
            differ.append((key, a, b, floor, ca, cb, abs(a - b) - floor))
    print(f"   {len(common)} cells compared, {REPEATS} runs each, median per cell")
    print(f"   a cell fails when the medians differ by more than {tol} AND more than the range the two "
          f"binaries together spent between runs")
    for key, a, b, floor, ca, cb, gap in differ[:15]:
        print(f"   FAIL {key_name(key)}: clean {a:.4f}, refbench {b:.4f}, {abs(a - b):.4f} apart, "
              f"beyond the {floor:.4f} both spent between runs "
              f"(clean {ca[0]:.4f}..{ca[1]:.4f}, refbench {cb[0]:.4f}..{cb[1]:.4f}), by {gap:.4f}")
    if len(differ) > 15:
        print(f"   ... and {len(differ) - 15} more")
    return 1 if differ else 0

if __name__ == "__main__":
    raise SystemExit(main())
