#!/usr/bin/env python3
"""The stars first, as TMDb bills them.

His Girl Friday listed eight extras and neither Cary Grant nor Rosalind Russell
(2026-12-17): an early pass kept twenty names in no order and numbered them as if
it were the billing. 350 of 9,649 films lacked one of their top two stars.

The first ten of TMDb's credits replace an item's cast only when that cast shows it
is the same film: three of the names we hold (Decision 125), or half of them, are
in TMDb's full list.
Anything else is reported, because it is a wrong match or an uploader's own credits.

    python3 tools/cast_billing.py            # report
    python3 tools/cast_billing.py --apply    # write ./catalog.json (fetch it first)
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import json
import re
import sys
import unicodedata
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
REPO = Path(__file__).resolve().parent.parent
KEEP = 10


def norm(name):
    flat = unicodedata.normalize("NFD", name or "")
    return re.sub(r"[^a-z0-9]", "", "".join(c for c in flat if not unicodedata.combining(c)).lower())


def billed(ours, theirs):
    """(the cast to hold, None) or (None, why not). `theirs` is TMDb's credits.cast."""
    if not theirs:
        return None, "no credits"
    rows = sorted((c for c in theirs if c.get("name")), key=lambda c: c.get("order", 999))
    known = {norm(c["name"]) for c in rows}
    held = {norm(c.get("name")): c for c in ours}
    same = sum(1 for n in held if n in known)
    if same < 3 and same * 2 < len(held):
        return None, "a different cast"
    out = []
    for i, c in enumerate(rows[:KEEP]):
        had = held.get(norm(c["name"]), {})
        out.append({"name": c["name"], "character": c.get("character") or had.get("character") or None, "order": i,
                    "profilePath": c.get("profile_path") or had.get("profilePath"), "tmdbPersonID": c.get("id")})
    if [norm(c["name"]) for c in out] == [norm(c.get("name")) for c in ours[:len(out)]] and len(ours) <= len(out):
        return None, "already so"
    return out, None


def main():
    import requests
    import tmdb_lib as T
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--catalog", type=Path, default=REPO / "catalog.json")
    ap.add_argument("--max", type=int, default=0)
    a = ap.parse_args()
    token = T.load_tmdb_token(REPO / "Secrets.xcconfig")
    if not token:
        sys.exit("no TMDb token")
    cat = json.loads(a.catalog.read_text())
    items = [it for it in cat["items"] if it.get("tmdbID") and it.get("cast")
             and (it.get("contentType") or "") not in ("tv-series", "tv-episode")]
    if a.max:
        items = items[:a.max]
    session = requests.Session()

    def credits(tid):
        for _ in range(3):
            r = session.get(f"{T.TMDB_API}/movie/{tid}/credits", headers=T._headers(token), timeout=20)
            if r.status_code != 429:
                return r.json().get("cast") if r.ok else (r.status_code if r.status_code in (401, 403) else None)
        return None

    ids = list(dict.fromkeys(it["tmdbID"] for it in items))
    with cf.ThreadPoolExecutor(8) as ex:
        got = dict(zip(ids, ex.map(credits, ids)))
    answered = sum(1 for v in got.values() if isinstance(v, list))
    # A refused sign-in answers every film with nothing; that is not a clean bill.
    if any(v in (401, 403) for v in got.values()) or answered < len(ids) * 0.8:
        sys.exit(f"TMDb answered {answered} of {len(ids)}; nothing changed")
    changed, odd, starless = 0, [], 0
    for it in items:
        cast = got.get(it["tmdbID"])
        new, why = billed(it["cast"], cast if isinstance(cast, list) else None)
        if new:
            had = {norm(c.get("name")) for c in it["cast"]}
            if any(norm(c["name"]) not in had for c in new[:2]):
                starless += 1
                print(f"  {it['archiveID']}: now {', '.join(c['name'] for c in new[:2])}")
            it["cast"] = new
            changed += 1
        elif why == "a different cast":
            odd.append(f"{it['archiveID']} ({it.get('title')}): {', '.join(str(c.get('name')) for c in it['cast'][:3])}"
                       f" | TMDb {it['tmdbID']}: {', '.join(c['name'] for c in cast[:3])}")
    print(f"[billing] {len(items)} films, {changed} casts rewritten ({starless} had lacked a top-two star), "
          f"{len(odd)} held back as a different cast")
    for line in odd[:40]:
        print("  held back:", line)
    if a.apply and changed:
        a.catalog.write_text(json.dumps(cat, ensure_ascii=False), encoding="utf-8")
        print("[billing] wrote", a.catalog.name)


if __name__ == "__main__":
    main()
