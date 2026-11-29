#!/usr/bin/env python3
import re
import subprocess
import sys
import tempfile

LLC = "/home/levosilimo/code/compiler-models/build-llvm/bin/llc"
CC1 = "/home/levosilimo/code/compiler-models/build-a64/gcc/cc1"
TRIPLE = "aarch64-linux-gnu"
CPU = "cortex-a72"

SYMBOL = re.compile(r"^d(\d+):\s*(//.*)?$")

def build_module(tool, divisors):
    if tool == "llvm":
        return "".join(
            "define i32 @d%d(i32 %%x) {\n  %%r = udiv i32 %%x, %d\n  ret i32 %%r\n}\n" % (d, d)
            for d in divisors)
    body = ["volatile unsigned sink;"]
    body += ["void d%d(unsigned x) { sink = x / %du; }" % (d, d) for d in divisors]
    return "\n".join(body) + "\n"

def compile_module(tool, divisors):
    suffix = ".ll" if tool == "llvm" else ".c"
    with tempfile.NamedTemporaryFile("w", suffix=suffix, delete=False) as f:
        f.write(build_module(tool, divisors))
        path = f.name
    cmd = ([LLC, "-mtriple=" + TRIPLE, "-mcpu=" + CPU, path, "-o", "-"] if tool == "llvm"
           else [CC1, "-nostdinc", "-mcpu=" + CPU, "-O2", "-quiet", path, "-o", "-"])
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout

def split_bodies(asm):
    bodies, cur = {}, None
    for raw in asm.splitlines():
        line = raw.split("//")[0].split("@")[0].rstrip()
        m = SYMBOL.match(line)
        if m:
            cur = int(m.group(1))
            bodies[cur] = []
            continue
        if cur is None:
            continue
        s = line.strip()
        if not s or s.startswith("."):
            continue
        if s.endswith(":"):
            break
        mnemonics = s.split()
        if "//" in mnemonics:
            mnemonics = mnemonics[:mnemonics.index("//")]
        bodies[cur].append(mnemonics[0])
    return bodies

def form(mnemonics):
    counts = {}
    for m in mnemonics:
        counts[m] = counts.get(m, 0) + 1
    has_shift = any(m in counts for m in ("lsr", "lsl", "asr", "ubfx"))
    if "umulh" in counts:
        return "umulh"
    if "umull" in counts:
        return "umull+shift" if has_shift else "umull"
    if has_shift and counts.get("lsr", 0) + counts.get("lsl", 0) == 1:
        return "shift-only"
    return "other:" + "+".join(sorted(counts))

def main():
    tool, lo, hi = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    target, every, radius = (int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])) if len(sys.argv) > 6 else (None, 1, 0)
    divisors = [d for d in range(lo, hi + 1) if d > 1]
    if target is not None:
        wanted = sorted({d for d in range(target - radius, target + radius + 1) if d > 1}
                        | set(divisors[::every]))
        divisors = wanted
    bodies = split_bodies(compile_module(tool, divisors))
    print("tool,divisor,form")
    for d in divisors:
        print("%s,%d,%s" % (tool, d, form(bodies.get(d, ["MISSING"]))))

if __name__ == "__main__":
    main()
