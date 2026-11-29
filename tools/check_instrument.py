import pathlib
import re
import sys

tree = pathlib.Path(sys.argv[1])
sources = sorted(p for p in tree.rglob('*.c'))
if not sources:
    sys.exit(0)

DEFN = re.compile(r'^(?:static\s+)?(?:inline\s+)?[\w \t\*]+?\b(\w+)\s*\(')

entries = []
problems = []
for path in sources:
    text = path.read_text(encoding='utf-8', errors='replace')
    lines = text.split('\n')
    blocks = []
    i = 0
    while i < len(lines):
        m = DEFN.match(lines[i])
        if m and not lines[i].rstrip().endswith(';'):
            j, depth, opened = i, 0, False
            while j < len(lines):
                bare = re.sub(r'"[^"]*"', '', lines[j])
                depth += bare.count('{') - bare.count('}')
                opened = opened or '{' in bare
                if opened and depth == 0:
                    break
                j += 1
            name = m.group(1)
            if name.startswith('block_'):
                blocks.append((name, '\n'.join(lines[i:j + 1])))
            i = j + 1
            continue
        i += 1
    if 'int rb_run(' in text:
        entries.append(str(path))
    for name, body in blocks:
        for other, _ in blocks:
            if other != name and re.search(r'\b' + re.escape(other) + r'\b', body):
                problems.append('%s: %s calls %s' % (path, name, other))

if len(entries) > 1:
    problems.append('more than one entry point: ' + ', '.join(entries))
for problem in problems:
    print('   ' + problem)
print('   rule 3d: %d entr%s, %d .c file(s), no block calls another'
      % (len(entries), 'y' if len(entries) == 1 else 'ies', len(sources)))
sys.exit(1 if problems else 0)
