#!/usr/bin/env python3
"""A false early date does not make a modern video public domain by age."""
import json
from pathlib import Path

import audit_rights as A
import early_date_watch as W

E = Path(__file__).resolve().parent.parent / "shared" / "editorial"
pilot = {"archiveID": "penn-zero-part-time-hero-pilot", "year": 1900, "title": "Penn Zero: Part-Time Hero Pilot",
         "contentType": "short-film", "collections": ["opensource_movies"]}
assert A.bucket(pilot) == ("false_date_modern", "hide") and "false_date_modern" in A.HIDE_BUCKETS
assert A.bucket({**pilot, "archiveID": "a-real-1900-film"})[1] == "keep", "control: the date alone still keeps"
listed, seen = A.false_dates(), set(json.loads((E / "early_dates_seen.json").read_text()))
assert all(isinstance(v, str) and len(v) > 8 for v in listed.values()), "each entry says why"
new = {**pilot, "archiveID": "new-upload"}
assert W.unseen([new, pilot, {**new, "imdbID": "tt1"}, {**new, "year": 1999}, {**new, "collections": ["prelinger"]},
                 {**new, "excluded": True}], seen | {pilot["archiveID"]}) == [new]
print(f"PASS: {len(listed)} false dates, {len(seen)} looked at")

# A match is an identity only if it explains the upload's own name.
import early_date_watch as W  # noqa: E402
up = lambda aid, title, year, **k: {"archiveID": aid, "title": title, "year": year, "tmdbID": 1, "downloadURL": f"https://x/{aid}/a.mp4", **k}  # noqa: E731
wrong = [up("garfield-the-movie-sampler-dvd-from-skippy-sanitarium", "The Sanitarium", 1910),
         up("6ReasonsYourFeetArePeelingLikeCrazy", "Crazy Feet", 1929), up("bear-in-the-big-blue-house-dance-fever", "Big Pal", 1925)]
right = [up("TheGeneral_201505", "The General", 1926), up("SilentHeroes1913--Dir.ByThomasInce", "Silent Heroes", 1913),
         up("THESPOILERSWilliamFarnumTomSantschi", "The Spoilers", 1914, cast=[{"name": "William Farnum"}, {"name": "Tom Santschi"}]),
         up("MyMovie_20190211", "The Man Without Desire", 1923)]
assert W.misnamed(wrong + right, set()) == wrong, [i["archiveID"] for i in W.misnamed(wrong + right, set())]
assert W.misnamed(wrong, {i["archiveID"] for i in wrong}) == []
import build_sqlite as B  # noqa: E402
assert B._is_adult({"title": "Makoshake Cowgirl Fuck Pov"}) and not any(B._is_adult({"title": t}) for t in (
    "The Pornographers", "The Naked Island", "Addams Cum Laude", "Sex Hygiene", "Ride 'em, Cowgirl"))
print("PASS: a match that does not explain the upload is listed")

W.REM._omdb_cache = lambda: {"tt1": {"runtime_min": 80}}
cut = {"archiveID": "SailingAlong", "title": "Sailing Along", "year": 1938, "imdbID": "tt1", "runtimeSeconds": 660}
assert W.far_shorter([cut, {**cut, "runtimeSeconds": 4700}, {**cut, "archiveID": "serial_chapter_1"},
                      {**cut, "imdbID": "tt2"}], set()) == [cut]
print("PASS: a file far shorter than its film is listed, a chapter is not")

# A match re-dated by hand was another film: its director, cast and QID go with it.
import contextlib, io  # noqa: E402, E401
redated = {"archiveID": "cyclone-of-the-saddle", "title": "Cyclone Of The Saddle", "year": 1925, "imdbID": "tt0159715",
           "director": "Richard Thorpe", "wikidataQID": "Q1", "cast": [{"name": "Jay Wilsey"}], "contentType": "feature-film"}
with contextlib.redirect_stdout(io.StringIO()):
    W.REM.remediate([redated])
assert (redated["year"], redated.get("director"), redated.get("wikidataQID"), redated.get("cast")) == (1935, None, None, []), redated
print("PASS: a re-dated match loses the other film's credits")
