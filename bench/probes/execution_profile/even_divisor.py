#!/usr/bin/env python3
import collections
import glob
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CORPUS = os.path.join(HERE, "..", "corpus_sites")
sys.path.insert(0, CORPUS)
import scan  # noqa: E402  (corpus_sites owns the site definition; duplicating it here would let the two drift)

W = 32

def magics_is_add(D):
    assert D > 2 and (D & (D - 1)) != 0, "0, 1, 2 and powers of two are decided before this"
    AllOnes = (1 << W) - 1
    SignedMin = 1 << (W - 1)
    SignedMax = SignedMin - 1
    NC = AllOnes - ((AllOnes + 1 - D) % D)
    assert NC % D == D - 1
    P = W - 1
    Q1, R1 = SignedMin // NC, SignedMin % NC
    Q2, R2 = SignedMax // D, SignedMax % D
    is_add = False
    while True:
        P += 1
        if R1 >= NC - R1:
            Q1 = (Q1 << 1) + 1
            R1 = (R1 << 1) - NC
        else:
            Q1 <<= 1
            R1 <<= 1
        if R2 + 1 >= D - R2:
            if Q2 >= SignedMax:
                is_add = True
            Q2 = (Q2 << 1) + 1
            R2 = (R2 << 1) + 1 - D
        else:
            if Q2 >= SignedMin:
                is_add = True
            Q2 <<= 1
            R2 = (R2 << 1) + 1
        Delta = D - 1 - R2
        if not (P < W * 2 and (Q1 < Delta or (Q1 == Delta and R1 == 0))):
            return is_add

def is_signed(mnem):
    return mnem.startswith("idiv") or mnem.startswith("sdiv")

def width_of(mnem):
    m = re.search(r"(32|64)$", mnem)
    if m:
        return int(m.group(1))
    if mnem.endswith("w"):
        return 32
    if mnem.endswith("x"):
        return 64
    return 0

def classify(divisor, bits, signed=False):
    if divisor is None or divisor in (0, 1):
        return None
    even = (divisor % 2 == 0)
    if bits == 64:
        return "wide64", even
    if bits != 32:
        return "signed32" if signed else "classic", even
    if signed:
        return "signed32", even
    if divisor & (divisor - 1) == 0:
        return "pow2", even
    if magics_is_add(divisor):
        return ("even_is_add" if even else "is_add"), even
    return "classic", even

LLC = os.environ.get("LLC", os.path.expanduser("~/code/compiler-models/build-llvm/bin/llc"))
CONTROL_DIVISORS = (list(range(3, 401)) + [641, 1000, 1024, 1440, 2020, 3392, 3600, 4096, 4712, 4830, 6896,
                                          10000, 16384, 16960, 20863, 20864, 51712, 65536, 86400, 100000,
                                          1000000, 1000000000, 2000000000, 4294967295])

def control(divisors=CONTROL_DIVISORS):
    if not (os.path.isfile(LLC) and os.access(LLC, os.X_OK)):
        return None, f"no llc at {LLC}; set LLC= to the pinned build"
    ds = sorted(set(divisors))
    ll = "\n".join(f"define i32 @f_{d}(i32 %x) {{\n  %r = udiv i32 %x, {d}\n  ret i32 %r\n}}" for d in ds)
    asm = subprocess.run([LLC, "-mtriple=aarch64-linux-gnu", "-mcpu=cortex-a72", "-O2", "-", "-o", "-"],
                         input=ll, capture_output=True, text=True)
    if asm.returncode != 0:
        return None, f"llc failed: {asm.stderr.strip()[:200]}"
    got, cur = {}, None
    for line in asm.stdout.splitlines():
        m = re.match(r"^f_(\d+):", line)
        if m:
            cur = int(m.group(1))
            got[cur] = set()
            continue
        if cur is None:
            continue
        for k in ("umulh", "umull", "lsr"):
            if re.search(r"\b" + k + r"\b", line):
                got[cur].add(k)
    bad, tested = [], 0
    for d in ds:
        if d & (d - 1) == 0:
            continue
        tested += 1
        emitted_widen = "umulh" in got[d]
        if emitted_widen != magics_is_add(d):
            bad.append(f"{d}:llc={'umulh' if emitted_widen else 'no-umulh'},port={magics_is_add(d)}")
    detail = ";" .join(bad[:6])
    return (tested, len(bad)), detail

def rows_from_corpus(paths):
    out = []
    for path in paths:
        for line in open(path, errors="ignore"):
            if not line.startswith("R,"):
                continue
            f = line.rstrip("\n").split(",")
            if len(f) < 5:
                continue
            mnem, d = f[3], int(f[4])
            c = classify(d, width_of(mnem), is_signed(mnem))
            if c:
                out.append((f"{f[1]}:{f[2]}", mnem, d, c, 1))
    return out

def _sha(path, cache={}):
    if path not in cache:
        import hashlib
        h = hashlib.sha256()
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
        cache[path] = h.hexdigest()
    return cache[path]

def rows_from_profile(outdir):
    passport = {}
    for line in open(os.path.join(outdir, "passport.txt"), errors="ignore"):
        k, _, v = line.rstrip("\n").partition(",")
        passport[k] = v
    binary, sha = passport.get("binary", "?"), passport.get("binary_sha256", "")
    cand = [p for p in glob.glob(os.path.join(CORPUS, "inputs", "*", "out", "**", "busybox-*"), recursive=True)
            if os.path.isfile(p)]
    match = [p for p in cand if _sha(p) == sha]
    if not match:
        return None, binary, sha
    sites, _bad = scan.scan_elf(match[0])
    by_addr = {addr: (mnem, d) for mnem, d, addr in sites}
    out = []
    for line in open(os.path.join(outdir, "site-rows.csv"), errors="ignore"):
        f = line.rstrip("\n").split(",")
        if f[0] != "R":
            continue
        addr, n = int(f[2], 16), int(f[5])
        mnem, d = by_addr.get(addr, (f[3], None))
        out.append((addr, mnem, d, classify(d, width_of(mnem), is_signed(mnem)), n))
    return out, binary, sha

KEYS = ("of_sites", "even", "pow2", "wide64", "signed32", "in_scope", "is_add", "even_is_add", "even_not_add")

def summarise_sites(label, rows):
    c = collections.Counter()
    for _lbl, _mnem, _d, cl, _n in rows:
        if not cl:
            continue
        cls, even = cl
        c["of_sites"] += 1
        c["even"] += even
        c[cls] += 1
        if cls in ("pow2", "classic", "is_add", "even_is_add"):
            c["in_scope"] += 1
        if even and cls in ("pow2", "classic"):
            c["even_not_add"] += 1
    return f"E,{label}," + ",".join(f"{k},{c[k]}" for k in KEYS)

def summarise_exec(label, rows):
    total = sum(n for _a, _m, _d, cls, n in rows if cls)
    if not total:
        return f"S,{label},constant_executions,0"
    c = collections.Counter()
    for _a, _m, _d, cls, n in rows:
        if not cls:
            continue
        c["of_sites"] += 1
        c["even"] += n * cls[1]
        c[cls[0]] += n
        if cls[1] and cls[0] in ("pow2", "classic"):
            c["even_not_add"] += n
    pct = lambda k: f"{100.0 * c[k] / total:.1f}"  # noqa: E731
    c["in_scope"] = c["pow2"] + c["classic"] + c["is_add"] + c["even_is_add"]
    return (f"S,{label},constant_executions,{total},even,{pct('even')},pow2,{pct('pow2')},"
            f"wide64,{pct('wide64')},is_add,{pct('is_add')},even_is_add,{pct('even_is_add')},"
            f"even_not_add,{pct('even_not_add')},distinct_constant_sites,{c['of_sites']}")

def main(argv):
    res, detail = control()
    if res is None:
        print(f"C,not-run,{detail}")
        print("# the class was not verified against llc; the shares below are unverified", file=sys.stderr)
        failed = True
    else:
        tested, bad = res
        print(f"C,{tested},{bad},{'PASS' if bad == 0 else 'FAIL'}")
        if detail:
            print(f"# {detail}", file=sys.stderr)
        failed = bad != 0
    sites, profiles = [], []
    it = iter(argv)
    for a in it:
        if a == "--sites":
            sites.append(next(it))
        elif a == "--profile":
            profiles.append(next(it))
    if sites:
        print(summarise_sites("corpus", rows_from_corpus(sites)))
    for d in profiles:
        rows, binary, sha = rows_from_profile(d)
        if rows is None:
            print(f"F,{d},binary_not_in_corpus,{binary},{sha}")
            continue
        label = f"{os.path.basename(os.path.normpath(d))}:{binary}"
        print(summarise_sites(label, rows))
        print(summarise_exec(label, rows))
    return 3 if failed else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
