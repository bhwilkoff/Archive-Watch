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
from drop_hidden_site_files import REASONS

REPO = Path(__file__).resolve().parent.parent
MOST = 0.05


def withheld(it) -> bool:
    return bool(it.get("searchOnly") or (it.get("excluded") and it.get("excludedReason") in REASONS))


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
    ids = {it["archiveID"] for it in items if withheld(it)}
    db = sqlite3.connect(args.db)
    print(f"[withhold] {len(ids)} hidden titles; films removed: {withhold(db, ids)}")
    db.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
