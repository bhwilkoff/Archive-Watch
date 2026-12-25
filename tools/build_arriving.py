#!/usr/bin/env python3
"""build_arriving.py: the films that enter the US public domain next January 1.

Writes shared/editorial/arriving.json, the list behind archivewatch.org/<year>/
(WEB-DESIGN 3.2b). Run by hand once a year, read, and committed; nothing here runs
in CI. The pages come from build_arriving_pages.py.

A film is on the list only when two records agree on the year:
  1. TMDb releases it in that year, AND
  2. its US copyright was renewed, by the Catalog of Copyright Entries
     (cce_renewals.json, or a person's reading in cce_renewals_by_hand.json), under
     an original date in that year; or a named list in
     shared/editorial/arriving_lists.json gives it (Duke Law's, Copyright Lately's).
A renewal and a film are the same work when the title key is equal and the running
time fits the reels printed in the record. Anything that matches two films, or
none, is left out and printed. A film the site already plays is left out too: it is
not arriving.

Two exceptions a person writes down. A renewal row may name its film ("tmdb") when
TMDb dates the release the year after the copyright. A film TMDb has no record of
is listed from arriving_lists.json "not_on_tmdb" when a copy of it is in hand.

  python3 tools/build_arriving.py --year 1931 --catalog catalog.json.gz
"""
import argparse
import datetime as dt
import gzip
import json
import re
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "tools"))
import image_rejects as IR  # noqa: E402
from build_share_pages import title_key  # noqa: E402

EDITORIAL = REPO / "shared" / "editorial"
OUT = EDITORIAL / "arriving.json"
CAST_MAX = 15


def record_title(t):
    """A printed title without the series number and the description OCR ran on."""
    t = re.sub(r",?\s*No\.?\s*\d+(-\d+)?\.?$", "", t)
    return re.sub(r",?\s+.{0,4}(photoplay|photopliay|motion picture|two reels).*$", "", t, flags=re.I)


def fits_reels(reels, minutes):
    """A reel runs up to about 11 minutes; a film in three or more fills at least half."""
    if not reels or not minutes:
        return True
    return minutes <= reels * 13 and (reels <= 2 or minutes >= reels * 5)


def same_length(copy, film):
    """A copy is the same film only if it is as long (Decision 194): within 15%, or
    two minutes for a short, where a missing title card is more than that. An
    unknown length says nothing either way."""
    return not copy or not film or abs(copy - film) <= 2 or 0.85 < copy / film < 1.15


def registration(r):
    m = re.match(r"(L|M)P?(\d+)$", r.get("reg") or "")
    return (m[1], int(m[2])) if m else None


def term_year(row):
    """The year the 95-year term runs from (cce_renewals_by_hand.json 'term')."""
    return row.get("term") or row.get("y")


def merged(read, scanned):
    """Both tables, without the scan's row for an entry a person read: the reading
    may give it another year."""
    def entry(r):
        return r["r"], title_key(r["t"])
    done = {entry(r) for r in read}
    return read + [r for r in scanned if entry(r) not in done]


def renewals(rows, year):
    """This year's renewals, one row per work. A date OCR could not read ("yr") is
    accepted when its registration number falls among the numbers of that year; a
    serial's renewed chapters answer for the serial."""
    mine = [r for r in rows if term_year(r) == year]
    ranges = {}
    for letter in "LM":
        n = sorted(registration(r)[1] for r in mine
                   if not r.get("yr") and registration(r) and registration(r)[0] == letter)
        if n:
            ranges[letter] = (n[len(n) * 3 // 100], n[-1 - len(n) * 3 // 100])
    out, serials = [], set()
    for r in mine:
        if r.get("yr"):
            reg = registration(r)
            if not reg or not ranges.get(reg[0]) or not ranges[reg[0]][0] <= reg[1] <= ranges[reg[0]][1]:
                continue
        if r.get("ch"):
            if r.get("sr") and title_key(r["s"]) not in serials:
                serials.add(title_key(r["s"]))
                out.append({**r, "t": r["s"], "rl": None})
            continue
        out.append(r)
    return out


def later_entry(film, rows, year):
    """The printed entry that dates a listed film past the class year. A person's row
    naming the film decides; otherwise a renewal of the class year does, and a named
    list does not outrank the print."""
    read = [r for r in rows if r.get("tmdb") and r["tmdb"] == film.get("tmdb")]
    if read:
        return next((r for r in read if term_year(r) > year), None)
    if any("renewal" in e for e in film["evidence"]):
        return None
    names = {title_key(film["title"]), title_key(film.get("original") or "")} - {""}
    for r in rows:
        if (not r.get("tmdb") and term_year(r) == year + 1 and not r.get("ch")
                and title_key(record_title(r["t"])) in names and fits_reels(r.get("rl"), film.get("minutes"))):
            return r
    return None


# What keeps an upload hidden whatever its copyright (audit_rights' FOREIGN markers).
BROKEN = ("livenessReason", "livenessDead", "duplicateOf", "duplicateMergedInto", "excludedReason",
          "codecUnsupported", "playbackDead", "strictFail", "needsReSource")


def opens_with(it, year):
    """True when January 1 alone puts this upload on the site: hidden today only by
    the copyright claim, kept by the same audit a year on, whole, and its file
    already played through by both playback checks."""
    import audit_rights as A
    held = it.get("heldForYear") == year        # its file was played through before it was added
    if not (it.get("playbackVerified") and (held or it.get("strictVerified"))) or any(it.get(k) for k in BROKEN):
        return False
    line = A.PD_BY_AGE
    try:
        A.PD_BY_AGE = year
        now = A.bucket(it)
        A.PD_BY_AGE = year + 1
        then = A.bucket(it)
    finally:
        A.PD_BY_AGE = line
    return (held or now == ("copyright_claim_evidence", "hide")) and then[1] == "keep"


def visible_films(catalog, index_ids, year):
    """(tmdb ids, imdb ids) of what the site plays now, and tmdb id -> (title, minutes)
    of the copies that open with the year; a copy with no TMDb id is kept under the
    IMDb id it was checked as (heldForYear), else the renewal number that hides it. The file is 300 MB, so it is read an item at a time."""
    tmdb, imdb, ready = set(), set(), defaultdict(list)
    opener = gzip.open if str(catalog).endswith(".gz") else open
    dec = json.JSONDecoder()
    with opener(catalog, "rt", encoding="utf-8") as f:
        buf = f.read(1 << 20)
        buf = buf[buf.index('"items": [') + 10:]
        while True:
            buf = buf.lstrip(", \n")
            if buf.startswith("]"):
                break
            try:
                it, end = dec.raw_decode(buf)
            except ValueError:
                more = f.read(1 << 20)
                if not more:
                    raise
                buf += more
                continue
            buf = buf[end:]
            if it.get("archiveID") in index_ids:
                tmdb.add(it.get("tmdbID"))
                imdb.add(it.get("imdbID"))
            elif it.get("excluded") and opens_with(it, year):
                cited = re.search(r"renewal (R\w+)", (it.get("copyrightClaimEvidence") or {}).get("via") or "")
                key = it.get("tmdbID") or (it.get("heldForYear") and it.get("imdbID")) or (cited and cited[1])
                if key:
                    ready[key].append((
                        it.get("title") or "", (it.get("fileRuntimeSeconds") or it.get("runtimeSeconds") or 0) / 60))
    return tmdb - {None}, imdb - {None}, ready


def upload_keys(title):
    """The film names an upload's own title can carry: "City Streets - Las calles de
    la ciudad", "Betty Boop: Mask-a-Raid", 'Fleischer Screen Song "Any Little Girl"'."""
    parts = [title] + re.split(r"\s+-\s+|:\s+", title) + re.findall(r'"([^"]+)"', title)
    return {title_key(p) for p in parts} - {""}


class TMDb:
    def __init__(self):
        import requests
        import tmdb_lib
        token = tmdb_lib.load_tmdb_token(REPO / "Secrets.xcconfig")
        if not token:
            sys.exit("no TMDB_BEARER_TOKEN in the environment or Secrets.xcconfig")
        self.api, self.s = tmdb_lib.TMDB_API, requests.Session()
        self.s.headers.update(tmdb_lib._headers(token))

    def get(self, path, **params):
        for n in range(5):
            r = self.s.get(self.api + path, params=params, timeout=20)
            if r.status_code != 429:
                r.raise_for_status()
                time.sleep(0.03)
                return r.json()
            time.sleep(2 * (n + 1))
        raise RuntimeError(f"TMDb kept refusing {path}")

    def pool(self, year):
        """Every film TMDb dates to the year. Sorted by date: popularity shifts between
        pages, and lost 66 of 1931's 1,953 films in one run."""
        out, page, pages = {}, 1, 1
        while page <= pages:
            j = self.get("/discover/movie", primary_release_year=year, page=page,
                         include_adult="false", sort_by="primary_release_date.asc")
            pages = min(j["total_pages"], 500)
            out.update({m["id"]: m for m in j["results"]})
            page += 1
        if len(out) < j["total_results"]:
            sys.exit(f"TMDb gave {len(out)} of {j['total_results']} films for {year}: run it again")
        return out


def kind_of(d, reels):
    if any(g["id"] == 16 for g in d.get("genres") or []):
        return "cartoon"
    minutes = d.get("runtime") or 0
    return "short" if (0 < minutes < 40 or (not minutes and reels and reels <= 3)) else "feature"


def film(d, evidence, reels):
    crew, cast = d["credits"]["crew"], d["credits"]["cast"]
    return {k: v for k, v in {
        "tmdb": d["id"], "imdb": (d.get("external_ids") or {}).get("imdb_id") or None,
        "title": d["title"],
        "original": d["original_title"] if title_key(d["original_title"]) != title_key(d["title"]) else None,
        "date": d["release_date"], "minutes": d.get("runtime") or None, "kind": kind_of(d, reels),
        "director": ", ".join(dict.fromkeys(c["name"] for c in crew if c["job"] == "Director")) or None,
        "writer": ", ".join(list(dict.fromkeys(
            c["name"] for c in crew if c["job"] in ("Screenplay", "Writer")))[:4]) or None,
        "cast": [[c["name"], c.get("character") or None, c.get("profile_path")] for c in cast[:CAST_MAX]],
        "genres": [g["name"] for g in d.get("genres") or []],
        "studios": [c["name"] for c in d.get("production_companies") or []][:3],
        "synopsis": (d.get("overview") or "").strip() or None,
        "poster": IR.allowed(IR.load(), d.get("poster_path"), tmdb_id=d["id"]),
        "backdrop": IR.allowed(IR.load(), d.get("backdrop_path"), tmdb_id=d["id"]),
        "votes": d.get("vote_count") or 0, "evidence": evidence,
    }.items() if v not in (None, [], "")}


def slugs(films):
    """Each film's address. Once published an address is kept, so the previous list's
    slugs are carried by TMDb id."""
    import unicodedata
    old = {f.get("tmdb") or f["title"]: f["slug"] for f in json.loads(OUT.read_text())["films"]} if OUT.exists() else {}
    taken = set(old.values())
    for f in films:
        s = "".join(c for c in unicodedata.normalize("NFD", f["title"].lower()) if not unicodedata.combining(c))
        key = f.get("tmdb") or f["title"]
        s = re.sub(r"[^a-z0-9]+", "-", re.sub(r"['’]", "", s)).strip("-") or str(key)
        if key not in old and s in taken:
            s = f"{s}-{f.get('tmdb') or f['date'][:4]}"
        f["slug"] = old.get(key, s)
        taken.add(f["slug"])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--year", type=int, required=True)
    ap.add_argument("--catalog", required=True, help="catalog.json(.gz) from tools/catalog_release.py")
    args = ap.parse_args()
    lists = json.loads((EDITORIAL / "arriving_lists.json").read_text())
    if lists["class"] != args.year:
        sys.exit(f"arriving_lists.json is for {lists['class']}: write the lists for {args.year} first")
    reject = {r["tmdb"]: r["why"] for r in lists["reject"]}
    named = {f["tmdb"]: f["by"] for f in lists["films"]}
    api = TMDb()
    pool = api.pool(args.year)
    by_key = defaultdict(dict)
    for m in pool.values():
        for t in (m["title"], m["original_title"]):
            by_key[title_key(t)][m["id"]] = m

    details, evidence, reels, registered, left = {}, defaultdict(list), {}, {}, []
    pinned, mine = set(), {}

    def detail(i):
        if i not in details:
            details[i] = api.get(f"/movie/{i}", append_to_response="credits,external_ids")
        return details[i]

    rows = merged(json.loads((EDITORIAL / "cce_renewals_by_hand.json").read_text())["rows"],
                  json.loads((EDITORIAL / "cce_renewals.json").read_text()))
    for r in renewals(rows, args.year):
        mine.setdefault(r["r"], r)
        t = lists["title_fixes"].get(r["t"]) or record_title(r["t"])
        # A person's row also gives the entry's title where the upload's differs.
        keys = [title_key(x) for x in (t, r.get("printed")) if x]
        hits = [i for i in dict.fromkeys(i for k in keys for i in by_key.get(k, {})) if i not in reject]
        fit = [i for i in hits if fits_reels(r.get("rl"), detail(i).get("runtime")) or i in named]
        if r.get("tmdb"):
            pinned.add(r["tmdb"])
            fit = [r["tmdb"]]
        # Two films of one name: the longer record is the longer film only when a
        # single one fits, and a person's list settles the rest.
        if len(fit) > 1:
            fit = [i for i in fit if i in named] or fit
        # Two versions of one film (Dracula and Drácula) were registered apart; the
        # record under the English title is the English film's.
        if len(fit) > 1:
            fit = [i for i in fit if detail(i)["original_language"] == "en"] or fit
        if len(fit) != 1:
            if hits:
                left.append((r["t"], r.get("rl"), [(i, pool[i]["title"], detail(i).get("runtime")) for i in hits]))
            continue
        i = fit[0]
        reels[i] = r.get("rl")
        if r.get("r") and not any(e.get("renewal") for e in evidence[i]):
            evidence[i].append({"renewal": r["r"], "volume": r["vol"]})
            registered[i] = r["reg"]
    for i, by in named.items():
        if detail(i)["release_date"][:4] != str(args.year):
            sys.exit(f"{detail(i)['title']} ({i}) is on a list, but TMDb dates it {detail(i)['release_date']}")
        evidence[i] += [{"list": b} for b in by]

    # A number the scan gives two works is misread on one of them: cite the registration.
    cited = Counter(x["renewal"] for ev in evidence.values() for x in ev if "renewal" in x)
    for i, ev in evidence.items():
        for x in ev:
            if cited[x.get("renewal")] > 1 and registered.get(i):
                x["registered"] = registered[i]

    index = json.loads((REPO / "catalog-index.json").read_text())["items"]
    here_tmdb, here_imdb, copies = visible_films(args.catalog, {r[0] for r in index}, args.year)
    # An upload nobody matched to TMDb is known by its title, that year and its length:
    # the catalog's 7-minute "The Iron Man" is not Tod Browning's Iron Man.
    here_titles = defaultdict(list)
    for r in index:
        if r[2] == args.year and r[3] not in ("tv-series", "tv-special", "tv-episode"):
            for k in upload_keys(str(r[1])):
                here_titles[k].append(r[17])

    def by_title(d):
        a = d.get("runtime")
        return any(not a or not b or 0.6 < b / a < 1.7
                   for t in (d["title"], d["original_title"]) for b in here_titles.get(title_key(t), []))
    def in_hand(f, keys):
        """The copies that open with the year and are this film: as long as it, and
        for one known only by its renewal number, under its title."""
        names = {title_key(f["title"]), title_key(f.get("original") or "")} - {""}
        found = [c for k in keys for c in copies.get(k, [])
                 if isinstance(k, int) or k == f.get("imdb") or names & upload_keys(c[0])]
        return [t for t, minutes in found if minutes and same_length(minutes, f.get("minutes"))]

    films, here = [], []
    for i, ev in evidence.items():
        d = detail(i)
        assert d["release_date"][:4] == str(args.year) or i in pinned, d["title"]
        playing = (i in here_tmdb or (d["external_ids"].get("imdb_id") in here_imdb)
                   or by_title(d))
        f = film(d, ev, reels.get(i))
        late = later_entry(f, rows, args.year)
        if late:
            left.append((d["title"], f"the printed entry is {term_year(late)}", late["r"]))
            continue
        good = in_hand(f, [i, f.get("imdb")] + [e["renewal"] for e in ev if "renewal" in e])
        if good:
            f["ready"] = True
            # The upload's own name for it ("Swiss Movement"), so the page finds it.
            f["called"] = sorted({title_key(t) for t in good} - {title_key(d["title"]), ""})
            if not f["called"]:
                del f["called"]
        elif i in copies:
            left.append((d["title"], "copy is the wrong length", [round(m, 1) for _, m in copies[i]], d.get("runtime")))
        (here if playing else films).append(f)
    for x in lists["not_on_tmdb"]:
        r = mine[x["renewal"]]
        f = {"title": x["title"], "date": str(args.year), "minutes": x["minutes"], "kind": "short", "votes": 0,
             "evidence": [{"renewal": r["r"], "volume": r["vol"]}]}
        if in_hand(f, [r["r"]]):
            films.append({**f, "ready": True})
        else:
            left.append((x["title"], "not on TMDb, and no copy opens with the year"))
    films.sort(key=lambda f: (-f["votes"], title_key(f["title"])))
    slugs(films)
    OUT.write_text(json.dumps({
        "class": args.year, "opens": f"{args.year + 96}-01-01", "builtAt": dt.date.today().isoformat(),
        "sources": lists["sources"], "films": films}, ensure_ascii=False, indent=1) + "\n")
    print(f"{len(films)} films arriving ({sum(any('renewal' in e for e in f['evidence']) for f in films)} by renewal), {sum('ready' in f for f in films)} with a copy in hand")
    print(f"left out, already playing here ({len(here)}): " + ", ".join(sorted(f["title"] for f in here)))
    print(f"left out, no single match ({len(left)}):")
    for x in left:
        print("  ", *x)


if __name__ == "__main__":
    main()
