#!/usr/bin/env python3
"""Open uploads that claim an early date, with nothing outside to vouch for it,
that no person has looked at. 51 of the first 1,483 were modern: Disney pilots
dated 1900, a 2019 feature dated 1917, Scooby-Doo dated 1928 (2026-12-16).

Look at each one's picture and record. Modern: shared/editorial/false_dates.json,
with the reason. Either way its id goes in shared/editorial/early_dates_seen.json.

  tools/early_date_watch.py [--summary FILE]
"""
import argparse
import json
from pathlib import Path

R = Path(__file__).resolve().parent.parent
SEEN = R / "shared" / "editorial" / "early_dates_seen.json"
OPEN = {"opensource_movies", "community_video", "community", "communityvideo", "opensource"}


def unseen(items, seen):
    out = []
    for i in items:
        cols = {c.lower() for c in i.get("collections") or []}
        if (isinstance(i.get("year"), int) and i["year"] < 1965 and not i.get("excluded")
                and i.get("contentType") not in ("tv-series", "tv-episode", "tv-special")
                and not any(i.get(k) for k in ("imdbID", "tmdbID", "wikidataQID"))
                and cols & OPEN and i["archiveID"] not in seen):
            out.append(i)
    return sorted(out, key=lambda i: (i.get("colorMode") != "color", i["year"]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--summary")
    a = ap.parse_args()
    new = unseen(json.loads((R / "catalog.json").read_text(encoding="utf-8"))["items"],
                 set(json.loads(SEEN.read_text(encoding="utf-8"))))
    lines = [f"{len(new)} open upload(s) with an early date that nobody has looked at"]
    lines += [f"- {i['year']} {i.get('title')} (`{i['archiveID']}`{', color' if i.get('colorMode') == 'color' else ''})" for i in new[:25]]
    print("\n".join(lines))
    if a.summary:
        with open(a.summary, "a", encoding="utf-8") as f:
            f.write("\n### Early dates\n" + "\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
