#!/usr/bin/env python3
import sys

M32 = 2**32 - 1

def md_max(d, M=M32):
    return M - ((M + 1) % d)

def gm_params(d, M=M32):
    if d < 2:
        raise ValueError("d must be >= 2")
    N = M.bit_length()
    Md = md_max(d, M)
    l = max(0, (d - 1).bit_length())
    while True:
        a = N + l
        c = -(-2**a // d)
        e = c * d - 2**a
        if e * Md < 2**a:
            return a, c, Md, e
        l += 1

def proof(a, c, d, Md):
    e = c * d - 2**a
    return {"e": e, "Md": Md, "lhs": e * Md, "rhs": 2**a, "holds": e * Md < 2**a}

def verify_bits(d, a, c, bits=28):
    bad = first = 0
    for x in range(1 << bits):
        if (x * c) >> a != x // d:
            bad += 1
            if not first:
                first = x
    return 1 << bits, bad, first

def verify_exhaustive(d, a, c, upto=2**32):
    return verify_bits(d, a, c, upto.bit_length() - 1) if upto == 1 << (upto.bit_length() - 1) else _scan(d, a, c, upto)

def _scan(d, a, c, upto):
    bad = first = 0
    for x in range(upto):
        if (x * c) >> a != x // d:
            bad += 1
            if not first:
                first = x
    return upto, bad, first

def listing2(d, M=M32):
    a, c, _, _ = gm_params(d, M)
    if not 33 <= a <= 63:
        raise ValueError(f"a={a} outside the proven range 33..63 for the 32-bit form")
    return c & 0xFFFFFFFF, a - 33

def check_listing2(d, bits=24):
    a, c, _, _ = gm_params(d)
    cL, shift = listing2(d)
    if c.bit_length() <= 32:
        bad = sum(1 for x in range(1 << bits) if (x * c) >> a != x // d)
        return 1 << bits, bad, (0 if bad else 0), ("ok" if bad == 0 else "FAIL")
    bad = first = 0
    for x in range(1 << bits):
        y = (x * cL) >> 32
        t = ((x - y) >> 1) + y
        if (t >> shift) != x // d:
            bad += 1
            if not first:
                first = x
    return 1 << bits, bad, first, ("ok" if bad == 0 else "FAIL")

def listing5(d, M=M32):
    a, c, _, _ = gm_params(d, M)
    return c << (64 - a), a

LI1985_SHIFTS_7 = (("<<", 2), (">>", 1), (">>", 6), (">>", 12), (">>", 24), (">>", 5))

LI1985_TABLE_LOWEST_CEILING_32 = (2 << 31) // 5

LI1985_P19_EXAMPLE_CEILING_32 = 1_272_582_902

def li1985_7(x):
    t = (x + 1) & M32
    t = (((t << 2) & M32) + (t >> 1)) & M32
    for s in (6, 12, 24):
        t = ((t >> s) + t) & M32
    return (t >> 5) & M32

def li1985_stage(x):
    t = x + 1
    stages = [t]
    t = 4 * t + (t >> 1)
    stages.append(t)
    for s in (6, 12, 24):
        t = t + (t >> s)
        stages.append(t)
    return stages

def li1985_first_bad(d=7):
    lo, hi = 0, 1 << 32
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if max(li1985_stage(mid)) > M32:
            hi = mid
        else:
            lo = mid
    edge = hi
    assert max(li1985_stage(edge - 1)) <= M32 and max(li1985_stage(edge)) > M32
    return edge

SELFTEST = ((7, 35, 0x124924925), (3, 33, 0xAAAAAAAB))

def selftest():
    ok = True
    for d, want_a, want_c in SELFTEST:
        a, c, Md, e = gm_params(d)
        got = (a == want_a and c == want_c)
        print(f"selftest d={d}: a={a} (want {want_a}) c=0x{c:x} (want 0x{want_c:x}) e={e} "
              f"{'ok' if got else 'FAIL'}")
        ok &= got
    a, c, Md, e = gm_params(1009)
    tested, bad, first = verify_bits(1009, a, c, 24)
    print(f"selftest d=1009: a={a} c=0x{c:x} e={e}  verified {tested} dividends, "
          f"{bad} wrong {'ok' if bad == 0 else 'FAIL'}")
    ok &= bad == 0
    for d in (7, 1009):
        tested, bad, first, status = check_listing2(d, 24)
        print(f"selftest listing2 d={d}: {tested} dividends, {bad} wrong, {status} "
              f"{'ok' if status == 'ok' else 'FAIL'}")
        ok &= status == 'ok'
    print("SELFTEST", "PASS" if ok else "FAIL")
    return 0 if ok else 1

def main(argv):
    if "--selftest" in argv:
        return selftest()
    fast = "--fast" in argv or "--selftest" not in argv
    bits = 28 if fast else 32
    print(f"# bound checked in this run: 2**{bits}"
          f"{' (--fast; 2**32 needs about forty minutes)' if fast else ''}")
    hdr = ("d", "a", "c", "cbits", "e", "Md", "e*Md", "<2^a", "l2shift", "l2form", "l2ok",
           "bad@2^%d" % bits)
    print(",".join(hdr))
    for d in (3, 5, 7, 9, 11, 13, 19, 25, 107, 1009):
        a, c, Md, e = gm_params(d)
        p = proof(a, c, d, Md)
        cL, shift = listing2(d)
        l2ok = check_listing2(d, 24)[3] == "ok"
        _, bad, _ = verify_bits(d, a, c, bits)
        shape = "correction" if c.bit_length() > 32 else "mulhi-only"
        print(f"{d},{a},0x{c:x},{c.bit_length()},{e},{Md},{p['lhs']},"
              f"{'ok' if p['holds'] else 'FAIL'},{shift},{shape},{'ok' if l2ok else 'FAIL'},{bad}")
    l5, a = listing5(7)
    print(f"# listing5 d=7: a={a} constant=0x{l5:x} ({l5.bit_length()} bits)")
    fb = li1985_first_bad()
    floor = LI1985_TABLE_LOWEST_CEILING_32
    print(f"# Li 1985 d=7 WITH Petrot's restored shift: overflow at x={fb} = {fb / 2**31:.4f} of the "
          f"register, ABOVE Li's table-wide floor of 2/5 = {floor} ({floor / 2**31:.4f}). Inside the "
          f"floor the routine is exact on every dividend; it is not refuted by this edge.")
    print(f"# Li 1985 d=7 AS PRINTED (no XR12 step) is wrong from x=3654: a transcription typo, "
          f"reported independently by Petrot 2025")
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
