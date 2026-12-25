#!/usr/bin/env python3
"""
check_liveness.py — flag catalog items whose Archive item is dead, and refresh
stale download URLs for the ones that are still alive.

Why: items accumulate in the catalog with a downloadURL baked at ingest time
(Decision 023 / playback is catalog-first). When an Archive item is later
darkened, removed, or has its derivative re-derived under a new filename, the
baked URL 404s and the title "doesn't play at all" — and, worse, IMDb dedup
(build_sqlite.dedupe_by_imdb) can pick the DEAD copy as the single survivor and
HIDE the live duplicates (the Niagara Falls 1941 case: a dead
`niagara_falls_1941_202201` won the tiebreak over two playable copies).

What it does, per item (concurrent, resumable):
  * Fetch archive.org/metadata/{archiveID}.
  * DEAD  -> set excluded=true (reversible, Decision 027) + livenessReason, when
            the signal is DEFINITIVE: is_dark, an {"error": ...} body, no files,
            or no playable video derivative. dedupe_by_imdb skips excluded items
            (so a live sibling surfaces) and populate_items never inserts them.
  * ALIVE -> if the baked downloadURL's filename is gone but a current playable
            derivative exists, refresh downloadURL (+ runtimeSeconds). Clears any
            stale excluded/livenessDead WE set (never touches a rights exclusion).
  * UNPLAYABLE -> the metadata lists a derivative, but a ranged GET of its first
            KB shows it is not a playable video (404/410 on the file itself, a
            0-byte body, an HTML/JSON error page, or a container signature that
            doesn't match the extension). Same reversible excluded=true +
            playbackDead. Metadata liveness is NOT playability: a listed .mp4
            can be empty or truncated, and nothing downstream noticed until a
            user pressed play.
  * UNREACHABLE (timeout / 5xx after retries) -> left UNCONFIRMED: not excluded,
            not marked checked, so the next run retries it. Never wrongly hide.
            archive.org answers 503 for a missing item and throttles under load,
            so only 404/410 on the file is treated as definitive.

Two independent markers: `livenessChecked` (metadata) and `playbackVerified` +
`playbackCheckedAt` (bytes). The whole back catalog predates the probe, so those
items are live-but-unverified and still need a first probe; --reprobe-days (90)
re-verifies afterwards, since a URL that dies AFTER its check would otherwise
never be re-probed. Priority: IMDb-dedup-cluster members first (a dead winner
there hides live copies), then by popularity — so Home-facing titles verify
first.

Run: python tools/check_liveness.py [--limit N] [--workers 12]
                                    [--clusters-only] [--refresh] [--dry-run]
                                    [--no-probe] [--reprobe-days 90]
Catalog I/O via the local catalog.json (catalog_release.py fetch first in CI).
"""

from __future__ import annotations

import argparse
import json
import sys
import threading
import time
from collections import Counter, defaultdict
from datetime import date
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent))
import archive_lib as A  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
CATALOG = REPO / "catalog.json"

# Marker keys we own (so --refresh / alive-recovery only touches OUR flags and
# never a rights-audit exclusion from audit_rights.py).
DEAD_FLAG = "livenessDead"
PLAYBACK_DEAD_FLAG = "playbackDead"

# Byte-probe constants. Metadata liveness (the item exists, a derivative is
# listed) is NOT the same as playability — a listed .mp4 can be 0 bytes or a
# truncated/HTML error body, and nothing downstream would notice until a user
# pressed play. Only 404/410 is definitive; 403/429/5xx/timeouts are transient
# (archive.org throttles) and are left UNCONFIRMED, never wrongly hidden — the
# same discipline validate_posters.py uses for images.
PROBE_BYTES = 1024
PLAYBACK_DEAD_CODES = {404, 410}

# Fractional gap between the catalog runtime and the file's own duration
# beyond which the catalog value is treated as simply wrong.
RUNTIME_DRIFT = 0.25

# Container signatures, checked against the first KB. Keyed by extension so an
# unrecognised/exotic extension is never failed for lack of a signature.
CONTAINER_SIGS = {
    ".mp4": lambda b: b[4:8] == b"ftyp",
    ".m4v": lambda b: b[4:8] == b"ftyp",
    ".mov": lambda b: b[4:8] in (b"ftyp", b"moov", b"mdat", b"wide", b"free"),
    ".mkv": lambda b: b.startswith(b"\x1a\x45\xdf\xa3"),
    ".webm": lambda b: b.startswith(b"\x1a\x45\xdf\xa3"),
    ".ogv": lambda b: b.startswith(b"OggS"),
    ".avi": lambda b: b.startswith(b"RIFF"),
}


def probe_playable(url, session, timeout=25):
    """Ranged GET of the first KB of the actual video. Returns
    (ok: bool|None, reason: str|None) — None means transient/unknown, so the
    caller leaves the item unverified and retries next run.

    Reads at most PROBE_BYTES and closes: a storage node that ignores the
    Range header answers 200 with the WHOLE file, and streaming without a cap
    would pull gigabytes per item.
    """
    r = None
    try:
        r = session.get(url, headers={"User-Agent": A.UA,
                                      "Range": f"bytes=0-{PROBE_BYTES - 1}",
                                      "Accept": "video/*,*/*"},
                        stream=True, timeout=timeout, allow_redirects=True)
        if r.status_code in PLAYBACK_DEAD_CODES:
            return False, f"derivative_http_{r.status_code}"
        if r.status_code not in (200, 206):
            return None, None                      # throttle / 5xx -> retry
        head = r.raw.read(PROBE_BYTES, decode_content=True) or b""
        if len(head) == 0:
            return False, "empty_file"
        ctype = (r.headers.get("Content-Type") or "").lower()
        if ctype.startswith(("text/html", "application/json")):
            return False, "error_page_not_video"
        ext = "." + url.rsplit(".", 1)[-1].lower().split("?")[0] if "." in url else ""
        sig = CONTAINER_SIGS.get(ext)
        if sig and not sig(head):
            return False, f"bad_container{ext}"
        return True, None
    except requests.RequestException:
        return None, None
    finally:
        if r is not None:
            r.close()


def metadata(iaid, session):
    """Return (status, json|None). status in {ok, dark, error, unreachable}.
    Retries transient failures so a busy node never reads as 'dead'."""
    last = "unreachable"
    for attempt in range(4):
        # Back off between attempts and lengthen the timeout. Three back-to-back
        # tries against a host that is throttling all fail together, which is why
        # a genuinely DEAD item (metadata returns `files: []` — a definitive
        # signal this function already handles) came back "unreachable" from CI
        # while answering definitively from a laptop that happened to pause
        # between tries. "Unreachable" is never acted on, so an under-patient
        # probe does not merely lose information: it leaves the item unresolved
        # forever, re-probed and re-abandoned on every sweep. 1,075 items landed
        # there in the 2026-08-09 run, including both titles the owner reported.
        if attempt:
            time.sleep(3 * (2 ** (attempt - 1)))      # 3s, 6s, 12s
        try:
            r = session.get(A.ARCHIVE_META + iaid,
                            headers={"User-Agent": A.UA}, timeout=30 + 30 * attempt)
        except requests.RequestException:
            last = "unreachable"
            continue
        if r.status_code in (500, 502, 503, 504):
            last = "unreachable"
            continue
        if r.status_code == 404:
            return "error", None
        if r.status_code != 200:
            last = "unreachable"
            continue
        try:
            d = r.json()
        except ValueError:
            last = "unreachable"
            continue
        if isinstance(d, dict) and d.get("error"):
            return "error", None          # {"error": "unable to load metadata ..."}
        if isinstance(d, dict) and d.get("is_dark"):
            return "dark", d
        return "ok", d
    return last, None


def classify(it, session, probe=True):
    """Return (verdict, info, playback). verdict in
    {alive, dead, unplayable, unreachable}; info carries a reason or a
    refreshed URL; playback is True (bytes verified), a reason string (hard
    fail), or None (not probed / transient — leave unverified, retry)."""
    iaid = it.get("archiveID")
    if not iaid:
        return "unreachable", None, None
    status, d = metadata(iaid, session)
    if status == "unreachable":
        return "unreachable", None, None
    if status == "dark":
        return "dead", "dark", None
    if status == "error":
        return "dead", "metadata_error", None
    files = d.get("files") or []
    if not files:
        return "dead", "no_files", None
    vf = A.pick_video(files, it.get("title"))
    if not vf:
        # Name the RESTRICTED case separately from an item that simply has no
        # video. Both are definitively unplayable, but only one of them is a
        # rights condition that will never resolve on its own, and a reason
        # that says so saves the next person re-probing it.
        meta = d.get("metadata") or {}
        if str(meta.get("access-restricted-item") or "").lower() == "true":
            return "dead", "access_restricted", None
        if any(str(f.get("private") or "").lower() == "true" for f in files):
            return "dead", "private_files", None
        return "dead", "no_playable_video", None
    # Alive. Is the baked downloadURL still valid (filename present)?
    cur = A.download_url(iaid, vf.get("name"))
    refreshed = None
    if (it.get("downloadURL") or "") != cur:
        names = {f.get("name") for f in files}
        baked = (it.get("downloadURL") or "").rsplit("/", 1)[-1]
        baked = requests.utils.unquote(baked)
        if baked not in names:        # the exact baked file is gone -> repoint
            refreshed = (cur, A.runtime_from_file(vf))
        else:
            # The baked file exists but is ANOTHER work in a multi-work item
            # (April Maze baked as "Felix Finds Out"): repoint to the title's.
            vids = [f for f in files if (f.get("name") or "").lower().endswith(
                (".mp4", ".m4v", ".webm", ".mkv", ".ogv", ".avi", ".mpeg", ".mpg", ".mov"))]
            tf = A.title_files(vids, it.get("title"))
            if tf and vf in tf and baked not in {f.get("name") for f in tf}:
                refreshed = (cur, A.runtime_from_file(vf))
    # Archive derives each derivative's `length` from the file itself at ingest,
    # so it is the authority on how long the thing we actually stream runs —
    # unlike runtimeSeconds, which came from whichever TMDb/OMDb record matched.
    it["_fileRuntime"] = A.runtime_from_file(vf)
    if not probe:
        return "alive", refreshed, None
    # The metadata says a derivative exists; confirm the BYTES are a real video.
    ok, reason = probe_playable(refreshed[0] if refreshed else (it.get("downloadURL") or cur),
                                session)
    if ok is False:
        return "unplayable", reason, reason
    return "alive", refreshed, (True if ok else None)


def apply_file_runtime(it, tally):
    """Reconcile runtimeSeconds against the file's own duration.

    Fills a missing runtime, and corrects one that disagrees by >25% — the
    "wrong length" class: a catalog runtime matched from an external record
    that describes a different cut (or a different film) than the copy we
    stream. Measured on 45 popular titles: 42 agreed, 2 were badly wrong (a
    Pink Panther item claiming 115 min over a 25 min file). The file wins
    because it is what the user actually watches.
    """
    fl = it.pop("_fileRuntime", None)
    cur = it.get("runtimeSeconds") or 0
    # Under a minute the file may only fill a missing length, never overrule one.
    # A film with no length gets an hour-scale slot on a channel: a 56-second
    # commercial stood for 50 minutes (issue 7).
    if not fl or (fl < 60 and cur > 0):
        return
    it["fileRuntimeSeconds"] = fl
    if cur <= 0:
        it["runtimeSeconds"] = fl
        it["runtimeSource"] = "archive_file"
        tally["runtime_filled"] += 1
    elif abs(fl - cur) / fl > RUNTIME_DRIFT:
        it["runtimeWasSeconds"] = cur
        it["runtimeSeconds"] = fl
        it["runtimeSource"] = "archive_file"
        tally["runtime_corrected"] += 1


def cluster_priority(items):
    """archiveIDs whose IMDb id is shared by >1 non-excluded item — a dead one
    here hides its live siblings, so check these first."""
    by_imdb = defaultdict(list)
    for it in items:
        if it.get("excluded") or it.get(DEAD_FLAG):
            continue
        k = it.get("imdbID")
        if k:
            by_imdb[k].append(it.get("archiveID"))
    out = set()
    for k, v in by_imdb.items():
        if len(v) > 1:
            out.update(v)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--workers", type=int, default=12)
    ap.add_argument("--clusters-only", action="store_true",
                    help="only check items in multi-copy IMDb clusters")
    ap.add_argument("--refresh", action="store_true",
                    help="re-check items already marked livenessChecked")
    ap.add_argument("--dry-run", action="store_true", help="report only; write nothing")
    ap.add_argument("--ids", default=None,
                    help="TARGETED mode: probe EXACTLY the archiveIDs in this file "
                         "(one per line), ignoring the popularity-first/budget "
                         "ordering. Used by discover-content to vet freshly-"
                         "ingested items BEFORE they can surface. Reuses the same "
                         "metadata + playability probe; still respects a foreign "
                         "(rights) exclusion as final.")
    ap.add_argument("--no-probe", action="store_true",
                    help="metadata only; skip the byte-level playability probe")
    ap.add_argument("--reprobe-days", type=int, default=90,
                    help="re-verify playback for items last verified longer ago "
                         "than this (0 = never re-verify)")
    ap.add_argument("--hot-reprobe-days", type=int, default=14,
                    help="shorter TTL for items eligible to be RECOMMENDED "
                         "(designed artwork = the Home/browse gate). A dead "
                         "source is only as invisible as its check is fresh, and "
                         "the front page is where a dead link costs the most. "
                         "0 = use --reprobe-days for everything")
    ap.add_argument("--max-minutes", type=float, default=0,
                    help="stop starting new probes after this long and publish "
                         "what's done (0 = no budget). Bounds how long the run "
                         "holds the shared catalog-writers lock; the work is "
                         "resumable, so the next run continues where this left off")
    args = ap.parse_args()

    deadline = (time.monotonic() + args.max_minutes * 60) if args.max_minutes else None

    today = date.today().isoformat()

    def is_hot(it):
        """Eligible to be RECOMMENDED — designed artwork is the Home/browse gate
        (build_sqlite orders designed-art-first everywhere and the discovery rows
        require it), so this is the population a viewer is steered into."""
        return bool(it.get("hasRealArtwork")
                    and (it.get("artworkSource") or "archive") not in ("archive", "generated", ""))

    def playback_stale(it):
        """A URL that dies AFTER its check would otherwise never be re-probed.

        The TTL is TIERED because a stale check is invisible: `playbackVerified`
        records that a title played ONCE, not that it plays now, and the app has
        no way to tell the difference. City That Never Sleeps and The Missing
        Juror were both probed 2026-07-18/19, passed, and were removed from
        archive.org afterwards — so they kept their `playable = 1` and kept being
        recommended, and under a flat 90-day TTL would not have been re-checked
        until mid-October. Meanwhile the daily run was using 314 of its 8,000
        budget. The long tail can wait 90 days; the front page cannot.
        """
        ttl = args.reprobe_days
        if args.hot_reprobe_days > 0 and is_hot(it):
            ttl = min(ttl, args.hot_reprobe_days) if ttl > 0 else args.hot_reprobe_days
        if ttl <= 0:
            return False
        when = it.get("playbackCheckedAt")
        if not when:
            return True
        try:
            age = (date.today() - date.fromisoformat(str(when))).days
        except ValueError:
            return True
        return age >= ttl

    if not CATALOG.exists():
        print("[liveness] no catalog.json (run catalog_release.py fetch first)")
        return 2

    cat = json.load(open(CATALOG))
    items = cat["items"] if isinstance(cat, dict) else cat

    prio = cluster_priority(items)

    def candidate(it):
        if not it.get("downloadURL"):
            return False
        # A rights-audit exclusion (no livenessDead flag) is final — skip it; we
        # only ever ADD a liveness exclusion or recover one WE set.
        # A film held for its January 1 is probed too, so it opens already checked.
        if it.get("excluded") and not it.get(DEAD_FLAG) and not it.get("heldForYear"):
            return False
        if args.clusters_only and it.get("archiveID") not in prio:
            return False
        if args.refresh or not it.get("livenessChecked"):
            return True
        # Liveness (metadata) and playability (bytes) are separate markers: the
        # whole back catalog was checked metadata-only before the probe existed,
        # so those items are live-but-unverified and still need a first probe.
        return not args.no_probe and playback_stale(it)

    if args.ids:
        # TARGETED mode: probe exactly the requested archiveIDs (a small, freshly-
        # ingested set), bypassing candidate()'s livenessChecked/staleness gate and
        # the visibility sort/limit — but still skip an item with no downloadURL or
        # one another tool (rights audit) has excluded (that exclusion is final).
        wanted = {ln.strip() for ln in Path(args.ids).read_text().splitlines() if ln.strip()}
        targets = [it for it in items
                   if it.get("archiveID") in wanted
                   and it.get("downloadURL")
                   and not (it.get("excluded") and not it.get(DEAD_FLAG) and not it.get("heldForYear"))]
        print(f"[liveness] --ids: {len(wanted)} requested, {len(targets)} probeable "
              f"in catalog; workers {args.workers}{' DRY-RUN' if args.dry_run else ''}",
              flush=True)
        # Fall through to the SAME executor below (work()/classify()/probe_playable).
    else:
        targets = [it for it in items if candidate(it)]

    # Order by what the USER can actually reach, not by catalog bookkeeping.
    #
    # The original sort put IMDb-cluster members first, for a real reason: a dead
    # copy that wins dedup hides its live siblings. But cluster members are
    # mostly DUPLICATE uploads, and build_sqlite merges them away — so they never
    # become rows the app can show. Measured on the first probe run: 7,565 of
    # 8,000 probed items were cluster members, and only 3,063 of the 7,916 alive
    # ones survived into the published DB. Most of the budget bought coverage of
    # copies nobody sees.
    #
    # CAREFUL: the stored `shelves` field is NOT shelf membership. Only 934 of
    # the 21,860 items in the published `item_shelves` table carry one — the rest
    # are assigned at build time by build_sqlite._shelf_ids_for() from their
    # COLLECTIONS. Sorting on `shelves` alone therefore promotes ~4% of what the
    # user actually sees, so visibility is approximated by the signals that do
    # exist here: designed artwork (the Home/browse gate — build_sqlite orders
    # designed-art-first everywhere) and popularity (how every shelf orders).
    # Cluster membership stays last: those are mostly duplicate uploads that get
    # merged away, so probing them buys coverage of copies nobody can open.
    def visibility(it):
        designed = bool(it.get("hasRealArtwork")
                        and (it.get("artworkSource") or "archive") != "archive")
        return (bool(it.get("shelves")),
                designed,
                it.get("popularityScore") or 0,
                it.get("archiveID") in prio)

    if not args.ids:      # --ids probes exactly the given set, no sort/limit
        targets.sort(key=visibility, reverse=True)
        if args.limit:
            targets = targets[:args.limit]
        print(f"[liveness] {len(targets)} items to probe "
              f"({sum(1 for it in targets if it.get('archiveID') in prio)} in IMDb clusters; "
              f"workers {args.workers}{' DRY-RUN' if args.dry_run else ''})", flush=True)

    tally = Counter()
    lock = threading.Lock()
    session = requests.Session()

    def flush():
        tmp = CATALOG.with_suffix(".json.tmp")
        json.dump(cat, open(tmp, "w"), ensure_ascii=False, separators=(",", ":"))
        tmp.replace(CATALOG)

    def work(it):
        # Budget exhausted: drain the remaining futures cheaply rather than
        # cancelling mid-flight. The item stays unmarked, so the next run picks
        # it up — the whole tool is resumable by design.
        if deadline and time.monotonic() > deadline:
            return "skipped_budget"
        verdict, info, playback = classify(it, session, probe=not args.no_probe)
        if args.dry_run:
            return verdict
        if verdict == "unreachable":
            return verdict                       # leave unconfirmed; retry next run
        it["livenessChecked"] = True
        if verdict != "alive":
            it.pop("_fileRuntime", None)      # temp carrier; never persist it
        if verdict == "dead":
            it["excluded"] = True
            it[DEAD_FLAG] = True
            it["livenessReason"] = info
            return verdict
        if verdict == "unplayable":
            # Metadata listed a derivative, but its bytes aren't a playable
            # video. Same reversible mechanism as a dead item.
            it["excluded"] = True
            it[PLAYBACK_DEAD_FLAG] = True
            it["playbackReason"] = info
            it["playbackVerified"] = False
            it["playbackCheckedAt"] = today
            return verdict
        # alive
        # Recover an exclusion WE previously set (item came back / was a
        # transient false-dead); never clear a rights exclusion.
        for flag, reason_key in ((DEAD_FLAG, "livenessReason"),
                                 (PLAYBACK_DEAD_FLAG, "playbackReason")):
            if it.get(flag):
                it.pop(flag, None)
                it.pop(reason_key, None)
                if it.get("excluded") and not it.get("heldForYear"):   # audit_rights opens a held film
                    it["excluded"] = False
        if playback is True:
            it["playbackVerified"] = True
            it["playbackCheckedAt"] = today
        with lock:
            apply_file_runtime(it, tally)
        if info:
            # runtimeSeconds is already reconciled from this same file above.
            it["downloadURL"] = info[0]
            return "alive_repointed"
        return verdict

    done = 0
    with ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = [ex.submit(work, it) for it in targets]
        for fut in as_completed(futs):
            v = fut.result()
            with lock:
                tally[v] += 1
                done += 1
            if done % 200 == 0 or done == len(targets):
                if not args.dry_run:
                    flush()
                print(f"[{done}/{len(targets)}] {dict(tally)}", flush=True)
    if not args.dry_run:
        flush()
    print(f"[liveness] done: {dict(tally)}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
