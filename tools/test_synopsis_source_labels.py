#!/usr/bin/env python3
"""Decision 124: every screen that shows a synopsis names its source, in the
same words. Apple, Android, the web and Roku each keep their own copy of the
list; a source added or reworded on one and not the others fails here."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ("tmdb", "omdb", "wikipedia", "tvmaze", "agent-reviewed")
UPLOADER = "Uploader's description on archive.org"


def block(path, start, end):
    text = (ROOT / path).read_text()
    i = text.index(start)
    return text[i:text.index(end, i)]


def labels(body, pattern):
    return {k: v for k, v in re.findall(pattern, body) if k in SOURCES}


PLATFORMS = {
    "Apple": (block("ArchiveWatch/ArchiveWatch/Models/Catalog.swift", "var synopsisProvenance", "var synopsisIsUploaderText"),
              r'case "([\w-]+)":\s+return "([^"]+)"'),
    "Android": (block("android/app/src/main/java/app/archivewatch/android/data/Models.kt", "val CatalogItem.synopsisProvenance", "/** One binge-queue"),
                r'"([\w-]+)" -> "([^"]+)"'),
    "Web": (block("watch.js", "function synopsisSourceName", UPLOADER + '";'),
            r"'?([\w-]+)'?: '([^']+)'"),
    "Roku": (block("roku/components/MainScene.brs", "function awSynopsisSource", "end function"),
             r'(?:names\[")?\b([\w-]+)(?:"\])?\s*[:=]\s*"([^"]+)"'),
}

fails = 0
want = labels(*PLATFORMS["Apple"])
if set(want) != set(SOURCES):
    print(f"FAIL Apple names {sorted(want)}, not {sorted(SOURCES)}")
    fails += 1
for name, (body, pattern) in PLATFORMS.items():
    got = labels(body, pattern)
    if got != want:
        print(f"FAIL {name} says {got}, Apple says {want}")
        fails += 1
    elif name != "Web" and UPLOADER not in body:
        print(f"FAIL {name} has no '{UPLOADER}' for an unknown source")
        fails += 1
    else:
        print(f"ok   {name}")
sys.exit(1 if fails else 0)
