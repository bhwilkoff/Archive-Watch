#!/usr/bin/env python3
"""The macOS Creation Studio's two indexes hold no row of a film the catalog hides
for what it is, nor of a film kept for title search only (Decision 210).

clips.sqlite (the stock-shot browser) and subtitle.sqlite (spoken lines) only ever
grow, and the app reads them without asking the catalog, so a film hidden after it
was indexed went on offering its shots. Run between the restore and
sqlite_publish_guard's snapshot, so the guard still catches every other loss. A
title that returns is indexed again by the next run. Refuses to take more than
MOST of the films, which is a broken catalog and not a decision.

    python3 tools/withhold_index_rows.py clips.sqlite [--catalog catalog.json]
"""
import argparse
import json
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import remediate_catalog as R
import takedown_lib as T
from drop_hidden_site_files import REASONS

REPO = Path(__file__).resolve().parent.parent
MOST = 0.05


def withheld(it) -> bool:
    """An item hidden first for something else ("not a film") is read again: the index
    was made from every upload, and a Bosko reel hidden that way was still in it. Such
    a reel is often typed "tv-special", so its names are read as a cartoon's are; its
    tags are not, because on live action they sit on films about racism."""
    as_cartoon = it if it.get("contentType") == "animation" else \
        {**it, "contentType": "animation", "keywords": [], "subjects": []}
    return bool(it.get("searchOnly") or (it.get("excluded") and (
        it.get("excludedReason") in REASONS or R.slur_in_title(it) or R.racist_film(as_cartoon))))


def episodes_of_hidden_series(items, repo=REPO) -> set:
    """The uploads of a series hidden as racist. They are not catalog items, so its
    card is the only thing that says so (Decision 211)."""
    out = set()
    for slug in T.hidden_series_slugs([i for i in items if i.get("excludedReason") == "racist_film"]):
        f = Path(repo) / "series" / f"{slug}.json"
        if f.exists():
            spine = json.loads(f.read_text(encoding="utf-8"))
            out |= {T.item_of(e.get("archiveID")) for s in spine["seasons"] for e in s["episodes"]}
    return out


def withhold(db, ids) -> dict:
    """Delete every row of `ids` from each table that names an archiveID."""
    out = {}
    for (t,) in db.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall():
        if "archiveID" not in [c[1] for c in db.execute(f'PRAGMA table_info("{t}")')]:
            continue
        have = {r[0] for r in db.execute(f'SELECT DISTINCT archiveID FROM "{t}"')}
        gone = have & ids
        if len(gone) > max(MOST * len(have), 10):
            raise SystemExit(f"::error::{len(gone)} of {len(have)} films in {t} would go; "
                             "that is a broken catalog. Nothing was removed.")
        out[t] = gone
    for t, gone in out.items():
        db.executemany(f'DELETE FROM "{t}" WHERE archiveID = ?', [(a,) for a in gone])
    db.commit()
    return {t: len(g) for t, g in out.items()}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("db")
    ap.add_argument("--catalog", default=str(REPO / "catalog.json"))
    args = ap.parse_args()
    if not Path(args.db).exists():
        print("[withhold] no index restored; nothing to do")
        return 0
    cat = json.loads(Path(args.catalog).read_text(encoding="utf-8"))
    items = cat["items"] if isinstance(cat, dict) else cat
    ids = {it["archiveID"] for it in items if withheld(it)} | episodes_of_hidden_series(items)
    db = sqlite3.connect(args.db)
    print(f"[withhold] {len(ids)} hidden titles; films removed: {withhold(db, ids)}")
    db.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
