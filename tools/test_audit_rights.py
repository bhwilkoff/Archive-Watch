#!/usr/bin/env python3
"""
test_audit_rights.py — fast, network-free regression guard for the rights audit
(Decision 027). Verifies the keep/hide bucketing, the licenseurl rescue logic
(esp. the old-style `licenses/publicdomain` URL that must NOT rescue a modern
film), and that build_sqlite + the seed selection actually SKIP excluded items.

Run: python tools/test_audit_rights.py   (exit 0 = pass)
"""
import sys, sqlite3, tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
# The fixtures were written against the 2026 age line, which moves every January 1
# (Decision 137): pin the date before the rules read it.
import datetime, us_date  # noqa: E401,E402
us_date.us_today = lambda now=None: datetime.date(2026, 6, 1)
import audit_rights as A
import build_sqlite as B

CC0 = "http://creativecommons.org/publicdomain/zero/1.0/"
PDMARK = "http://creativecommons.org/publicdomain/mark/1.0/"
OLDPD = "http://creativecommons.org/licenses/publicdomain/"   # the substring trap
CCBYSA = "https://creativecommons.org/licenses/by-sa/4.0/"

CASES = [
    # CC0 keeps any year; PD-Mark/old-PD/no-license do NOT rescue a modern film
    # Still hidden, and now for the TRUE reason: this is not "a modern film with
    # no dedication" (it has a PD mark) — it is a studio release wearing a
    # dedication its uploader had no standing to make. Both buckets hide; the
    # rejected manifest now says which.
    ({"archiveID": "a", "title": "Peanuts", "year": 2015, "contentType": "feature-film",
      "rightsStatus": "public_domain", "colorMode": "color", "artworkSource": "tmdb",
      "tmdbID": 1, "archiveLicense": PDMARK, "rightsConfirmed": True}, "uploader_cannot_dedicate"),
    ({"archiveID": "a", "title": "Sita", "year": 2008, "contentType": "feature-film",
      "rightsStatus": "public_domain", "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_licence_only"),
    ({"archiveID": "a", "title": "Sita (corroborated)", "rightsCorroborated": {"source": "https://www.wikidata.org/entity/Q1", "via": "test"}, "year": 2008, "contentType": "feature-film",
      "rightsStatus": "public_domain", "archiveLicense": CC0, "rightsConfirmed": True}, "safe_archive_license"),
    ({"archiveID": "a", "title": "CCbysa", "year": 2012, "contentType": "feature-film",
      "rightsStatus": "public_domain", "archiveLicense": CCBYSA, "rightsConfirmed": True}, "uploader_licence_only"),
    ({"archiveID": "a", "title": "CCbysa (corroborated)", "rightsCorroborated": {"source": "https://www.wikidata.org/entity/Q1", "via": "test"}, "year": 2012, "contentType": "feature-film",
      "rightsStatus": "public_domain", "archiveLicense": CCBYSA, "rightsConfirmed": True}, "safe_archive_license"),
    # the substring trap: old-style licenses/publicdomain must be year-gated
    ({"archiveID": "a", "title": "modern oldPD", "year": 2014, "contentType": "feature-film",
      "rightsStatus": "public_domain", "archiveLicense": OLDPD, "rightsConfirmed": True}, "modern_copyright_confirmed"),
    ({"archiveID": "a", "title": "1972 oldPD", "year": 1972, "contentType": "feature-film",
      "rightsStatus": "public_domain", "archiveLicense": OLDPD, "rightsConfirmed": True}, "safe_archive_license"),
    # year tiers + collections
    ({"archiveID": "a", "title": "NotLD", "year": 1968, "contentType": "feature-film",
      "rightsStatus": "public_domain", "colorMode": "bw"}, "renewal_zone_bw"),
    ({"archiveID": "a", "title": "silent", "year": 1922, "contentType": "silent-film",
      "rightsStatus": "public_domain"}, "safe_pd_age"),
    # 2026-09-10: a bare CC CLAIM does not rescue a 1964-77 studio film; a real
    # licence still does; the 5,000-vote footprint gate hides the studio film;
    # a documented PD-by-defect cult film with the same footprint stays.
    ({"archiveID": "a", "title": "The Sand Pebbles", "year": 1966, "contentType": "feature-film",
      "rightsStatus": "creative_commons", "imdbVotes": 17295}, "renewal_zone_commercial"),
    ({"archiveID": "a", "title": "A Bridge Too Far", "year": 1977, "contentType": "feature-film",
      "rightsStatus": "creative_commons", "colorMode": "color"}, "renewal_zone"),
    ({"archiveID": "a", "title": "Licensed 1970", "year": 1970, "contentType": "feature-film",
      "rightsStatus": "creative_commons", "archiveLicense": CCBYSA}, "safe_cc"),
    ({"archiveID": "a", "title": "Santa Claus Conquers the Martians", "year": 1964, "contentType": "feature-film",
      "rightsStatus": "public_domain", "imdbVotes": 12783, "colorMode": "color"}, "renewal_zone"),
    # 2026-09-10: a pre-1964 year the item's own id / releaseDate contradicts is a wrong match
    ({"archiveID": "the.-tinder.-swindler.-2022.720p", "title": "The Swindler", "year": 1919,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "wrongmatch_idyear"),
    # A title-resolved want judged wrong against the Archive's own title hides
    # BEFORE every rescue — the record wears the want's 1922 identity.
    ({"archiveID": "cartoon-female-image-gallery-11-minnie-mouse-and-daisy-duck",
      "title": "Cartoon Female Image Gallery #11 - Minnie Mouse and Daisy Duck", "year": 1922,
      "contentType": "animation", "rightsStatus": "public_domain", "imdbID": "tt0013392",
      "wrongMatchTitle": {"want": "Minnie", "reason": "stray words"}}, "wrongmatch_title"),
    # ...and a gov-collection item with the marker still hides (the marker beats safe_gov).
    ({"archiveID": "nasa-thing", "title": "NASA Seals", "year": 2008, "collections": ["nasa"],
      "contentType": "animation", "rightsStatus": "public_domain",
      "wrongMatchTitle": {"want": "NASA Seals", "reason": "stray words"}}, "wrongmatch_title"),
    # Negative control: the same 1922 record WITHOUT the marker keeps as before.
    ({"archiveID": "minnie-1922-marshall-neilan", "title": "Minnie", "year": 1922,
      "contentType": "silent-film", "rightsStatus": "public_domain", "imdbID": "tt0013392"}, "safe_pd_age"),
    ({"archiveID": "opening-closing-to-harry-potter-and-the-prisoner-of-azkaban-2004",
      "title": "The Prisoner", "year": 1923, "contentType": "feature-film",
      "rightsStatus": "public_domain"}, "wrongmatch_idyear"),
    # the controls: a restoration year, a colorized reissue, a year that IS the
    # title, and a YouTube rip of a PD film are all still the old film
    ({"archiveID": "m-1951-restored-movie-720p-hd", "title": "M", "year": 1931,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "presumed_pd"),
    ({"archiveID": "algiers-1983-colorized-movie-576p-sd", "title": "Algiers", "year": 1938,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "presumed_pd"),
    ({"archiveID": "koko-in-1999_1927", "title": "Koko in 1999", "year": 1927,
      "contentType": "animation", "rightsStatus": "public_domain"}, "safe_pd_age"),
    ({"archiveID": "LuisBunuelUnChienAndalou1928YouTube", "title": "Un Chien Andalou", "year": 1928,
      "contentType": "silent-film", "rightsStatus": "public_domain"}, "safe_pd_age"),
    ({"archiveID": "TheGeneral720p1926", "title": "The General", "year": 1926,
      "contentType": "silent-film", "rightsStatus": "public_domain"}, "safe_pd_age"),
    ({"archiveID": "2000_leagues_under_the_sea_ipod", "title": "20,000 Leagues Under the Sea", "year": 1916,
      "contentType": "silent-film", "rightsStatus": "public_domain"}, "safe_pd_age"),
    ({"archiveID": "the-rag-man-exit-smiling-tcm-12.04.2005", "title": "Exit Smiling", "year": 1926,
      "contentType": "silent-film", "rightsStatus": "public_domain"}, "safe_pd_age"),
    ({"archiveID": "a", "title": "NASA", "year": 2019, "contentType": "documentary",
      "rightsStatus": "public_domain", "collections": ["nasa"]}, "safe_gov"),
    ({"archiveID": "a", "title": "presumed", "year": 1955, "contentType": "feature-film",
      "rightsStatus": "public_domain"}, "presumed_pd"),
    # modern needs confirm before it can be hidden; bw modern routes to re-date
    ({"archiveID": "a", "title": "unconf", "year": 2011, "contentType": "feature-film",
      "rightsStatus": "public_domain", "colorMode": "color"}, "modern_copyright_unconfirmed"),
    ({"archiveID": "a", "title": "bwunconf", "year": 2011, "contentType": "feature-film",
      "rightsStatus": "public_domain", "colorMode": "bw"}, "wrongmatch_bw"),
    # commercials: own surface
    ({"archiveID": "a", "title": "ad2025", "year": 2025, "contentType": "commercial",
      "rightsStatus": "public_domain"}, "commercial_modern_risk"),
    ({"archiveID": "a", "title": "jeans83", "year": 1983, "contentType": "commercial",
      "rightsStatus": "public_domain"}, "commercial_modern_risk"),
    ({"archiveID": "a", "title": "jeans77", "year": 1977, "contentType": "commercial",
      "rightsStatus": "public_domain"}, "commercial_keep"),
    ({"archiveID": "bandicam-2023-x", "title": "Logos compilation", "year": 1985,
      "contentType": "commercial", "rightsStatus": "public_domain"}, "commercial_slop"),
    # false-positive guards: vintage single ads must NOT be slop
    ({"archiveID": "a", "title": "Pillsbury Cake Mix Commercial", "year": 1962,
      "contentType": "commercial", "rightsStatus": "public_domain"}, "commercial_keep"),
    ({"archiveID": "a", "title": "Classic Commercials for Defunct Products, Part 4", "year": 1960,
      "contentType": "commercial", "rightsStatus": "public_domain"}, "commercial_keep"),
    ({"archiveID": "a", "title": "Disney Junior Commercial Breaks", "year": 1985,
      "contentType": "commercial", "rightsStatus": "public_domain"}, "commercial_slop"),
    # renewed-copyright classics (1929-63 presumed-PD tier) — hide; precise so PD
    # B-movies / silents / parodies that share a word are NOT caught.
    ({"archiveID": "a", "title": "Gone with the Wind (1939)", "year": 1939,
      "contentType": "feature-film", "rightsStatus": "public_domain", "tmdbID": 770}, "renewed_copyright_classic"),
    ({"archiveID": "a", "title": "King Kong 1933 Español", "year": 1933,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "renewed_copyright_classic"),
    ({"archiveID": "a", "title": "Psycho (1960)", "year": 1960,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "renewed_copyright_classic"),
    ({"archiveID": "a", "title": "Anatomy Of A Psycho", "year": 1961,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "presumed_pd"),
    ({"archiveID": "a", "title": "The Giant Claw (1957) Colorized", "year": 1957,
      "contentType": "feature-film", "rightsStatus": "public_domain"}, "presumed_pd"),
    ({"archiveID": "a", "title": "The Wonderful Wizard of Oz", "year": 1910,
      "contentType": "silent-film", "rightsStatus": "public_domain"}, "safe_pd_age"),
    # even a bogus CC claim doesn't rescue a renewed classic
    ({"archiveID": "a", "title": "Casablanca (1942)", "year": 1942,
      "contentType": "feature-film", "rightsStatus": "creative_commons"}, "renewed_copyright_classic"),

    # 2026-09-11 — a CC0 DEDICATION nobody had standing to make. CC0 is a waiver
    # only an owner can sign, and `imdbVotes: None` on a studio work means
    # nobody enriched it, not that nobody watched it. The external match is what
    # establishes the work as a published release.
    #
    # CONTROLS FIRST — every one of these must still be KEPT:
    ({"archiveID": "a", "title": "creator CC0, no match", "year": 2008,
      "contentType": "feature-film", "rightsStatus": "public_domain",
      "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_licence_only"),
    ({"archiveID": "a", "title": "creator CC0, no match (corroborated)", "rightsCorroborated": {"source": "https://www.wikidata.org/entity/Q1", "via": "test"}, "year": 2008,
      "contentType": "feature-film", "rightsStatus": "public_domain",
      "archiveLicense": CC0, "rightsConfirmed": True}, "safe_archive_license"),
    ({"archiveID": "vimeo-24595853", "title": "self-published CC0 short", "year": 2011,
      "contentType": "animation", "rightsStatus": "public_domain", "imdbID": "tt1995250",
      "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_licence_only"),
    ({"archiveID": "vimeo-24595853", "title": "self-published CC0 short (corroborated)", "rightsCorroborated": {"source": "https://www.wikidata.org/entity/Q1", "via": "test"}, "year": 2011,
      "contentType": "animation", "rightsStatus": "public_domain", "imdbID": "tt1995250",
      "archiveLicense": CC0, "rightsConfirmed": True}, "safe_archive_license"),
    ({"archiveID": "youtube-27lZiillddg", "title": "Fossils", "year": 2021,
      "contentType": "animation", "rightsStatus": "public_domain", "imdbID": "tt14778270",
      "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_licence_only"),
    ({"archiveID": "youtube-27lZiillddg", "title": "Fossils (corroborated)", "rightsCorroborated": {"source": "https://www.wikidata.org/entity/Q1", "via": "test"}, "year": 2021,
      "contentType": "animation", "rightsStatus": "public_domain", "imdbID": "tt14778270",
      "archiveLicense": CC0, "rightsConfirmed": True}, "safe_archive_license"),
    ({"archiveID": "a", "title": "indie CC BY-SA with a match", "year": 2012,
      "contentType": "short-film", "rightsStatus": "public_domain", "imdbID": "tt0005849",
      "archiveLicense": CCBYSA, "rightsConfirmed": True}, "uploader_licence_only"),
    ({"archiveID": "a", "title": "indie CC BY-SA with a match (corroborated)", "rightsCorroborated": {"source": "https://www.wikidata.org/entity/Q1", "via": "test"}, "year": 2012,
      "contentType": "short-film", "rightsStatus": "public_domain", "imdbID": "tt0005849",
      "archiveLicense": CCBYSA, "rightsConfirmed": True}, "safe_archive_license"),
    ({"archiveID": "a", "title": "pre-1978 CC0 with a match", "year": 1972,
      "contentType": "feature-film", "rightsStatus": "public_domain", "tmdbID": 99,
      "archiveLicense": CC0, "rightsConfirmed": True}, "safe_archive_license"),
    # ...and the five the live catalog was actually serving:
    ({"archiveID": "the-real-adventures-of-jonny-quest-the-complete-series_202304",
      "title": "The Real Adventures Of Jonny Quest The Complete Series", "year": 1996,
      "contentType": "tv-special", "rightsStatus": "public_domain", "tmdbID": 1168,
      "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_cannot_dedicate"),
    ({"archiveID": "the-simpsons-some-enchanted-evening-pilot-episode",
      "title": "The Simpsons - Some Enchanted Evening (Pilot Episode)", "year": 1989,
      "contentType": "tv-special", "rightsStatus": "public_domain", "tmdbID": 456,
      "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_cannot_dedicate"),
    ({"archiveID": "BoysFromSyracuse", "title": "Boys From Syracuse", "year": 1986,
      "contentType": "tv-special", "rightsStatus": "public_domain", "imdbID": "tt0185948",
      "imdbVotes": 17, "archiveLicense": CC0, "rightsConfirmed": True}, "uploader_cannot_dedicate"),
    # the PD MARK is a dedication too, and carries the same standing problem
    ({"archiveID": "a", "title": "studio work, PD mark", "year": 1994,
      "contentType": "feature-film", "rightsStatus": "public_domain", "tmdbID": 7,
      "archiveLicense": PDMARK, "rightsConfirmed": True}, "uploader_cannot_dedicate"),
]


def main():
    fails = 0
    for it, exp in CASES:
        got = A.bucket(it)[0]
        if got != exp:
            fails += 1
            print(f"  FAIL bucket {it['title']!r}: expected {exp}, got {got}")
    print(f"bucket logic: {len(CASES) - fails}/{len(CASES)} pass")

    cat = {"version": 1, "items": [
        {"archiveID": "keep1", "title": "K", "year": 1955, "contentType": "feature-film", "artworkSource": "archive"},
        {"archiveID": "hide1", "title": "H", "year": 2015, "contentType": "feature-film", "artworkSource": "tmdb", "excluded": True},
        {"archiveID": "keep2", "title": "K2", "year": 1960, "contentType": "feature-film", "artworkSource": "archive"},
    ]}
    tmp = Path(tempfile.mktemp(suffix=".sqlite"))
    # materialize_episodes=False: Decision 045 made the full build also add
    # every TV episode from the repo's real series/*.json (2,769 of them), so
    # this three-film catalog came back with thousands of rows and the check
    # failed on a build that was skipping `hide1` correctly all along.
    B.build_db_obj(cat, tmp, materialize_episodes=False)
    con = sqlite3.connect(str(tmp))
    ids = sorted(r[0] for r in con.execute("SELECT archiveID FROM items"))
    con.close(); tmp.unlink()
    if ids != ["keep1", "keep2"]:
        fails += 1
        print(f"  FAIL build_sqlite skip: got {ids}")
    else:
        print("build_sqlite excluded-skip: OK")

    seed = sorted(it["archiveID"] for it in B.select_seed_items(cat["items"]))
    if "hide1" in seed:
        fails += 1
        print(f"  FAIL seed skip: {seed}")
    else:
        print("seed excluded-skip: OK")

    # The confirm pass re-dates a 1978+ black-and-white item to archive.org's
    # own date, but never a year a person judged: Rumpole of the Bailey (the
    # 1978-92 series, dated 1975 by its uploader) was put back to 1975 every
    # night. The control, with no hand mark, is re-dated exactly as before.
    # CATALOG points at a temp file: confirm_pass writes it, and on the real
    # path it overwrote the local catalog once (2026-09-29).
    import copy
    real_cat, real_fetch = A.CATALOG, A.fetch_archive
    A.CATALOG = Path(tempfile.mkdtemp()) / "catalog.json"
    A.fetch_archive = lambda aid: (True, None, 1975, None)
    try:
        rump = dict(archiveID="rump", title="Rumpole Of The Bailey", contentType="tv-special",
                    year=1978, colorMode="bw", runtimeSeconds=6240, artworkSource="archive",
                    collections=["classic_tv_1970s", "classic_tv", "television"])
        hand = dict(copy.deepcopy(rump), yearSource="agent-reviewed")
        ctrl = copy.deepcopy(rump)
        A.confirm_pass({"items": [hand, ctrl]}, 1, 0)
        if hand["year"] != 1978 or A.bucket(hand)[0] != "modern_copyright_confirmed":
            fails += 1
            print(f"  FAIL hand-judged year re-dated: {hand['year']} {A.bucket(hand)}")
        else:
            print("confirm keeps a hand-judged year: OK")
        if ctrl["year"] != 1975:
            fails += 1
            print(f"  FAIL control not re-dated: {ctrl['year']}")
        else:
            print("control: an unjudged year is still re-dated: OK")
    finally:
        A.CATALOG, A.fetch_archive = real_cat, real_fetch

    # Sourced evidence beats the popularity check (owner, 2026-09-29): a
    # creator's own free-culture release with thousands of votes is kept when
    # a source names it; the same film without evidence is not, and an NC
    # licence is not freed by evidence of it.
    sita = dict(archiveID="Sita1080pFLAC", title="Sita Sings the Blues", contentType="feature-film",
                year=2008, imdbVotes=5022, colorMode="color",
                archiveLicense="http://creativecommons.org/licenses/by-sa/3.0/us/")
    ev = {"source": "https://www.sitasingstheblues.com/", "via": "curated", "at": "2026-09-29"}
    cases = [("popular CC BY-SA with sourced evidence is kept", dict(sita, rightsCorroborated=ev), "keep"),
             ("control: the same film without evidence is not kept", dict(sita), None),
             ("control: an NC licence is not freed by evidence",
              dict(sita, rightsCorroborated=ev,
                   archiveLicense="http://creativecommons.org/licenses/by-nc/3.0/"), None)]
    for name, it, want in cases:
        b, act = A.bucket(it)
        ok = (act == "keep") if want == "keep" else (act != "keep")
        if not ok:
            fails += 1
            print(f"  FAIL {name}: {b} {act}")
        else:
            print(f"{name}: OK ({b})")

    print("ALL PASS" if not fails else f"{fails} FAILURES")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
