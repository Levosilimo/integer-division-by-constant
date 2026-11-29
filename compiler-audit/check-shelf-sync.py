#!/usr/bin/env python3
import pathlib
import sys

SHELF = pathlib.Path.home() / "code" / "integer-division-paper" / "docs" / "compiler-audit"
CODE = pathlib.Path(__file__).resolve().parent

CODE_SUFFIXES = {".py", ".c", ".cpp", ".s", ".patch"}
PROSE_SUFFIXES = {".md"}

def main():
    if not SHELF.exists():
        print(f"no paper shelf at {SHELF}; nothing to compare", file=sys.stderr)
        return 0
    duplicated = []
    prose = 0
    for shelf_file in sorted(SHELF.rglob("*")):
        if not shelf_file.is_file():
            continue
        rel = shelf_file.relative_to(SHELF)
        if shelf_file.suffix in PROSE_SUFFIXES:
            prose += 1
            continue
        if shelf_file.suffix in CODE_SUFFIXES:
            duplicated.append(str(rel))
    if duplicated:
        for rel in duplicated:
            print(f"FAIL {rel}: a code file belongs in the code repository, not the shelf", file=sys.stderr)
        return 1
    print(f"   {prose} prose file(s) on the shelf; no code duplicated between the two trees")
    return 0

if __name__ == "__main__":
    sys.exit(main())
