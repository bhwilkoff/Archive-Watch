#!/usr/bin/env python3
"""Android TV's type sizes come from TvType (TV-DESIGN 4.3), never a number."""
import re
import sys
from pathlib import Path

TV = Path(__file__).resolve().parent.parent / "android/app/src/main/java/app/archivewatch/android/ui/tv"
BAD = re.compile(r"fontSize\s*=\s*(?:if\s*\([^)]*\)\s*)?\d+\.sp")


def offenders(name, text):
    return [f"{name}:{i}: {line.strip()}" for i, line in enumerate(text.splitlines(), 1) if BAD.search(line)]


assert offenders("x", "Text(a, fontSize = 18.sp)") and not offenders("x", "Text(a, fontSize = TvType.Body)")
files = sorted(TV.glob("*.kt"))
assert len(files) > 10, f"only {len(files)} files read"
bad = [o for f in files for o in offenders(f.name, f.read_text())]
print("\n".join(bad) or f"PASS: {len(files)} Android TV files use TvType")
sys.exit(1 if bad else 0)
