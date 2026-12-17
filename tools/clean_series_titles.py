#!/usr/bin/env python3
"""Run the uploader-title rules over television's own files.

Films pass through remediate_catalog at every publish. A show's page reads
series/{slug}.json, which the TV builders write from archive.org and TVmaze and
no cleaner ever read. Runs in tv-canonical after the builders and before the
commit, so a show found next week is cleaned the day it arrives. Idempotent.

  tools/clean_series_titles.py [--dry-run]
"""
import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

import fold_episodes
import uploader_titles as U

SERIES = Path(__file__).resolve().parent.parent / "series"
REJECTS = SERIES.parent / "shared" / "editorial" / "image_rejects.json"
ALIASES = SERIES.parent / "shared" / "editorial" / "episode_aliases.json"

# What an uploader adds to a SHOW's name: the season it is ("Thriller S01", "Way Out –
# Season 1", "Baretta Season 3;") or where it stood in their list ("5. Microbes & Men").
_SEASON = re.compile(r"\s*[-–—:,]?\s+(?:S\d{1,2}|Season\s+\d{1,2})\s*;?$", re.I)
_PLACE = re.compile(r"^(?:\d{1,2}\.|Series \d{1,2} [-–—])\s+(?=[A-Z])")


def show_title(t, alone=True):
    """A show's name without those. With another show of the same name in the files the
    season stays: two seasons filed as two shows still have to be told apart."""
    c = _PLACE.sub("", t)
    return ((_SEASON.sub("", c) if alone else c).strip()) or t


def drop_rejected_stills(d, rejects):
    """Clear the pictures a person has named as wrong for this show."""
    bad = ((rejects.get(f"series:{d.get('seriesID')}") or {}).get("url") or "").rsplit("/", 1)[-1]
    n = 0
    for e in [e for s in d.get("seasons") or [] for e in s.get("episodes") or []] if bad else []:
        if (e.get("stillURL") or "").endswith(bad):
            e["stillURL"] = None
            n += 1
    return n


def clean_spine(d):
    """Clean a spine in place -> how many titles changed. Its id and file name,
    which links and favorites carry, never change with them."""
    n = 0
    for row in [d] + [e for s in d.get("seasons") or [] for e in s.get("episodes") or []]:
        t = row.get("title")
        if t and (c := U.clean(t, {"archiveID": row.get("archiveID")})) != t:
            row["title"] = c
            n += 1
    return n


def bundle_pictures(d, scanned, still):
    """An episode that is a file of a whole-series item shows a frame of that file,
    from the list the scan keeps (`still` is build_bundle_series._still)."""
    n = 0
    for e in [e for s in d.get("seasons") or [] for e in s.get("episodes") or []]:
        item, _, token = (e.get("archiveID") or "").partition("@")
        name = (e.get("videoFile") or {}).get("name")
        if token and name and not e.get("stillURL") and (u := still((scanned.get(item) or {}).get("files") or [], item, name)):
            e["stillURL"] = u
            n += 1
    return n


def own_pictures(d):
    """An episode that is an archive.org item of its own shows a frame of itself when it has
    no picture or wears the one its neighbors wear. Lock-Up had one picture on 73 episodes."""
    eps = [e for s in d.get("seasons") or [] for e in s.get("episodes") or [] if e.get("archiveID")]
    worn, items = Counter(e.get("stillURL") for e in eps), Counter(e["archiveID"] for e in eps)
    n = 0
    for e in eps:
        a, u = e["archiveID"], e.get("stillURL")
        if "@" not in a and items[a] == 1 and (not u or worn[u] > 1):
            e["stillURL"] = f"https://archive.org/services/img/{a}"
            n += 1
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    dry = ap.parse_args().dry_run
    total = files = 0
    import build_bundle_series as BUNDLE  # needs `requests`, which the tests of this file do not
    scanned = BUNDLE.load_cache()
    rejects = json.loads(REJECTS.read_text(encoding="utf-8"))
    aliases = json.loads(ALIASES.read_text(encoding="utf-8")) if ALIASES.exists() else {}
    spines = {f: f.read_text(encoding="utf-8") for f in sorted(SERIES.glob("*.json"))}
    names = {f: (json.loads(raw).get("title") or "") for f, raw in spines.items()}
    bare = [show_title(t).casefold() for t in names.values()]
    for f, raw in spines.items():
        d = json.loads(raw)
        n = clean_spine(d) + sum(fold_episodes.fold(d, aliases)) + drop_rejected_stills(d, rejects) + own_pictures(d) + bundle_pictures(d, scanned, BUNDLE._still)
        t = d.get("title") or ""
        if (c := show_title(t, alone=bare.count(show_title(t).casefold()) == 1)) != t:
            d["title"], n = c, n + 1
        if n:
            total, files = total + n, files + 1
            if not dry:
                indent = None if "\n" not in raw.strip() else 2 if raw.startswith('{\n  "') else 1
                f.write_text(json.dumps(d, ensure_ascii=False, indent=indent) + ("\n" if raw.endswith("\n") else ""),
                             encoding="utf-8")
    if not dry:
        ALIASES.write_text(json.dumps(aliases, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(f"[series-titles] {'would clean' if dry else 'cleaned'} {total} title(s), picture(s) and doubled episode(s) in {files} file(s)")


if __name__ == "__main__":
    sys.exit(main())
