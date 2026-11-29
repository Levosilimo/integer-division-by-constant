#!/usr/bin/env python3
import ast
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

DIRECTIVE = re.compile(
    r"""^\s*(?:
            \#!
          | \#\s*(?:shellcheck|noqa|type:|pylint|pyright|mypy|isort:|coverage:|fmt:)
          | \#(?:include|define|if|ifdef|ifndef|elif|else|endif|undef|error|warning|pragma|line)\b
        )""",
    re.VERBOSE,
)

HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
QUOTE = "'\""

def is_directive(line):
    return bool(DIRECTIVE.match(line))

def cut_hash(line):
    quote, depth, i, n = None, 0, 0, len(line)
    while i < n:
        ch = line[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
            i += 1
            continue
        if ch in QUOTE:
            quote = ch
        elif ch == "$" and line.startswith("${", i):
            depth += 1
            i += 2
            continue
        elif ch == "}" and depth:
            depth -= 1
        elif ch == "#" and not depth:
            if i and not line[i - 1].isspace():
                i += 1
                continue
            if is_directive(line[i:]):
                return line.rstrip()
            head = line[:i].rstrip()
            return head if head else None
        i += 1
    return line.rstrip()

def cut_c_line(line, in_block):
    out, i, n = [], 0, len(line)
    quote = None
    while i < n:
        ch = line[i]
        if in_block:
            end = line.find("*/", i)
            if end < 0:
                return ("".join(out).rstrip() or None), True
            i = end + 2
            in_block = False
            continue
        if quote:
            if ch == "\\":
                out.append(line[i:i + 2])
                i += 2
                continue
            if ch == quote:
                quote = None
            out.append(ch)
            i += 1
            continue
        if ch in QUOTE:
            quote = ch
            out.append(ch)
            i += 1
            continue
        if line.startswith("/*", i):
            end = line.find("*/", i + 2)
            if end < 0:
                return ("".join(out).rstrip() or None), True
            i = end + 2
            continue
        if line.startswith("//", i) and not line.startswith("://", i - 1):
            if not is_directive(line):
                break
        out.append(ch)
        i += 1
    text = "".join(out).rstrip()
    text = re.sub(r"[ \t]{2,}", " ", text)
    return (text if text.strip() else None), in_block

def tidy(lines):
    out = []
    for line in lines:
        if line == "" and out and out[-1] == "":
            continue
        out.append(line)
    while out and out[-1] == "":
        out.pop()
    return "\n".join(out) + "\n"

def strip_python(text):
    kept = []
    for line in text.split("\n"):
        if is_directive(line):
            kept.append(line.rstrip())
            continue
        if line.lstrip().startswith("#"):
            continue
        kept.append(cut_hash(line) or "")
    stripped = tidy(kept)
    try:
        tree = ast.parse(stripped)
    except SyntaxError:
        return stripped
    drop = set()
    for node in ast.walk(tree):
        bodies = [node] if isinstance(node, ast.Module) else []
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            bodies.append(node)
        for body_owner in bodies:
            body = body_owner.body
            if (body and isinstance(body[0], ast.Expr) and isinstance(body[0].value, ast.Constant)
                    and isinstance(body[0].value.value, str)):
                first = body[0]
                drop.update(range(first.lineno, (first.end_lineno or first.lineno) + 1))
    if not drop:
        return stripped
    return tidy([l for n, l in enumerate(stripped.split("\n"), 1) if n not in drop])

def strip_shell(text):
    lines = text.split("\n")
    out, i = [], 0
    while i < len(lines):
        line = lines[i]
        if line.lstrip().startswith("#") and not is_directive(line):
            i += 1
            continue
        if is_directive(line):
            out.append(line.rstrip())
            i += 1
            continue
        m = HEREDOC.search(line)
        out.append(cut_hash(line) or "")
        i += 1
        if not m:
            continue
        marker = m.group(2)
        body = []
        while i < len(lines) and lines[i].strip() != marker:
            body.append(lines[i])
            i += 1
        joined = "\n".join(body)
        if "import " in joined or "def " in joined:
            out.extend(strip_python(joined).rstrip("\n").split("\n"))
        else:
            out.extend(body)
        if i < len(lines):
            out.append(lines[i])
            i += 1
    return tidy(out)

def strip_c(text):
    out, in_block = [], False
    for line in text.split("\n"):
        if is_directive(line):
            out.append(line.rstrip())
            continue
        text_line, in_block = cut_c_line(line, in_block)
        out.append(text_line if text_line is not None else "")
    return tidy(out)

def strip_hash_prefixed(text):
    out = []
    for line in text.split("\n"):
        if line.lstrip().startswith("#") and not is_directive(line):
            continue
        out.append(cut_hash(line) or "" if not line.lstrip().startswith("#") else line.rstrip())
    return tidy(out)

def strip_ini(text):
    return strip_hash_prefixed(text)

def keep_whole(text):
    return text

BY_SUFFIX = {
    ".py": strip_python,
    ".sh": strip_shell,
    ".c": strip_c,
    ".h": strip_c,
    ".cpp": strip_c,
    ".cc": strip_c,
    ".s": keep_whole,
    ".S": keep_whole,
}

BY_NAME = {
    "Makefile": strip_hash_prefixed,
    "Dockerfile": strip_hash_prefixed,
    ".gitignore": strip_hash_prefixed,
    "PIN": strip_hash_prefixed,
}

SKIP_SUFFIX = {".md", ".txt", ".json", ".csv", ".yml", ".yaml", ".cff", ".bib", ".csl",
               ".docx", ".pdf", ".png", ".ll", ".td", ".patch", ".in"}

def stripper_for(path):
    if path.name in BY_NAME or path.name.startswith("Dockerfile"):
        return BY_NAME.get(path.name, strip_hash_prefixed)
    return BY_SUFFIX.get(path.suffix)

GENERATED = {"core/common/divider_events.h", "core/params.h"}

def files(explicit):
    if explicit:
        return [pathlib.Path(p).resolve() for p in explicit]
    out = []
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file() or ".git" in path.parts or path.suffix in SKIP_SUFFIX:
            continue
        if str(path.relative_to(ROOT)) in GENERATED:
            continue
        if stripper_for(path):
            out.append(path)
    return out

def main(argv):
    write = "--write" in argv
    explicit = [a for a in argv if not a.startswith("--")]
    offenders = 0
    for path in files(explicit):
        strip = stripper_for(path)
        if not strip:
            continue
        original = path.read_text(encoding="utf-8", errors="replace")
        stripped = strip(original)
        if stripped == original:
            continue
        offenders += 1
        rel = path.relative_to(ROOT) if str(path).startswith(str(ROOT)) else path
        removed = len(original.split("\n")) - len(stripped.split("\n"))
        print(f"   {'stripped' if write else 'prose'}: {rel}  ({removed} line(s))")
        if write:
            path.write_text(stripped, encoding="utf-8")
    if not offenders:
        print("   no prose in any source file")
        return 0
    print(f"   {offenders} file(s) {'stripped' if write else 'carry prose'}")
    return 0 if write else 1

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
