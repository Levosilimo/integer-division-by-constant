#!/usr/bin/env python3
import os
import pathlib
import subprocess
import sys
import tempfile

CORES = (
    "cortex-a72",
    "cortex-a57",
    "cortex-a76",
    "neoverse-n1",
    "cortex-a53",
    "cortex-a55",
    "cortex-x1",
    "neoverse-v2",
)

SHORT = 50
LONG = 150
UMULH = "umulh x1, x1, x2"
UMULL = "umaddl x1, w1, w2, xzr"

def cycles(mca, cpu, ins, count):
    text = "".join(f"{ins}\n" for _ in range(count))
    out = subprocess.run(
        [mca, "-mtriple=aarch64", f"-mcpu={cpu}", "-iterations=1"],
        input=text, capture_output=True, text=True,
    ).stdout
    for line in out.splitlines():
        if line.startswith("Total Cycles:"):
            return int(line.split()[2])
    raise SystemExit(f"llvm-mca printed no cycle count for {cpu}")

def latency(mca, cpu, ins):
    return (cycles(mca, cpu, ins, LONG) - cycles(mca, cpu, ins, SHORT)) // (LONG - SHORT)

def decision(clang, llc, cpu):
    with tempfile.TemporaryDirectory() as scratch:
        src = pathlib.Path(scratch) / "d.c"
        ir = pathlib.Path(scratch) / "d.ll"
        src.write_text("unsigned f(unsigned x) { return x / 14u; }\n")
        subprocess.run(
            [clang, "--target=aarch64-linux-gnu", "-O2", "-emit-llvm", "-S",
             str(src), "-o", str(ir)],
            check=True, capture_output=True, text=True,
        )
        text = ir.read_text()
    sub = subprocess.run(
        [llc, "-mtriple=aarch64-linux-gnu", f"-mcpu={cpu}", "-O2", "-o", "-"],
        input=text, capture_output=True, text=True,
    ).stdout
    if "umulh" in sub:
        return "widened"
    if "umull" in sub:
        return "pre-shift"
    raise SystemExit(f"llc emitted neither multiply for {cpu}")

def main():
    mca = os.environ.get("LLVM_MCA")
    llc = os.environ.get("LLC")
    clang = os.environ.get("CLANG", "clang")
    if not mca or not llc:
        print("set LLC and LLVM_MCA to a build carrying AArch64SchedA72.td", file=sys.stderr)
        return 1
    print(f"{'core':<14} {'umulh':>6} {'umull':>6} {'gap':>4}  {'llc decides':<10} rule")
    for cpu in CORES:
        hi = latency(mca, cpu, UMULH)
        lo = latency(mca, cpu, UMULL)
        got = decision(clang, llc, cpu)
        rule = "pre-shift" if hi - lo > 1 else "widened"
        mark = "" if rule == got else "  MISMATCH"
        print(f"{cpu:<14} {hi:>6} {lo:>6} {hi - lo:>4}  {got:<10} {rule}{mark}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
