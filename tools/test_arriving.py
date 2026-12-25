#!/usr/bin/env python3
"""test_arriving.py: the Public Domain Day pages promise nothing early and list no
film whose year cannot be shown (WEB-DESIGN 3.2b, Decision 200).

If a case here fails: a film would be linked to playable video while it is still
under copyright, or a visitor would be told something untrue about when it plays."""
import datetime as dt
import json
import re
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "tools"))
import audit_rights as A_R  # noqa: E402
import build_arriving as L  # noqa: E402
import build_arriving_pages as P  # noqa: E402
import discover_pd_wants as W  # noqa: E402
import us_date  # noqa: E402

failed = []


def check(name, ok, detail=""):
    if not ok:
        failed.append(name)
        print(f"FAIL {name} {detail}")


DATA = json.loads(P.LIST.read_text())
FILMS, YEAR = DATA["films"], DATA["class"]
OPENS = dt.date.fromisoformat(DATA["opens"])
EVE = OPENS - dt.timedelta(days=1)

# --- the list ---
lists = json.loads((L.EDITORIAL / "arriving_lists.json").read_text())
by_hand = [r for r in json.loads((L.EDITORIAL / "cce_renewals_by_hand.json").read_text())["rows"]
           if L.term_year(r) == YEAR]
renewed = {r["r"] for r in by_hand + json.loads((L.EDITORIAL / "cce_renewals.json").read_text()) if L.term_year(r) == YEAR}
named = {f["tmdb"] for f in lists["films"]}
pinned = {r["tmdb"] for r in by_hand if r.get("tmdb")}      # copyrighted that year, released the next
for f in FILMS:
    check("released in the class year", f["date"].startswith(str(YEAR))
          or (f.get("tmdb") in pinned and f["date"][:4] in (str(YEAR - 1), str(YEAR + 1))), f["title"])
    check("a renewal of that year or a named list", f["evidence"] and all(
        e["renewal"] in renewed if "renewal" in e else f.get("tmdb") in named for e in f["evidence"]), f["title"])
# A film hidden for its renewal comes back on January 1, so the list has to say so.
cited = {e.get("renewal") for f in FILMS for e in f["evidence"]}
for r in by_hand:
    check("a renewal a person read is on the list", r["r"] in cited, r["t"])
if YEAR == 1931:
    ready = {f.get("tmdb") for f in FILMS if f.get("ready")}
    titles = {f["title"] for f in FILMS if f.get("ready")}
    # The Spider's copy has no TMDb id; TMDb has no record of the other three at all.
    for name in ("The Spider", "Plant Growth", "Plant Traps", "Tiny Water Animals"):
        check("a copy TMDb does not know is promised too", name in titles, name)
    for tmdb, name in ((110781, "A Connecticut Yankee"), (108875, "Ambassador Bill"), (156417, "Border Law"),
                       (247776, "Business and Pleasure"), (73420, "Dishonored"), (327390, "Dude Ranch"),
                       (766877, "Hash House Blues"), (187882, "Jazz Mad"), (239190, "Lawyer's Secret"),
                       (322416, "Soda Poppa"), (184245, "Trader Hound"), (162572, "Up for Murder")):
        check("hidden until the day, promised for it", tmdb in ready, name)
term = [{"t": "A", "y": 1932, "term": 1931, "r": "R1", "reg": ""}, {"t": "B", "y": 1931, "term": 1930, "r": "R2", "reg": ""}]
check("the term's year decides, not the entry's date", [r["t"] for r in L.renewals(term, 1931)] == ["A"])
# A person who corrects an entry's year must not be outvoted by the scan's reading of it.
scan = [{"t": "A", "y": 1931, "r": "R1", "reg": "L1"}, {"t": "B", "y": 1931, "r": "R1", "reg": "L2"}]
read = [{"t": "A", "y": 1932, "r": "R1", "reg": "L1"}]
check("a read row replaces the scan's row", [r["t"] for r in L.renewals(L.merged(read, scan), 1931)] == ["B"])
with tempfile.TemporaryDirectory() as td:
    copy = {"archiveID": "untagged", "title": "The Spider", "year": YEAR, "excluded": True, "playbackVerified": True,
            "strictVerified": True, "fileRuntimeSeconds": 3564, "contentType": "feature-film",
            "copyrightClaimEvidence": {"year": YEAR, "via": f"Catalog of Copyright Entries: renewal R1 of L1 ({YEAR})"}}
    (Path(td) / "c.json").write_text(json.dumps({"items": [copy]}))
    check("a hidden copy with no TMDb id is known by its renewal",
          L.visible_films(Path(td) / "c.json", set(), YEAR)[2].get("R1") == [("The Spider", 59.4)])
    held = {k: v for k, v in copy.items() if k not in ("copyrightClaimEvidence", "strictVerified")}
    (Path(td) / "c.json").write_text(json.dumps({"items": [{**held, "heldForYear": YEAR, "imdbID": "tt1"}]}))
    check("a held copy with no TMDb id is known by the IMDb id it was checked as",
          L.visible_films(Path(td) / "c.json", set(), YEAR)[2].get("tt1") == [("The Spider", 59.4)])
check("no film a person refused", not {f.get("tmdb") for f in FILMS} & {r["tmdb"] for r in lists["reject"]})
check("one page per film", len({f["slug"] for f in FILMS}) == len({f.get("tmdb") or f["title"] for f in FILMS}) == len(FILMS))
if YEAR == 1931:
    check("Frankenstein and Dracula", {3035, 138} <= {f.get("tmdb") for f in FILMS})
    # Duke: Cimarron's copyright is 1930. M already plays here.
    check("no Cimarron, no M", not {"Cimarron", "M"} & {f["title"] for f in FILMS})
# Printed 5, 14, and 16 January 1932 and renewed in 1959 (L2738, L2758, L2812): protected
# through 2027, whatever a list or an upload's year says.
later = {3019: "Dr. Jekyll and Mr. Hyde", 35545: "Mata Hari", 84298: "Arrowsmith"}
if YEAR == 1931:
    for tmdb, name in later.items():
        check("a film whose entry is 1932 is not promised for 2027", tmdb not in {f.get("tmdb") for f in FILMS}, name)
    listed = {"tmdb": 1, "title": "Mata Hari", "minutes": 89, "evidence": [{"list": "x"}]}
    entry = {"t": "MATA HARI", "y": 1932, "rl": 10, "r": "R1", "reg": "L1"}
    check("a named list does not outrank a printed 1932", L.later_entry(listed, [entry], 1931) == entry)
    check("this year's renewal stands before a later namesake",
          not L.later_entry({**listed, "evidence": [{"renewal": "R2"}]}, [entry], 1931))
    read = {**entry, "tmdb": 1}
    check("a person's 1932 reading stands before a same-title renewal the scan attached",
          L.later_entry({**listed, "evidence": [{"renewal": "R2"}]}, [read], 1931) == read)
    check("a 1941 remake's entry says nothing", not L.later_entry(listed, [{**entry, "y": 1941}], 1931))
    line = A_R.PD_BY_AGE
    for tmdb, name in later.items():
        upload = {"archiveID": f"new-upload-{tmdb}", "title": name, "year": 1931, "contentType": "feature-film",
                  "collections": ["feature_films"]}
        for how, it in (("by its TMDb id", {**upload, "tmdbID": tmdb, "title": "x"}), ("by its title", upload),
                        ("in a government collection", {**upload, "collections": ["prelinger"]})):
            A_R.PD_BY_AGE = 1932
            check(f"hidden on January 1, 2027, {how}", A_R.bucket(it)[1] == "hide", name)
            A_R.PD_BY_AGE = 1933
            check(f"released on January 1, 2028, {how}", A_R.bucket(it)[1] == "keep", name)
    A_R.PD_BY_AGE = 1932
    why = A_R.evidence_for({"archiveID": "u", "title": "Mata Hari", "year": 1931}, "copyright_claim_evidence")
    check("the manifest names the entry that holds it", "R229201" in why and "1932" in why, why)
    check("the 1920 film of the name is not held", A_R.bucket(
        {"archiveID": "silent", "title": "Dr. Jekyll and Mr. Hyde", "year": 1920, "tmdbID": 3016})[1] == "keep")
    A_R.PD_BY_AGE = line
check("a 62-minute film is not a 3-reel short", not L.fits_reels(3, 62))
check("a 7-reel feature of 71 minutes fits", L.fits_reels(7, 71))

# --- the pages ---
face = next(f for f in FILMS if f.get("ready") and f.get("minutes"))
other = next(f for f in FILMS if not f.get("ready"))


def row(film, aid, minutes=None):
    r = [aid, film["title"], YEAR, "feature-film", None] + [None] * 13
    r[17] = minutes or film["minutes"]
    return r


def built(day, rows):
    with tempfile.TemporaryDirectory() as td:
        urls = P.build(Path(td), rows, today=day)
        text = {u: (Path(td) / u[len(P.B.SITE) + 1:] / "index.html").read_text() for u in urls}
        return urls, text, (Path(td) / "arriving.json").read_text()


here = [row(face, "a-copy-of-it")]
url = f"{P.B.SITE}/{YEAR}/{face['slug']}/"
missing = f"{P.B.SITE}/{YEAR}/{other['slug']}/"
urls, eve, feed = built(EVE, here)
check("a page for the list and each film", len(urls) == len(FILMS) + 1)
for u, h in eve.items():
    for bad in ("archive.org/", "/#/item/", "Watch now", "Free to watch", "WatchAction", "isAccessibleForFree",
                ".mp4", "<video", "a-copy-of-it"):
        check(f"before the day, no {bad}", bad not in h, u)
    for good in ('property="og:title"', 'property="og:description"', f'<link rel="canonical" href="{u}">',
                 "This product uses the TMDB API but is not endorsed or certified by TMDB."):
        check(f"every page has {good[:30]}", good in h, u)
    check("no em dash in our words", "—" not in h.split('<div class="day">')[-1].split("</div>")[0], u)
check("the list has a picture to preview", 'property="og:image"' in eve[urls[0]])
check("the list links every film", all(f'href="/{YEAR}/{f["slug"]}/"' in eve[urls[0]] for f in FILMS))
check("the feed carries no upload's address", "archive.org" not in feed and "a-copy-of-it" not in feed)
check("a copy in hand is promised", "Plays here January 1" in eve[url])
check("no copy, no promise", "Plays here" not in eve[missing] and "don’t have a good copy yet" in eve[missing])
check("the words for after the day are on the page", f'data-after="In the US public domain since' in eve[missing])

_, day, feed = built(OPENS, here)
check("on the day a film in the catalog plays", f'{P.B.SITE}/#/item/a-copy-of-it">Watch now' in day[url])
check("a film with no copy still has no link", "Watch now" not in day[missing])
check("nothing on the day says it is still coming",
      not any("Enters the US public domain" in h or "Plays here January" in h or "data-after" in h for h in day.values()))
check("a film that plays leaves the arriving search", json.dumps(face["slug"]) not in feed)
_, day, _ = built(OPENS, [row(face, "a-trailer", minutes=2)])
check("a trailer is not the film", "Watch now" not in day[url])
_, day, _ = built(OPENS, [[*row(face, "remake")[:2], YEAR + 20, *row(face, "remake")[3:]]])
check("a remake is not the film", "Watch now" not in day[url])

_, day, _ = built(OPENS, [row(face, "it-colorized"), row(face, "it-as-released")])
check("the film as released stands before a colorized copy", "/#/item/it-as-released" in day[url])
check("a 5-minute copy of a 6-minute short is the short", L.same_length(5, 6))
check("a 17-minute chapter is not the serial", not L.same_length(17, 217))

twin = {**face, "title": "The Village Barber"}      # TMDb gives two Iwerks cartoons one poster
borrowed = [*row(twin, "another-film")[:4], f"https://image.tmdb.org/t/p/w500{face['poster']}", *row(twin, "x")[5:]]
_, day, _ = built(OPENS, [borrowed, row(face, "the-film")])
check("a shared poster never beats the title", "/#/item/the-film" in day[url])
_, day, _ = built(OPENS, [[*borrowed[:2], YEAR - 1, *borrowed[3:]]])
check("last year's film with the same poster is not the film", "Watch now" not in day[url])
_, day, _ = built(OPENS, [[*row(face, "no-length")[:17], None]])
check("an upload of unknown length is not vouched for", "Watch now" not in day[url])
_, day, _ = built(OPENS, json.loads((REPO / "catalog-index.json").read_text())["items"])
if us_date.us_today() < OPENS:
    check("today's catalog plays none of them", not any("Watch now" in h for h in day.values()))
turned = re.sub(r'data-after="([^"]*)">[^<]*', r'>\1', eve[urls[0]])
check("read after the day, the list says nothing is still to come",
      not re.search(r"that day|Playing January|enter the US", turned.split("<main>")[1]))

late = next((f for f in FILMS if f.get("ready") and not f["date"].startswith(str(YEAR))), None)
check("a film copyrighted in the year and released the next is listed", late is not None)
if late:
    r = row(late, "released-late")
    r[2] = int(late["date"][:4])
    _, day, _ = built(OPENS, [r])
    check("and plays on the day", "/#/item/released-late" in day[f"{P.B.SITE}/{YEAR}/{late['slug']}/"])
bare = next((f for f in FILMS if not f.get("tmdb")), None)
if bare:
    page = eve[f"{P.B.SITE}/{YEAR}/{bare['slug']}/"]
    check("a film TMDb does not know cites nothing of TMDb's",
          "themoviedb.org/movie" not in page and "Synopsis from TMDb" not in page and "Plays here January 1" in page)
    _, day, _ = built(OPENS, [row(bare, "bare-copy")])
    check("and plays on the day", "/#/item/bare-copy" in day[f"{P.B.SITE}/{YEAR}/{bare['slug']}/"])

# --- January 1 is the United States' ---
utc = dt.timezone.utc
check("the runner's new year is still December 31 here",
      us_date.us_today(dt.datetime(YEAR + 96, 1, 1, 7, 59, tzinfo=utc)) == EVE)
check("and then it is not", us_date.us_today(dt.datetime(YEAR + 96, 1, 1, 8, 0, tzinfo=utc)) == OPENS)
for name in ("audit_rights", "remediate_catalog", "social_select", "discover_pd_wants",
             "discover_archive_collections", "build_catalog_index"):
    text = (REPO / "tools" / f"{name}.py").read_text()
    check(f"{name} draws the age line in US time",
          "date.today().year - 9" not in text and "us_today().year - 9" in text)
import takedown_check  # noqa: E402
import takedown_lib  # noqa: E402
new_year = dt.datetime(YEAR + 96, 1, 1, 4, 30, tzinfo=utc)       # the nightly publish, still December 31 here
takedown_lib.us_today = takedown_check.us_today = lambda: us_date.us_today(new_year)
check("a claim until the new year holds through December 31",
      len(takedown_lib.load()) == sum(not k.startswith("_") and v.get("until", YEAR + 96) >= YEAR + 96
          for k, v in json.loads(takedown_lib.path().read_text()).items()))
check("and age is judged on the same day", not takedown_check.public_domain_by_age(YEAR))

# --- asking archive.org for the rest ---
catalog = [{"title": other["title"], "year": YEAR, "tmdbID": other["tmdb"], "excluded": True}]
queue = {"candidates": []}
check("nothing is asked for before the day", W.feed_arriving(queue, EVE, DATA, catalog) == [])
asked = {w["tmdbID"] for w in W.feed_arriving(queue, OPENS, DATA, catalog)}
check("a film whose only copy is hidden is asked for", other["tmdb"] in asked)
check("a film with a copy in hand is not", face["tmdb"] not in asked)
catalog[0].pop("excluded")
check("nor one that plays", other["tmdb"] not in {w["tmdbID"] for w in W.feed_arriving(queue, OPENS, DATA, catalog)})
c = {"source": "arriving", "tmdbID": other["tmdb"], "status": "unresolved", "discovered_at": f"{OPENS}T09:00:00Z"}
queue["candidates"] = [c]
W.feed_arriving(queue, OPENS + dt.timedelta(days=29), DATA, [])
check("a miss waits 30 days", c["status"] == "unresolved")
W.feed_arriving(queue, OPENS + dt.timedelta(days=30), DATA, [])
check("then is asked again", c["status"] == "new")

# A film whose first answer is the hidden copy already here gets the next one.
import archive_lib as A  # noqa: E402
A.adv_search = lambda *a, **k: [{"identifier": i, "title": "Graft", "year": YEAR, "downloads": n}
                                for i, n in (("have-it", 9000), ("another", 10))]
check("the next copy answers", A.resolve_title("Graft", YEAR, None, skip={"have-it"})[0] == "another")
A.adv_search = lambda *a, **k: [{"identifier": "have-it", "title": "Graft", "year": YEAR},
                                {"identifier": "namesake", "title": "Graft", "year": 1987}]
check("a namesake from another year does not", A.resolve_title("Graft", YEAR, None, skip={"have-it"}, same_year=True)[0] is None)
check("and nothing else changes", A.resolve_title("Graft", YEAR, None)[0] == "have-it")

print(f"arriving: {len(FILMS)} films, {'FAILED ' + str(len(failed)) if failed else 'all checks passed'}")
sys.exit(bool(failed))
