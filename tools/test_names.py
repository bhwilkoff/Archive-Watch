#!/usr/bin/env python3
"""No screen uses a name docs/NAMES.md retired. Run: python3 tools/test_names.py"""
import pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
RETIRED = ["Retry", "Recently Watched", "Watch History", "Find Subtitles", "Cartoons!", "Marathon",
           "Join someone's room", "Join a Watch Together room", "New Channel", "Surprise me",
           "Choose a copy", "Choose a Copy", "Copies", "Standard copy", "Download the standard copy",
           "Use the Default Copy", "No other copies", "Loading copies…", "Looking for copies…",
           "Create a channel…", "Cartoons", "Start a cartoon marathon", "Join a Watch Together room…",
           "Choose a different copy…", "Keep the current copy", "Looking up the copies on archive.org…"]
PAT = re.compile("\"(" + "|".join(map(re.escape, RETIRED)) + ")\"")

def found(text):
    return [(n, m.group(1)) for n, l in enumerate(text.splitlines(), 1)
            if not l.strip().startswith(("//", "*", "/*", "'")) for m in PAT.finditer(l)]

assert found('Button("Retry") {}') == [(1, "Retry")] and not found('// "Retry"\nText("Try Again")')
bad = [f"{p.relative_to(ROOT)}:{n} {w}" for d, g in (("ArchiveWatch/ArchiveWatch", "*.swift"), ("android/app/src/main/java", "*.kt"),
                                                ("roku/components", "*.brs"))
       for p in (ROOT / d).rglob(g) for n, w in found(p.read_text(errors="replace"))]
print("\n".join("FAIL " + b for b in bad) or "names: PASS")
sys.exit(bool(bad))
