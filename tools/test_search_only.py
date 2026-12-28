#!/usr/bin/env python3
"""The Birth of a Nation is found by typing its title, and nothing else leads to it
(Decision 210; owner, 2026-12-28: it "can continue to be searchable (but never
recommended or surfaced via anything other than direct search)").

Builds the app database, the web index, the site's pages and the outside feeds
from three films: this one, a copy of it uploaded tomorrow under another name, and
an ordinary film by the same director. Then it asks each what the apps ask.
"""
import json
import sqlite3
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_film_feeds
import build_mcp_data
import build_roku_search_feed
import build_sqlite as B
import remediate_catalog as R
import withhold_index_rows as W

REPO = Path(__file__).resolve().parent.parent
ok = True


def check(name, got, want=True):
    global ok
    good = got == want
    ok &= good
    print(f"  {'ok  ' if good else 'FAIL'} {name}" + ("" if good else f"  got={got!r} want={want!r}"))


def film(aid, title, **kw):
    return {"archiveID": aid, "title": title, "year": 1915, "decade": 1910, "contentType": "silent-film",
            "director": "D. W. Griffith", "cast": [{"name": "Lillian Gish"}], "genres": ["Drama", "War"],
            "keywords": ["american civil war"], "studios": ["Epoch"], "collections": ["silent_films"],
            "shelves": ["silent-hall-of-fame"], "synopsis": "A family in the Civil War.",
            "runtimeSeconds": 11000, "popularityScore": 90, "imdbRating": 6.1, "imdbVotes": 27000,
            "posterURL": "https://image.tmdb.org/t/p/w500/x.jpg", "hasRealArtwork": True, "artworkSource": "tmdb",
            "rightsStatus": "public_domain", "playbackVerified": True, "numReviews": 50, "views30d": 900,
            "downloadURL": f"https://archive.org/download/{aid}/{aid}.mp4", **kw}


SO, NEW, OTHER = "nation-1915", "upload-of-tomorrow", "way-down-east"
items = [film(SO, "The Birth of a Nation", imdbID="tt0004972"),
         film(NEW, '"The Birth of a Nation" part I', runtimeSeconds=5000),
         film(OTHER, "Way Down East", year=1920)]
R.flag_propaganda(items, Counter(), table={})
check("both copies are search only", [i["archiveID"] for i in items if i.get("searchOnly")], [SO, NEW])
other = [film("n", "The Birth of a Nation", year=2016), film("r", "The Birth of a Race", year=1918)]
R.flag_propaganda(other, Counter(), table={})
check("control: the 2016 film and the 1918 rebuttal are not", [bool(i.get("searchOnly")) for i in other], [False, False])

with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    db = sqlite3.connect(tmp / "c.sqlite")
    B.create_schema(db)
    B.populate_items(db, items)
    db.commit()

    def ids(sql, *a):
        return {r[0] for r in db.execute(sql, a)}
    both = {SO, NEW}
    fts = "SELECT archiveID FROM items_fts WHERE items_fts MATCH ?"
    check("search by title finds it", both <= ids(fts, '"birth"* "nation"*'))
    for q in ("griffith", "gish", "civil", "drama"):
        check(f"a search for {q!r} does not", ids(fts, f'"{q}"*') & both, set())
        check(f"control: it does find the other film ({q!r})", OTHER in ids(fts, f'"{q}"*'))
    check("no movie grid (the apps' own rule)", ids(
        "SELECT archiveID FROM items i WHERE i.contentType NOT IN ('tv-series','tv-special','tv-episode')"), {OTHER})
    check("no TV grid", ids("SELECT archiveID FROM items WHERE contentType IN ('tv-series','tv-special')"), set())
    for t in ("item_genres", "item_keywords", "item_studios", "item_collections", "item_shelves"):
        check(f"no row in {t}", ids(f"SELECT archiveID FROM {t}") & both, set())
    check("on no director's row", ids("SELECT archiveID FROM items WHERE director = ?", "D. W. Griffith"), {OTHER})
    check("no hidden gem, never recommended",
          db.execute("SELECT MAX(hiddenGem), MIN(noRecommend) FROM items WHERE archiveID IN (?,?)", (SO, NEW)).fetchone(), (0, 1))
    check("the Detail page keeps its facts",
          json.loads(db.execute("SELECT json FROM item_json WHERE archiveID=?", (SO,)).fetchone()[0])["director"], "D. W. Griffith")

    # The site's pages, from an index shaped as build_catalog_index writes it.
    row = B.search_only_row(items[0])
    fields = ["id", "title", "year", "contentType", "poster", "pro", "search", "backdrop", "playable", "documentary",
              "rating10", "votes", "director", "genres", "color", "bif", "heroSafe", "minutes", "noRecommend"]
    index = {"fields": fields, "searchOnly": {SO: "silent-film"}, "items": [
        [SO, row["title"], 1915, row["contentType"], None, 1, None, None, 1, 0, None, None, None, None, None, 0, 0, 183, 1],
        [OTHER, "Way Down East", 1920, "silent-film", None, 1, None, None, 1, 0, 72, 5000, "D. W. Griffith", "Drama", None, 0, 1, 145, 0]]}
    (tmp / "i.json").write_text(json.dumps(index))
    (tmp / "d").mkdir()
    (tmp / "d" / "00.json").write_text(json.dumps({
        SO: [None, "x", "D. W. Griffith", [["Lillian Gish"]]],
        OTHER: [None, "x", "D. W. Griffith", [["Lillian Gish"]], None, None, None, None, None, None, [SO]]}))
    subprocess.run([sys.executable, str(REPO / "tools/build_share_pages.py"), "--out", str(tmp / "site"), "--index",
                    str(tmp / "i.json"), "--details", str(tmp / "d"), "--state-url", "", "--page-extras", str(tmp / "none"),
                    "--aliases", str(tmp / "none.json"), "--episodes", str(tmp / "none.json")], check=True, capture_output=True)
    page = (tmp / "site/item" / SO / "index.html").read_text()
    check("a link somebody was sent still opens", "The Birth of a Nation" in page)
    check("... and search engines are asked to leave it out", 'name="robots" content="noindex"' in page)
    check("... under its own kind, not 'Episode'", "Silent film" in page and "Episode" not in page)
    linked = [str(p.relative_to(tmp)) for p in (tmp / "site").rglob("*")
              if p.is_file() and p.parent.name != SO and f"/item/{SO}" in p.read_text(errors="ignore")]
    check("no other page, A to Z list or sitemap links to it", linked, [])
    check("control: the other film is listed", f"/item/{OTHER}" in (tmp / "site/films/w/index.html").read_text())
    subprocess.run([sys.executable, str(REPO / "tools/build_people_index.py"), "--details", str(tmp / "d"), "--index",
                    str(tmp / "i.json"), "--out", str(tmp / "p.json")], check=True, capture_output=True)
    check("on no actor's list", json.loads((tmp / "p.json").read_text()), {"Lillian Gish": [OTHER]})
    films, _words = build_mcp_data.build(index)
    check("not offered by the assistant endpoint", {a for s in films.values() for a in s}, {OTHER})

feed, _ = build_film_feeds.films({"items": items}, {SO, NEW, OTHER})
check("in no playlist", [i["archiveID"] for i in feed], [OTHER])
check("not in Roku's own search feed",
      build_roku_search_feed.eligibility(items[0], {SO}, "guaranteed"), "search_only")

# The macOS clip browser reads its own index, which only grows.
clips = sqlite3.connect(":memory:")
clips.execute("CREATE TABLE shots(id TEXT, archiveID TEXT)")
clips.executemany("INSERT INTO shots VALUES (?,?)", [("a", SO), ("b", "hid"), ("c", OTHER), ("d", "dead")])
cat = items + [{"archiveID": "hid", "excluded": True, "excludedReason": "racist_film"},
               {"archiveID": "dead", "excluded": True, "excludedReason": "not_a_film"}]
W.withhold(clips, {i["archiveID"] for i in cat if W.withheld(i)})
check("its shots and a hidden film's leave the clip index",
      sorted(r[0] for r in clips.execute("SELECT archiveID FROM shots")), ["dead", OTHER])
hid = {"excluded": True, "excludedReason": "not_a_film", "contentType": "tv-special", "year": 1932}
for name, it, want in [("a Bosko reel hidden first as not a film", {**hid, "title": "Every Bosko Cartoon"}, True),
                       ("control: another reel hidden that way", {**hid, "title": "Every Popeye Cartoon"}, False),
                       ("control: a live film with a tag about racism",
                        {**hid, "title": "Trader Hound", "keywords": ["racist stereotype"]}, False),
                       ("control: a visible film", {"title": "Bosko", "contentType": "animation"}, False)]:
    check("out of the index: " + name, W.withheld({"archiveID": "x", **it}), want)
with tempfile.TemporaryDirectory() as d:
    (Path(d) / "series").mkdir()
    for slug in ("hidden-show", "claimed-show"):
        (Path(d) / "series" / f"{slug}.json").write_text(json.dumps(
            {"seasons": [{"episodes": [{"archiveID": f"{slug}-1"}, {"archiveID": f"{slug}-2@e01"}]}]}))
    cards = [{"archiveID": "series:hidden-show", "seriesID": "hidden-show", "excluded": True, "excludedReason": "racist_film"},
             {"archiveID": "series:claimed-show", "seriesID": "claimed-show", "excluded": True, "copyrightClaimEvidence": {"via": "R1"}}]
    check("a hidden series' episodes leave the index, a claimed one's are not this rule's",
          W.episodes_of_hidden_series(cards, d), {"hidden-show-1", "hidden-show-2"})
clips.executemany("INSERT INTO shots VALUES (?,?)", [(str(n), f"f{n}") for n in range(100)])
try:
    W.withhold(clips, {f"f{n}" for n in range(60)})
    check("a broken catalog empties nothing", False)
except SystemExit:
    check("a broken catalog empties nothing", clips.execute("SELECT COUNT(*) FROM shots").fetchone()[0], 102)

print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
