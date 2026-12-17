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
