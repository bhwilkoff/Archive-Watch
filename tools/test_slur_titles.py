#!/usr/bin/env python3
"""A title that is a racial slur is hidden on every surface (Decision 209; owner,
2026-12-28: "do a thorough search for how this made it through and make sure it
doesn't show anywhere"). A 1904 film with one in its title had been in the
catalog since before the first index of June 5, 2026. No rule read titles for
slurs, and Decision 174 read cartoons only, for a tag this film did not carry.

The words are assembled here so that the file does not print them.
Controls are titles the visible catalog holds. Run: python3 tools/test_slur_titles.py
"""
import json
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import remediate_catalog as R

ok = True


def check(name, cond):
    global ok
    ok &= bool(cond)
    print(("PASS " if cond else "FAIL ") + name)


def film(aid, title, **kw):
    return {"archiveID": aid, "title": title, "year": 1904, "contentType": "silent-film", **kw}


N = "n" + "igg" + "er"
D = "dar" + "kie"
P = "picka" + "ninny"

# The reported film's shape: live action, 1904, matched on TMDb, no tag.
reported = film(f"silent-a-{N}-in-the-yard", f"A {N.title()} in the Yard", subjects=[],
                rightsEvidence="pre_1930", matchVerified=True)
check("the gap: Decision 174 has nothing to say about it", R.racist_caricature(dict(reported)) is None)
items = [reported]
R.remediate(items)
check("the reported film's shape is hidden by a whole build",
      reported.get("excluded") is True and reported.get("excludedReason") == "slur_title")

cases = [film("a", f"Two {N}s"), film("b", f"The {D}s' Picnic"), film("c", f"The {P.title()}"),
         film(f"silent-{N}-comedy", "Retitled by TMDb"), film(f"Funny{N.title()}Film", "Retitled"),
         film("d", "Retitled", originalTitle=f"The {N.title()}"),
         film("e", f"{N} reel", contentType="tv-special"), film("f", f"{N} cartoon", contentType="animation")]
R.exclude_slur_titles(cases, Counter(), keep={})
for i in cases:
    check(f"hidden: case {i['archiveID'][:1] if len(i['archiveID']) == 1 else 'id only'} ({i['contentType']})",
          i.get("excludedReason") == "slur_title")

J, W = "J" + "ap", "Wet" + "back"
for name, title in [("wartime newsreel", f"Rout {J} Naval Force"), ("wartime newsreel, plural", f"B-29s Bomb {J}s"),
                    ("1954 newsreel", f"{W} Round-up")]:
    it = film("reel", title, year=1944, contentType="newsreel")
    R.exclude_slur_titles([it], Counter(), keep={})
    check(f"hidden: {name} (Decision 211)", it.get("excludedReason") == "slur_title")

controls = [film(f"tokkan-kozo-ozu-{J.lower()}-1929", "A Straightforward Boy"),
            film("country", f"Tokkan kozo (Yasujiro Ozu, {J.upper()}, 1929)"), film("japan", "Japan at War"),
            film("HMCoonHunting98342", "Home Movie: 98342: Coon Hunting"),
            film("negrosoldier", "The Negro Soldier"), film("NegroPilots", "Negro Pilots"),
            film("dating", "Stop That Sniggering"), film("niger", "Down the Niger"),
            film("dark", "The Darkening Trail"), film("darkness", "Darkness"),
            film("animal-crackers", "Animal Crackers"), film("spooks", "Haunted Spooks"),
            film("none", "And Then There Were None", akaTitles=[f"Ten Little {N.title()}s"])]
R.exclude_slur_titles(controls, Counter(), keep={})
for i in controls:
    check(f"CONTROL: {i['title']} stays", "excluded" not in i)

kept = film("kept-by-a-person", f"The {P.title()}")
R.exclude_slur_titles([kept], Counter(), keep={"kept-by-a-person": "looked at"})
check("a title a person kept stays", "excluded" not in kept)
R.exclude_slur_titles([cases[0]], Counter(), keep={"a": "looked at"})
check("and one hidden before comes back", cases[0].get("excluded") is False and "excludedReason" not in cases[0])

# The playback checks clear `excluded` and leave the marker (Decision 175).
cases[1]["excluded"] = False
R.exclude_slur_titles([cases[1]], Counter(), keep={})
check("a hidden title another tool showed again is hidden at the next build", cases[1]["excluded"] is True)

taken = film("t", f"{N}", excluded=True, excludedReason="takedown")
R.exclude_slur_titles([taken], Counter(), keep={})
check("a takedown keeps its own reason", taken["excludedReason"] == "takedown")

listed = json.loads(R._SLUR_KEEP_PATH.read_text())["keep"]
check("every kept title says why, with a date",
      all(any(c.isdigit() for c in why) and len(why.split()) > 3 for why in listed.values()))
sys.exit(0 if ok else 1)
