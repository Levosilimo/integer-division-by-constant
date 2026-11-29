#!/usr/bin/env python3
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import gm

M = 2**16 - 1

def brute_best_pair(d, M):
    N = M.bit_length()
    a = N
    while True:
        c = -(-2**a // d)
        if all((x * c) >> a == x // d for x in range(M + 1)):
            return a, c
        a += 1
        if a > N + 40:
            return None, None

def check(d):
    a_t, c_t, Md_t, e_t = gm.gm_params(d, M)
    a_b, c_b = brute_best_pair(d, M)
    if a_b is None:
        return False, f"d={d}: no working pair found by brute force"
    works = all((x * c_t) >> a_t == x // d for x in range(M + 1))
    holds = e_t * Md_t < 2**a_t
    ok = works and holds
    if a_t > a_b:
        print(f"      note: GM's rule costs {a_t - a_b} extra bit(s) of shift at d={d} "
              f"(theorem a={a_t}, smallest working a={a_b}) - sufficient, not tight")
    detail = (f"d={d:5d} theorem a={a_t:2d} c=0x{c_t:x} (e={e_t}, Md={Md_t}) "
              f"brute a={a_b:2d} c=0x{c_b:x}  works={works} bound={holds} "
              f"works and bound hold")
    return ok, detail

def main():
    divisors = [3, 5, 7, 9, 11, 13, 19, 25, 107, 1009, 4093, 65521]
    bad = 0
    for d in divisors:
        if d > M:
            continue
        ok, detail = check(d)
        print(("PASS  " if ok else "FAIL  ") + detail)
        bad += 0 if ok else 1
    a, c, _, _ = gm.gm_params(3, M)
    wrong_shift_works = all((x * c) >> (a + 1) == x // 3 for x in range(M + 1))
    print(f"{'PASS' if not wrong_shift_works else 'FAIL'}  pairing d=3 c=0x{c:x} against shift "
          f"a={a+1} divides correctly everywhere: {wrong_shift_works} (must be False - a constant "
          f"with the wrong shift is the defect this file exists to catch)")
    bad += 0 if not wrong_shift_works else 1
    bad += check_li()
    print(f"\n{len(divisors) + 3} checks, {bad} failed")
    return 0 if bad == 0 else 1

LI_SWEEP = os.path.join(os.path.dirname(os.path.abspath(__file__)), "li_sweep.c")

PRESHRUNK_SWEEP = os.path.join(os.path.dirname(os.path.abspath(__file__)), "preshrunk_sweep.c")

def preshrunk_sweep():
    import gen_params
    lines = []
    for d in gen_params.DIVISORS:
        k, ml, sh = gen_params.preshrunk(d)
        if k:
            lines.append(f"{d},{k},{ml},{sh}")
    if not lines:
        return []
    exe = os.path.join(tempfile.mkdtemp(prefix="preshrunk."), "preshrunk_sweep")
    subprocess.run(["cc", "-O2", "-std=gnu11", PRESHRUNK_SWEEP, "-o", exe], check=True)
    out = subprocess.run([exe], input="\n".join(lines) + "\n", capture_output=True,
                         text=True).stdout
    rows = []
    for line in out.splitlines():
        f = line.split(",")
        if len(f) < 8 or f[0] != "preshrunk":
            continue
        rows.append({"d": int(f[1]), "k": int(f[2]), "ml": int(f[3]), "sh": int(f[4]),
                     "wrong": int(f[5]), "checked": int(f[6])})
    return rows

def li_sweep():
    exe = os.path.join(tempfile.mkdtemp(prefix="li_sweep."), "li_sweep")
    subprocess.run(["cc", "-O2", "-std=gnu11", LI_SWEEP, "-o", exe], check=True)
    out = subprocess.run([exe], capture_output=True, text=True, check=True).stdout
    rows, summary = {}, {}
    for line in out.splitlines():
        f = line.split(",")
        if len(f) < 4 or f[0] != "sweep":
            continue
        if f[1] == "row":
            name = f[2]
            summary[name] = {"documented_floor": int(f[4]),
                             "exact_inside_floor": f[6]}
            continue
        name, kind = f[1], f[2]
        row = rows.setdefault(name, {})
        if kind == "wrong_first":
            row["wrong_first"] = int(f[3])
            row["wrong_count"] = int(f[5])
            row["checked"] = int(f[7])
        elif kind == "overflow_first":
            row["overflow_first"] = None if f[3] == "none" else int(f[3])
    return rows, summary

def check_li():
    failed = 0
    try:
        rows, summary = li_sweep()
    except Exception as exc:                                  # noqa: BLE001 - reported, not raised
        print(f"FAIL  Li 1985 d=7: the exhaustive sweep did not run: {exc}")
        return 1

    printed = rows.get("as_printed", {})
    corrected = rows.get("corrected", {})
    floor = gm.LI1985_TABLE_LOWEST_CEILING_32

    a_ok = (int(printed.get("wrong_first", -1)) == 3654
            and int(printed.get("wrong_count", 0)) > 4_000_000_000
            and summary.get("as_printed", {}).get("exact_inside_floor") == "no")
    print(f"{'PASS' if a_ok else 'FAIL'}  Li 1985 d=7 as printed (no XR12 step): wrong from "
          f"x={printed.get('wrong_first')}, {printed.get('wrong_count')} of "
          f"{printed.get('checked')} dividends wrong -> a transcription typo, not a range limit")
    failed += 0 if a_ok else 1

    c_ok = (int(corrected.get("wrong_first", -1)) > floor
            and summary.get("corrected", {}).get("exact_inside_floor") == "yes"
            and int(corrected.get("overflow_first", -1)) == int(corrected.get("wrong_first", -2)))
    print(f"{'PASS' if c_ok else 'FAIL'}  Li 1985 d=7 with the step restored: exact on every "
          f"dividend up to Li's table-wide floor {floor} (2/5 of 2**31), overflow at "
          f"x={corrected.get('wrong_first')} = 7/16 of the register, above that floor - the paper "
          f"documents the ceiling, so this edge is not a refutation")
    failed += 0 if c_ok else 1

    e_ok = (gm.LI1985_TABLE_LOWEST_CEILING_32 == (2 << 31) // 5
            and gm.LI1985_P19_EXAMPLE_CEILING_32 == 1_272_582_902
            and gm.LI1985_TABLE_LOWEST_CEILING_32 < gm.LI1985_P19_EXAMPLE_CEILING_32)
    print(f"{'PASS' if e_ok else 'FAIL'}  Li 1985 states two ceilings for two different things: "
          f"2/5 of the register table-wide = {gm.LI1985_TABLE_LOWEST_CEILING_32}, against "
          f"{gm.LI1985_P19_EXAMPLE_CEILING_32} for the p=19 worked example alone")
    failed += 0 if e_ok else 1

    try:
        rows = preshrunk_sweep()
    except Exception as exc:                                  # noqa: BLE001 - reported, not raised
        print(f"FAIL  pre-shifted form: the exhaustive sweep did not run: {exc}")
        return failed + 1
    for r in rows:
        ok = r["wrong"] == 0 and r["checked"] == 4_294_967_296
        print(f"{'PASS' if ok else 'FAIL'}  pre-shifted form d={r['d']} "
              f"(x>>{r['k']})*0x{r['ml']:x}>>{r['sh']}: "
              f"{r['wrong']} wrong of {r['checked']} dividends")
        failed += 0 if ok else 1
    return failed

if __name__ == "__main__":
    sys.exit(main())
