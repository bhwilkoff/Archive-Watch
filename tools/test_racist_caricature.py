#!/usr/bin/env python3
"""A film whose whole premise is racist caricature is hidden on every surface
(Decision 210; owner, 2026-12-28: "You should hide all racist movies from the app").

Seen by a person: the title is in no search, grid, shelf or page. Cases are what
the catalog held that day, including the copies the older rule walked past: an
uploader's longer title, a variant title, a Bosko short without his name in it, a
short typed as live action. Controls: a different film under the same title, a
cartoon with one bad scene (kept, never recommended), a film ABOUT racism, a
classic with a blackface scene (the owner's choice, not this rule's).
"""
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import remediate_catalog as R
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
         film("X", 1940, subjects=["vintage cartoons; Censored Eleven"]))]:
    check(name, hidden(it), True)

for name, it in [
        ("another film of the same title (the 1950 vulture cartoon)", film("All This and Rabbit Stew", 1950)),
        ("a title that only contains a short listed one", film("Bold Anything Goes", 1930)),
        ("a cartoon with one bad scene", film("Santa's Surprise", 1947, keywords=["ethnic stereotype"])),
        ("'banned' alone (the Hays Code)", film("Betty Boop Halloween Party", 1933, subjects=["banned cartoons"])),
        ("a film about racism", film("Crisis in Levittown", 1957, "short-film", subjects=["racism"])),
        ("a classic with a blackface scene", film("The Jazz Singer", 1927, "silent-film", keywords=["blackface"])),
        ("a rebuttal to The Birth of a Nation", film("The Birth of a Race", 1918, "silent-film"))]:
    check("control: " + name, hidden(it), False)

weak = film("Santa's Surprise", 1947, keywords=["ethnic stereotype"])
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

print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
