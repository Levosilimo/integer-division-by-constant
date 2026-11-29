#!/usr/bin/env python3
import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

HASHED = (
    "blocks.c", "measure.c", "clock.c", "emit.c", "select.c",
    "params.h", "refbench.h", "measure.h", "emit.h", "clock.h", "select.h",
    "common/events.c", "common/events.h", "common/divider_events.h",
    "hosts/posix.c", "hosts/riscv.c", "hosts/xenon.c",
)

KEYWORDS = set("""auto break case char const continue default do double else enum extern float for goto
if inline int long register restrict return short signed sizeof static struct switch typedef union
unsigned void volatile while _Alignas _Alignof _Bool _Static_assert uint8_t uint16_t uint32_t uint64_t
int8_t int16_t int32_t int64_t size_t intptr_t uintptr_t""".split())

KEEP = set("""ITERS_FORM ITERS_BASE SAMPLES TICKS_TARGET ALT_ITERATIONS RB_VERIFY_STRIDE
size_chain run_best run_chain run_best64 core_emit magic_state rb_gm_table block_wanted cell
cell_form clock_pair""".split())

CONVERSION = re.compile(
    r'%[-+ #0]*[0-9]*(?:\.[0-9]+)?(?:hh|h|ll|l|L|z|j|t)?[diouxXeEfgGaAcspn%]')
SIZED = re.compile(r'0[xX][0-9a-fA-F]+[uUlL]*|(?:[0-9]+\.[0-9]*|\.[0-9]+)(?:[eE][-+]?[0-9]+)?[fF]?'
                   r'|[0-9]+[uUlLfF]*')
IDENT = re.compile(r'[A-Za-z_][A-Za-z0-9_]*')
QUOTED = re.compile(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'')
STATIC = re.compile(
    r'\nstatic\s+[A-Za-z_][A-Za-z0-9_ *]*?\b([A-Za-z_][A-Za-z0-9_]*)\s*\([^;{]*\)\s*\{')
CAPABILITY = re.compile(r'^(RB_[A-Z0-9_]+|[A-Z][A-Z0-9_]{2,})$')

def strip_comments(src):
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c == '/' and i + 1 < n and src[i + 1] == '/':
            while i < n and src[i] != '\n':
                i += 1
            continue
        if c == '/' and i + 1 < n and src[i + 1] == '*':
            i += 2
            while i + 1 < n and not (src[i] == '*' and src[i + 1] == '/'):
                i += 1
            i += 2
            continue
        if c in '"\'':
            quote = c
            out.append(c)
            i += 1
            while i < n:
                out.append(src[i])
                if src[i] == '\\' and i + 1 < n:
                    out.append(src[i + 1])
                    i += 2
                    continue
                if src[i] == quote:
                    i += 1
                    break
                i += 1
            continue
        out.append(c)
        i += 1
    return ''.join(out)

def canon(literal):
    body = literal[1:-1]
    prose = body.lstrip('"').startswith('#')
    if not CONVERSION.search(body):
        return 'N' if prose else 'K' + literal
    pieces = []
    last = 0
    for m in CONVERSION.finditer(body):
        between = body[last:m.start()]
        pieces.append(',' * between.count(',') + ''.join(re.findall(r'[0-9]+', between)))
        pieces.append(m.group(0))
        last = m.end()
    after = body[last:]
    pieces.append(',' * after.count(',') + ''.join(re.findall(r'[0-9]+', after)))
    return ('#' if prose else '') + 'L(' + ''.join(pieces) + ')'

def prune_uncalled(texts):
    whole = '\n'.join(texts.values())
    counts = {}
    for name in IDENT.findall(whole):
        counts[name] = counts.get(name, 0) + 1
    pruned = {}
    for name, text in texts.items():
        for m in list(STATIC.finditer(text)):
            if counts.get(m.group(1), 0) != 1:
                continue
            depth, i = 0, m.end() - 1
            while i < len(text):
                if text[i] == '{':
                    depth += 1
                elif text[i] == '}':
                    depth -= 1
                    if depth == 0:
                        break
                i += 1
            text = text[:m.start()] + '\n' + text[i + 1:]
        pruned[name] = text
    return pruned

def tokens(src):
    src = strip_comments(src)
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c.isspace():
            i += 1
            continue
        m = QUOTED.match(src, i)
        if m:
            out.append(canon(m.group(0)) if c == '"' else m.group(0))
            i = m.end()
            continue
        m = SIZED.match(src, i)
        if m:
            out.append(m.group(0))
            i = m.end()
            continue
        m = IDENT.match(src, i)
        if m:
            word = m.group(0)
            if word in KEYWORDS or word in KEEP or CAPABILITY.match(word):
                out.append(word)
            else:
                out.append('I')
            i = m.end()
            continue
        out.append(c)
        i += 1
    return out

def digest(core=None, flags=()):
    base = Path(core) if core else ROOT / "core"
    texts = {name: (base / name).read_text()
             for name in HASHED if (base / name).exists()}
    missing = [name for name in HASHED if name not in texts]
    if missing:
        raise SystemExit(f"stamp: {base} is missing {', '.join(missing)}, so a "
                         f"capture taken against it could not be identified")
    texts = prune_uncalled(texts)
    h = hashlib.sha256()
    for name in HASHED:
        h.update(('F' + name).encode())
        h.update(' '.join(tokens(texts[name])).encode())
        h.update(b'\0')
    h.update(('A' + ' '.join(flags)).encode())
    return h.hexdigest()

def main(argv):
    rest = [a for a in argv if not a.startswith("--")]
    print(digest(rest[0] if rest else None))
    return 0

if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
