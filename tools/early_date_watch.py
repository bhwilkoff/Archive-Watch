#!/usr/bin/env python3
"""Open uploads that claim an early date, with nothing outside to vouch for it,
that no person has looked at. 51 of the first 1,483 were modern: Disney pilots
dated 1900, a 2019 feature dated 1917, Scooby-Doo dated 1928 (2026-12-16).

And uploads MATCHED to an old film whose name does not explain theirs. A match gives
a date, and an old date is what makes a film public domain, so a Garfield DVD stood
as "The Sanitarium" (1910) and a foot-care clip as "Crazy Feet" (1929): 46 of them.

And uploads under a third as long as the film they were matched to, under its own
title: a two-minute NASA video wore "Heart to Heart" (1949). 33 of the first 70 were
another film (2026-12-17); the rest were chapters, reels and cuts.

Look at each one's picture and record. Modern: shared/editorial/false_dates.json,
with the reason. Another film of the same name: match_rejects.json. Either way its id goes in shared/editorial/early_dates_seen.json.

  tools/early_date_watch.py [--summary FILE]
"""
import argparse
import json
import re
import unicodedata
from pathlib import Path
from urllib.parse import unquote

import remediate_catalog as REM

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


# Words an upload's name carries whatever the film is.
NOISE = set("""the and der die das les del los las una une une with for from film movie full complete feature silent
short dvd dvdrip bluray blu ray brrip bdrip webrip rip x264 x265 h264 hevc aac dts mp4 mkv avi mpg mpeg remastered restored
restoration version english eng french german spanish italian subtitles subtitled subs classic old public domain vhs upload
video archive org part reel cinema color colorized edition original audio sound music score comedy drama horror western scan
print high quality starring directed director theatrical 35mm 16mm 8mm bill sprague collection""".split())


def flat(s):
    return "".join(c for c in unicodedata.normalize("NFD", s or "") if not unicodedata.combining(c)).lower()


def unexplained(item):
    """True when the film an upload was matched to says little of what the upload is
    called: no year near the film's in its name, and most of its words are neither in
    the film's titles nor among its people."""
    year, aid = item.get("year"), item["archiveID"]
    name = aid + " " + unquote((item.get("downloadURL") or "").rsplit("/", 1)[-1])
    if not year or any(str(y) in name for y in (year - 1, year, year + 1)):
        return False
    known = [item.get(k) for k in ("title", "canonicalTitle", "originalTitle", "director", "writer")]
    known += (item.get("akaTitles") or []) + [c.get("name") for c in item.get("cast") or []]
    known = re.sub(r"[^a-z0-9]", "", flat(" ".join(str(k) for k in known if k)))
    words = [w for w in re.findall(r"[a-z]+", flat(re.sub(r"([a-z])([A-Z])", r"\1 \2", aid))) if len(w) > 2 and w not in NOISE]
    missing = [w for w in words if w not in known]
    return len(missing) >= 2 and len(missing) * 2 >= len(words)


def misnamed(items, seen):
    return [i for i in items if isinstance(i.get("year"), int) and i["year"] < 1931 and not i.get("excluded")
            and (i.get("tmdbID") or i.get("imdbID")) and "@" not in i["archiveID"]
            and not str(i.get("contentType") or "").startswith("tv-")
            and i["archiveID"] not in seen and unexplained(i)]


def far_shorter(items, seen):
    """Not a chapter, a part or a reel, and under a third of its film's length."""
    out = []
    for i in items:
        if i.get("excluded") or i["archiveID"] in seen or "@" in i["archiveID"] or str(i.get("contentType") or "").startswith("tv-"):
            continue
        own, film = REM._own_runtime(i) or i.get("runtimeSeconds"), REM._matched_runtime(i)
        name = re.sub(r"[_.-]", " ", f"{i.get('title') or ''} {i['archiveID']}")
        if own and film and film >= 1200 and own < film * .34 and not REM._PIECE.search(name):
            out.append(i)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--summary")
    a = ap.parse_args()
    items = json.loads((R / "catalog.json").read_text(encoding="utf-8"))["items"]
    seen = set(json.loads(SEEN.read_text(encoding="utf-8")))
    new = unseen(items, seen)
    lines = [f"{len(new)} open upload(s) with an early date that nobody has looked at"]
    lines += [f"- {i['year']} {i.get('title')} (`{i['archiveID']}`{', color' if i.get('colorMode') == 'color' else ''})" for i in new[:25]]
    odd = misnamed(items, seen)
    lines += ["", f"{len(odd)} upload(s) matched to a film before 1931 that does not explain their name"]
    lines += [f"- {i['year']} {i.get('title')} (`{i['archiveID']}`)" for i in odd[:40]]
    cut = far_shorter(items, seen)
    lines += ["", f"{len(cut)} upload(s) under a third as long as the film they are matched to"]
    lines += [f"- {i['year']} {i.get('title')} (`{i['archiveID']}`)" for i in cut[:40]]
    print("\n".join(lines))
    if a.summary:
        with open(a.summary, "a", encoding="utf-8") as f:
            f.write("\n### Early dates\n" + "\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
