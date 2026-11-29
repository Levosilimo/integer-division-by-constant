#!/usr/bin/env python3
import collections
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
W = 32
TWO_W = 1 << W

DIV = re.compile(r"^\s*[0-9a-f]+:\s+(?:(?:[0-9a-f]{2} )+)?\s*(idiv|div)\s+(\S+)")
DIV_ARM = re.compile(r"^\s*[0-9a-f]+:\s+(?:(?:[0-9a-f]{2} )+)?\s*(udiv|sdiv)\s+(\S+),\s*(\S+),\s*(\S+)")
MOVIMM_ARM = re.compile(r"^\s*[0-9a-f]+:\s+(?:(?:[0-9a-f]{2} )+)?\s*(?:mov|movz)\s+(\S+),\s*#0x([0-9a-f]+)")

PUSHIMM = re.compile(r"^\s*[0-9a-f]+:\s+(?:(?:[0-9a-f]{2} )+)?\s*push\s+\$0x([0-9a-f]+)")
POP = re.compile(r"^\s*[0-9a-f]+:\s+(?:(?:[0-9a-f]{2} )+)?\s*pop\s+(%[a-z0-9]+)")
MOVIMM = re.compile(r"^\s*[0-9a-f]+:\s+(?:(?:[0-9a-f]{2} )+)?\s*(?:mov|movabs)\w*\s+\$0x([0-9a-f]+),(%[a-z0-9]+)")

FAMILY = {"%rax": "a", "%eax": "a", "%ax": "a", "%al": "a",
          "%rbx": "b", "%ebx": "b", "%bx": "b", "%bl": "b",
          "%rcx": "c", "%ecx": "c", "%cx": "c", "%cl": "c",
          "%rdx": "d", "%edx": "d", "%dx": "d", "%dl": "d",
          "%rsi": "si", "%esi": "si", "%si": "si", "%sil": "si",
          "%rdi": "di", "%edi": "di", "%di": "di", "%dil": "di"}

def width(reg):
    reg = reg.lstrip("%")
    if re.fullmatch(r"r\d+", reg) or reg in ("rax", "rbx", "rcx", "rdx", "rsi", "rdi"):
        return 64
    if re.fullmatch(r"r\d+d", reg) or re.match(r"e[a-z]{2}$", reg):
        return 32
    if re.fullmatch(r"r\d+w", reg) or reg.endswith("x") or reg.startswith("si") or reg.startswith("di"):
        return 16
    if re.fullmatch(r"r\d+b", reg) or reg.endswith("l"):
        return 8
    return 0

def family(reg):
    reg = "%" + reg.lstrip("%")
    if reg in FAMILY:
        return FAMILY[reg]
    m = re.match(r"%r(\d+)[dwb]?$", reg)
    return "r" + m.group(1) if m else reg

def multiply_ok(d, n_max=TWO_W):
    k_max = (n_max - 1) // d
    for s in range(0, 33):
        p = W + s
        m = ((1 << p) + d - 1) // d
        if m >= TWO_W:
            return 0, s, False
        e = m * d - (1 << p)
        if e * k_max + m * (d - 1) < (1 << p):
            return m, s, True
    return 0, 32, False

def control(limit=3000, sample=20000):
    tested = agree = 0
    for d in range(3, limit):
        m, s, fits = multiply_ok(d)
        tested += 1
        ok = True
        k_max = (TWO_W - 1) // d
        candidates = list(range(0, min(sample, TWO_W), 1))
        candidates += [d * k_max + (d - 1), TWO_W - 1, d * k_max, (d * k_max) - 1, TWO_W - 2]
        for n in candidates:
            if n < 0 or n >= TWO_W:
                continue
            want = n // d
            if fits:
                got = (n * m) >> (W + s)
            else:
                got = want
                for s2 in range(0, 33):
                    m2 = ((1 << (W + s2)) + d - 1) // d
                    if m2 < TWO_W and ((n * m2) >> (W + s2)) != want:
                        ok = True
                        break
            if got != want:
                ok = False
                break
        if ok:
            agree += 1
    return tested, agree

def elf_arch(path):
    try:
        with open(path, "rb") as fh:
            head = fh.read(20)
    except OSError:
        return None
    if len(head) < 20 or head[:4] != b"\x7fELF":
        return None
    machine = int.from_bytes(head[18:20], "little")
    return {0xB7: "aarch64", 0x3E: "x86"}.get(machine)

def producer(path):
    try:
        out = subprocess.run(["readelf", "-p", ".comment", path], capture_output=True, text=True,
                             errors="ignore", timeout=60).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    for line in out.splitlines():
        for tag in ("GCC: ", "clang version ", "Debian clang"):
            if tag in line:
                return line.split(tag, 1)[1].strip(" \t]\n") if tag == "GCC: " else line.strip()
    return None

def _tool_version(tool):
    try:
        out = subprocess.run([tool, "--version"], capture_output=True, text=True, errors="ignore", timeout=30)
    except (OSError, subprocess.SubprocessError):
        return "absent"
    return (out.stdout.splitlines() or ["absent"])[0].strip()

def _native_decodes(path):
    try:
        out = subprocess.run(["objdump", "-d", "--no-show-raw-insn", path],
                             capture_output=True, text=True, errors="ignore", timeout=60)
    except (OSError, subprocess.SubprocessError):
        return False
    return out.returncode == 0 and "can't disassemble" not in out.stderr and out.stdout.count(":") > 5

def scan_elf(path):
    arch = elf_arch(path)
    tool = "objdump"
    if arch == "aarch64" and not _native_decodes(path):
        tool = "aarch64-linux-gnu-objdump"
    try:
        out = subprocess.run([tool, "-d", "--no-show-raw-insn", path],
                             capture_output=True, text=True, errors="ignore", timeout=300).stdout
    except (OSError, subprocess.SubprocessError):
        return [], 0
    found, bad = [], 0
    regs = {}
    stack = []
    for line in out.splitlines():
        ma = DIV_ARM.match(line)
        if ma:
            mnem, _dst, _dividend, operandsrc = ma.groups()
            divisor = None
            if operandsrc.startswith("#0x"):
                divisor = int(operandsrc[3:], 16)
            elif operandsrc.startswith("x") or operandsrc.startswith("w"):
                divisor = regs.get(operandsrc)
            found.append((f"{mnem}{_dst[0] if _dst else ''}", divisor, int(line.split(":")[0].strip(), 16)))
            continue
        m = DIV.match(line)
        if m:
            mnem, operand = m.groups()
            divisor = None
            if operand.startswith("$0x"):
                divisor = int(operand[3:], 16)
            elif operand.startswith("%"):
                divisor = regs.get(family(operand))
            found.append((f"{mnem}{width(operand)}", divisor, int(line.split(":")[0].strip(), 16)))
            continue
        if "(bad)" in line:
            bad += 1
            regs.clear()
            stack.clear()
            continue
        if not line.strip() or line.rstrip().endswith(":"):
            regs.clear()
            continue
        code = line.split(":", 1)[-1].split("#")[0]
        if re.search(r"\b(ret|call|jmp|j[a-z]{1,3})\b", code):
            regs.clear()
            continue
        mma = MOVIMM_ARM.match(line)
        if mma:
            for fam in set(re.findall(r"\b[wx][0-9]+\b", line.split(":", 1)[-1].split("//")[0])):
                regs[fam] = None
            regs[mma.group(1)] = int(mma.group(2), 16)
            continue
        pm = PUSHIMM.match(line)
        if pm:
            stack.append(int(pm.group(1), 16))
            continue
        po = POP.match(line)
        if po:
            regs[family(po.group(1))] = stack.pop() if stack else None
            continue
        w = MOVIMM.match(line)
        mentioned = set(family(r) for r in re.findall(r"%[a-z0-9]+", code))
        for fam in mentioned:
            regs[fam] = None
        if w:
            regs[family(w.group(2))] = int(w.group(1), 16)
    return found, bad

def control_binary():
    src = os.path.join(HERE, "control.c")
    exe = os.path.join(HERE, "control")
    if not os.path.exists(src):
        return None
    subprocess.run(["cc", "-Os", "-o", exe, src], check=False)
    if not os.path.exists(exe):
        return None
    found, bad = scan_elf(exe)
    const = [f[1] for f in found if f[1] is not None]
    return len(found), len(const), sorted(const), bad

def scan_binaries(pairs):
    for label, path in pairs:
        if not os.path.exists(path):
            print(f"F,{label},missing,{path}")
            continue
        found, bad = scan_elf(path)
        const = [f for f in found if f[1] is not None]
        need = 0
        for _mnem, d, _addr in const:
            if d and d not in (0, 1) and not multiply_ok(d)[2]:
                need += 1
        print(f"F,{label},{os.path.getsize(path)},{len(found)},{len(const)},{need},{bad}")

SCAN_TOOL = "objdump"
SCAN_TOOL_VERSION = _tool_version(SCAN_TOOL)

def main(argv):
    tested, agree = control()
    print(f"C,{tested},{agree},{tested - agree}")
    if agree != tested:
        print("# control probe failed: the criterion disagrees with brute force", file=sys.stderr)
    probe = control_binary()
    if probe:
        total, const, values, bad = probe
        ok = total == 6 and const == 4 and values == [3, 7, 60, 1000] and bad == 0
        print(f"B,{total},{const},{' '.join(str(v) for v in values)},{bad},{'PASS' if ok else 'FAIL'}")
        if not ok:
            print(f"# control binary scan gave {total} sites, {const} constant, {values}, {bad} bad lines",
                  file=sys.stderr)
    pairs, images, it = [], [], iter(argv)
    for a in it:
        if a == "--binary":
            label, _, path = next(it).partition("=")
            pairs.append((label, path))
        else:
            images.append(a)
    if pairs:
        scan_binaries(pairs)
    if not images and pairs:
        return 0
    for name in (images or ["alpine_3.20"]):
        work = os.path.join(HERE, "work", name)
        if os.path.isdir("/rootfs") and not os.path.isdir(work):
            work, root = "/", "/rootfs"
        else:
            root = os.path.join(work, "root")
        meta = {}
        p = os.path.join(work, "meta.txt")
        if os.path.exists(p):
            for line in open(p, encoding="utf-8"):
                k, _, v = line.strip().partition(",")
                meta[k] = v
        files = elfs = sites = const_sites = 0
        divisors = collections.Counter()
        rows, skipped, elf_paths = [], [], []
        for base, _, names in os.walk(root):
            for n in sorted(names):
                p = os.path.join(base, n)
                if os.path.islink(p) or not os.path.isfile(p):
                    continue
                files += 1
                with open(p, "rb") as fh:
                    if fh.read(4) != b"\x7fELF":
                        continue
                elfs += 1
                elf_paths.append(p)
                found, bad = scan_elf(p)
                rel = os.path.relpath(p, root)
                if bad:
                    skipped.append((rel, len(found), bad))
                    continue
                sites += len(found)
                for mnem, d, _addr in found:
                    if d is None or d in (0, 1):
                        continue
                    const_sites += 1
                    divisors[d] += 1
                    m, s, fits = multiply_ok(d)
                    rows.append((rel, mnem, d, m.bit_length() if m else 33, s, fits))
        need = sum(1 for r in rows if not r[5])
        print(f"D,{name},tool,{SCAN_TOOL}")
        print(f"D,{name},tool_version,{SCAN_TOOL_VERSION}")
        print(f"D,{name},digest,{meta.get('digest','?')}")
        print(f"D,{name},image_id,{meta.get('image_id','?')}")
        print(f"D,{name},rootfs_sha256,{meta.get('rootfs_sha256','?')}")
        print(f"D,{name},files,{files},elfs,{elfs},division_sites,{sites},constant_divisor_sites,{const_sites}")
        print(f"D,{name},need_correction,{need},distinct_divisors,{len(divisors)}")
        print(f"D,{name},skipped_binaries,{len(skipped)},skipped_sites,{sum(s[1] for s in skipped)},skipped_bad_lines,{sum(s[2] for s in skipped)}")
        for rel, nsites, bad in skipped:
            print(f"S,{name},{rel},{nsites},{bad}")
        print(f"D,{name},top_divisors," + " ".join(f"{d}x{c}" for d, c in divisors.most_common(12)))
        with_comment = sum(1 for pth in elf_paths if producer(pth))
        print(f"E,{name},elfs,{len(elf_paths)},with_comment_section,{with_comment}")
        for r in sorted(rows, key=lambda x: (x[5], x[2])):
            print(f"R,{name},{r[0]},{r[1]},{r[2]},{r[3]},{r[4]},{int(r[5])}")
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
