#!/usr/bin/env python3
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "data" / "divider_events_sources.json"
TARGET = ROOT / "core/common/divider_events.h"

INTEGER_ONLY = ["ARITH.IDIV_ACTIVE", "ARITH.INT_DIVIDER_ACTIVE"]
WHOLE_DIVIDER = ["ARITH.DIVIDER_ACTIVE", "ARITH.DIV_ACTIVE"]
CYCLES_BUSY = ["ARITH.CYCLES_DIV_BUSY.ANY", "ARITH.CYCLES_DIV_BUSY.ALL", "ARITH.CYCLES_DIV_BUSY"]
INTEL_ORDER = INTEGER_ONLY + WHOLE_DIVIDER + CYCLES_BUSY

AMD_EVENT = "ex_div_busy"

HEADER = """\
#ifndef RB_DIVIDER_EVENTS_H
#define RB_DIVIDER_EVENTS_H

struct rb_divider_event {
    unsigned    family, model, core_type;
    unsigned    event, umask, cmask;
    const char *name;
};

static const struct rb_divider_event rb_divider_events[] = {
"""

MIDDLE = """\
};

static const struct rb_divider_event rb_amd_divider_events[] = {
"""

FOOTER = """\
};

#define RB_DIVIDER_EVENTS_COUNT (sizeof rb_divider_events / sizeof rb_divider_events[0])
#define RB_AMD_DIVIDER_EVENTS_COUNT (sizeof rb_amd_divider_events / sizeof rb_amd_divider_events[0])

#endif
"""

def intel_pick(events):
    by_name = {e["EventName"]: e for e in events}
    for name in INTEL_ORDER:
        if name in by_name:
            return by_name[name]
    return None

def intel_rows(snapshot):
    events = snapshot["intel"]["events"]
    cache = {}
    out = []
    for key in sorted(snapshot["intel"]["models"]):
        family, model = (int(part, 16) for part in key.split("/"))
        for entry in snapshot["intel"]["models"][key]:
            architecture = entry["architecture"].replace("_", "_events_", 1)
            if architecture not in events:
                continue
            if architecture not in cache:
                cache[architecture] = intel_pick(events[architecture])
            event = cache[architecture]
            if event is None:
                continue
            out.append((family, model, entry["core_type"], event))
    out.sort(key=lambda row: (row[0], row[1], row[2]))
    return out

def amd_rows(snapshot):
    out = []
    for key in sorted(snapshot["amd"]["models"]):
        family = int(key, 16)
        codes = set()
        for architecture in snapshot["amd"]["models"][key]:
            for event in snapshot["amd"]["events"].get(architecture, []):
                if event["EventName"] == AMD_EVENT:
                    codes.add(event["EventCode"])
        if len(codes) != 1:
            raise SystemExit(f"AMD family 0x{family:02x}: expected one {AMD_EVENT} code, got {sorted(codes)}")
        out.append((family, int(str(codes.pop()), 16)))
    return out

def render(snapshot):
    body = []
    for family, model, core_type, event in intel_rows(snapshot):
        umask = event["UMask"]
        umask = int(str(umask), 16) if umask is not None else 0
        cmask = event["CounterMask"] or "0"
        body.append(
            f'    {{0x{family:02x}, 0x{model:02x}, 0x{core_type:02x}, '
            f'0x{int(str(event["EventCode"]), 16):02x}, 0x{umask:02x}, {cmask}u, "{event["EventName"]}"}},'
        )
    amd = []
    for family, event in amd_rows(snapshot):
        amd.append(f'    {{0x{family:02x}, 0x00, 0x00, 0x{event:02x}, 0x00, 0u, "{AMD_EVENT}"}},')
    return HEADER + "\n".join(body) + "\n" + MIDDLE + "\n".join(amd) + "\n" + FOOTER

def main():
    snapshot = json.loads(SOURCE.read_text())
    text = render(snapshot)
    counts = (len(intel_rows(snapshot)), len(amd_rows(snapshot)))
    if "--check" in sys.argv:
        current = TARGET.read_text() if TARGET.exists() else ""
        if current != text:
            print(f"STALE: {TARGET.relative_to(ROOT)} does not match {SOURCE.relative_to(ROOT)}", file=sys.stderr)
            print("run: python3 tools/gen_events.py", file=sys.stderr)
            return 1
        print(f"current: {counts[0]} Intel model row(s), {counts[1]} AMD famil(ies)")
        return 0
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(text)
    print(f"wrote {TARGET.relative_to(ROOT)}: {counts[0]} Intel model row(s), {counts[1]} AMD famil(ies)")
    return 0

if __name__ == "__main__":
    sys.exit(main())
