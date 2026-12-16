#!/usr/bin/env python3
"""A Swift file that opens with `#if os(…)` closes with its `#endif`.

2026-12-16: code added after the last `#endif` of an Apple TV file compiled
there and broke the iPhone and Mac apps on main. Run: python3 tools/test_platform_guard.py
"""
import pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent / "ArchiveWatch" / "ArchiveWatch"

def outside(text):
    """The first line of code after the guard that wraps the whole file closes."""
    lines = [l.strip() for l in text.splitlines()]
    code = [(n, l) for n, l in enumerate(lines, 1) if l and not l.startswith("//")]
    if not code or not re.match(r"#if (os|canImport|!os)\(", code[0][1]):
        return None
    depth = 0
    for n, l in code:
        if depth == 0 and n != code[0][0] and not l.startswith("#if"):
            return n if n > len(lines) / 2 else None   # a guarded import at the top is not a file's guard
        depth += l.startswith("#if") - l.startswith("#endif")
    return None

assert outside("#if os(tvOS)\nstruct A {}\n#endif\nstruct B {}\n") == 4
assert outside("#if os(tvOS)\n#if DEBUG\nlet a = 1\n#endif\n#endif\n// a note\n") is None
assert outside("import SwiftUI\n#if os(iOS)\n#endif\nstruct B {}\n") is None
# Both halves are meant: the process list is the Mac's, the rule about which apps
# may be captured is everyone's.
DELIBERATE = {"Studio/StudioAudioProcesses.swift"}
bad = [f"{p.relative_to(ROOT)}:{n}" for p in sorted(ROOT.rglob("*.swift")) if str(p.relative_to(ROOT)) not in DELIBERATE and (n := outside(p.read_text()))]
print("\n".join("FAIL code outside the file's platform guard: " + b for b in bad) or "platform guards: PASS")
sys.exit(bool(bad))
