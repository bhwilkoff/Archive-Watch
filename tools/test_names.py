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
# "copy" for another upload or file of a title, inside a longer sentence.
COPY = re.compile(r'"[^"\n]*(chooses the copy|published for this copy)[^"\n]*"')
assert COPY.search('Text("the host chooses the copy.")') and not COPY.search('"The copy on archive.org may have been removed"')
bad += [f"{p.relative_to(ROOT)}:{n} {m.group(1)}" for p in (ROOT / "android/app/src/main/java").rglob("*.kt")
        for n, l in enumerate(p.read_text(errors="replace").splitlines(), 1) for m in COPY.finditer(l)]
# The website and its TV layer: a name stands in quotes of any kind, or as an element's text.
WEB = re.compile("(?:['\"`>]|[▶＋+] ?)(" + "|".join(map(re.escape, RETIRED + ["New channel", "Default copy", "Choose copy"])) + ")(?:['\"`<…])")
assert WEB.search("<button>▶ Marathon</button>") and WEB.search("link('Surprise me', x)") and not WEB.search("the marathon's queue")
for f in ("index.html", "watch.js", "tv.js"):
    for n, l in enumerate((ROOT / f).read_text(errors="replace").splitlines(), 1):
        if not l.strip().startswith(("//", "*", "/*")):
            bad += [f"{f}:{n} {m.group(1)}" for m in WEB.finditer(l)]
# A switch shows whether it is off; and "copy" for a version, inside a longer sentence.
UNSAID = re.compile(r'"[^"\n]*(Off by default|only copy|chooses the copy|other copies|different copy|change the copy|No copy of)[^"\n]*"')
assert UNSAID.search('Text("Off by default — adult")') and not UNSAID.search('// Off by default so it never ships')
bad += [f"{p.relative_to(ROOT)}:{n} {m.group(1)}" for d, g in (("ArchiveWatch/ArchiveWatch", "*.swift"), ("roku/components", "*.brs"))
        for p in (ROOT / d).rglob(g) for n, l in enumerate(p.read_text(errors="replace").splitlines(), 1)
        if not l.strip().startswith(("//", "*", "/*", "'")) for m in UNSAID.finditer(l)]
print("\n".join("FAIL " + b for b in bad) or "names: PASS")
sys.exit(bool(bad))
