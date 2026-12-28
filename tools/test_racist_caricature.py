#!/usr/bin/env python3
"""A film whose whole premise is racist caricature is hidden on every surface
(Decision 210; owner, 2026-12-28: "You should hide all racist movies from the app").

Seen by a person: the title is in no search, grid, shelf or page. Cases are what
the catalog held that day, including the copies the older rule walked past: an
uploader's longer title, a variant title, a Bosko short without his name in it, a
short typed as live action. Controls: a different film under the same title, a
cartoon with one bad scene (kept, never recommended), a film ABOUT racism. The
borderline films the owner was shown are a list of their own (Decision 211), so a
classic he did not name still stays.
"""
import json
import sys
import tempfile
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import remediate_catalog as R
import takedown_lib as T
from drop_hidden_site_files import hidden_for_rights

ok = True


def check(name, got, want):
    global ok
    good = got == want
    ok &= good
    print(f"  {'ok  ' if good else 'FAIL'} {name}" + ("" if good else f"  got={got!r} want={want!r}"))


def film(title, year, kind="animation", **kw):
    return {"archiveID": title.lower().replace(" ", "-"), "title": title, "year": year,
            "contentType": kind, **kw}


def hidden(it):
    R.exclude_racist_films([it], Counter())
    return it.get("excludedReason") == "racist_film"


for name, it in [
        ("the record (Censored Eleven)", film("Jungle Jitters", 1938)),
        ("... without punctuation", film("Goldilocks and the Jivin Bears", 1944)),
        ("... inside an uploader's longer title",
         film("Merrie Melodies - Hittin The Trail For Hallelujah Land", 1931)),
        ("... under its variant title", film("Hittin' The Trail To Hallelujah Land", 1931)),
        ("a documented title with no tag", film("Scrub Me Mama with a Boogie Beat", 1941)),
        ("a series by its character's name", film("Bosko's Holiday", 1931)),
        ("... by its film's title alone", film("Congo Jazz", 1930)),
        ("... with the article dropped, typed as a short", film("The Dumb Patrol", 1931, "short-film")),
        ("live action by title and year", film("Revival Day", 1930, "short-film")),
        ("a cartoon's own clear tag", film("The Chinaman", 1920, keywords=["racist stereotype"])),
        ("... in a subject phrase split on ';'",
         film("X", 1940, subjects=["vintage cartoons; Censored Eleven"])),
        ("a classic the owner chose to hide (Decision 211)", film("The Jazz Singer", 1927, "silent-film")),
        ("... a cartoon he chose, whatever its tag", film("Santa's Surprise", 1947)),
        ("... a chapter of a serial he chose", film("Shadow of Chinatown: The Bomb", 1936, "short-film")),
        ("... a whole series he chose", film("The Adventures of Dr. Fu Manchu", 1956, "tv-series"))]:
    check(name, hidden(it), True)

for name, it in [
        ("another film of the same title (the 1950 vulture cartoon)", film("All This and Rabbit Stew", 1950)),
        ("a title that only contains a short listed one", film("Bold Anything Goes", 1930)),
        ("a cartoon with one bad scene", film("Toyland Premiere", 1934, keywords=["ethnic stereotype"])),
        ("'banned' alone (the Hays Code)", film("Betty Boop Halloween Party", 1933, subjects=["banned cartoons"])),
        ("a film about racism", film("Crisis in Levittown", 1957, "short-film", subjects=["racism"])),
        ("a classic with a blackface scene he was not shown",
         film("Swing Time", 1936, "feature-film", keywords=["blackface"])),
        ("a classic he was shown and kept (Decision 211)", film("Broken Blossoms", 1919, "silent-film")),
        ("... an Our Gang short he kept", film("The Kid from Borneo", 1933, "short-film")),
        ("... another he kept", film("Washee-Ironee", 1934, "short-film")),
        ("a later film of a listed title", film("The Jazz Singer", 1952, "feature-film")),
        ("a listed title inside another film's", film("Big Boy Rides Again", 1931, "feature-film")),
        ("another show's episode of a listed name",
         film("Racket Squad - Check and Double Check", 1952, "tv-special")),
        ("a rebuttal to The Birth of a Nation", film("The Birth of a Race", 1918, "silent-film"))]:
    check("control: " + name, hidden(it), False)

weak = film("Toyland Premiere", 1934, keywords=["ethnic stereotype"])
R.flag_propaganda([weak], Counter(), table={})
check("the one with a bad scene is still never recommended (Decision 174)", weak.get("noRecommend"), True)

it = film("Jungle Jitters", 1938)
hidden(it)
check("its subtitles leave the site too", hidden_for_rights(it), True)
R.exclude_racist_films([it], Counter(), table={"not": {it["archiveID"]: "looked at"}})
check("a title a person keeps comes back", it.get("excluded"), False)
both = {**film("Bosko in Person", 1933), "excluded": True}
hidden(both)
R.exclude_racist_films([both], Counter(), table={})
check("... unless its rights had hidden it already", both["excluded"], True)
gone = {**film("Jungle Jitters", 1938), "excluded": True, "excludedReason": "takedown"}
R.exclude_racist_films([gone], Counter(), table={})
check("a takedown is never undone by this rule", gone["excluded"], True)

for name, title, year, plays, want in [
        ("a harmless title that plays a hidden cartoon", "A Tale of Two Kitties", 1942, "Jungle Jitters (1938).mp4", True),
        ("... in a collection", "Restored Looney Tunes", 1930, "02 - Congo Jazz.ia.mp4", True),
        ("... by the character's name", "Cartoons", 1932, "Bosko_at_the_Zoo.mp4", True),
        ("control: the file is another film of that name", "All This and Rabbit Stew", 1950,
         "All This and Rabbit Stew (1950).mp4", False),
        ("control: a file that says nothing", "A Tale of Two Kitties", 1942, "1942-kitties.mp4", False)]:
    check(name, hidden(film(title, year, videoFile={"name": plays})), want)

# The same shorts filed as episodes of a "TV" collection were live on 2026-12-28.
with tempfile.TemporaryDirectory() as d:
    (Path(d) / "series").mkdir()
    for slug, genre, titles in [("early-cartoons", "Animation", ["Congo Jazz [9-22-30 LT]", "Smile, Darn Ya, Smile!"]),
                                ("a-live-show", "Drama", ["Hold Anything", "Congo Jazz"]),
                                ("shorts-by-name-and-year", "Comedy", ["Boxing Gloves (1929)", "Bear Shooters (1930)",
                                                                        "The Kid from Borneo (1933)", "Washee-Ironee (1934)"]),
                                ("a-genreless-show", None, ["Japoteurs", "Volcano"])]:
        (Path(d) / "series" / f"{slug}.json").write_text(json.dumps({
            "seriesID": slug, "yearStart": 1930, "genres": [genre] if genre else [], "episodesCount": 2,
            "seasons": [{"episodes": [{"archiveID": f"{slug}@{i}", "title": t} for i, t in enumerate(titles)]}]}))
    R._racist_table()["add"]["a-genreless-show@0"] = "listed by its id"
    T.strip_spines({}, Path(d))
    left = {f.stem: [e["title"] for s in json.loads(f.read_text())["seasons"] for e in s["episodes"]]
            for f in (Path(d) / "series").glob("*.json")}
check("the same short filed as an episode is hidden, its neighbor stays", left["early-cartoons"], ["Smile, Darn Ya, Smile!"])
check("a short filed under its own name and year is hidden in any show, and the two he kept stay",
      left["shorts-by-name-and-year"], ["Bear Shooters (1930)", "The Kid from Borneo (1933)", "Washee-Ironee (1934)"])
check("an episode listed by its id is hidden in any show", left["a-genreless-show"], ["Volcano"])
check("control: a live show's episode that shares the name stays", left["a-live-show"], ["Hold Anything", "Congo Jazz"])
card = {**film("The Adventures of Dr. Fu Manchu", 1956, "tv-series"), "archiveID": "series:fu", "seriesID": "fu"}
hidden(card)
check("a hidden series takes its episodes with it", T.hidden_series_slugs([card]), {"fu"})

print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
