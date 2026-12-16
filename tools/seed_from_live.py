#!/usr/bin/env python3
"""Cut the catalog bundled in every app from the LIVE catalog database.

A new install shows this file until its first download. It was built by hand from
a local catalog.json, last on 2026-08-24, so it still served films taken down
since: The Pink Panther, Yojimbo, Dracula (1931). Cut from the live database it
cannot hold a title the live one does not, whatever the rights audit, the
takedown list or the clean-up passes have done in between.

  tools/seed_from_live.py              download the live database, write seed.sqlite
  tools/seed_from_live.py --check      fail if the bundled file serves a title the
                                       live one does not, or is over 14 days old.
                                       Run before every store build.
"""
import argparse
import datetime as dt
import shutil
import sqlite3
import sys
import tempfile
import urllib.request
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SEED = REPO / "ArchiveWatch" / "ArchiveWatch" / "seed.sqlite"
LIVE = "https://github.com/bhwilkoff/Archive-Watch/releases/download/catalog-db/catalog.sqlite.zz"
POPULAR, PER_SHELF, MAX_AGE_DAYS = 1500, 40, 14


def fetch(into):
    out = Path(into) / "live.sqlite"
    inflate = zlib.decompressobj(-15)
    with urllib.request.urlopen(LIVE, timeout=120) as r, open(out, "wb") as f:
        while chunk := r.read(1 << 20):
            f.write(inflate.decompress(chunk))
        f.write(inflate.flush())
    return out


def build(live, out):
    work = Path(str(out) + ".tmp")
    shutil.copyfile(live, work)
    db = sqlite3.connect(work)
    db.execute("PRAGMA journal_mode = OFF")
    db.execute("CREATE TEMP TABLE keep (archiveID TEXT PRIMARY KEY)")
    # Every series card, so the TV page is whole offline; each shelf's leading
    # titles, so Home paints; and the most popular films, for Browse and the hero.
    db.execute("INSERT OR IGNORE INTO keep SELECT archiveID FROM items WHERE contentType = 'tv-series'")
    db.execute("""INSERT OR IGNORE INTO keep SELECT archiveID FROM (
                    SELECT s.archiveID, ROW_NUMBER() OVER (PARTITION BY s.shelfID ORDER BY
                        COALESCE(i.hasRealArtwork, 0) DESC, s.position) n
                    FROM item_shelves s JOIN items i USING(archiveID)
                    WHERE i.contentType != 'tv-episode') WHERE n <= ?""", (PER_SHELF,))
    db.execute("""INSERT OR IGNORE INTO keep SELECT archiveID FROM items
                  WHERE contentType != 'tv-episode' ORDER BY popularityScore DESC LIMIT ?""", (POPULAR,))
    tables = [r[0] for r in db.execute(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'items_fts_%'")]
    for t in tables:
        cols = [c[1] for c in db.execute(f"PRAGMA table_info({t})")]
        if t.startswith("item") and "archiveID" in cols:
            db.execute(f"DELETE FROM {t} WHERE archiveID NOT IN (SELECT archiveID FROM keep)")
    db.execute("DELETE FROM item_aliases WHERE newID NOT IN (SELECT archiveID FROM keep)")
    db.execute("INSERT INTO items_fts(items_fts) VALUES ('optimize')")
    db.execute("UPDATE meta SET value = (SELECT COUNT(*) FROM items) WHERE key = 'itemCount'")
    db.execute("INSERT OR REPLACE INTO meta VALUES ('seedBuiltAt', ?)",
               (dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),))
    db.commit()
    db.execute("VACUUM")
    db.execute("ANALYZE")
    db.commit()
    ok = db.execute("PRAGMA integrity_check").fetchone()[0]
    n = db.execute("SELECT COUNT(*) FROM items").fetchone()[0]
    db.close()
    if ok != "ok" or n < 2000:
        work.unlink()
        sys.exit(f"[seed] refused: integrity {ok}, {n} titles")
    work.replace(out)
    print(f"[seed] {n} titles, {out.stat().st_size / 1e6:.1f} MB")


def check(live, seed):
    db = sqlite3.connect(f"file:{seed}?mode=ro", uri=True)
    db.execute("ATTACH ? AS live", (f"file:{live}?mode=ro",))
    gone = db.execute("""SELECT archiveID, title FROM main.items WHERE archiveID NOT IN
                         (SELECT archiveID FROM live.items) ORDER BY popularityScore DESC""").fetchall()
    merged = {a for a, in db.execute("SELECT oldID FROM live.item_aliases")}
    removed = [g for g in gone if g[0] not in merged]
    row = db.execute("SELECT value FROM meta WHERE key = 'seedBuiltAt'").fetchone()
    age = (dt.datetime.now(dt.timezone.utc) - dt.datetime.fromisoformat(row[0])).days if row else None
    if gone:
        print(f"[seed] {len(gone)} bundled titles are not in the live catalog: "
              f"{len(gone) - len(removed)} merged into another copy, {len(removed)} removed, led by:")
        for a, t in removed[:8]:
            print(f"    {t}  ({a})")
    if age is None or age > MAX_AGE_DAYS:
        print(f"[seed] built {'by the old tool' if age is None else f'{age} days ago'}")
    if gone or age is None or age > MAX_AGE_DAYS:
        print("[seed] run tools/seed_from_live.py and commit the file before building for a store")
        return 1
    print("[seed] every bundled title is live")
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--live", help="a live database already on disk")
    ap.add_argument("--out", default=str(SEED))
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        live = Path(args.live) if args.live else fetch(tmp)
        if args.check:
            return check(live, args.out)
        build(live, Path(args.out))
        return check(live, args.out)


if __name__ == "__main__":
    sys.exit(main())
