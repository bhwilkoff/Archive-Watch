#!/usr/bin/env python3
"""A genre has one name everywhere, so a filter shows all of it (2026-12-16)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import genre_names as G  # noqa: E402
import remediate_catalog as R  # noqa: E402

CANON = [("Sci-Fi", "Science Fiction"), ("Science-Fiction", "Science Fiction"),
         ("science fiction film", "Science Fiction"), ("drama film", "Drama"),
         ("musical film", "Musical"), ("film noir", "Film Noir"), ("Music", "Music"),
         # subgenres are not collapsed into their parent
         ("comedy drama", "comedy drama"), ("heist film", "heist film")]
fails = [(g, G.canon(g), want) for g, want in CANON if G.canon(g) != want]
if G.canon_list(["Sci-Fi", "Drama", "Science-Fiction"]) != ["Science Fiction", "Drama"]:
    fails.append("duplicates survive")
if [g for g in ("Short", "silent film", "TV Movie") if not G.is_form(g)] or G.is_form("Drama"):
    fails.append("forms")
# Our own subject map was the writer of "Sci-Fi".
if "Science Fiction" not in R.genres_from_subjects({"title": "Untitled", "subjects": ["sci-fi"]}):
    fails.append("subject map")
for value in {v for _, v in R._SUBJECT_GENRES}:
    if G.canon(value) != value:
        fails.append(f"subject map writes {value!r}, the catalog calls it {G.canon(value)!r}")
print("FAIL" if fails else "ok", fails)
sys.exit(bool(fails))
