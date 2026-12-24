#!/usr/bin/env python3
"""Which Python tests need a Mac, what they guard, and the proof the two stay true.

A test needs a Mac when it runs xcrun. The Tests workflow boots a Mac only when a change
touches something those tests read (GUARDED, and the tests themselves). On the Mac each one
runs under `trace`, which fails it if it reads a repository file GUARDED does not cover, so
the list cannot fall behind the tests.

    python3 tools/mac_tests.py list
    python3 tools/mac_tests.py changed < paths     # prints mac=true or mac=false
    python3 tools/mac_tests.py trace tools/test_x.py
"""
import fnmatch
import os
import runpy
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MARK = '"xc' 'run"'
GUARDED = [
    "ArchiveWatch/*",                   # Apple sources and the Swift rules
    "tools/*.swift",                    # the harnesses
    "tools/test_share_crossplatform.sh",
    "tools/fixtures/share_blob.txt",
    "topshelf.json",                    # the Top Shelf rotation reads the served file
    "android/app/src/test/java/app/archivewatch/android/data/TitleOrderTest.kt",   # its cases
    "tools/mac_tests.py",
    "tools/run_all_tests.sh",
    ".github/workflows/tests.yml",
]


def mac_tests():
    return sorted(f"tools/{p.name}" for p in (ROOT / "tools").glob("test_*.py") if MARK in p.read_text())


def guarded(path):
    return path in mac_tests() or any(fnmatch.fnmatchcase(path, g) for g in GUARDED)


def needs_mac(paths):
    """No paths means the change could not be read: build."""
    return not paths or any(guarded(p) for p in paths)


def trace(test):
    seen = set()

    def note(value, cwd=None):
        if isinstance(value, (str, bytes, os.PathLike)):
            p = Path(cwd or os.getcwd(), os.fsdecode(value))
            try:
                if p.is_file():
                    seen.add(p.resolve().relative_to(ROOT).as_posix())
            except (OSError, ValueError):
                pass   # not a file name, or outside the repository

    def hook(event, args):
        if event == "open" and isinstance(args[1], str) and "r" in args[1]:
            note(args[0])
        elif event == "subprocess.Popen":
            for a in args[1] if isinstance(args[1], (list, tuple)) else [args[1]]:
                note(a, args[2])

    sys.argv = [test]
    sys.addaudithook(hook)
    code = 0
    try:
        runpy.run_path(test, run_name="__main__")
    except SystemExit as e:
        if isinstance(e.code, str):
            print(e.code)
        code = e.code if isinstance(e.code, int) else int(bool(e.code))
    loose = sorted(p for p in seen.copy() if "__pycache__" not in p and not guarded(p))
    if loose:
        print(f"FAIL {test} reads files that would not boot a Mac when changed: {loose}. Add them to GUARDED.")
    return code or int(bool(loose))


if __name__ == "__main__":
    cmd = sys.argv[1:2]
    if cmd == ["list"]:
        print(*mac_tests(), sep="\n")
    elif cmd == ["changed"]:
        paths = [l for l in sys.stdin.read().splitlines() if l]
        for p in filter(guarded, paths):
            print(f"guarded: {p}", file=sys.stderr)
        print(f"mac={str(needs_mac(paths)).lower()}")
    elif cmd == ["trace"] and len(sys.argv) == 3:
        sys.exit(trace(sys.argv[2]))
    else:
        sys.exit(__doc__)
