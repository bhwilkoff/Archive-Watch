#!/usr/bin/env python3
"""ROKU-DESIGN §13.11 — the ship gate, as a lint over roku/components.

Each rule here is a defect that was on the glass at least once this project:
  - a Roku system font by name (§13.1: every level is a bundled face at a size)
  - an instruction sentence on screen (§13.8: nothing narrates navigation)
  - a raw contentType printed as a label (§13.2: KindLabel() or nothing)
  - a focused LABEL painted marquee (§13.3: orange means "plays", never focus)
  - the old orange ring 9-patch (§13.3: the ring is light)
  - a Button in Roku's own font (§13.1: a button is the Row level, Inter)
  - a length of time in bare minutes (§14.14: "1h 50m", as the Apple and Android apps say it)
  - art of any shape left floating in its cell (§14.14)
  - a Rectangle behind content that is not a title card or chrome (§13.6)

It reads source, so it cannot see geometry; the adversarial screenshot pass
still owns "does it look designed". This owns "did a banned shape come back".
"""
import re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent / "roku" / "components"
RULES = [
    ("§13.1 system font by name",      re.compile(r'"font:[A-Za-z]+SystemFont"')),
    ("§13.8 instruction on screen",    re.compile(r'\.text\s*=\s*"[^"]*\bPress (OK|Right|Left|Up|Down|\*)\b')),
    ("§13.8 instruction on screen",    re.compile(r'"[^"]*\b(OK|Select) to (open|play|tune)\b')),
    ("§13.8 instruction on screen",    re.compile(r'"[^"]*\bwith \*')),
    ("§13.2 raw slug as label",        re.compile(r'\.text\s*=\s*UCase\((it|c|item)\.awType\)')),
    ("§13.3 focused label in marquee", re.compile(r'(title|label|caption)\.color\s*=\s*m\.t\.marquee')),
    ("§13.3 orange ring bitmap",       re.compile(r'focus_ring\.9\.png|focus_footprint\.9\.png')),
    ("§13.1 Button in Roku's font",   re.compile(r'(\w+) = \S+\.CreateChild\("Button"\)[ \t]*\n(?!\s*AWChipFont\(\1\))', re.I)),
    ("§14.14 bare minutes",           re.compile(r'fmt\((mins|left)\) \+ "m( left)?"$', re.M)),
    ("§14.14 lit row runs off screen", re.compile(r'm\.grid\.vertFocusAnimationStyle\s*=\s*"floatingFocus"')),
    ("§13.5 flat plate button",        re.compile(r'CreateChild\("Rectangle"\)\s*\n\s*\w+\.height\s*=\s*66')),
]
ALLOW = {
    # A rule-scoped exception must say why, here, or it is a defect.
    "GuideRow.brs:m.chip.color = m.t.marquee": "the ON NOW tag is meaning (§5.3), not focus",
    "EpisodeRow.brs:m.bar.color = m.t.marquee": "progress is meaning (§5.3)",
    "Theme.brs:fmt(mins) + \"m\"": "AWMinutes, under an hour",
    "SurpriseScreen.brs:m.grid.vert": "three rows, all on screen (§14.4)",
    "NavRail.brs:r.pill.color = m.t.marquee": "the selected rail item is the one allowed marquee chrome (§5.3)",
}

# Tiles whose art comes in any shape: it is seated again when its real size is known, and when the tile grows.
SEATED = {"GridTile.brs": ("onArtLoaded", "setSize"), "PosterTile.brs": ("onArtLoaded", "setSize"),
          "EpisodeRow.brs": ("onStillLoaded",)}


def code(raw):
    """The source with its comments blanked, keeping line numbers. Comments are not UI."""
    return "\n".join(re.match(r'(?:[^"\'\n]|"[^"\n]*"?)*', ln)[0] for ln in raw.splitlines())


def main(root=None):
    findings = []
    files = sorted((root or ROOT).glob("*.brs"))
    for f in files:
        text = code(f.read_text())
        for sub in SEATED.get(f.name, ()):
            at = text.find(f"sub {sub}(")
            if at < 0 or "AWSeatArt(" not in text[at:text.find("end sub", at)]:
                findings.append((f.name, text.count("\n", 0, max(at, 0)) + 1, "§14.14 art not seated on its caption", sub))
        for name, rx in RULES:
            for m in rx.finditer(text):
                line = text.count("\n", 0, m.start()) + 1
                snippet = text[m.start(): m.end()].strip().splitlines()[0][:90]
                key = f"{f.name}:{snippet}"
                if any(key.startswith(k) for k in ALLOW):
                    continue
                findings.append((f.name, line, name, snippet))
    for fn, line, name, snip in findings:
        print(f"{fn}:{line}: {name}: {snip}")
    print(f"\n{len(findings)} finding(s) across {len(files)} components")
    return 1 if findings else 0

if __name__ == "__main__":
    sys.exit(main())
