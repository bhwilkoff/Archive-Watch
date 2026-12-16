#!/usr/bin/env python3
"""What the apps are about to serve, checked for titles that are not titles.

The rules in uploader_titles know the habits seen so far. This reads the BUILT
database at every publish and counts what still looks like an uploader's, so a
new habit in next month's uploads is reported instead of found by a viewer
(owner, 2026-12-16: "solving for them in the future via our pipelines"). It
warns and never fails: a title is not a reason to hold back a publish.

  tools/audit_served_titles.py catalog.sqlite [--summary FILE]
"""
import argparse
import re
import sqlite3
import sys

import uploader_titles as U

CLASSES = [
    ("space at an end", lambda t: t != t.strip()),
    ("shouted", U.is_shouted),
    ("file name", lambda t: bool(re.search(r"\.(mp4|avi|mkv|mov|mpe?g|wmv|mxf|iso)\b|\w_\w|^\S+-\S+-\S+-\S+$", t, re.I))),
    ("rip or quality words", lambda t: bool(re.search(
        r"\b(2160p|1080p|720p|576p|480p|x26[45]|dvdrip|bdrip|brrip|webrip|blu-?ray|full movie|free download)\b", t, re.I))),
    ("stock or asset number", lambda t: bool(re.search(r"\s[A-Za-z]{0,2}\d{5,}[a-z]?$", t))
        and not re.match(r"(Home Movies?|Prelinger Archives)\b", t)),
    ("lone quotation mark", lambda t: t.count('"') % 2 == 1 or t.count("“") != t.count("”")),
    ("unclosed bracket", lambda t: t.count("(") != t.count(")") or t.count("[") != t.count("]")),
    ("acronym cased as a word", lambda t: bool(re.search(r"\b(Wwii?|Nasa|Uss|Usaf|Ussr|Nbc|Cbs|Fbi|Us Navy|Us Army)\b", t))),
    ("no letters", lambda t: not re.search(r"[^\W\d_]", t) and not re.fullmatch(r"[\d\W]{1,9}", t)),
    ("web address or handle", lambda t: bool(re.search(r"https?://|www\.|\.com\b|@\w", t))),
]


def audit(rows):
    """{class: [(title, id)]}; a title counts under the first class it matches."""
    out = {name: [] for name, _ in CLASSES}
    for aid, title in rows:
        for name, test in CLASSES:
            if test(title or ""):
                out[name].append((title, aid))
                break
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("db")
    ap.add_argument("--summary", help="append a table to this file (GITHUB_STEP_SUMMARY)")
    ap.add_argument("--warn-at", type=int, default=25, help="a class this size is worth a rule")
    a = ap.parse_args()
    db = sqlite3.connect(f"file:{a.db}?mode=ro", uri=True)
    rows = db.execute("SELECT archiveID, title FROM items").fetchall()
    found = audit(rows)
    lines = [f"### Titles that still look like an uploader's ({sum(map(len, found.values()))} of {len(rows):,})", "",
             "| Kind | Titles | For example |", "|---|---|---|"]
    for name, hits in found.items():
        example = hits[0][0][:80].replace("|", "/") if hits else ""
        lines.append(f"| {name} | {len(hits)} | {example} |")
        if len(hits) >= a.warn_at:
            print(f"::warning::{len(hits)} served titles: {name}, e.g. {example!r} ({hits[0][1]})")
    print("\n".join(lines))
    if a.summary:
        with open(a.summary, "a", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    sys.exit(main())
