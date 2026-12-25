#!/usr/bin/env python3
"""
ingest_candidates.py — turn discovered PD candidates into catalog items.

Drains shared/editorial/discovery_candidates.json (produced by
tools/discover_wikidata_pd.py) a daily-capped batch at a time. For each
candidate it:

  1. Fetches live Archive metadata for the candidate's Internet Archive ID
     and picks the best playable video derivative. (Many Wikidata IA IDs
     are stale/renamed/darkened — those are marked status="no_video" and
     skipped, never retried.)
  2. Builds a normalized catalog item (same schema the JS builder emits),
     classifying content type from collections/subjects/runtime.
  3. Enriches via OMDb (poster + rich fields) when the candidate has an
     IMDb ID, using the shared tools/omdb_lib.py.
  4. Appends it to BOTH catalogs (full + bundled seed) and marks the
     candidate status="ingested".

Idempotent: an already-ingested archiveID is never added twice. Rights:
only candidates with rightsConfidence=="high" are ingested by default
(genuinely PD by flag or age) — low-confidence ones (incidental recent
uploads) are left in the queue unless --include-low-confidence.

Usage:
    python tools/ingest_candidates.py --max-items 40
    python tools/ingest_candidates.py --max-items 5 --dry-run
"""

import argparse
import concurrent.futures as cf
import datetime as dt
import json
import re
import sys
import threading
import time
from pathlib import Path

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent))
import omdb_lib as L  # noqa: E402
import archive_lib as A  # noqa: E402
import audit_rights as AR  # noqa: E402  (the confirm pass's own evidence)
from content_type import classify  # noqa: E402  (shared, dependency-free)

REPO = Path(__file__).resolve().parent.parent
FULL_CATALOG = REPO / "catalog.json"
SEED_CATALOG = REPO / "ArchiveWatch" / "ArchiveWatch" / "catalog.json"
CANDIDATES   = REPO / "shared" / "editorial" / "discovery_candidates.json"
CACHE_PATH   = REPO / "shared" / "editorial" / "omdb_cache.json"
SECRETS_PATH = REPO / "Secrets.xcconfig"

ARCHIVE_DL = A.ARCHIVE_DL

# Archive helpers now live in archive_lib (shared with backfill_tv_episodes).
archive_meta = A.archive_meta
pick_video = A.pick_video


def load_json(p):
    return json.loads(p.read_text(encoding="utf-8"))

def dump_json(p, data):
    tmp = p.with_suffix(p.suffix + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(p)


def as_list(v):
    if v is None:
        return []
    return v if isinstance(v, list) else [v]


_MODERN_TITLE_RE = re.compile(
    r"[\U0001D400-\U0001D7FF\U0001F300-\U0001FAFF]|\bfeat\.?\s|\bft\.\s"
    r"|\b60\s?fps\b|\b(19[89]\d|20[0-3]\d)\b", re.I)


# A modern year that belongs to an EDITION, not the film: "Buster Keaton
# Short Films Collection (2011)", "Masters of Cinema (2008)", "1994
# Restoration", "Riedizione 2021". The first nightly hold list (2026-09-25)
# held three copies of Keaton's The Love Nest (1923) on exactly this.
_EDITION_WORDS = re.compile(
    r"\b(collection|masters of cinema|criterion|kino|edition|restor\w*|remaster\w*"
    r"|riedizione|blu-?ray|dvd|reconstruct\w*)\b", re.I)
_MODERN_YEAR = re.compile(r"\b(19[89]\d|20[0-3]\d)\b")


_OPEN_UPLOADS = ("opensource_movies", "community", "folksoundomy", "musicvideobin")


def _placeholder_year(item, md, cand):
    """1900/1901 from the uploader's own date, with no Wikidata year, no IMDb
    id and no year in the title or identifier to back it, on an item in the
    open-upload collections."""
    if item.get("year") not in (1900, 1901) or cand.get("year") or cand.get("imdbID"):
        return False
    if re.search(r"(?<!\d)190[01](?!\d)", f"{item.get('archiveID', '')} {item.get('title') or ''}"):
        return False
    colls = " ".join(as_list(md.get("collection"))).lower()
    return any(c in colls for c in _OPEN_UPLOADS)


def _suspect_age_title(title):
    if not _MODERN_TITLE_RE.search(title):
        return False
    # Emoji / fancy text, "feat.", 60 fps hold regardless; a modern year
    # alone does not when the title is describing an edition of the film.
    stripped = _MODERN_YEAR.sub("", title)
    if _MODERN_TITLE_RE.search(stripped):
        return True
    return not _EDITION_WORDS.search(title)


def build_item(cand, meta, session, omdb_key, omdb_cache, now):
    """Construct a catalog item from Archive metadata + candidate, enriched
    via OMDb. Returns (item, reason) — item is None with a reason string
    when the candidate can't be ingested."""
    md = meta.get("metadata", {})
    files = meta.get("files", [])
    iaid = cand["iaid"]

    if md.get("mediatype") not in (None, "movies", "video"):
        return None, "not_video_mediatype"

    # A film a person identified on the upload itself (Decision 205): its name,
    # year and file are theirs, not the uploader's.
    read = isinstance(cand.get("heldForYear"), int)
    _t = cand["title"] if read else md.get("title")
    if read and cand.get("file"):
        files = [f for f in files if f.get("name") == cand["file"]]
    vf = pick_video(files, _t[0] if isinstance(_t, list) and _t else _t if isinstance(_t, str) else None)
    if not vf:
        return None, "no_video"

    collections = [c.lower() for c in as_list(md.get("collection"))]
    if A.is_adult(collections):
        return None, "adult_collection"

    subjects = as_list(md.get("subject"))
    title = (cand["title"] if read else md.get("title")) or cand.get("title") or iaid
    # archive.org sometimes returns a LIST for title; one such item at the
    # head of the oldest-first queue crashed a whole night's ingest
    # (2026-09-25, run 36093064909: TypeError in the year regex, 0 ingested).
    if isinstance(title, list):
        title = next((t for t in title if isinstance(t, str) and t.strip()), None) or iaid
    title = str(title)

    # Year: Archive metadata.year, the candidate's Wikidata year, or a year in
    # the title. Deliberately NOT metadata.date — that's frequently the upload/
    # publication date, which leaked modern years (e.g. 2026) onto old films.
    # remediate_catalog.py is the safety net for anything that still slips.
    year = None
    title_yr = re.search(r"\b(18[7-9]\d|19\d\d|20[0-2]\d)\b", title or "")
    for src in (cand["heldForYear"] if read else None, md.get("year"), cand.get("year"),
                title_yr.group(1) if title_yr else None):
        if src:
            m = re.search(r"(\d{4})", str(src))
            if m:
                year = int(m.group(1))
                break

    runtime_sec = None
    rt = vf.get("length")  # "HH:MM:SS" or seconds
    if rt:
        parts = str(rt).split(":")
        try:
            if len(parts) == 3:
                runtime_sec = int(parts[0]) * 3600 + int(parts[1]) * 60 + int(float(parts[2]))
            elif len(parts) == 2:
                runtime_sec = int(parts[0]) * 60 + int(float(parts[1]))
            else:
                runtime_sec = int(float(parts[0]))
        except ValueError:
            runtime_sec = None

    download_url = A.download_url(iaid, vf["name"])

    # Commercials carry a synthetic "aw_commercials" collection so the app's
    # Commercials collection card + byCollection query group them regardless of
    # which Archive collection they actually live in (prelinger, opensource_movies…).
    collections_out = as_list(md.get("collection"))
    hint = cand.get("contentTypeHint")
    if hint == "commercial" and "aw_commercials" not in [c.lower() for c in collections_out]:
        collections_out = collections_out + ["aw_commercials"]
    content_type = hint or classify(collections, subjects, runtime_sec, year)

    item = {
        "archiveID": iaid,
        "title": title,
        "year": year,
        "decade": (year // 10 * 10) if year else None,
        "runtimeSeconds": runtime_sec,
        "synopsis": (md.get("description") or None),
        "collections": collections_out,
        "subjects": subjects[:25] if isinstance(subjects, list) else [],
        "mediatype": md.get("mediatype") or "movies",
        "language": (as_list(md.get("language")) or [None])[0],
        "imdbID": cand.get("imdbID"),
        "tmdbID": None,
        "wikidataQID": cand.get("wikidataQID"),
        "tvmazeID": None,
        "videoFile": {
            "name": vf["name"],
            "format": vf.get("format") or "",
            "sizeBytes": int(vf.get("size") or 0),
            "tier": 1,
        },
        "downloadURL": download_url,
        "posterURL": "https://archive.org/services/img/" + iaid,
        "backdropURL": None,
        "hasRealArtwork": False,
        "artworkSource": "archive",
        "contentType": content_type,
        "genres": [],
        "countries": as_list(md.get("country")),
        "cast": [],
        "director": (as_list(md.get("director")) or [None])[0],
        "producer": (as_list(md.get("producer")) or [None])[0],
        "seriesName": None,
        "network": None,
        "enrichmentTier": "archiveOnly",
        "shelves": [],
        "rightsStatus": "public_domain" if cand.get("rightsConfidence") == "high" else "unknown",
        "qualityScore": None,
        "popularityScore": None,
        "bestSourceType": "archive_org",
        "isSilentFilm": (year is not None and year < 1928),
        "discoverySource": cand.get("source") or "wikidata",
    }

    if read:
        # Hidden from the first write; audit_rights lifts it on January 1.
        item.update(heldForYear=cand["heldForYear"], excluded=True,
                    yearSource="agent-reviewed", titleSource="agent-reviewed")

    # CONFIRMED AT INGEST. The rights audit hides a modern (1978+) title only
    # once `rightsConfirmed` says its archive licence and date were read; until
    # then it is `modern_copyright_unconfirmed` and VISIBLE, which lasted until
    # the next day's --confirm run. We hold that very metadata object now, so
    # stamp what --confirm would, and the same night's publish-db --apply
    # judges the item fully. Mattered little at 18 ingests a night; at the
    # sweep's ~750 (2026-09-24) it would have shown hundreds of modern films.
    #
    # Only for the buckets the confirm pass itself targets: stamping a licence
    # on everything rescued 2006-2011 commercials the owner's cutoff hides.
    if AR.bucket(item)[0] in AR.NEED_CONFIRM:
        lic, ayr, aimdb = AR.confirm_fields(md)
        item["rightsConfirmed"] = True
        if lic:
            item["archiveLicense"] = lic
        if isinstance(ayr, int):
            item["archiveDate"] = ayr
        if aimdb and not item.get("imdbID"):
            item["archiveImdb"] = aimdb
    # HELD, NOT INGESTED: a modern work whose only claim to stay is the
    # uploader's licence. license_rescues keeps it while it has no IMDb votes,
    # and a fresh ingest never has any — so every pirated studio upload with a
    # CC tag passed (a 52-item trial: A Better Tomorrow, Hard Boiled, Police
    # Story, Taxi Driver). Decision 114: a bare CC claim rescues nothing. The
    # candidate keeps this status for review rather than vanishing.
    b = AR.bucket(item)[0]
    if b == "uploader_licence_only":     # the audit's own verdict (owner, 2026-09-25)
        return None, "held_modern_license"
    # HELD, NOT INGESTED: public domain BY AGE resting on an uploader's year
    # that the title contradicts. The audit trusts the year, so a 2015 music
    # video tagged 1919 ("ME! ME! ME! Daoko (feat Teddy Loid) (1080p 60fps)")
    # and emoji-titled compilations came out safe_pd_age. Unicode fancy text
    # or pictographs, "feat.", 60 fps, or a 1980+ year in the title. Measured
    # 2026-09-24: 204 of 8,220 pre-1928 archive items would hold (community TV
    # tapes, restoration-credit clips, AI-colourised footage, and a few real
    # restorations naming their year — review those), 0 of 573 1928-30
    # candidates. "1080p" alone is NOT a marker: restorations use it.
    if b == "safe_pd_age" and _suspect_age_title(item.get("title") or ""):
        return None, "held_suspect_year"
    # HELD, NOT INGESTED: the turn of the century as a placeholder. Uploaders
    # to the open collections set date 1900 or 1901 on anything (2026-09-29:
    # Disney's 2011 Jake and the Never Land Pirates pilot, an Enya album, a
    # Gladiator clip, a 2020 recitation), and that year alone made each one
    # public domain BY AGE and typed it silent-film. Nothing but the uploader
    # vouches for it, so it waits for review with the rest of the holds.
    if b == "safe_pd_age" and _placeholder_year(item, md, cand):
        return None, "held_placeholder_year"

    # OMDb enrichment (poster + rich fields) when we have an IMDb ID.
    imdb = cand.get("imdbID")
    if imdb and omdb_key:
        entry = omdb_cache["entries"].get(imdb)
        rec = None
        if entry and not entry.get("error") and int(entry.get("schema", 1)) >= L.CACHE_SCHEMA_VERSION:
            rec = {k: entry.get(k) for k in
                   ("poster_url", "imdb_rating", "imdb_votes", "content_rating", "plot", "runtime_min")}
        else:
            try:
                rec = L.fetch_omdb(imdb, omdb_key, session)
                omdb_cache["entries"][imdb] = L.cache_record(rec, now)
            except RuntimeError:
                rec = None
        if rec:
            L.apply_rich(item, rec)
            if item.get("hasRealArtwork"):
                item["enrichmentTier"] = "identifierResolved"

    return item, "ok"


def existing_archive_ids(*catalogs):
    s = set()
    for cat in catalogs:
        for it in cat.get("items", []):
            aid = it.get("archiveID")
            if aid:
                s.add(aid)
    return s


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--max-items", type=int, default=40,
                    help="Max candidates to ingest this run (default 40).")
    ap.add_argument("--include-low-confidence", action="store_true",
                    help="Also ingest rightsConfidence=='low' candidates.")
    ap.add_argument("--dry-run", action="store_true",
                    help="Resolve + classify but don't write catalogs.")
    ap.add_argument("--throttle", type=float, default=0.3,
                    help="Seconds between Archive fetches (default 0.3).")
    ap.add_argument("--resolve-limit", type=int, default=120,
                    help="Max high-confidence candidates WITHOUT an Archive id "
                         "to resolve by title+year this run (default 120). "
                         "0 disables the resolver.")
    ap.add_argument("--workers", type=int, default=1,
                    help="Concurrent Archive fetchers (1 = sequential; raise to "
                         "drain a big queue fast — Archive metadata has no hard cap).")
    ap.add_argument("--chunk", type=int, default=400,
                    help="Checkpoint catalogs after each chunk (resumable).")
    ap.add_argument("--no-seed", action="store_true",
                    help="Add only to the full catalog, not the bundled seed "
                         "(keeps the app bundle lean; users get new items via "
                         "the GitHub Pages refresh). Use for bulk drains.")
    ap.add_argument("--prioritize-source", default=None,
                    help="Drain candidates with this discoverySource first "
                         "(e.g. 'commercials') within the --max-items budget.")
    ap.add_argument("--skip-omdb", action="store_true",
                    help="Don't call OMDb during ingest — add items as archiveOnly "
                         "and let enrich_movies (TMDb, uncapped) fill metadata later.")
    ap.add_argument("--ingested-ids-out", default=None,
                    help="Write the archiveIDs newly ingested this run (one per "
                         "line) to this file — fed to check_liveness.py --ids so "
                         "new items get a playability probe BEFORE they can surface.")
    args = ap.parse_args()

    if not CANDIDATES.exists():
        print("[ingest] no candidates file — run discover_wikidata_pd.py first", file=sys.stderr)
        return 1

    cand_doc = load_json(CANDIDATES)
    candidates = cand_doc.get("candidates", [])
    # Decision 018: the committed seed catalog.json is gone (the seed is a SQLite
    # built from the full catalog). Ingest into the full catalog ONLY — loading
    # the removed seed path crashed every CI ingest, silently halting new content.
    full_catalog = load_json(FULL_CATALOG)
    omdb_cache = load_json(CACHE_PATH)
    omdb_cache.setdefault("entries", {})
    omdb_key = L.load_omdb_key(SECRETS_PATH)

    have = existing_archive_ids(full_catalog)
    now = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
    if args.skip_omdb:
        omdb_key = None

    # Per-thread HTTP session (requests.Session isn't safe to share across
    # threads); used when --workers > 1.
    _tl = threading.local()
    def sess():
        s = getattr(_tl, "s", None)
        if s is None:
            s = requests.Session(); _tl.s = s
        return s
    session = sess()

    # ── Resolver pass ──────────────────────────────────────────────────
    # High-confidence PD candidates with NO Archive id (the ~6,800 that
    # Wikidata flags PD but lacks a P724) get matched to a playable Archive
    # item by title+year. This is the big unlock — without it those films
    # are undiscoverable. Each candidate is resolved at most once: success
    # stamps `iaid` + resolvedVia="title"; a miss marks status="unresolved"
    # so we don't re-search it every day.
    if args.resolve_limit:
        unresolved = [c for c in candidates
                      if c.get("status") == "new" and not c.get("iaid")
                      and c.get("title")
                      and (args.include_low_confidence or c.get("rightsConfidence") == "high")]
        # The films people were told are coming, then older (more likely genuinely
        # PD) titles first: by age alone the newest class would be asked for last.
        unresolved.sort(key=lambda c: (c.get("source") != "arriving", c.get("year") or 9999))
        batch = unresolved[:args.resolve_limit]
        resolved_n = miss_n = 0

        unread_n = 0

        def resolve_one(cand):
            try:
                # An arriving film may have a copy here that is hidden for good; the
                # question is whether archive.org has another.
                coming = cand.get("source") == "arriving"
                iaid, score, _ = A.resolve_title(cand["title"], cand.get("year"), sess(),
                                                 skip=have if coming else (), same_year=coming)
                return (cand, iaid, score)
            except Exception:  # noqa: BLE001
                # archive.org did not answer: not a miss, so not "unresolved"
                # for good. It stays "new" and is asked again next run.
                return (cand, None, "unread")

        with cf.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
            for cand, iaid, score in ex.map(resolve_one, batch):
                if score == "unread":
                    unread_n += 1
                elif iaid and iaid not in have:
                    cand["iaid"] = iaid
                    cand["resolvedVia"] = "title"
                    cand["resolveScore"] = score
                    resolved_n += 1
                else:
                    cand["status"] = "unresolved"
                    miss_n += 1
        print(f"[ingest] title-resolver: matched {resolved_n} / {len(batch)} "
              f"({miss_n} no Archive match, {unread_n} unread — archive.org did not answer)", flush=True)
        if unread_n:
            print(f"::warning::title-resolver: archive.org did not answer for {unread_n} of "
                  f"{len(batch)}; they stay queued", flush=True)

    # Pick the queue: status "new", now has an IA id (native or resolved),
    # right confidence.
    workable = [c for c in candidates
                if c.get("status") == "new" and c.get("iaid")
                and (args.include_low_confidence or c.get("rightsConfidence") == "high")]
    # Already in the catalog: a candidate queued before another route (a TV
    # backfill, a rebuild, an earlier run) added it. Settle those HERE, before
    # the --max-items slice. They used to be recognised only inside the loop,
    # AFTER the slice, so they spent the night's budget: 2026-09-24, 881 of
    # 900 slots went to items already present and 18 films were added.
    stale = [c for c in workable
             if c["iaid"] in have or c["iaid"].rsplit(".", 1)[0] in have]
    for c in stale:
        c["status"] = "duplicate"
    if stale:
        workable = [c for c in workable if c.get("status") == "new"]
        print(f"[ingest] {len(stale):,} queued candidates were already in the catalog "
              f"— settled as duplicate, not counted against --max-items", flush=True)
    # OLDEST FIRST. The queue arrives newest-year-first (the discovery writers
    # sort `-year`), so a bounded night spent its budget on 2026 uploads and
    # commercials — a 60-item trial (2026-09-24) ingested 45 items and every
    # one was hidden by the rights audit — while 1930 films waited behind
    # them. Public domain is a property of AGE; spend the night on it.
    # Unknown years go last. Stable, so prioritize_source below still wins.
    workable.sort(key=lambda c: (not isinstance(c.get("year"), int), c.get("year") or 0))
    # Optionally float a named discovery source (e.g. "commercials") to the front
    # so a bounded run drains it first regardless of queue position. Stable sort
    # preserves existing order within each group.
    if args.prioritize_source:
        workable.sort(key=lambda c: 0 if c.get("source") == args.prioritize_source else 1)
    print(f"[ingest] {len(workable):,} workable candidates (status=new, has IA id, "
          f"{'any' if args.include_low_confidence else 'high'} confidence)"
          f"{f' · prioritizing source={args.prioritize_source}' if args.prioritize_source else ''}",
          flush=True)

    ingested = no_video = skipped = errored = 0
    ingested_ids = []          # archiveIDs actually added this run (for --ingested-ids-out)
    queue = workable[:args.max_items]

    def write_all():
        if args.dry_run:
            return
        cand_doc["candidates"] = candidates
        cand_doc["updated_at"] = now
        dump_json(FULL_CATALOG, full_catalog)
        dump_json(CACHE_PATH, omdb_cache)
        dump_json(CANDIDATES, cand_doc)

    def fetch(cand):
        iaid = cand["iaid"]
        if iaid in have or iaid.rsplit(".", 1)[0] in have:
            return (cand, None, "dup")
        try:
            return (cand, archive_meta(iaid, sess()), "ok")
        except Exception as e:  # noqa: BLE001
            return (cand, None, "error:" + str(e))

    # Parallel-fetch Archive metadata per chunk, then build/append serially and
    # checkpoint — so a big drain is fast (Archive metadata has no hard cap)
    # and resumable. OMDb (rate-capped) is skipped under --skip-omdb; those
    # items go in as archiveOnly and enrich_movies (TMDb) fills them later.
    for start in range(0, len(queue), args.chunk):
        chunk = queue[start:start + args.chunk]
        with cf.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
            fetched = list(ex.map(fetch, chunk))
        chunk_items = []
        for cand, meta, status in fetched:
            if status == "dup":
                cand["status"] = "duplicate"; skipped += 1; continue
            if status.startswith("error"):
                cand["status"] = "error"; cand["error"] = status[6:]; errored += 1; continue
            # One malformed archive record must not end the night: it did, on
            # 2026-09-25, and 900 slots produced nothing. Mark it and go on.
            try:
                item, reason = build_item(cand, meta, sess(), omdb_key, omdb_cache, now)
            except Exception as e:  # noqa: BLE001
                cand["status"] = "error"; cand["error"] = f"build: {type(e).__name__}: {e}"[:200]
                errored += 1
                continue
            if item is None:
                cand["status"] = reason; no_video += 1; continue
            iaid = cand["iaid"]
            if iaid in have:                 # de-dup within the concurrent chunk
                cand["status"] = "duplicate"; skipped += 1; continue
            have.add(iaid)
            item.setdefault("addedAt", now)      # "New to Archive Watch" (owner 2026-09-25)
            chunk_items.append(item)
            ingested_ids.append(iaid)
            cand["status"] = "ingested"; cand["ingested_at"] = now; ingested += 1
        full_catalog["items"].extend(chunk_items)
        write_all()
        print(f"[ingest] {min(start + len(chunk), len(queue))}/{len(queue)} processed · "
              f"+{ingested} ingested · {no_video} no-video · {skipped} dup · {errored} err",
              flush=True)

    if not queue:
        write_all()   # persist resolver status changes even with nothing to ingest
    # Emit the newly-ingested archiveIDs so a targeted liveness/playability probe
    # can vet them BEFORE they surface (check_liveness.py --ids). Always write the
    # file (even empty) so a downstream step can run unconditionally. Skipped on
    # --dry-run (nothing was actually added).
    if args.ingested_ids_out and not args.dry_run:
        Path(args.ingested_ids_out).write_text("\n".join(ingested_ids) + ("\n" if ingested_ids else ""))
        print(f"[ingest] wrote {len(ingested_ids)} ingested archiveIDs -> "
              f"{args.ingested_ids_out}", flush=True)
    print(f"[ingest] done: +{ingested} ingested, {no_video} no-video/skip, "
          f"{skipped} dup, {errored} err"
          f"{' (full-only)' if args.no_seed else ''}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
