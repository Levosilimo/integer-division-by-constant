#!/usr/bin/env python3
import hashlib
import os
import shlex
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

SOURCES = ("blocks.c", "measure.c", "clock.c", "emit.c", "select.c")

STAMP = Path(__file__).resolve().parent / "core_stamp.py"

CODE_STAMP = Path(__file__).resolve().parent / "asm_hash.py"

CC = ("cc", "-O2", "-std=gnu11", "-Wall", "-Werror=format")

TUNE = {"posix": "generic"}

STATIC_LINK = ("-static",)

HOSTS = {
    "posix": ("hosts/posix.c", ("common/events.c",)),
    "riscv": ("hosts/riscv.c", ()),
    "xenon": ("hosts/xenon.c", ()),
}

def core_dir(core=None):
    return Path(core) if core else ROOT / "core"

def digest(core=None):
    import subprocess
    out = subprocess.run(
        [sys.executable, str(STAMP), str(core_dir(core))],
        capture_output=True, text=True, check=True)
    return out.stdout.strip()

def code_digest(core=None, extra=()):
    import subprocess
    try:
        out = subprocess.run(
            [sys.executable, str(CODE_STAMP), str(core_dir(core)), *extra],
            capture_output=True, text=True, check=True, timeout=120)
    except Exception:
        return "none"
    return out.stdout.strip() or "none"

def command(core=None, host="posix", extra=(), output=None, quiet=False, static=False, tune=None):
    base = core_dir(core)
    host_file, host_extra = HOSTS[host]
    compiler = os.environ.get("CC") or CC[0]
    line = [compiler] + [word for word in CC[1:] if not (quiet and word in ("-Wall", "-Werror=format"))]
    if tune is not None or host in TUNE:
        line.append("-mtune=" + (tune or TUNE[host]))
    if static:
        line += STATIC_LINK
    line += ["-I" + str(base), "-I" + str(base / "common")]
    line += list(extra)
    if output:
        line += ["-o", str(output)]
    line += [str(base / name) for name in SOURCES]
    line.append(str(base / host_file))
    line += [str(base / name) for name in host_extra]
    line.append("-lm")
    return line

def main(argv):
    rest = [a for a in argv if not a.startswith("--")]
    if "--flags" in argv:
        host = "posix"
        if "--host" in argv:
            host = argv[argv.index("--host") + 1]
        print(" ".join(list(CC) + (["-mtune=" + TUNE[host]] if host in TUNE else [])))
        return 0
    if "--digest" in argv:
        print(digest(rest[0] if rest else None))
        return 0
    if "--cc" in argv:
        host = "posix"
        extra = []
        output = None
        static = False
        tune = None
        words = argv[argv.index("--cc") + 1:]
        if "--" in words:
            cut = words.index("--")
            options, words = words[:cut], words[cut + 1:]
            for i, word in enumerate(options):
                if word == "--host":
                    host = options[i + 1]
                elif word == "--define":
                    extra.append("-D" + options[i + 1])
                elif word == "--quiet":
                    pass
                elif word == "--static":
                    static = True
                elif word == "--tune":
                    tune = options[i + 1]
            if words:
                output = words[0]
        core = words[0] if len(words) > 1 else (rest[0] if rest and not words else None)
        line = command(core if len(words) > 1 else None, host=host, extra=extra,
                       output=output, quiet="--quiet" in argv, static=static, tune=tune)
        print(" ".join(shlex.quote(word) for word in line))
        return 0
    print(f"sources: {', '.join(SOURCES)}")
    print(f"cc:      {' '.join(CC)} -mtune=<target>")
    print(f"tune:    {', '.join(f'{k}={v}' for k, v in TUNE.items())}")
    print(f"hosts:   {', '.join(HOSTS)}")
    print(f"digest:  {digest()}")
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
