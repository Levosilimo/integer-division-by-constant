#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

CONTROL = {
    "Zen 3": 1.00,
    "Zen 3 (5600)": 1.00,
    "Zen 2 (5500U)": 1.00,
    "Zen+": 1.00,
    "Tiger Lake": 1.00,
    "Raptor Lake": 1.00,
    "Comet Lake": 1.00,
    "Kaby Lake": 1.00,
    "Coffee Lake Refresh": 1.00,
    "Ivy Bridge": 1.00,
    "Haswell": 1.00,
    "Cortex-A72": 1.00,
    "Xenon": 1.00,
    "ESP32-C3": 3.01,
    "ESP32-S3": 4.02,
}

LOUDNESS = {
    "ESP32-C3": 0.06,
    "ESP32-S3": 0.08,
}
LOUDNESS_UNKNOWN = 0.02

STABLE_SPREAD = 0.02

RELATIVE = 0.02

BRAND_ROWS = (
    ("esp32-c3", "ESP32-C3"),
    ("esp32c3", "ESP32-C3"),
    ("esp32-s3", "ESP32-S3"),
    ("esp32s3", "ESP32-S3"),
    ("cortex-a72", "Cortex-A72"),
    ("xenon", "Xenon"),
    ("ryzen 9 5900x", "Zen 3"),
    ("ryzen 5 5600", "Zen 3 (5600)"),
    ("ryzen 5 5500u", "Zen 2 (5500U)"),
    ("i7-1165g7", "Tiger Lake"),
    ("i7-14700hx", "Raptor Lake"),
    ("i5-10300h", "Comet Lake"),
    ("i7-7700hq", "Kaby Lake"),
    ("i7-9700f", "Coffee Lake Refresh"),
    ("i7-3612qm", "Ivy Bridge"),
    ("i5-4570", "Haswell"),
)

def design_for_text(text):
    low = (text or "").lower()
    for needle, design in BRAND_ROWS:
        if needle in low:
            return design
    if text in CONTROL:
        return text
    return None

def control(design=None):
    return CONTROL.get(design) if design else None

def loudness(design=None):
    return LOUDNESS.get(design, LOUDNESS_UNKNOWN)

def control_band(text):
    design = design_for_text(text)
    return control(design), loudness(design)

def within_control(value, text):
    expected, band = control_band(text)
    if expected is None:
        return True
    return abs(value - expected) <= band

def tolerance(median):
    return max(STABLE_SPREAD, RELATIVE * abs(median))

def main():
    if "--loudness" in sys.argv:
        at = sys.argv.index("--loudness")
        given = sys.argv[at + 1] if len(sys.argv) > at + 1 and not sys.argv[at + 1].startswith("-") else ""
        print(f"{loudness(design_for_text(given)):g}")
        return 0
    if "--control" in sys.argv:
        at = sys.argv.index("--control")
        given = sys.argv[at + 1] if len(sys.argv) > at + 1 and not sys.argv[at + 1].startswith("-") else ""
        expected = control(design_for_text(given))
        print("none" if expected is None else f"{expected:g}")
        return 0
    if "--check" in sys.argv:
        at = sys.argv.index("--check")
        given = sys.argv[at + 1] if len(sys.argv) > at + 1 else ""
        parts = given.split(":")
        value = float(parts[0])
        text = parts[1] if len(parts) > 1 else ""
        return 0 if within_control(value, text) else 1
    if "--table" in sys.argv:
        import refbench_sources as ref
        print(f"{'design':22s} {'expect':>7s} {'band':>5s}  {'captures read':>16s}")
        for design in sorted(CONTROL):
            values = []
            try:
                for _n, rows, _h in ref.usable_captures(design):
                    got = ref.control_of(rows)
                    if got is not None:
                        values.append(got)
            except Exception:
                pass
            seen = f"{min(values):.4f}..{max(values):.4f}" if values else "-"
            mark = "" if not values or all(within_control(v, design) for v in values) else "  OUT OF BAND"
            print(f"{design:22s} {CONTROL[design]:7.2f} {loudness(design):5.2f}  {seen:>16s}{mark}")
        print(f"{'<unknown>':22s} {'?':7s} {LOUDNESS_UNKNOWN:5.2f}  {'not checked':>16s}")
        return 0
    print(__doc__.strip().split("\n")[0])
    print(f"  designs: {len(CONTROL)}")
    print(f"  spread:  {STABLE_SPREAD}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
