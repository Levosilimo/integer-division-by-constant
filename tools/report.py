#!/usr/bin/env python3
import csv
import pathlib
import statistics
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CAPTURES = ROOT / "bench" / "captures"

REPEATS = [
    "pi_20261123T234859Z_refbench.csv",
    "pi_20261124T001635Z_refbench.csv",
    "pi_20261124T004401Z_refbench.csv",
]

DIVISOR = "14"

FORMS = [
    ("fig42_muluh", "Fig 4.2 as GM print it", "`umulh`",
     "Granlund & Montgomery Figure 4.2, printed with the high-half multiply. Both GM figures "
     "multiply by a 32-bit constant, so on AArch64 their MULUH is umull followed by taking the "
     "upper word - the two GM rows use the same instruction and differ only in the constant"),
    ("mitsunari2026_listing5", "Mitsunari Listing 5", "`umulh`",
     "Mitsunari & Hoshino Listing 5, an optimization of the GM method"),
    ("listing2_magic_in_memory", "Fig 4.1", "`umull`",
     "Granlund & Montgomery Figure 4.1"),
    ("listing2_magic_preshrunk", "Fig 4.2 with a widening multiply", "`umull`",
     "Figure 4.2, realized with the widening multiply instead of the high half"),
]

LATENCY_TOLERANCE = 0.05
THROUGHPUT_TOLERANCE = 0.05

def read(name):
    path = CAPTURES / name
    if not path.exists():
        raise SystemExit(f"missing capture: {path.relative_to(ROOT)}")
    latency, throughput = {}, {}
    with path.open() as handle:
        for row in csv.reader(handle):
            if not row or row[0].startswith("#") or len(row) < 4:
                continue
            block, metric, _, value = row[0], row[1], row[2], row[3]
            try:
                number = float(value)
            except ValueError:
                continue
            if block == "form_latency":
                latency[metric] = number
            elif block == "form_throughput":
                throughput[metric] = number
    return latency, throughput

def collect():
    digests = {}
    for name in REPEATS:
        with (CAPTURES / name).open() as handle:
            for line in handle:
                if line.startswith("# core_sha256="):
                    digests[name] = line.split("=", 1)[1].strip()
                    break
    if len(set(digests.values())) > 1:
        raise SystemExit("the repeats were taken by different builds: "
                         + ", ".join(f"{k.split('_')[0]}={v[:8]}" for k, v in digests.items()))

    per_matrix = {}
    for name in REPEATS:
        latency, throughput = read(name)
        for metric, _, _, _ in FORMS:
            row = per_matrix.setdefault(metric, {"latency": [], "throughput": []})
            if metric in latency:
                row["latency"].append(latency[metric])
            if metric in throughput:
                row["throughput"].append(throughput[metric])
    return per_matrix

def worst_spread(values):
    return (max(values) - min(values)) if len(values) > 1 else 0.0

def report(markdown, show_spread):
    data = collect()
    failures = []

    if markdown:
        print("| sequence | multiply | latency (cycles) | throughput (cycles/division) |")
        print("|---|---|---|---|")
        for metric, _, multiply, label in FORMS:
            row = data[metric]
            lat = statistics.median(row["latency"])
            thr = statistics.median(row["throughput"])
            print(f"| {label} | {multiply} | {lat:.2f} | {thr:.2f} |")
        print()
        print(f"Median of {len(REPEATS)} captures of `x / {DIVISOR}` on one Cortex-A72 at 1.8 GHz, "
              f"taken by the code in this tree.")
        print()
    else:
        print(f"x / {DIVISOR} on Cortex-A72, {len(REPEATS)} captures, median of repeats")
        print(f"{'sequence':<36} {'multiply':<9} {'latency':>8} {'thrpt':>8} {'n':>3}   spread (lat/thr)")
        for metric, label, multiply, _ in FORMS:
            row = data[metric]
            lat = statistics.median(row["latency"])
            thr = statistics.median(row["throughput"])
            ls, ts = worst_spread(row["latency"]), worst_spread(row["throughput"])
            n = max(len(row["latency"]), len(row["throughput"]))
            print(f"{label:<36} {multiply:<9} {lat:>8.2f} {thr:>8.2f} {n:>3}   {ls:.4f} / {ts:.4f}")
            if ls > LATENCY_TOLERANCE or ts > THROUGHPUT_TOLERANCE:
                failures.append(f"{label}: spread {ls:.4f}/{ts:.4f} exceeds "
                                f"{LATENCY_TOLERANCE}/{THROUGHPUT_TOLERANCE}")
        print()

    if show_spread:
        print("every repeat, in capture order")
        for metric, label, _, _ in FORMS:
            row = data[metric]
            lat = ", ".join(f"{v:.4f}" for v in row["latency"])
            thr = ", ".join(f"{v:.4f}" for v in row["throughput"])
            print(f"  {label:<46} latency {lat}   throughput {thr}")
        print()
        print("captures: " + ", ".join(f"bench/captures/{name}" for name in REPEATS))
        print()

    absent = [(label, len(data[metric]["latency"])) for metric, label, _, _ in FORMS
              if len(data[metric]["latency"]) < len(REPEATS)]
    if absent and not markdown:
        for label, n in absent:
            print(f"note {label}: {n} of {len(REPEATS)} captures measured it")

    a, b = data["fig42_muluh"], data["listing2_magic_preshrunk"]
    if a["latency"] and b["latency"]:
        dlat = statistics.median(a["latency"]) - statistics.median(b["latency"])
        dthr = statistics.median(a["throughput"]) / statistics.median(b["throughput"])
        print(f"the same arithmetic, carried by the other multiply: {dlat:.2f} cycles less latency, "
              f"{dthr:.2f}x the throughput")
        print()

    if failures:
        for f in failures:
            print(f"FAIL {f}", file=sys.stderr)
        return 1
    return 0

def main(argv):
    return report("--markdown" in argv, "--spread" in argv)

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
