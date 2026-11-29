#!/bin/sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
BENCH=$(cd "$HERE/.." && pwd)

MAX_FUNC_LINES=30
MAX_DEPTH=3

fail=0
say()  { printf '   %s\n' "$*"; }
bad()  { printf '   FAIL %s\n' "$*"; fail=1; }
head_() { printf '== %s\n' "$*"; }

sources() {
    find "$1" -type f \( -name '*.c' -o -name '*.h' -o -name '*.sh' -o -name '*.py' \) \
        ! -path '*/.git/*' ! -path '*/build*' ! -path '*/out/*' 2>/dev/null
}

check_comments() {
    found=0
    for f in $(sources "$1"); do
        hits=$(python3 - "$f" <<'PY'
import re, sys
path = sys.argv[1]
code = []
for n, line in enumerate(open(path, encoding='utf-8', errors='replace').read().split('\n'), 1):
    stripped = line.strip()
    if not stripped or stripped.startswith('#!'):
        continue
    if re.match(r'#', stripped):
        if '/*' in line or '*/' in line or re.search(r'(^|[^:"])//', line):
            code.append(n)
        continue
    if '/*' in line or '*/' in line:
        code.append(n)
    elif re.search(r'(^|[^:"])//', line):
        code.append(n)
print(' '.join(map(str, code)))
PY
)
        if [ -n "$hits" ]; then
            n=$(printf '%s\n' $hits | wc -l | tr -d ' ')
            say "$f: $n comment(s), lines $(printf '%s' "$hits" | cut -d' ' -f1-4)"
            found=$((found + n))
        fi
    done
    [ "$found" -eq 0 ] || bad "rule 1: $found comment(s) in the clean tree"
}

check_markdown() {
    files=$(find "$1" -type f -name '*.md' ! -path '*/.git/*' 2>/dev/null)
    [ -z "$files" ] || { printf '%s\n' "$files" | while read -r f; do say "$f: Markdown in the clean tree"; done; bad "rule 2: Markdown in the clean tree"; }
    for name in README README.txt INSTALL INSTALL.txt HOWTO; do
        files=$(find "$1" -type f -name "$name" ! -path '*/.git/*' 2>/dev/null)
        [ -z "$files" ] || { printf '%s\n' "$files" | while read -r f; do say "$f: a README is documentation nobody keeps"; done; bad "rule 2: $name in the clean tree"; }
    done
}

check_shape() {
    python3 - "$1" "$MAX_FUNC_LINES" "$MAX_DEPTH" <<'PY' || fail=1
import os, pathlib, re, sys
tree = pathlib.Path(sys.argv[1])
limit, depth_limit = int(sys.argv[2]), int(sys.argv[3])

BACKSLASH = chr(92)
STATEMENT_WORDS = {'return', 'if', 'while', 'for', 'switch', 'do', 'else', 'case', 'goto', 'sizeof'}
STATEMENT_WORDS = {'return', 'if', 'while', 'for', 'switch', 'do', 'else', 'case', 'goto', 'sizeof'}

def parseable(path):
    out = []
    continuing = False
    for line in path.read_text(encoding='utf-8', errors='replace').split('\n'):
        continued = line.rstrip().endswith(BACKSLASH)
        if continuing:
            continuing = continued
            out.append('')
            continue
        if line.lstrip().startswith('#'):
            continuing = continued
            out.append('')
            continue
        out.append(line)
    return out

def unquoted(line):
    out, quote = [], None
    for i, ch in enumerate(line):
        if quote:
            if ch == quote:
                quote = None
            elif ch == BACKSLASH and i + 1 < len(line):
                out.append(' ')
            out.append(' ')
            continue
        if ch in ('"', "'"):
            quote = ch
            out.append(' ')
            continue
        out.append(ch)
    return ''.join(out)

def _block_open(text, at):
    j = at - 1
    while j >= 0 and text[j].isspace():
        j -= 1
    if j < 0:
        return True
    if text[j] == ')':
        return True
    k = j
    while k >= 0 and (text[k].isalnum() or text[k] == '_'):
        k -= 1
    return text[k + 1:j + 1] in ('else', 'do')

def depths(lines):
    stack, out = [], []
    for line in lines:
        text = unquoted(line)
        deepest = len(stack)
        for i, ch in enumerate(text):
            if ch == '{':
                stack.append(_block_open(text, i))
                deepest = max(deepest, sum(1 for b in stack if b))
            elif ch == '}' and stack:
                stack.pop()
        out.append((sum(1 for b in stack if b), deepest))
    return out

DEBT_LONG = set()
DEBT_DEEP = set()

long_fn, deep, stale = 0, 0, 0
reported = set()
seen_long, seen_deep = set(), set()
DEF = r'^[A-Za-z_]\w*[\s\*][\w\s\*]*?\**(\w+)\s*\([^;]*\)\s*$'
for path in sorted(tree.rglob('*.c')):
    lines = parseable(path)
    pairs = depths(lines)
    level_after = [d for d, _ in pairs]
    deepest_on_line = [d for _, d in pairs]
    start, entered = None, False
    for i, line in enumerate(lines):
        if start is None and i == 0 or (start is None and level_after[i - 1] == 0):
            if re.match(DEF, line.strip()):
                start, entered = i, False
        entered = entered or deepest_on_line[i] > 0
        if deepest_on_line[i] > depth_limit and (path, i) not in reported:
            owner = start is not None and lines[start].strip() or ""
            name = (re.search(r'(\w+)\s*\(', owner) or [None, ""])[1]
            if (path.name, name) in DEBT_DEEP:
                seen_deep.add((path.name, name))
            else:
                print(f"   {path}:{i+1}: nesting depth {deepest_on_line[i]}, the limit is {depth_limit}")
                reported.add((path, i))
                deep += 1
        if level_after[i] == 0 and start is not None and entered:
            length = i - start + 1
            name = (re.search(r'(\w+)\s*\(', lines[start].strip()) or [None, ""])[1]
            if length > limit:
                if (path.name, name) in DEBT_LONG:
                    seen_long.add((path.name, name))
                else:
                    print(f"   {path}:{start+1}: {length} lines, the limit is {limit}")
                    long_fn += 1
            start, entered = None, False

if (tree.resolve() / "core" / "blocks.c").exists():
    for gone in sorted((DEBT_LONG - seen_long) | (DEBT_DEEP - seen_deep)):
        print(f"   {gone[0]}: the debt entry for {gone[1]} is stale - it is inside the limit now, delete it")
        stale += 1

print(f"   rule 3a: {long_fn} function(s) over {limit} lines outside the debt list" if long_fn
      else f"   rule 3a: {len(DEBT_LONG)} function(s) over the limit, all known; nothing new")
print(f"   rule 3b: {deep} place(s) nested deeper than {depth_limit} outside the debt list" if deep
      else f"   rule 3b: {len(DEBT_DEEP)} function(s) nest deeper than the limit, all known; nothing new")
sys.exit(1 if long_fn or deep or stale else 0)
PY
}

check_dead() {
    python3 - "$1" <<'PY' || fail=1
import os, pathlib, re, sys
tree = pathlib.Path(sys.argv[1])

BACKSLASH = chr(92)
STATEMENT_WORDS = {'return', 'if', 'while', 'for', 'switch', 'do', 'else', 'case', 'goto', 'sizeof'}

def parseable(path):
    out, continuing = [], False
    for line in path.read_text(encoding='utf-8', errors='replace').split('\n'):
        continued = line.rstrip().endswith(BACKSLASH)
        if continuing:
            continuing = continued
            out.append('')
            continue
        if line.lstrip().startswith('#'):
            continuing = continued
            out.append('')
            continue
        out.append(line)
    return '\n'.join(out)

files = sorted(list(tree.rglob('*.c')) + list(tree.rglob('*.h')))
text = {p: parseable(p) for p in files}
every = '\n'.join(text.values())
def called_elsewhere(name):
    return False

DEAD = 0
for path, body in text.items():
    for m in re.finditer(r'^(?:static\s+)?[A-Za-z_]\w*[\s\*][\w\s\*]*?\**(\w+)\s*\([^;{]*\)\s*\{', body, re.M):
        name = m.group(1)
        if name in ('main', 'app_main') or name.startswith('rb_'):
            continue
        total = len(re.findall(r'\b' + re.escape(name) + r'\b', every))
        prototypes = 0
        for line in every.split('\n'):
            if not re.search(r'\b' + re.escape(name) + r'\s*\(', line) or not line.rstrip().endswith(';'):
                continue
            if line.lstrip().startswith('#'):
                continue
            head = line.split(name, 1)[0].strip()
            if '=' in head or ',' in head:
                continue
            if head.split() and head.split()[0] in STATEMENT_WORDS:
                continue
            if re.search(r'^[A-Za-z_][\w\s\*]*$', head):
                prototypes += 1
        if total - prototypes <= 1:
            if called_elsewhere(name):
                continue
            print(f"   {path}: {name}() is defined and never called")
            DEAD += 1
print(f"   rule 3c: {DEAD} function(s) nobody calls" if DEAD else "   rule 3c: every function is called")
sys.exit(1 if DEAD else 0)
PY
}

check_instrument() {
    python3 "$HERE/check_instrument.py" "$1" || fail=1
}

check_junk() {
    junk=$(find "$1" \( -name '*.o' -o -name '*.obj' -o -name '*.a' -o -name '*.so' -o -name 'CMakeCache.txt' \
                          -o -name '*.cmake' -o -name '.ninja*' -o -name 'compile_commands.json' \) \
             ! -path '*/.git/*' ! -path '*/build*' ! -path '*/out/*' 2>/dev/null | head -20)
    if [ -n "$junk" ]; then
        printf '%s\n' "$junk" | while read -r f; do say "$f: a build leftover"; done
        bad "rule 4: build leftovers in the clean tree"
    fi
}

run_on() {
    head_ "clean tree: $1"
    check_comments "$1"
    check_markdown "$1"
    check_shape    "$1"
    check_dead     "$1"
    check_instrument "$1"
    check_junk     "$1"
}

selftest() {
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    errors=0

    fixture() { rm -rf "$tmp/t"; mkdir -p "$tmp/t"; printf '%s\n' "$2" > "$tmp/t/$1"; }

    expect() {
        want=$1
        label=$2
        fail=0
        run_on "$tmp/t" >"$tmp/log" 2>&1
        if [ "$fail" -ne "$want" ]; then
            printf '   FAIL selftest: %s\n' "$label"
            sed -n '1,8p' "$tmp/log" | sed 's/^/      /'
            errors=$((errors + 1))
        else
            printf '   selftest ok: %s\n' "$label"
        fi
    }

    fixture ok.c 'int main(void) { return 0; }'
    expect 0 "a clean tree passes"

    fixture block.c 'int main(void) { /* why */ return 0; }'
    expect 1 "rule 1 catches a block comment"

    fixture trail.c 'int main(void) { return 0; } // trailing'
    expect 1 "rule 1 catches a trailing comment"

    fixture defcomment.c '#define N 3 // three
int main(void) { return N; }'
    expect 1 "rule 1 catches a comment on a #define"

    fixture ifcomment.c '#if 0 /* off */
#endif
int main(void) { return 0; }'
    expect 1 "rule 1 catches a comment on a #if"

    fixture notes.md '# notes'
    expect 1 "rule 2 catches Markdown"

    fixture README 'how to run'
    expect 1 "rule 2 catches a README"

    long=$(python3 -c 'print("int grow(int x)\n{") ; print("\n".join(f"  x += {i};" for i in range(32))) ; print("  return x;\n}\nint main(void) { return grow(1); }")')
    fixture long.c "$long"
    expect 1 "rule 3a catches a long function"

    fixture deep.c 'int main(void) { if (1) { if (2) { if (3) { return 1; } } } return 0; }'
    expect 1 "rule 3b catches deep nesting"

    fixture dead.c 'static int nobody(void) { return 1; }
int main(void) { return 0; }'
    expect 1 "rule 3c catches a function nobody calls"

    fixture nest.c 'void block_one(void) { block_two(); }
void block_two(void) { }
int rb_run(void *o) { return 0; }'
    expect 1 "rule 3d catches a block calling a block"

    fixture one.c 'void block_a(void) { }
int rb_run(void *o) { return 0; }'
    fixture two.c 'void block_b(void) { }
int rb_run(void *o) { return 0; }'
    expect 1 "rule 3d catches two entry points"
    rm -f "$tmp/t/two.c"

    fixture proj.o 'binary'
    expect 1 "rule 4 catches a build leftover"

    printf '   selftest: %s\n' "$([ $errors -eq 0 ] && echo 'every fixture behaves' || echo "$errors broken")"
    [ $errors -eq 0 ] || exit 1
}

case ${1:-} in
    --selftest) selftest ; exit 0 ;;
    '')         tree="$BENCH/clean" ;;
    *)          tree=$1 ;;
esac

if [ ! -d "$tree" ]; then
    printf '== clean tree\n   %s does not exist, so nothing is checked\n' "$tree"
    printf '   absent is not clean: a tree that is not there has not been measured\n'
    exit 2
fi

fail=0
run_on "$tree"
exit $fail
