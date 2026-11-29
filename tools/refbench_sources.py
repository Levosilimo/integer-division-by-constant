#!/usr/bin/env python3
import glob
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from tolerances import STABLE_SPREAD, within_control, tolerance as band  # noqa: E402
ROOT = os.path.dirname(HERE)
RUN = os.path.join(ROOT, "bench", "captures")

DESIGN = {"User-PC": "Zen 3", "cnw": "Zen 3", "mint": "Kaby Lake", "lovdory-X580VD": "Kaby Lake",
          "411": "Tiger Lake", "thinkpad": "Zen+", "brinie": "Ivy Bridge", "cmw-serv": "Haswell",
          "pi": "Cortex-A72", "vitya": "Kaby Lake"}

MODEL = [
    ("xenon", "Xenon"),
    ("esp32-c3", "ESP32-C3"),
    ("esp32c3", "ESP32-C3"),
    ("esp32-s3", "ESP32-S3"),
    ("esp32s3", "ESP32-S3"),
    ("ryzen 5 5600", "Zen 3 (5600)"),
    ("ryzen 5 5500u", "Zen 2 (5500U)"),
    ("ryzen 9 5900x", "Zen 3"),
    ("i7-3612qm", "Ivy Bridge"),
    ("i5-4570", "Haswell"),
    ("i7-1165g7", "Tiger Lake"),
    ("i7-14700hx", "Raptor Lake"),
    ("i5-10300h", "Comet Lake"),
    ("i7-7700hq", "Kaby Lake"),
    ("i7-9700f", "Coffee Lake Refresh"),
    ("ryzen 5 3500", "Zen+"),
    ("cortex-a72", "Cortex-A72"),
    ("raspberry pi 400", "Cortex-A72"),
    ("raspberry pi 4", "Cortex-A72"),
]

_already_warned = set()

def design_of(host, brand=""):
    low = (brand or "").lower()
    for needle, design in MODEL:
        if needle in low:
            return design
    name = (host or "").lower().replace("xenon_nv", "xenon")
    for needle, design in MODEL:
        if name.startswith(needle) or needle in name:
            return design
    if host in DESIGN:
        return DESIGN[host]
    if host not in _already_warned:
        _already_warned.add(host)
        print(f"refbench_sources: no design for host {host!r} brand {brand!r}; "
              f"printing it as itself - add a MODEL row if it should own a design", file=sys.stderr)
    return host

def all_captures(design):
    out = []
    found = []
    for path in glob.glob(os.path.join(RUN, "*_refbench.csv")):
        name = os.path.basename(path)
        rows, header = load(path)
        if design_of(name.split("_")[0], header.get("cpu_brand", "")) == design:
            found.append((name, rows, header))
    out = sorted(found, key=lambda item: (_stamp(item[0]), _verified(item[2])), reverse=True)
    core = None
    for _name, _rows, header in out:
        core = header.get("core_sha256")
        if core:
            break
    if core:
        out = [item for item in out if item[2].get("core_sha256") == core]
    return out[:REPEATS]

REPEATS = 3

def control_of(rows):
    values = []
    for row in rows:
        if row[0] == "two_outputs" and len(row) >= 6 and row[2] == "add":
            try:
                values.append(float(row[4]))
            except ValueError:
                pass
        elif row[0] == "two_outputs" and len(row) >= 6:
            try:
                values.append(float(row[5]))
            except ValueError:
                for field in row[5:]:
                    if field.startswith("control="):
                        try:
                            values.append(float(field.split("=", 1)[1]))
                        except ValueError:
                            pass
        elif row[0] == "divisor_quotient_grid" and len(row) >= 9:
            for field in row[8:]:
                if field.startswith("control="):
                    try:
                        values.append(float(field.split("=", 1)[1]))
                    except ValueError:
                        pass
    return max(values) if values else None

def control_is_one(design):
    return design != "Xenon"

def usable_captures(design):
    caps = all_captures(design)
    def quiet_at_start(header):
        raw = str(header.get("load_at_start", "")).strip()
        if not raw:
            return True
        try:
            one = float(raw.split()[0])
        except (IndexError, ValueError):
            return True
        cpus = 0
        for field in str(header.get("machine_prep", "")).split(","):
            if field.startswith("cpus:"):
                cpus = int(field.split(":", 1)[1] or 0)
        return one <= max(1.0, 0.5 * (cpus or os.cpu_count() or 1))

    caps = [c for c in caps if quiet_at_start(c[2])]
    caps = [c for c in caps if not str(c[2].get("machine_prep", "")).startswith("not-prepared")]
    if not caps:
        return all_captures(design)
    controls = [(name, control_of(rows)) for name, rows, _h in caps]
    known = [c for _n, c in controls if c is not None]
    if len(known) < 2:
        return caps
    known.sort()
    median = known[len(known) // 2] if len(known) % 2 else (known[len(known) // 2 - 1] + known[len(known) // 2]) / 2.0
    tolerance = band(median)
    keep = []
    for name, control in controls:
        if control is None or abs(control - median) <= tolerance:
            keep.append(next(c for c in caps if c[0] == name))
    return keep

def rejected_captures(design):
    caps = all_captures(design)
    controls = [c for _n, c in ((n, control_of(r)) for n, r, _h in caps) if c is not None]
    if len(controls) < 2:
        return []
    controls.sort()
    median = controls[len(controls) // 2] if len(controls) % 2 else (controls[len(controls) // 2 - 1] + controls[len(controls) // 2]) / 2.0
    tolerance = band(median)
    out = []
    for name, rows, _h in caps:
        control = control_of(rows)
        if control is not None and abs(control - median) > tolerance:
            out.append((name, abs(control - median)))
    return out

def control_ok(rows, design=None):
    control = control_of(rows)
    if control is None:
        return True
    if design is None:
        return within_control(control, "")
    caps = all_captures(design)
    controls = sorted(c for _n, c in ((n, control_of(r)) for n, r, _h in caps) if c is not None)
    if len(controls) < 2:
        return within_control(control, design)
    median = controls[len(controls) // 2] if len(controls) % 2 else (controls[len(controls) // 2 - 1] + controls[len(controls) // 2]) / 2.0
    return within_control(control, design) and abs(control - median) <= band(median)

def stable_values(design, extract):
    per_key = {}
    for _name, rows, _header in usable_captures(design):
        for key, value in extract(rows).items():
            if value is None:
                continue
            per_key.setdefault(key, []).append(value)
    def stat(values):
        values = sorted(v for v in values if v is not None)
        if not values:
            return None, None, 0
        n = len(values)
        median = values[n // 2] if n % 2 else (values[n // 2 - 1] + values[n // 2]) / 2.0
        return median, values[-1] - values[0], n

    out = {}
    for key, values in per_key.items():
        if isinstance(values[0], tuple):
            components = list(zip(*values))
            parts = tuple(stat(list(c)) for c in components)
            if any(p[0] is None for p in parts):
                continue
            out[key] = parts
        else:
            median, spread, n = stat(values)
            if median is None:
                continue
            out[key] = (median, spread, n)
    return out

def _stamp(name):
    if "T" in name and name.endswith("_refbench.csv") and "Z" in name:
        i, j = name.index("T"), name.index("Z")
        return name[max(0, i - 8):j + 1]
    return ""

def _verified(header):
    return not any("skipped by --no-verify" in key for key in header)

def captures():
    best = {}
    order = {}
    for path in glob.glob(os.path.join(RUN, "*_refbench.csv")):
        name = os.path.basename(path)
        rows, header = load(path)
        design = design_of(name.split("_")[0], header.get("cpu_brand", ""))
        key = (_stamp(name), _verified(header))
        if design not in best or key > order[design]:
            best[design] = (name, rows, header)
            order[design] = key
    return best

def rows_of(entry, block, minimum=4):
    if not entry:
        return []
    out = []
    for row in entry[1]:
        if not row or row[0] != block or len(row) < minimum:
            continue
        out.append(row)
    return out

def block_rows(design, block, minimum=4):
    return rows_of(captures().get(design), block, minimum)

def load(path):
    rows, header = [], {}
    with open(path, encoding="utf-8", errors="ignore") as handle:
        for line in handle:
            line = line.rstrip("\r\n")
            if line.startswith("#"):
                key, _, value = line[1:].partition("=")
                header[key.strip()] = value.strip()
                continue
            fields = line.split(",")
            if len(fields) >= 4 and fields[0]:
                rows.append(fields)
    return rows, header

def legacy_outputs_labelled(design, form="d32"):
    cap = captures().get(design)
    if not cap:
        return None
    got = {}
    for row in cap[1]:
        if row[0] != "two_outputs" or len(row) < 5 or row[1] != form:
            continue
        try:
            got[(row[2], row[3])] = float(row[4])
        except ValueError:
            continue
    q = got.get(("quotient", "large"))
    r = got.get(("remainder", "large"))
    out = {
        "quotient, large": q,
        "quotient, small": got.get(("quotient", "small")),
        "remainder, large": r,
        "remainder, small": got.get(("remainder", "small")),
        "gap, large": None if (q is None or r is None) else r - q,
        "gap, small": None,
    }
    qs, rs = out["quotient, small"], out["remainder, small"]
    if qs is not None and rs is not None:
        out["gap, small"] = rs - qs
    if q is not None and qs is not None:
        out["early exit"] = out["quotient, small"] - q if False else q - qs
    return out

def _j_rows(rows):
    got = {}
    for raw in rows:
        if raw[0] != "in_flight" or len(raw) < 5:
            continue
        try:
            n, div, add = int(raw[1]), float(raw[3]), float(raw[4])
        except ValueError:
            continue
        got[(n, 0)] = div
        got[(n, 1)] = add
    return got

def outputs_median(design, form="d32"):
    chain = {"quotient": "q", "remainder": "r", "quotient-control": "m", "add": "add"}

    def extract(rows):
        got = {}
        for raw in rows:
            if raw[0] != "two_outputs" or len(raw) < 5 or raw[1] != form:
                continue
            label = chain.get(raw[2])
            if label is None:
                continue
            try:
                got[(label, raw[3])] = float(raw[4])
            except ValueError:
                continue
        return got

    return stable_values(design, extract)

def outputs(design, form="d32"):
    out = {}
    for key, (median, spread, n) in outputs_median(design, form).items():
        out[key] = {"value": median, "spread": spread, "n": n, "unstable": spread > STABLE_SPREAD}
    return out or None

def inflight(design):
    cap = captures().get(design)
    if not cap:
        return None
    med = stable_values(design, lambda rows: {
        key: value for key, value in _j_rows(rows).items()})
    if med:
        div = {n: med[(n, 0)][0] for (n, idx) in med if idx == 0}
        add = {n: med[(n, 1)][0] for (n, idx) in med if idx == 1}
        if div:
            plateau = min(v for n, v in div.items() if n > 1) if len(div) > 1 else None
            return {"div": div, "add": add, "plateau": plateau,
                    "ratio": None if not plateau else div[min(div)] / plateau}
    div, add = {}, {}
    for row in cap[1]:
        if row[0] != "in_flight" or len(row) < 5:
            continue
        try:
            n = int(row[1])
            value = float(row[3])
            control = float(row[4])
        except ValueError:
            continue
        div[n] = value
        add[n] = control
    if 1 not in div:
        return None
    plateau = min(v for n, v in div.items() if n > 1) if len(div) > 1 else None
    return {"div": div, "add": add, "plateau": plateau,
            "ratio": None if not plateau else div[1] / plateau}

def shape(design):
    cap = captures().get(design)
    if not cap:
        return None
    def extract(rows):
        out, ladder = {}, {}
        for row in rows:
            if len(row) < 4:
                continue
            try:
                if row[0] == "chain_shape":
                    out[row[1]] = float(row[3])
                elif row[0] == "chain_shape_trace":
                    ladder.setdefault(row[1], {})[int(row[2])] = float(row[3])
            except ValueError:
                continue
        if out:
            for name, ladder_cells in ladder.items():
                for k, v in ladder_cells.items():
                    out[f"{name}@{k}"] = v
        return out
    med = stable_values(design, extract)
    if med:
        got = {}
        per_k = {}
        for key, (median, spread, _n) in med.items():
            if "@" in key:
                name, k = key.split("@")
                per_k.setdefault(name, {})[int(k)] = median
            else:
                got[key] = median
        if "add" in got:
            got["calibration"] = got["add"]
        if per_k:
            got["per_k"] = per_k
        return got or None
    got, per_k = {}, {}
    for row in cap[1]:
        if len(row) < 4:
            continue
        try:
            if row[0] == "chain_shape":
                got[row[1]] = float(row[3])
            elif row[0] == "chain_shape_trace":
                per_k.setdefault(row[1], {})[int(row[2])] = float(row[3])
        except ValueError:
            continue
    if "add" in got:
        got["calibration"] = got["add"]
    if per_k:
        got["per_k"] = per_k
    return got or None

def busy(design):
    cap = captures().get(design)
    if not cap:
        return None
    got = {}
    for row in cap[1]:
        if row[0] != "divider_busy" or len(row) < 3 or row[2] in ("", "0.0000"):
            continue
        try:
            got[row[1]] = float(row[2])
        except ValueError:
            continue
    return got or None

def covered(designs):
    have = captures()
    return ([d for d in designs if d in have], [d for d in designs if d not in have])

def source_line(designs):
    have, missing = covered(designs)
    caps = captures()
    if have and not missing:
        return ("Every row is the reference benchmark's own capture — "
                + ", ".join(f"{d} (`{caps[d][0]}`)" for d in have)
                + " — read by `scripts/refbench_sources.py`.")
    if have:
        return ("Rows on " + ", ".join(have) + " are the reference benchmark's captures; "
                "rows on " + ", ".join(missing) + " come from the experiment named in the record, because the "
                "reference has not run there.")
    return ("No row of this table is the reference benchmark's: it has not run on "
            + ", ".join(missing) + ".")

if __name__ == "__main__":
    for design, (name, rows, header) in sorted(captures().items()):
        print(f"{design:12s} {name}")
        for block, cells in (("two_outputs", outputs(design)), ("in_flight", inflight(design)),
                             ("chain_shape", shape(design)), ("divider_busy", busy(design))):
            print(f"    {block}: " + ("absent" if not cells else
                                      ", ".join(f"{k}={v:.2f}" if isinstance(v, float) else f"{k}={v}"
                                                for k, v in cells.items())))
