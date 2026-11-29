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
IMMOV = re.compile(r"^(mov|movz|movn)\s+([xw])\d+,\s*#?(-?(?:0x)?[0-9a-fA-F]+)\s*$")
MOVK = re.compile(r"^movk\s+([xw])\d+,\s*#?(-?(?:0x)?[0-9a-fA-F]+),\s*lsl\s*#?(\d+)$")
LSR = re.compile(r"^lsr\s+([xw])\d+,\s*([xw])\d+,\s*#?(\d+)$")
MUL = re.compile(r"^(umulh|umull|smulh|smull)\b")
IGNORED = ("ret", "adrp", "add", "sub", "str", "ldr", "nop", "b", "cbz", "cbnz", "uxtw", "sxtw",
           "mov", "and", "orr", "eor", "cmp", "cset", "csel", "tst", "prfm", "dmb", "dsb")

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
        if not s or s.startswith(".") or "cfi" in s or "kill:" in s:
            continue
        if s.endswith(":"):
            break
        bodies[cur].append(s)
    return bodies

ALGORITHM = ("umulh", "umull", "smulh", "smull", "mul", "lsr", "lsl", "asr", "ubfx", "mov", "movz",
             "movn", "movk", "uxtw", "add", "sub")

def algorithm_lines(body):
    return [s for s in body if s.split()[0] in ALGORITHM]

def decode(body):
    instrs = algorithm_lines(body)
    muls = [s for s in instrs if MUL.match(s)]
    lsr = [s for s in instrs if LSR.match(s)]
    if not muls:
        if len(lsr) == 1 and len(lsr) == len([s for s in instrs if s.startswith("lsr")]):
            return ("shift-only", 0, 0, int(LSR.match(lsr[0]).group(3)))
        return ("unknown:nomul", 0, 0, 0)
    if len(muls) != 1:
        return ("unknown:multi", 0, 0, 0)
    op = MUL.match(muls[0]).group(1)
    if op not in ("umulh", "umull"):
        return ("unknown:" + op, 0, 0, 0)

    pieces, base = [], None
    for s in instrs:
        m = IMMOV.match(s)
        if m:
            if base is not None:
                return ("unknown:two-constants", 0, 0, 0)
            base = (m.group(2), int(m.group(3), 0))
            continue
        m = MOVK.match(s)
        if m:
            pieces.append((m.group(1), int(m.group(2), 0) & 0xffff, int(m.group(3))))
    if base is None:
        return ("unknown:no-constant", 0, 0, 0)
    width, value = base
    if value < 0:
        value &= (1 << (32 if width == "w" else 64)) - 1
    for reg, chunk, pos in pieces:
        if reg == "w" and width == "x":
            return ("unknown:mixed-width", 0, 0, 0)
        value |= chunk << pos

    pre, post = 0, 0
    for s in lsr:
        m = LSR.match(s)
        if m.group(1) == "x":
            post = int(m.group(3))
        elif m.group(3) != "0":
            pre = int(m.group(3))
    if op == "umulh":
        if post or pre:
            return ("unknown:umulh-shape", 0, 0, 0)
        if value < (1 << 32):
            return ("unknown:umulh-small", 0, 0, 0)
        return ("umulh", value, 0, 0)
    if value >= (1 << 32):
        return ("unknown:umull-wide", 0, 0, 0)
    if not post:
        return ("unknown:umull-noshift", 0, 0, 0)
    return ("umull+shift", value, pre, post)

def main():
    tool, lo, hi = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    divisors = [d for d in range(lo, hi + 1) if d > 1]
    bodies = split_bodies(compile_module(tool, divisors))
    print("tool,divisor,form,magic,pre,post")
    for d in divisors:
        form, magic, pre, post = decode(bodies.get(d, []))
        print("%s,%d,%s,0x%x,%d,%d" % (tool, d, form, magic, pre, post))

if __name__ == "__main__":
    main()
