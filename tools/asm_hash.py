#!/usr/bin/env python3
import hashlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

UNITS = (
    "blocks.c", "measure.c", "clock.c", "emit.c", "select.c",
    "common/events.c", "hosts/posix.c",
)

STRUCTURAL = re.compile(
    r'^\s*\.(section|text|globl|global|type|size|align|p2align|cfi_[a-z_]+|ident|file|'
    r'local|comm|set|loc|weak|hidden|previous|popsection|pushsection)\b')
LABEL = re.compile(r'^[^:\s]+:\s*$')
SYMBOL = re.compile(r'\b(?!%|\.L)[a-zA-Z_][a-zA-Z0-9_]*\b')

def compile_unit(source, include, extra=()):
    cmd = ["cc", "-O2", "-std=gnu11", "-mtune=generic",
           "-I" + str(include), "-I" + str(include / "common"),
           '-DRB_CORE_SHA256="x"', '-DRB_CODE_SHA256="x"', *extra,
           "-S", "-o", "-", str(source)]
    done = subprocess.run(cmd, capture_output=True, text=True)
    if done.returncode != 0:
        raise SystemExit(f"code digest: cc failed on {source}:\n{done.stderr[:800]}")
    return done.stdout

def normalised(text):
    lines = []
    for line in text.split("\n"):
        if STRUCTURAL.match(line) or LABEL.match(line) or line.strip().startswith("#"):
            continue
        head = line.split()[0] if line.split() else ""
        rest = line[len(head):]
        if head.startswith(".string") or head.startswith(".ascii"):
            lines.append(line.strip())
            continue
        lines.append(head + SYMBOL.sub('S', rest))
    return "\n".join(lines)

def digest(core=None, extra=()):
    base = Path(core) if core else ROOT / "core"
    h = hashlib.sha256()
    for name in UNITS:
        source = base / name
        if not source.exists():
            h.update(('M' + name).encode())
            continue
        h.update(('F' + name).encode())
        h.update(normalised(compile_unit(source, base, extra)).encode())
        h.update(b'\0')
    return h.hexdigest()

def main(argv):
    rest = [a for a in argv if not a.startswith("--")]
    print(digest(rest[0] if rest else None))
    return 0

if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
