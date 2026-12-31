#!/usr/bin/env python3
"""A Prelinger reel does not wear a modern release's identity.

A viewer found a 1970s soap-commercial reel billed as Radiohead's 1998 video
and ranked first for the 1990s. If this fails, such a card is back on screen.
"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
import remediate_catalog as rc

reel = {"archiveID": "0813_Television_Commercials_15_18_12_00", "title": "Television Commercials",
        "year": 1998, "yearSource": "omdb", "tmdbID": 29625, "collections": ["prelinger"]}
cases = [
    ("the reported reel", reel, True),
    ("an old match on a Prelinger reel stays", {**reel, "year": 1958}, False),
    ("a modern film elsewhere stays", {**reel, "collections": ["opensource_movies"]}, False),
    ("a person's year stays", {**reel, "yearSource": "agent-reviewed"}, False),
    ("a year the item names itself stays", {**reel, "title": "Television Commercials 1998"}, False),
]
fails = 0
for name, item, want in cases:
    got = rc.prelinger_modern_match(item)
    fails += got != want
    print("PASS" if got == want else "FAIL", name, got)
sys.exit(1 if fails else 0)
