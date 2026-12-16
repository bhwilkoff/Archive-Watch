#!/usr/bin/env python3
"""A whole-series upload may not wear a film of the same name (Decision 172)."""
import build_bundle_series as B
import corroborate_copyright as CC
import remediate_catalog as R

OMDB = {"film": {"runtime_min": 49}, "long": {"runtime_min": 116}, "serial": {"runtime_min": 240},
        "show": {"runtime_min": 60}, "half": {"runtime_min": 30}, "one": {"runtime_min": 90}}
CASES = [  # name, files, total minutes, film, is it a contradiction
    ("Drifters: 12 half-hours on a 49 min documentary", 12, 290, "film", True),
    ("Snow White: 29 episodes on a 1916 feature", 29, 547, "long", True),
    ("a serial's chapters add up to its record", 12, 240, "serial", False),
    ("Roots: a show's record gives one episode", 8, 587, "show", False),
    ("Captain Z-Ro: a half-hour show", 24, 639, "half", False),
    ("three cuts of one film", 3, 187, "one", False),
    ("a film in its own four parts", 4, 92, "one", False),
    ("no record, no verdict", 12, 290, "none", False),
]
for name, n, total, film, want in CASES:
    got = R.bundle_contradicts_match({"archiveID": "x", "imdbID": film}, {"x": (n, total)}, OMDB)
    assert bool(got) == want, f"{name}: {got}"
assert R._bundle_lengths()["drifters-202605"][0] == 12, "the .ia copies count once"
rej, years = R._load_match_rejects(), R._load_year_corrections()
assert "1srh99" in rej and "Retribution-DT" in rej and years["getter-robo-armageddon-all-episode-raw"] == 1998
it = {"archiveID": "x", "title": "99", "year": 1918, "contentType": "silent-film", "rightsEvidence": "pre_1930"}
R.strip_named_wrong_film(it)
assert it["year"] is None and it["rightsEvidence"] is None, "the film's year goes with the film"
it = {"archiveID": "the-serial-1934", "title": "Serial", "year": 1934}
R.strip_named_wrong_film(it)
assert it["year"] == 1934, "a year the item itself states stays"

LIST = """Shorts with a vibe American Vitagraph Company - The Haunted Hotel (February 23, 1907)
Inkwell Studios: Out of the Inkwell - The Fortune Teller (October 1, 1923)
Walt Disney Productions: Silly Symphony - The Old Mill (November 5, 1937)
Walt Disney Productions: Mickey Mouse - Lonesome Ghosts (December 24, 1937)
Walt Disney Productions: Mickey Mouse - Pluto's Judgment Day (August 31, 1935)
United Productions of America - The Tell-Tale Heart (December 17, 1953)"""
ep = lambda n, t: {"archiveID": f"c@{n}", "title": t, "year": 1907, "runtimeSeconds": 480}
spine = {"title": "Cartoons", "yearStart": 1907, "yearEnd": None, "overview": LIST, "seasons": [{"episodes": [
    ep(1, "The Haunted Hotel"), ep(2, "The Old Mill"), ep(3, "Lonesome Ghosts"),
    ep(4, "Pluto's Judgment Day"), ep(5, "The Tell-Tale Heart")]}]}
assert not CC.compilation_claims([spine], 1931), "the control: one year on every file hides nothing"
B.stamp_years(spine, {})
assert [e["year"] for e in spine["seasons"][0]["episodes"]] == [1907, 1937, 1937, 1935, 1953]
assert spine["yearEnd"] == 1953
assert set(CC.compilation_claims([spine], 1931)) == {"c@2", "c@3", "c@4"}, "renewed, and not UPA's film for MGM's"
assert not B.listed_years("A serial (1934) with Larry Darmour (1932)."), "prose is not a list"
print(f"PASS: {len(CASES)} match cases and a dated compilation")
