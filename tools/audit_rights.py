#!/usr/bin/env python3
"""
audit_rights.py — copyright/rights auditor for the Archive Watch catalog.

WHY: 96% of the catalog is labelled `public_domain`, but that label is
unreliable for modern titles — 7,400+ items are dated >=1978 yet marked PD
(e.g. "The Peanuts Movie" 2015, "Nosferatu" 2024, "Azaad" 2025). Before an App
Store submission we must NOT ship videos that are still under copyright. This
tool buckets every item by how confidently we can call it public domain, then
HIDES the genuinely-modern-copyrighted titles and RE-DATES the wrong-match
old-video ones.

Catalog-only signals can't tell a genuine creator-dedicated PD film (Sita Sings
the Blues, NASA, CC works) apart from an uploader who slapped a bogus PD claim on
a studio film — both read `rightsStatus=public_domain`. The ONLY authoritative
signal is the Archive item's OWN `licenseurl`, so the audit has a network
confirmation phase:

  publicdomain/zero (CC0)         genuine waiver           -> KEEP
  creativecommons.org/licenses/*  real CC license          -> KEEP
  publicdomain/mark               uploader CLAIM (bogus on  -> not a rescue
                                  modern studio films)
  old licenses/publicdomain       legit for 1929-1977       -> KEEP pre-1978 only
                                  PD-by-defect; misapplied      (post-1978 can't
                                  on modern works               lose copyright)
  none / rights text only         no dedication            -> not a rescue

The same fetch reads Archive `date` to re-anchor wrong-dated old films (Tier-2 of
Decision 026): a video Archive dates to 1955 but a title-match dated 2015 is a
wrong match — re-date to 1955 (clearing the wrong modern poster) and it leaves
the risk bucket entirely.

Copyright year tiers (US):
  < 1929          PD by age                               -> SAFE
  1929 .. 1963    needed renewal; many lapsed; Archive    -> PRESUMED PD (keep)
                  curatorial stance treats as PD
  1964 .. 1977    renewals automatic; likely still in     -> RENEWAL ZONE
                  copyright UNLESS PD-by-notice-defect        (report; many here
                  (Night of the Living Dead etc.)             ARE genuinely PD)
  >= 1978         1976 Act: copyright from creation       -> HIGH RISK (confirm
                                                              -> hide unless CC0/CC)

REPORT-FIRST. No flags = measure + print. Phases:
  python tools/audit_rights.py                  # report (uses cached confirmations)
  python tools/audit_rights.py --samples 8      # + examples
  python tools/audit_rights.py --confirm        # NETWORK: fetch Archive license+date
                                                #   for risk items, re-date wrong
                                                #   matches, annotate catalog (additive)
  python tools/audit_rights.py --apply          # write excluded=true on confirmed hides
  python tools/audit_rights.py --apply --renewal-hide   # also hide 1964-77 color risk

Catalog lives on the release (Decision 018): fetch -> confirm -> apply -> publish.
"""

from __future__ import annotations

import argparse
import collections
import functools
import json
import re
import sys
import threading
import time
import unicodedata
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from us_date import us_today  # noqa: E402
import remediate_catalog as R  # noqa: E402  (_GOV_PD_COLLECTIONS, _clear_wrong_artwork, decade_of)

REPO = Path(__file__).resolve().parent.parent
CATALOG = REPO / "catalog.json"

# The first publication year NOT yet public domain by age. US works are
# protected 95 years and enter the public domain on January 1 of year + 96, so
# in 2026 everything published through 1930 is free. This was the literal 1929
# from 2024 and kept 1,691 items from 1929-30 in presumed_pd (the ERA
# assumption) when they are PD by AGE. It follows the calendar now; the Studio
# clients compute the same line (StudioRights.lastPublicDomainYear).
# January 1 is January 1 in the United States, not on the runner's UTC clock.
PD_BY_AGE = us_today().year - 95
RENEWAL_ZONE_START = 1964
MODERN = 1978
EARLIEST_MOTION_YEAR = 1874
COMMERCIAL_MODERN = 1995  # vintage-commercial cutoff; modern brand ads are copyrighted
COMMERCIAL_VOTES = 100    # an IMDb vote count >= this = a real theatrical/video release;
                          # no genuine rights-holder dedicates such a film to CC/CC0, so an
                          # uploader CC/CC0 tag on it is bogus (Virus 1980 CC0 3173 votes,
                          # Throw Momma 1987 43k votes, Black Cobra 1987 BY 686 votes).
# 1964-1977 renewal-zone gate: Decision 027 KEPT all 1964-77 (the PD-by-defect era), but that leaks
# famous COPYRIGHTED studio films (The Graduate, 2001, Jaws, Chinatown, Sound of Music…) — exactly
# the ones that surface on Home/Hero. A 1964-77 feature with a big commercial footprint is a renewed
# studio film, NOT public domain; hide it unless it's a KNOWN PD-by-defect classic (allowlist below).
# 20,000 until 2026-09-10. Measured that day: The Sand Pebbles (17,295 votes,
# Fox 1966), The Hill, The Collector, Hombre, The Pawnbroker, Valley of the
# Dolls and Disney's The Computer Wore Tennis Shoes all sat under it, visible
# in every app as public domain. The owner: "hide copyrighted content". The
# genuinely PD-by-defect cult films in the 5,000-20,000 band are NAMED in
# _PD_RENEWAL_ZONE below, which is what that list is for.
RENEWAL_COMMERCIAL_VOTES = 5000
# Genuinely public-domain 1964-77 films with a big footprint (failed renewal / no notice) that the
# renewal-zone commercial gate must NOT hide. Normalized-title substring, year ±1.
_PD_RENEWAL_ZONE = [
    ("night of the living dead", 1968), ("manos the hands of fate", 1966),
    ("the last man on earth", 1964), ("last man on earth", 1964),
    ("carnival of souls", 1962), ("the little shop of horrors", 1960),
    ("hercules", 1958),
    # Added 2026-09-10 with the 5,000-vote gate: PD by a notice or renewal
    # defect, widely documented, each with a real archive.org following.
    ("santa claus conquers the martians", 1964), ("horror express", 1972),
    ("spider baby", 1967), ("messiah of evil", 1973), ("dead people", 1973),
    ("silent night bloody night", 1972), ("dont look in the basement", 1973),
    ("the night stalker", 1972), ("night stalker", 1972),
]

GOV = R._GOV_PD_COLLECTIONS
# A private archive's public-domain standing, not a government's: a claim can outrank it.
CURATED_PD = {"prelinger", "prelingerhomemovies"}
EXTERNAL = {"tmdb", "omdb"}

MODERN_ID_RE = re.compile(
    r"youtube|(^|[-_])yt[-_]|ytdown|bandicam|obs[-_]|screen[-_.]?(recording|capture|cap)"
    r"|y-?2meta|2meta\.com|savefrom|light[-_]img|(^|[-_])img[-_]?\d{3,}"
    r"|recording[-_]?20[12]\d|capture[-_]?20[12]\d",
    re.I,
)
# High-precision slop signals only. Deliberately NOT here: bare "mix" (matches
# "Cake Mix"), "part/season/episode/channel N" (match legit vintage ad reels +
# misclassified vintage TV). Modern broadcast RECORDINGS are caught by the year
# rule anyway, so these title rules only ever mis-fired on legit pre-1995 content.
SLOP_TITLE_RE = re.compile(
    r"\bcompilation\b|\bplaylist\b|commercial breaks?\b|comml?\s*breaks?\b|\btandas?\b"
    r"|\blogos\b|\d+\s*hours?\b|full (recording|tape|broadcast)|\bdigital recording\b",
    re.I,
)


# Famous RENEWED-copyright films from the 1929-1963 window that the "presumed-PD"
# year tier would otherwise keep. Studio copyrights were renewed (protected ~95y),
# so these are NOT public domain. Curated; (normalized title, release year). Match
# is precise — normalized title substring + year within ±1 + feature/animation —
# so the genuinely-PD silent/parody versions (1910 & 1925 Wizard of Oz, Betty Boop
# Snow White 1933, the 1923 silent Ten Commandments) are NOT caught.
_RENEWED_CLASSICS = [
    ("gone with the wind", 1939), ("the wizard of oz", 1939), ("king kong", 1933),
    ("snow white and the seven dwarfs", 1937), ("pinocchio", 1940), ("fantasia", 1940),
    ("dumbo", 1941), ("bambi", 1942), ("cinderella", 1950), ("peter pan", 1953),
    ("lady and the tramp", 1955), ("sleeping beauty", 1959),
    ("casablanca", 1942), ("citizen kane", 1941), ("the maltese falcon", 1941),
    ("its a wonderful life", 1946), ("the best years of our lives", 1946),
    ("sunset boulevard", 1950), ("all about eve", 1950),
    ("singin in the rain", 1952), ("an american in paris", 1951),
    ("a streetcar named desire", 1951), ("the african queen", 1951),
    ("high noon", 1952), ("roman holiday", 1953), ("on the waterfront", 1954),
    ("rear window", 1954), ("white christmas", 1954), ("holiday inn", 1942),
    ("the ten commandments", 1956), ("the searchers", 1956),
    ("12 angry men", 1957), ("twelve angry men", 1957), ("the bridge on the river kwai", 1957),
    ("vertigo", 1958), ("touch of evil", 1958), ("witness for the prosecution", 1957),
    ("some like it hot", 1959), ("north by northwest", 1959), ("ben-hur", 1959),
    ("ben hur", 1959), ("psycho", 1960), ("spartacus", 1960), ("the apartment", 1960),
    ("breakfast at tiffanys", 1961), ("west side story", 1961), ("the hustler", 1961),
    ("lawrence of arabia", 1962), ("to kill a mockingbird", 1962), ("the birds", 1963),
]
_CLASSIC_SKIP_RE = re.compile(
    r"trailer|featurette|premiere|teaser|making of|reissue|reaction|\breview\b"
    r"|parody|three stooges|betty boop|\bcartoon\b|express\b|\bvs\.?\b", re.I)
_CLASSIC_OK_TYPES = {"feature-film", "animation", "tv-special"}
# Promotional fragments — never the work itself. Hidden when matched to a major film.
_PROMO_TYPES = {"trailer", "clip", "teaser", "featurette", "excerpt"}
PROMO_VOTES = 50000
_TITLE_YEAR_RE = re.compile(r"\b(19[0-7]\d)\b")   # 1900-1979 (covers the renewal zone)
# Edition/format/language noise stripped from a title before matching, so
# "King Kong 1933 Español" and "Holiday Inn 1942 *colorized" reduce to the canon.
_QUALIFIERS = {
    "restored", "colorized", "colorised", "hd", "sd", "4k", "1080p", "720p", "480p",
    "dvd", "bluray", "blu", "ray", "remastered", "espanol", "espaol", "eng", "sub",
    "subs", "subtitled", "subtitulado", "full", "movie", "film", "classic", "bw",
    "version", "edition", "complete", "english", "spanish", "dual", "audio",
    "cinematography",
}


def _norm_title(t):
    t = (t or "").lower()
    t = re.sub(r"\(.*?\)|\[.*?\]", " ", t)          # drop parentheticals
    t = re.sub(r"[^a-z0-9 ]", "", t)                # drop punctuation/apostrophes
    return re.sub(r"\s+", " ", t).strip()


def _core(title):
    """Title core: normalized, minus year tokens and format/language qualifiers."""
    words = _norm_title(title).split()
    return " ".join(w for w in words
                    if not re.fullmatch(r"(19|20)\d\d", w) and w not in _QUALIFIERS)


def is_renewed_classic(it):
    if it.get("contentType") not in _CLASSIC_OK_TYPES:
        return False
    title = it.get("title") or ""
    if _CLASSIC_SKIP_RE.search(title):
        return False
    y = it.get("year")
    if not isinstance(y, int):
        m = _TITLE_YEAR_RE.search(title)
        y = int(m.group(1)) if m else None
    if not isinstance(y, int):
        return False
    core = _core(title)
    for canon, cy in _RENEWED_CLASSICS:
        if abs(y - cy) > 1:
            continue
        cw = canon.split()
        # Multi-word canons (>=3 words) are unambiguous as a substring (catches
        # dubbed / actor-appended variants). Short canons ("psycho", "vertigo")
        # must equal the core, so "anatomy of a psycho" / "psychorama" are NOT
        # caught — avoids hiding genuinely-PD B-movies.
        if (len(cw) >= 3 and canon in core) or (len(cw) <= 2 and core == canon):
            return True
    return False


def pd_renewal_allowed(it):
    """A known PD-by-defect 1964-77 (or nearby) classic the renewal-zone commercial gate must keep."""
    title = it.get("title") or ""
    y = it.get("year")
    if not isinstance(y, int):
        m = _TITLE_YEAR_RE.search(title)
        y = int(m.group(1)) if m else None
    core = _core(title)
    for canon, cy in _PD_RENEWAL_ZONE:
        if isinstance(y, int) and abs(y - cy) > 1:
            continue
        cw = canon.split()
        if (len(cw) >= 3 and canon in core) or (len(cw) <= 2 and core == canon):
            return True
    return False


_PRINTED_YEAR = re.compile(r"Catalog of Copyright Entries: renewal \S+(?: of \S*)? \((\d{4})\)")


def claim_runs(it, yi):
    """Whether the claimed work is still within its term. The record's own year
    decides where it gives one: an upload's year can be a year off the entry's."""
    ev = it.get("copyrightClaimEvidence") or {}
    year = ev.get("year")
    if not isinstance(year, int):
        # Stored before evidence carried its year: a printed claim names it in
        # `via`. Those rows were not read by a person, so it only ever extends.
        m = _PRINTED_YEAR.search(ev.get("via") or "")
        year = max(yi, int(m.group(1))) if m and isinstance(yi, int) else yi
    return isinstance(year, int) and year >= PD_BY_AGE


_READ_ENTRIES = REPO / "shared/editorial/cce_renewals_by_hand.json"


@functools.lru_cache(maxsize=1)
def _named_entries():
    return tuple(r for r in json.loads(_READ_ENTRIES.read_text())["rows"] if r.get("tmdb"))


def read_entry_runs(it, yi):
    """The row, or None. A film whose printed entry a person read and named (a "tmdb" row of
    cce_renewals_by_hand.json) is held for that entry's term. It cannot wait for
    copyrightClaimEvidence: corroborate_copyright asks only about titles past the
    age line, so a 1931 upload of a 1932 registration added after January 1
    would never be asked."""
    for r in _named_entries():
        if (r.get("term") or r["y"]) < PD_BY_AGE:
            continue
        if it.get("tmdbID") == r["tmdb"] or (
                isinstance(yi, int) and r["y"] - 1 <= yi <= r["y"]
                and _core((it.get("title") or "").replace("&", " and ")) == _core(r["t"])):
            return r
    return None


def held_for_year(it):
    """A film a person confirmed for the next class, added before its January 1
    (Decision 205). Its term ends with that year whether or not a renewal is on
    record: a foreign film's copyright was restored without one (Decision 156)."""
    y = it.get("heldForYear")
    return isinstance(y, int) and y >= PD_BY_AGE


def colls(it):
    return {str(c).lower() for c in (it.get("collections") or [])}


_ID_YEAR_RE = re.compile(r"(?<!\d)(19[3-9]\d|20[0-2]\d)(?!\d)")


def _id_year(archive_id):
    ys = [int(y) for y in _ID_YEAR_RE.findall(archive_id or "")]
    return max(ys) if ys else None


_REISSUE_RE = re.compile(
    r"restor|colori[sz]|colouri[sz]|remaster|upscal|remux|\brip\b|dvd|blu[-_]?ray|bdrip|"
    r"transfer|scan|\bai\b|\btcm\b|broadcast|aired|record|reissue|re[-_]?release|"
    r"anniversary|edition|criterion|kino|\bmk\b", re.I)


def year_contradicted(it, yi):
    """The item's own archive id carries a year >= 1978 while the catalog says
    pre-1964, that year is not part of the title (Koko in 1999), and nothing in
    the id says the year is a restoration, reissue, transfer or broadcast date
    (m-1951-restored, algiers-1983-colorized, exit-smiling-tcm-2005). What is
    left is a modern upload wearing an old film's identity — measured
    2026-09-10: a 2022 Tinder Swindler rip as The Swindler (1919), a Harry
    Potter clip as The Prisoner (1923), a 2024 concert as a 1921 film."""
    if isinstance(it.get("heldForYear"), int):    # its frames were read (Decision 205)
        return False
    aid = it.get("archiveID") or ""
    iy = _id_year(aid)
    if not iy or iy < MODERN or iy <= yi + 2:
        return False
    # The year is part of the title, or of a number in it: "Koko in 1999",
    # "20,000 Leagues Under the Sea" (whose id reads 2000_leagues).
    if str(iy) in re.sub(r"\D", "", it.get("title") or ""):
        return False
    return not _REISSUE_RE.search(aid)


def _year_from_release_date(it):
    """The matched work's release year, when the catalog has no `year`.

    `releaseDate` comes from the external match (backfill_metadata), so it is
    the same provenance the year tiers already trust — it is simply stored in
    a different field. Returns None for anything not a plain YYYY-MM-DD, so a
    malformed value can never widen a rights judgement.
    """
    rd = (it.get("releaseDate") or "").strip()
    if not (len(rd) >= 4 and rd[:4].isdigit()):
        return None
    y = int(rd[:4])
    if not (1870 <= y <= 2035):
        return None

    # A HIDE is destructive, so a borrowed year must be corroborated before it
    # can cause one. Two ways the borrowed year is a WRONG match rather than a
    # modern film, both measured on the live catalog (2026-08-29):
    #
    #   1. The item's OWN era signal contradicts it. "The Age of Innocence" is
    #      typed silent-film here and matched to Scorsese's 1993 version —
    #      73,037 votes, a strong match and the wrong film. A silent-era item
    #      dated into the sound era means the MATCH is wrong (Decision 087),
    #      never that a silent film is modern.
    #   2. Nobody has rated the matched work. "Anna" matched "Annavru" (2003,
    #      17 votes); a Christmas Carol short took a 1979 date from a match
    #      with no votes at all.
    if it.get("contentType") == "silent-film" and y >= 1936:
        return None
    if it.get("isSilentFilm") and y >= 1936:
        return None
    votes = it.get("imdbVotes")
    if not isinstance(votes, int) or votes < 100:
        return None
    return y


def modern_id(it):
    return bool(MODERN_ID_RE.search(it.get("archiveID") or ""))


def is_commercial_slop(it):
    return bool(SLOP_TITLE_RE.search(it.get("title") or "")) or modern_id(it)


# The platforms where an uploader IS plausibly the author. A CC0 dedication on
# one of these is a creator waiving rights to their own short; the same mark on
# a catalogued studio release is a claim the uploader had no standing to make.
_SELF_PUBLISHED_ID = re.compile(
    r"^(vimeo|youtube|flickr|peertube|dailymotion|soundcloud)[-_]", re.I)


def _is_dedication(lic: str | None) -> bool:
    """A WAIVER of copyright (CC0 / the PD mark), as opposed to a LICENCE (CC BY, BY-SA)."""
    l = (lic or "").lower()
    return "publicdomain" in l or "/zero/" in l


def uploader_cannot_dedicate(it, yi) -> bool:
    """True when a CC0/PD dedication on this item cannot have come from its owner.

    CC0 is a WAIVER — only the rights holder can make one, and archive.org lets
    any uploader set the field. `license_rescues` already refuses a modern CC
    tag on a film with a commercial footprint, and its own docstring names the
    residual it cannot reach: a studio work whose `imdbVotes` is 0 or None has
    no footprint to gate on. That reads as "no audience" and is nothing of the
    kind — it is an item nobody ENRICHED. The Simpsons pilot (tmdb 456) and The
    Real Adventures of Jonny Quest (tmdb 1168) both sat on Home under a CC0
    dedication with `imdbVotes: None`.

    The signal the vote count was standing in for is whether the work is a
    CATALOGUED RELEASE at all. TMDb and IMDb hold records for published works;
    they hold none for a stranger's home video. So an external match on a
    1978-or-later item is itself the evidence that somebody published this, and
    that somebody is not the archive.org account that typed the licence in.

    Restricted to DEDICATIONS on purpose. CC0 and the PD mark say "this work has
    no owner", which is the studio-piracy tell — a rip marked public domain. CC
    BY and BY-SA say "I own this and here are the terms", which is the indie
    norm and exactly what the licence rescue exists for; measured on the live
    catalog, widening this rule to every licence caught six genuine CC works
    (a public-access programme, a museum film, two festival shorts) for every
    one it should. `license_rescues` already refuses modern NC/ND outright.

    The other exception is a self-published id. A vimeo/YouTube short can
    perfectly well have an IMDb entry AND a genuine creator dedication."""
    if not _is_dedication(it.get("archiveLicense")):
        return False                         # a LICENCE is the indie norm, not the piracy tell
    if not isinstance(yi, int) or yi < MODERN:
        return False                         # pre-1978 stays generously trusted (D027)
    if not (it.get("imdbID") or it.get("tmdbID")):
        return False                         # nothing establishes it as a release
    return not _SELF_PUBLISHED_ID.match(it.get("archiveID") or "")


def license_rescues(lic: str | None, year: int | None, votes: int | None = None) -> bool:
    """True if the Archive licenseurl is a genuine free dedication WE TRUST for this item.

    The licenseurl is uploader-controlled, so a MODERN work (>=1978) carrying a CC/CC0
    tag is NOT automatically trusted — uploaders routinely re-upload copyrighted studio
    films with a bogus CC0/CC license (measured: Virus 1980 CC0 3173 votes; Nayakan 1987
    CC0 27k votes; Black Cobra 1987 CC-BY 686 votes; Kagemusha 1980 CC-BY-NC-ND). The
    distinction the catalog CAN make for modern works:
      • a real commercial footprint (imdbVotes >= COMMERCIAL_VOTES) overrides ANY uploader
        license claim — a film with thousands of IMDb votes is a real release, never a
        creator CC dedication; these are exactly the high-popularity titles that reach the
        homepage's vote-floored shelves (the user-visible failure), so this gate is what
        keeps copyrighted studio films off Home.
      • only the FREE-CULTURE variants (CC0, CC-BY, CC-BY-SA) can rescue a modern work at
        all; the NonCommercial / NoDerivatives variants are both non-free AND the classic
        studio-piracy tell, so a modern NC/ND tag never rescues.
    PRE-1978 stays generously trusted per Decision 027 (any CC/CC0, and a bare PD claim).

    A residual class slips through: an UNMATCHED foreign studio film (imdbVotes 0/None)
    carrying a bogus CC0 (Lady Vengeance, Haider). Those have no commercial footprint to
    gate on, so they're kept here — but having 0 votes they never reach a vote-floored
    shelf, so they don't surface on Home; a curated denylist (is_renewed_classic) mops
    them up.

    Order matters: the OLD-style URL `creativecommons.org/licenses/publicdomain/` contains
    the substring `creativecommons.org/licenses/`, so the PD checks MUST run before the
    generic CC-license check or a modern film carrying that old PD URL would be wrongly kept."""
    if not lic:
        return False
    l = lic.lower()
    modern = isinstance(year, int) and year >= MODERN
    commercial = isinstance(votes, int) and votes >= COMMERCIAL_VOTES
    if "publicdomain/zero" in l:        # CC0 — genuine waiver
        return not (modern and commercial)
    if "publicdomain" in l:             # PD Mark / old-style bare PD claim —
        return not modern               # credible only pre-1978
    if "creativecommons.org/licenses/" in l:   # real CC license (by/sa/nc/nd)
        if not modern:
            return True                 # pre-1978: trusted
        m = re.search(r"creativecommons\.org/licenses/([a-z-]+)", l)
        variant = m.group(1) if m else ""
        return variant in ("by", "by-sa") and not commercial   # modern: free-culture + no footprint
    return False


def free_culture_license(lic: str | None) -> bool:
    """CC0, CC BY or CC BY-SA: a licence that frees the work (NC/ND do not)."""
    l = (lic or "").lower()
    if "publicdomain/zero" in l:
        return True
    m = re.search(r"creativecommons\.org/licenses/([a-z-]+)", l)
    return bool(m) and m.group(1) in ("by", "by-sa")


# Collections whose membership is itself the evidence: a government work or a
# Prelinger deposit is clear by origin even when every other field is empty.
_ORIGIN_SAFE = ("nasa", "gov", "prelinger", "usnationalarchives",
                "navy", "army", "airforce", "nationalarchives")


def unevidenced(it):
    """True when the pipeline has established NO fact that could clear this
    item: no year, no licence, no external match, no release date, and no
    origin collection. Not "we checked and it failed" — "we never learned
    anything at all"."""
    if it.get("year") or it.get("releaseDate"):
        return False
    if it.get("imdbID") or it.get("tmdbID"):
        return False
    if ((it.get("archiveLicense") or "") + (it.get("licenseurl") or "")).strip():
        return False
    joined = " ".join(it.get("collections") or []).lower()
    if any(k in joined for k in _ORIGIN_SAFE):
        return False
    return True


def bucket(it):
    """Return (bucket, action). action in {keep, fix, hide, report, confirm}.

    `confirm` = a modern PD-labelled item we have NOT yet checked against the
    Archive licenseurl; --apply will not hide it until --confirm has run.
    """
    # An uploader's date is what makes a thing public domain BY AGE. Disney pilots
    # dated 1900 and a 2019 film dated 1917 were kept on it (2026-12-16).
    if it.get("archiveID") in false_dates():
        return "false_date_modern", "hide"
    rs = (it.get("rightsStatus") or "").lower()
    y = it.get("year")
    yi = y if isinstance(y, int) else None
    # A year before any photographed motion (Janssen's 1874 revolver is the
    # earliest) is a typo, not evidence: `sirocco-1951` carried 1065 and so
    # was public domain BY AGE — the tier the hero, Roku's feed and the Studio
    # trust most — and a 1903 Alice carried 1803 (2026-09-25). Treat it as no
    # year, so the release date or the no-evidence rules judge it instead.
    if yi is not None and yi < EARLIEST_MOTION_YEAR:
        yi = None
    # A missing `year` used to mean UNJUDGEABLE, and an unjudgeable item is
    # KEPT — so a modern studio film with no year sailed through as
    # "unknown_year" and reached Home. Tinker Bell and the Lost Treasure
    # (DisneyToon, 2009) did exactly that, while the SAME catalog record
    # carried releaseDate "2009-09-03" and studios ["DisneyToon Studios",
    # "Prana Animation Studios"]. The evidence was in hand and this function
    # never looked at it (owner, 2026-08-29; the Decision-084 lesson again).
    if yi is None:
        yi = _year_from_release_date(it)
    ct = it.get("contentType")
    cl = colls(it)

    # A want that resolve_title matched into an unrelated upload, judged
    # against the Archive item's OWN title and date by audit_title_wants.py
    # (2026-09-14: a Minnie Mouse slideshow as the 1922 film *Minnie*; a
    # Holocaust-denial video as "The Denial"). The identity on the record is
    # the WANT's — year, imdb, cast, poster — so no tier below can judge it;
    # the marker is the only honest signal and it hides before any rescue.
    if it.get("wrongMatchTitle"):
        return "wrongmatch_title", "hide"
    # The uploader's own description claims copyright ("This film and all of
    # the films in the Penn Museum collection are copyrighted by the Penn
    # Museum, and are not in the public domain" — 30 items, 2026-09-16).
    # remediate records the claim before the sentence is stripped; a real
    # archive.org licence (CC/PD mark) on the item outranks the prose.
    if (it.get("descriptionClaimsCopyright") and it.get("archiveID") not in copyright_overrides()
            and not license_rescues(it.get("archiveLicense"), it.get("year"), it.get("imdbVotes"))):
        return "uploader_copyright_claim", "hide"

    # ---- always-safe ----
    # Prelinger's collections sit beside the government ones as public domain,
    # and for his ephemera that holds. But a studio's printed renewal is a claim
    # a reader can open (Decision 151), and it outranks a collection's standing:
    # MGM's Escape (1940), Castle's News Parade of 1945 and Monogram's Junior
    # Prom are all in "prelinger" and all renewed (2026-09-30). A government
    # work cannot be copyrighted, so a government collection stays first.
    if (read_entry_runs(it, yi) and not (cl & (GOV - CURATED_PD))
            and it.get("archiveID") not in copyright_overrides()):
        return "copyright_claim_evidence", "hide"
    if (cl & GOV and not (cl & (GOV - CURATED_PD)) and it.get("copyrightClaimEvidence")
            and claim_runs(it, yi)
            and it.get("archiveID") not in copyright_overrides()):
        return "copyright_claim_evidence", "hide"
    if cl & GOV:
        return "safe_gov", "keep"
    # Promotional fragments (trailer/clip/teaser/featurette/excerpt) matched to a MAJOR film
    # (high votes) are a copyrighted studio's material, never the work — hide regardless of
    # year. Without this bucket the --apply reconcile UN-HID them every build: the full "One
    # Flew Over the Cuckoo's Nest" mislabeled 'trailer' (1.15M votes) kept reappearing on Home
    # because its 'trailer' contentType escaped the renewal_zone_commercial gate
    # (_CLASSIC_OK_TYPES) and no other hide bucket covered it. Owner report 2026-06-27.
    _votes = it.get("imdbVotes")
    if ct in _PROMO_TYPES and isinstance(_votes, int) and _votes >= PROMO_VOTES:
        return "copyrighted_trailer", "hide"
    # Famous renewed-copyright classic that the year tiers would wrongly keep —
    # overrides even a bogus CC/PD claim (a studio classic has neither for real).
    if is_renewed_classic(it):
        return "renewed_copyright_classic", "hide"
    # A VERIFIABLE copyright claim (tools/corroborate_copyright.py: a
    # Copyright Office renewal record, or a referenced Wikidata statement that
    # applies to the US). Owner, 2026-09-28: "If we have verifiable copyright
    # claims on movies or TV shows, we should work to remove those items from
    # the database. If we truly don't know about the copyright status, then
    # they can stay." Past the age line the claim has expired, so the hide
    # lifts on its own; a person can clear a wrong match by listing it.
    if (it.get("copyrightClaimEvidence") and claim_runs(it, yi)
            and it.get("archiveID") not in copyright_overrides()):
        return "copyright_claim_evidence", "hide"
    # 1964-77 with a real commercial footprint = a renewed studio film (copyright), NOT public
    # domain — the famous titles that leak onto Home/Hero (The Graduate, 2001, Jaws, Chinatown…).
    # Hide unless a known PD-by-defect classic. BEFORE license_rescues so a bogus uploader PD/CC
    # mark can't rescue a studio film (Decision 027 amendment, owner report 2026-06-27).
    votes = it.get("imdbVotes")
    if (RENEWAL_ZONE_START <= (yi or 0) < MODERN and ct in _CLASSIC_OK_TYPES
            and isinstance(votes, int) and votes >= RENEWAL_COMMERCIAL_VOTES
            and not pd_renewal_allowed(it)):
        return "renewal_zone_commercial", "hide"
    # A bogus uploader "creative_commons" rightsStatus is common on modern STUDIO films
    # (e.g. Throw Momma From The Train, 1987). Only trust the CC label for a KNOWN pre-modern
    # year; a modern work must carry a REAL CC0/CC licenseurl (license_rescues) to be kept —
    # otherwise it falls through to the modern-copyright confirm/hide path below.
    # A "creative_commons" rightsStatus with NO licenseurl behind it is an
    # uploader's claim, not a licence: 82 of them sat on 1964-77 studio films
    # (The Sand Pebbles, A Bridge Too Far, Cross of Iron) on 2026-09-10. A real
    # licence is rescued by license_rescues just below; the bare claim falls
    # through to the year tiers like any other item.
    if (rs == "creative_commons" and isinstance(yi, int) and yi < MODERN
            and it.get("archiveLicense")):
        return "safe_cc", "keep"
    # A dedication nobody had standing to make rescues nothing. BEFORE
    # license_rescues, for the same reason the renewal-zone gate sits above it:
    # a rescue that runs first can never be overruled.
    if uploader_cannot_dedicate(it, yi) and it.get("archiveLicense"):
        return "uploader_cannot_dedicate", "hide"
    # SOURCED EVIDENCE BEATS POPULARITY (owner, 2026-09-29: "Yes on letting
    # sourced Creative Commons evidence beat the popularity check"). The
    # commercial-votes gate in license_rescues exists because a popular film
    # wearing a CC tag is usually a pirate upload; a creator's own release,
    # named by a source a reader can open, is the case it cannot tell apart —
    # Sita Sings the Blues (Nina Paley, CC BY-SA then CC0, 5,022 votes).
    if it.get("rightsCorroborated") and free_culture_license(it.get("archiveLicense")):
        return "safe_archive_license", "keep"
    if license_rescues(it.get("archiveLicense"), yi, it.get("imdbVotes")):
        # AN UPLOADER'S WORD IS NOT ENOUGH (owner, 2026-09-25): "Unless we have
        # evidence for CC or PD, an uploader's word is not enough." For a
        # modern or undated title the licence is the ONLY claim, so it needs
        # independent corroboration (tools/corroborate_licences.py: Wikidata
        # P275/P6216 by Internet Archive ID, or a curated source URL). The
        # 1931-77 band keeps the renewal rules' judgement — the owner's scope.
        if (yi is None or yi >= MODERN) and not it.get("rightsCorroborated"):
            return "uploader_licence_only", "hide"
        return "safe_archive_license", "keep"
    # A pre-1964 year the item's OWN id contradicts is a wrong match, not an
    # old film: "the.-tinder.-swindler.-2022" filed as The Swindler (1919), a
    # Harry Potter clip as The Prisoner (1923), a Doraemon feature as a 1921
    # title — all wearing an old film's poster, all served as public domain
    # (2026-09-10). Decision 026 trusts the Archive item's own signals over
    # the match; the id is one of them.
    if yi is not None and yi < RENEWAL_ZONE_START and year_contradicted(it, yi):
        return "wrongmatch_idyear", "hide"
    if yi is not None and yi < PD_BY_AGE:
        return "safe_pd_age", "keep"

    # ---- commercials: own surface; brand-ad licenseurl is uploader-applied,
    #      so it is NOT trusted to rescue. Curation rule: hide modern + slop. ----
    if ct == "commercial":
        if is_commercial_slop(it):
            return "commercial_slop", "hide"
        if yi is not None and yi >= COMMERCIAL_MODERN:
            return "commercial_modern_risk", "hide"
        if yi is None and modern_id(it):
            return "commercial_modern_risk", "hide"
        return "commercial_keep", "keep"

    # ---- non-commercial rights risk ----
    if yi is not None and yi >= MODERN:
        confirmed = it.get("rightsConfirmed")
        # "Likely an old film wearing a match's modern year" — unless the modern
        # year is the item's OWN (its title/id/filename, or a person's
        # judgement): vengeance.-is.-mine.-1979.1080p...yts is not an old film.
        if it.get("colorMode") == "bw" and not confirmed \
                and it.get("yearSource") not in ("source_naming", "agent-reviewed"):
            return "wrongmatch_bw", "fix"   # likely old video; --confirm re-dates
        return ("modern_copyright_confirmed", "hide") if confirmed else \
               ("modern_copyright_unconfirmed", "confirm")
    if yi is None:
        if modern_id(it):
            return "modern_noyear_risk", "hide"
        # NOTHING IS KNOWN ABOUT THIS ITEM, so it cannot be called public
        # domain. No year, no licence, no external match, no release date —
        # the pipeline has never established a single fact that would clear
        # it, and `unknown_year -> keep` was showing it anyway.
        #
        # The owner, 2026-09-11: "we are trying to ONLY have public domain
        # videos within the app... Those movies show up on every platform, so
        # they are getting through every gate we have ever set up." This is
        # the gate they were getting through. `keep` was the wrong default
        # for an item with no evidence at all: Decision 027's rule is never to
        # hide on a FAILED check, which is right, but never running a check is
        # not the same thing as running one that failed.
        #
        # MEASURED on the live catalog: 4,579 visible items have no year, no
        # licence, no match and no release date — 14.4%. Sampling them found
        # The Dick Van Dyke Show Season 5 (CBS), the 1979 JESUS Film, modern
        # web series and a DOS 6.2 demo. 806 of them sit in a government or
        # Prelinger collection and are age-safe whatever else is missing, so
        # those are exempt; 3,753 remain.
        #
        # THE NEGATIVE CONTROL that made this shippable: seventeen canon
        # titles (Potemkin, Le voyage dans la lune, Caligari, Nosferatu, Night
        # of the Living Dead, The General, Carnival of Souls, Detour, Scarlet
        # Street...) hold 99 copies between them; 4 copies fall in this bucket
        # and NO film loses its last copy. The canon survives because it is
        # enriched — a film anyone cares about has a match, and that match is
        # the evidence this rule asks for.
        if unevidenced(it):
            return "no_evidence", "hide"
        # A reviewer read this undated upload and judged it MODERN but could
        # not date it (owner, 2026-10-01: "Hide until identified"). A year
        # found later is judged normally; deleting the entry lifts the hide.
        if it.get("archiveID") in likely_modern():
            return "likely_modern_unidentified", "hide"
        return "unknown_year", "keep"
    if RENEWAL_ZONE_START <= yi < MODERN:
        return ("renewal_zone_bw", "report") if it.get("colorMode") == "bw" \
               else ("renewal_zone", "report")
    return "presumed_pd", "keep"            # 1929-1963


HIDE_BUCKETS = {"modern_copyright_confirmed", "modern_noyear_risk", "uploader_licence_only",
                "commercial_modern_risk", "commercial_slop",
                "renewed_copyright_classic", "renewal_zone_commercial",
                "copyrighted_trailer", "wrongmatch_idyear", "wrongmatch_title",
                "no_evidence", "uploader_cannot_dedicate", "uploader_copyright_claim",
                "copyright_claim_evidence", "likely_modern_unidentified", "false_date_modern"}

# A COPYRIGHT CLAIM BELONGS TO THE FILM, NOT TO ONE UPLOAD OF IT. The renewal
# match (corroborate_copyright) and the commercial-footprint tiers judge each
# copy by its own record, so a film with several uploads was hidden in one
# and served in the others: Gilda (1946, renewed by Columbia) was hidden as
# `gilda-1946` and served as `gilda-1946_202106`; The Hidden Fortress and El
# ocaso de una vida likewise (audit 2026-10-28). An imdbID is the film; a copy
# that shares it carries the claim unless a person has listed it in
# copyright_evidence_overrides.json, or it sits in a government collection
# (a government work cannot be copyrighted), or it carries a corroborated
# free licence.
COPYRIGHT_CLASS = {"copyright_claim_evidence", "renewed_copyright_classic",
                   "renewal_zone_commercial", "modern_copyright_confirmed"}


# An upload's own words about the copy, not the film: "Frankenstein English",
# "FIRE MAIDENS OF OUTER SPACE Full Movie".
_COPY_WORDS = set("english spanish espanol ingles latino castellano doblada doblado subtitulado subtitled subs full "
                  "movie film hd sd hq uhd 4k 480p 576p 720p 1080p dvd dvdrip bluray colorized colorised restored "
                  "remastered version original audio".split())
COPY_MINUTES = 2


def film_key(title):
    """The film's name with the copy's words taken off: letters and digits only,
    no article, no trailing number. None when too little is left to be a name."""
    t = unicodedata.normalize("NFD", title or "")
    t = "".join(c for c in t if unicodedata.category(c) != "Mn").lower()
    w = [x for x in re.findall(r"[a-z0-9]+", t) if x not in _COPY_WORDS]
    while len(w) > 1 and w[-1].isdigit():
        w.pop()
    if len(w) > 1 and w[0] in ("the", "a", "an"):
        w = w[1:]
    k = "".join(w)
    return k if len(re.findall(r"[a-z]", k)) >= 5 else None


def same_film(a, b):
    """Two uploads of one film with no shared imdbID: the same name (the caller's
    key), a year within one and a running time within two minutes. Two
    different imdbIDs are two films."""
    if a.get("imdbID") and b.get("imdbID") and a["imdbID"] != b["imdbID"]:
        return False
    ya, yb, ra, rb = a.get("year"), b.get("year"), a.get("runtimeSeconds"), b.get("runtimeSeconds")
    return (isinstance(ya, int) and isinstance(yb, int) and abs(ya - yb) <= 1
            and bool(ra) and bool(rb) and abs(ra - rb) <= COPY_MINUTES * 60)


def copyright_siblings(items):
    """imdbID -> (bucket, archiveID) of a copy the audit hides on a copyright
    claim, and "title:<film_key>" -> the copies hidden on a claim a reader can
    open, for the uploads no match ever reached: the renewal check asks by
    title, so "Frankenstein English" (1931) was served beside ten hidden copies
    of Frankenstein (2026-12-09)."""
    # The PD-by-defect list is the film's too: a copy dated a few years off
    # misses it (horror_express_ipod is dated 1976, the list says 1972), and
    # its footprint hide must not then take every correctly dated copy.
    pd_defect = {it.get("imdbID") for it in items if it.get("imdbID") and pd_renewal_allowed(it)}
    out = {}
    for it in items:
        imdb = it.get("imdbID")
        if it.get("archiveID") in copyright_overrides():
            continue
        b = bucket(it)[0]
        key = film_key(it.get("title")) if b == "copyright_claim_evidence" else None
        if key:
            out.setdefault("title:" + key, []).append(it)
        if not imdb:
            continue
        if b == "renewal_zone_commercial" and imdb in pd_defect:
            continue
        if b in COPYRIGHT_CLASS and imdb not in out:
            out[imdb] = (b, it.get("archiveID"))
    return out


def sibling_claim(it, siblings):
    """(bucket, archiveID) of the copy whose copyright claim this copy carries, or None."""
    claim = (siblings or {}).get(it.get("imdbID") or "")
    # A title alone does not reach a copy two years under the age line: a 1931
    # upload of Spooks must not take the public-domain Spooks of 1930 with it.
    y = it.get("year")
    if not claim and not (isinstance(y, int) and y < PD_BY_AGE - 1):
        src = next((c for c in (siblings or {}).get(f"title:{film_key(it.get('title'))}", ())
                    if same_film(it, c)), None)
        claim = ("copyright_claim_evidence", src.get("archiveID")) if src else None
    if not claim or claim[1] == it.get("archiveID") or it.get("archiveID") in copyright_overrides():
        return None
    if colls(it) & (GOV - CURATED_PD):
        return None
    if it.get("rightsCorroborated") and free_culture_license(it.get("archiveLicense")):
        return None
    return claim


def bucket_in(it, siblings):
    """bucket(it), or the film's copyright bucket when a sibling copy carries
    the claim. The sibling's OWN bucket name is used (all four are registered
    hides with a host sentence), so nothing downstream learns a new name; the
    apply records which copy it came from in `copyrightClaimFrom`."""
    b, act = bucket(it)
    if act == "hide":
        return b, act
    claim = sibling_claim(it, siblings)
    return (claim[0], "hide") if claim else (b, act)


_OVERRIDES = Path(__file__).resolve().parent.parent / "shared" / "editorial" / "copyright_evidence_overrides.json"


def copyright_overrides():
    """{archiveID: reason} a person wrote after judging a claim a wrong match."""
    if not hasattr(copyright_overrides, "ids"):
        try:
            copyright_overrides.ids = set(json.loads(_OVERRIDES.read_text(encoding="utf-8")))
        except (OSError, ValueError):
            copyright_overrides.ids = set()
    return copyright_overrides.ids


_LIKELY_MODERN = Path(__file__).resolve().parent.parent / "shared" / "editorial" / "likely_modern.json"


def likely_modern():
    """{archiveID: reason} — undated uploads a reviewer judged modern."""
    if not hasattr(likely_modern, "ids"):
        try:
            likely_modern.ids = set(json.loads(_LIKELY_MODERN.read_text(encoding="utf-8")))
        except (OSError, ValueError):
            likely_modern.ids = set()
    return likely_modern.ids


_FALSE_DATES = _LIKELY_MODERN.with_name("false_dates.json")


def false_dates():
    """{archiveID: why}: uploads a person found modern, whatever year they carry."""
    if not hasattr(false_dates, "ids"):
        d = json.loads(_FALSE_DATES.read_text(encoding="utf-8"))
        false_dates.ids = {k: v for k, v in d.items() if not k.startswith("_")}
    return false_dates.ids


def evidence_for(it, b):
    """Human-reviewable 'why this is rejected', from the item's OWN signals."""
    parts = []
    y, ad = it.get("year"), it.get("archiveDate")
    if it.get("copyrightClaimFrom"):
        parts.append(f"another copy of {it.get('imdbID') or it.get('title')} ({it['copyrightClaimFrom']}) is hidden as {b}")
    elif b == "modern_copyright_confirmed":
        parts.append(f"year {y} >= {MODERN} (born copyrighted)")
        parts.append(f"archive_date={ad}" if ad is not None else "archive_date=unknown")
        parts.append(f"license={it.get('archiveLicense') or 'NONE'} (no CC0/CC dedication)")
    elif b == "copyright_claim_evidence":
        read = read_entry_runs(it, y)
        e = it.get("copyrightClaimEvidence") or (read and {
            "via": f"Catalog of Copyright Entries, read by a person: renewal {read['r']} of {read['reg']} ({read['y']})",
            "source": f"https://archive.org/details/{read['vol']}"}) or {}
        parts.append(f"{e.get('via', 'copyright claim')} — {e.get('source', '')}")
        if e.get("claimant"):
            parts.append(f"claimant {e['claimant']}")
    elif b == "commercial_modern_risk":
        parts.append(f"modern brand ad, year {y if y is not None else '?'} >= {COMMERCIAL_MODERN}")
        if y is None and modern_id(it):
            parts.append("modern-capture archiveID")
    elif b == "commercial_slop":
        t = it.get("title") or ""
        m = SLOP_TITLE_RE.search(t)
        parts.append(f"slop title match: {m.group(0)!r}" if m else "modern-capture/rip archiveID")
    elif b == "uploader_cannot_dedicate":
        parts.append(f"year {y if y is not None else '?'} >= {MODERN}")
        ext = it.get("imdbID") or (f"tmdb:{it.get('tmdbID')}" if it.get("tmdbID") else "?")
        parts.append(f"catalogued release ({ext}) — a published work, not a creator upload")
        parts.append(f"license={it.get('archiveLicense')} applied by the uploader, who is not the owner")
    elif b == "wrongmatch_idyear":
        parts.append(f"catalog year {y} vs id year {_id_year(it.get('archiveID') or '')}, "
                     f"and the title is not in the id")
    elif b == "wrongmatch_title":
        wm = it.get("wrongMatchTitle") or {}
        parts.append(f"want {wm.get('want')!r} resolved by title into archive title "
                     f"{(it.get('archiveTitle') or '?')[:70]!r}: {wm.get('reason')}")
    elif b == "modern_noyear_risk":
        parts.append("no year + modern-capture/rip archiveID")
    elif b == "uploader_copyright_claim":
        parts.append("the uploader's own description says the film is copyrighted / not public domain")
    if it.get("colorMode"):
        parts.append(f"color={it['colorMode']}")
    if it.get("tmdbID"):
        parts.append(f"tmdbID={it['tmdbID']}")
    if it.get("imdbID") or it.get("archiveImdb"):
        parts.append(f"imdb={it.get('imdbID') or it.get('archiveImdb')}")
    return "; ".join(parts)


def write_rejected_report(items, path, siblings=None):
    """CSV manifest of every item that WOULD be / IS hidden, with the Archive's
    own evidence per row so a human can open the page and confirm the video is
    the modern/copyrighted title we claim. Sorted by popularity (most-seen first)
    + a SUSPECT flag on rows whose Archive date looks OLD (possible wrong hide)."""
    import csv
    if siblings is None:
        siblings = copyright_siblings(items)
    rejected = [(it, b) for it in items for b in [bucket_in(it, siblings)[0]] if b in HIDE_BUCKETS]
    rejected.sort(key=lambda r: (r[0].get("popularityScore") or 0), reverse=True)
    suspect = 0
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["archiveID", "archive_url", "title", "contentType", "stored_year",
                    "archive_date", "archive_license", "colorMode", "imdbID", "tmdbID",
                    "downloadURL", "bucket", "SUSPECT_old_video", "evidence"])
        for it, b in rejected:
            ad = it.get("archiveDate")
            # A hidden item that might actually be an OLD video (so our "modern"
            # claim could be a wrong match) — flag for manual review:
            #  * Archive itself dates it pre-1978, or
            #  * it's frame-verified B&W with NO corroborating Archive date
            #    (the modern label then rests only on a fuzzy title match).
            is_suspect = b == "modern_copyright_confirmed" and (
                (isinstance(ad, int) and ad < MODERN)
                or (it.get("colorMode") == "bw" and ad is None)
            )
            if is_suspect:
                suspect += 1
            w.writerow([
                it["archiveID"], f"https://archive.org/details/{it['archiveID']}",
                it.get("title") or "", it.get("contentType") or "", it.get("year"),
                ad if ad is not None else "", it.get("archiveLicense") or "",
                it.get("colorMode") or "", it.get("imdbID") or it.get("archiveImdb") or "",
                it.get("tmdbID") or "", it.get("downloadURL") or "", b,
                "SUSPECT" if is_suspect else "", evidence_for(it, b),
            ])
    print(f"[report] wrote {path}: {len(rejected)} rejected rows "
          f"({suspect} flagged SUSPECT_old_video for manual review)")
    return len(rejected), suspect


# ---------------------------------------------------------------- network confirm
_lock = threading.Lock()
DATE_YEAR_RE = re.compile(r"(1[89]\d\d|20[0-2]\d)")


_UA = {"User-Agent": "ArchiveWatch-rights-audit/1.0 (https://archivewatch.org)"}


def fetch_archive(aid: str, timeout=20, retries=3):
    """Return (ok, licenseurl, year, imdb) from archive.org metadata.

    ok=False means the fetch FAILED (network/throttle) — the caller must NOT mark
    the item confirmed, else a transient failure would hide a film as 'no license'
    when we simply never reached the Archive. Retries with backoff on failure."""
    md = None
    for attempt in range(retries):
        try:
            req = urllib.request.Request(f"https://archive.org/metadata/{aid}", headers=_UA)
            with urllib.request.urlopen(req, timeout=timeout) as r:
                md = json.load(r).get("metadata", {}) or {}
            break
        except Exception:
            if attempt == retries - 1:
                return False, None, None, None
            time.sleep(1.5 * (attempt + 1))
    if md is None:
        return False, None, None, None
    return (True, *confirm_fields(md))


def confirm_fields(md: dict):
    """(licenseurl, year, imdb) from an archive.org `metadata` object — the
    confirm pass's evidence, as a pure function so ingest (which has already
    fetched the same object) stamps exactly what --confirm would."""
    lic = md.get("licenseurl")
    if isinstance(lic, list):
        lic = lic[0] if lic else None
    # year from `date` (upload-independent; the work's date)
    yr = None
    for k in ("date", "year"):
        v = md.get(k)
        if isinstance(v, list):
            v = v[0] if v else None
        m = DATE_YEAR_RE.search(str(v or ""))
        if m:
            yr = int(m.group(1))
            break
    # imdb from external-identifier
    imdb = None
    ext = md.get("external-identifier")
    if ext:
        for e in (ext if isinstance(ext, list) else [ext]):
            m = re.search(r"(tt\d{6,9})", str(e))
            if m:
                imdb = m.group(1)
                break
    return lic, yr, imdb


# The buckets the confirm pass fetches archive evidence for — and so the only
# ones ingest may stamp from the metadata it already holds.
NEED_CONFIRM = {"modern_copyright_unconfirmed", "wrongmatch_bw", "modern_noyear_risk"}


def confirm_pass(cat, workers, limit):
    """NETWORK: fetch Archive license+date for items in confirm/fix/hide-modern
    buckets, annotate the catalog (additive, resumable via rightsConfirmed),
    and re-date wrong-dated old films (Tier-2)."""
    items = cat["items"]
    targets = [it for it in items
               if bucket(it)[0] in NEED_CONFIRM and not it.get("rightsConfirmed")]
    if limit:
        targets = targets[:limit]
    print(f"[confirm] fetching Archive metadata for {len(targets)} risk items "
          f"(workers={workers}) ...", flush=True)
    done = [0]
    redated = [0]
    rescued = [0]
    failed = [0]

    def work(it):
        ok, lic, ayr, imdb = fetch_archive(it["archiveID"])
        with _lock:
            if not ok:
                # fetch failed — leave UNCONFIRMED so a transient block never
                # causes a wrong hide; a re-run retries it (resumable).
                failed[0] += 1
                done[0] += 1
                return
            it["rightsConfirmed"] = True
            if lic:
                it["archiveLicense"] = lic
            if isinstance(ayr, int):
                it["archiveDate"] = ayr   # the work's own year per Archive — the
                                          # key verification signal for the report
            if imdb and not it.get("imdbID"):
                it["archiveImdb"] = imdb
            # Tier-2 re-date: Archive says the work is clearly old but it was
            # matched to a modern year -> wrong match. Re-date; clear a wrong
            # external poster.
            sy = it.get("year")
            # A year a person judged (year_corrections.json, yearSource
            # "agent-reviewed") outranks the uploader's date: Rumpole of the
            # Bailey is the 1978-92 Thames series dated 1975 by its uploader,
            # and this re-date put 1975 back every night.
            hand_judged = it.get("yearSource") == "agent-reviewed"
            if (not hand_judged and isinstance(ayr, int) and isinstance(sy, int)
                    and ayr < MODERN and (sy - ayr) > 2):
                if (it.get("artworkSource") or "").lower() in EXTERNAL:
                    R._clear_wrong_artwork(it, ayr)
                else:
                    it["year"] = ayr
                    it["decade"] = R.decade_of(ayr)
                it["rightsAudit"] = "redated_from_archive"
                redated[0] += 1
            elif license_rescues(lic, sy, it.get("imdbVotes")):
                rescued[0] += 1
            done[0] += 1
            if done[0] % 250 == 0:
                print(f"[confirm]   {done[0]}/{len(targets)} "
                      f"(redated={redated[0]} rescued={rescued[0]} failed={failed[0]})", flush=True)
            if done[0] % 1000 == 0:   # checkpoint so a crash is resumable
                CATALOG.write_text(json.dumps(cat, ensure_ascii=False), encoding="utf-8")

    with ThreadPoolExecutor(max_workers=workers) as ex:
        for _ in as_completed([ex.submit(work, it) for it in targets]):
            pass
    CATALOG.write_text(json.dumps(cat, ensure_ascii=False), encoding="utf-8")
    print(f"[confirm] done: targets={len(targets)} confirmed={len(targets)-failed[0]} "
          f"failed={failed[0]} (left unconfirmed, retried next run) redated={redated[0]} "
          f"rescued_by_license={rescued[0]} -> wrote {CATALOG.name}", flush=True)


# ----------------------------------------------------------------------- report
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=0)
    ap.add_argument("--json", help="write machine report here")
    ap.add_argument("--confirm", action="store_true",
                    help="NETWORK: fetch Archive license+date for risk items; annotate catalog")
    ap.add_argument("--workers", type=int, default=16)
    ap.add_argument("--limit", type=int, default=0, help="cap confirm targets (testing)")
    ap.add_argument("--apply", action="store_true",
                    help="write excluded=true on confirmed HIDE buckets")
    ap.add_argument("--renewal-hide", action="store_true",
                    help="with --apply, also hide 1964-77 color renewal-zone items")
    ap.add_argument("--report-rejected", metavar="PATH",
                    help="write a CSV manifest of every rejected item + Archive evidence")
    args = ap.parse_args()

    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    items = cat["items"]
    n = len(items)

    if args.confirm:
        confirm_pass(cat, args.workers, args.limit)
        cat = json.loads(CATALOG.read_text(encoding="utf-8"))
        items = cat["items"]

    counts = collections.Counter()
    actions = collections.Counter()
    samples = collections.defaultdict(list)
    bucket_action = {}
    siblings = copyright_siblings(items)
    for it in items:
        b, act = bucket_in(it, siblings)
        counts[b] += 1
        actions[act] += 1
        bucket_action[b] = act
        if len(samples[b]) < max(args.samples, 6):
            samples[b].append(it)

    sev = {"hide": 0, "confirm": 1, "fix": 2, "report": 3, "keep": 4}
    order = sorted(counts.items(), key=lambda kv: (sev[bucket_action[kv[0]]], -kv[1]))

    print(f"=== RIGHTS AUDIT — {n} items ===")
    print(f"tiers: <{PD_BY_AGE} pd-age | {PD_BY_AGE}-{RENEWAL_ZONE_START-1} presumed-pd | "
          f"{RENEWAL_ZONE_START}-{MODERN-1} renewal-zone | >={MODERN} modern-risk | "
          f"commercials>={COMMERCIAL_MODERN} modern\n")
    print(f"{'bucket':30} {'count':>7}  action")
    for b, _ in order:
        a = bucket_action[b]
        flag = {"hide": "  <-- HIDE", "confirm": "  (needs --confirm)",
                "fix": "  <- re-date"}.get(a, "")
        print(f"  {b:28} {counts[b]:7}  {a}{flag}")
    print(f"\nACTION TOTALS: hide={actions['hide']}  confirm={actions['confirm']}  "
          f"fix={actions['fix']}  report={actions['report']}  keep={actions['keep']}")

    if args.samples:
        print("\n=== SAMPLES ===")
        for b, _ in order:
            print(f"\n[{b}] ({bucket_action[b]}) — {counts[b]}")
            for it in samples[b][:args.samples]:
                print(f"   {it.get('year')} | {it.get('colorMode') or '?':5} | "
                      f"{it.get('contentType'):12} | lic={(it.get('archiveLicense') or '-')[:34]:34} | "
                      f"{(it.get('title') or '')[:38]!r} | {it['archiveID'][:30]}")

    if args.json:
        Path(args.json).write_text(json.dumps({
            "total": n, "counts": dict(counts), "actions": dict(actions),
            "bucket_action": bucket_action,
        }, indent=2, ensure_ascii=False))
        print(f"\n[json] wrote {args.json}")

    if args.report_rejected:
        write_rejected_report(items, args.report_rejected, siblings)

    if not args.apply:
        unconf = counts.get("modern_copyright_unconfirmed", 0)
        if unconf:
            print(f"\n[!] {unconf} modern items NOT yet confirmed — run --confirm "
                  f"before --apply so genuine CC0/CC films aren't hidden.")
        print("[report-only] pass --apply to write excluded=true on confirmed hides")
        return 0

    # ---- APPLY ----
    # `excluded` is a pure function of the CURRENT bucket, so apply is idempotent
    # and RECONCILING: a later --confirm that rescues an item (CC0/CC license) or
    # re-dates it out of the risk window will UN-hide it on the next apply, instead
    # of leaving a stale excluded flag stuck forever.
    HIDE = set(HIDE_BUCKETS)
    if args.renewal_hide:
        HIDE |= {"renewal_zone", "renewal_zone_bw"}
    # `excluded` is SHARED state — other tools own their own exclusions
    # (check_liveness.py -> livenessReason/livenessDead; dedupe_orphan_episodes.py +
    # merge_film_duplicates -> episodeDuplicate/duplicateOf/duplicateMergedInto). The
    # rights reconcile must touch ONLY exclusions the rights audit itself created, or
    # running --apply every build would UN-HIDE dead/duplicate items those tools hid.
    # `codecUnsupported` joins this list the same way and for the same reason:
    # audit_codecs.py hides AV1/VP9 files no Apple device can decode, and on
    # 2026-08-18 all 137 of them were UN-HIDDEN by this reconcile on the very
    # next build — the codec stamps and `codecUnsupported` survived in the
    # served DB while `excluded` was stripped from every one. A new tool that
    # hides items MUST register its marker here, or its work lasts exactly
    # until the next publish.
    FOREIGN = ("livenessReason", "livenessDead", "episodeDuplicate", "duplicateOf",
               "duplicateMergedInto", "excludedReason", "codecUnsupported",
               # The playback verifiers hide files that PROVABLY do not play —
               # check_liveness.py (dead video -> playbackDead) and
               # verify_playback_strict.py (no moov, mdat past EOF ->
               # strictReason/playbackReason/strictFail/needsReSource). None of
               # these was registered, so 676 items per build were being
               # un-hidden and shown again: films measured broken, restored to
               # the app on every publish. That is the owner's first complaint
               # with a mechanism behind it.
               #
               # Two markers are deliberately NOT here. `posterDead` DEMOTES a
               # poster, it never hides a film. And `strictReason` records the
               # verifier's OUTCOME, not a failure: 26,163 items carry it and
               # 20,629 of those say `decoded` — registering it would have
               # frozen most of the catalog against legitimate rights un-hides.
               # The warning below flags markers by NAME, which is a heuristic
               # that finds candidates; deciding which are real needs the value
               # distribution, not the suffix.
               "playbackDead", "playbackReason", "strictFail", "needsReSource")
    hidden = 0
    unhid = 0
    for it in items:
        b, _ = bucket_in(it, siblings)
        # A modern year with no licence is under copyright until the confirm
        # pass finds evidence otherwise, and a question still open (a fix or
        # confirm bucket) never re-shows what is already hidden. Until
        # 2026-09-29 both were shown between builds: correcting borrowed
        # silent-era years moved Sybil (2007) and Silas Marner (1988) from a
        # hide bucket to "unconfirmed", and the next publish served them.
        pending = (b == "modern_copyright_unconfirmed" or (b in NEED_CONFIRM and it.get("excluded"))
                   or held_for_year(it))
        claim = sibling_claim(it, siblings) if b in COPYRIGHT_CLASS and bucket(it)[1] != "hide" else None
        if claim:
            it["copyrightClaimFrom"] = claim[1]
        else:
            it.pop("copyrightClaimFrom", None)
        if b in HIDE or pending:
            it["excluded"] = True
            it["rightsAudit"] = b
            hidden += 1
        elif it.get("excluded") and not any(it.get(k) is not None for k in FOREIGN):
            it.pop("excluded", None)          # no longer a rights hide -> restore
            it["rightsAudit"] = "unhidden_" + b
            unhid += 1
    # A tool that hid items and did NOT register its marker above is invisible
    # otherwise: its exclusions simply vanish on the next publish and the run
    # still reports success. Name the suspects instead of silently un-hiding
    # them — every key seen on an item this reconcile just un-hid, that looks
    # like another tool's reason.
    if unhid:
        suspects = {}
        for it in items:
            if it.get("rightsAudit", "").startswith("unhidden_"):
                for k in it:
                    if k.endswith(("Reason", "Unsupported", "Dead", "Duplicate")) \
                       and k not in FOREIGN:
                        suspects[k] = suspects.get(k, 0) + 1
        if suspects:
            print("[!] un-hid items carrying UNREGISTERED exclusion markers — "
                  "another tool's work is being erased every build: "
                  + ", ".join(f"{k}x{v}" for k, v in sorted(suspects.items())))

    cat["items"] = items
    CATALOG.write_text(json.dumps(cat, ensure_ascii=False), encoding="utf-8")
    # Always emit the final rejection manifest alongside an apply.
    default_report = REPO / "tools" / "rejected_audit.csv"
    write_rejected_report(items, args.report_rejected or str(default_report), siblings)
    print(f"\n[apply] excluded={hidden} un-hidden={unhid} -> wrote {CATALOG.name}")
    print("[apply] now: build_sqlite.py && catalog_release.py publish && publish-db")
    return 0


if __name__ == "__main__":
    sys.exit(main())
