#!/usr/bin/env python3
"""Television type sizes come from the ramp (TV-DESIGN 4.3 TvType, tvOS-DESIGN
4.1 TVType), never a number. An icon may have its own size."""
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
KT = REPO / "android/app/src/main/java/app/archivewatch/android/ui/tv"
SW = REPO / "ArchiveWatch/ArchiveWatch/Views"
# Drawn to scale or debug-only.
SKIP = {"ProceduralPoster.swift", "DiagnosticsHUD.swift", "UIAudit.swift", "ScreensaverView.swift"}
KT_BAD = re.compile(r"fontSize\s*=\s*(?:if\s*\([^)]*\)\s*)?\d+\.sp")
SW_BAD = re.compile(r"(?:system\(size: |scaledFont\()\d+(?=[,)])")
VIEW = re.compile(r"\b(Image|Text|Label|TextField|Button)\(")


def kotlin(text):
    return [i for i, l in enumerate(text.splitlines(), 1) if KT_BAD.search(l)]


def swift(text):
    lines, out = text.splitlines(), []
    for i, l in enumerate(lines):
        if SW_BAD.search(l):
            view = next((lines[j] for j in range(i, max(-1, i - 4), -1) if VIEW.search(lines[j])), "")
            if "Image(" not in view or "Text(" in l:
                out.append(i + 1)
    return out


def tvos_only(text):
    """The text with every line outside `#if os(tvOS)` blanked, so line numbers
    hold. A file that opens without it can still carry a television view."""
    out, stack = [], []
    for line in text.split("\n"):
        s = line.strip()
        if s.startswith("#if "):
            stack.append(s == "#if os(tvOS)")
        elif s.startswith("#e") and stack:
            if s == "#endif":
                stack.pop()
            else:
                stack[-1] = s == "#elseif os(tvOS)"
        out.append(line if any(stack) else "")
    return "\n".join(out)


assert swift(tvos_only("#if os(tvOS)\nText(a).scaledFont(20)\n#endif")) == [2]
assert not swift(tvos_only("#if os(iOS)\nText(a).scaledFont(20)\n#endif"))
assert kotlin("Text(a, fontSize = 18.sp)") and not kotlin("Text(a, fontSize = TvType.Body)")
assert swift("Text(a)\n  .font(.system(size: 19, weight: .bold))") and swift("Text(a).scaledFont(17)")
assert not swift("Image(systemName: a)\n  .font(.system(size: 30))") and not swift("Text(a).scaledFont(TVType.meta)")
bad, n = [], 0
for folder, glob, check in ((KT, "*.kt", kotlin), (SW, "*.swift", swift)):
    for f in sorted(folder.glob(glob)):
        text = f.read_text()
        if f.name in SKIP:
            continue
        if glob == "*.swift":
            if "os(tvOS)" not in text:
                continue
            text = tvos_only(text)
        n += 1
        bad += [f"{f.name}:{i}: {text.splitlines()[i - 1].strip()}" for i in check(text)]
assert n > 35, f"only {n} files read"
print("\n".join(bad) or f"PASS: {n} television files use the ramp")
sys.exit(1 if bad else 0)
