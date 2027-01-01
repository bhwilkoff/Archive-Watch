#!/usr/bin/env python3
"""
remediate_catalog.py — one-shot, RE-RUNNABLE data-quality pass over the existing
catalog.json, fixing the high-confidence movie metadata bugs found in the
2026-06 audit without risky guesswork:

  1. YEAR: when the title/archiveID carries an explicit year and the stored year
     is implausible (in the future, or off by >1 from a confident title year, or
     a silent film dated after 1930), trust the title year. Years beyond the
     current year, or silent-era films dated >1930 with no title year, are
     nulled (better unknown than a 2026 on a black-and-white film).
  2. SILENT vs SOUND: year < 1928 features become silent-film; silent-film items
     dated >=1930 are demoted to feature-film (false silents like the 1930
     "Abraham Lincoln" / 1932 "Speak Easily").
  3. ANIMATION: items with a hard animation signal (genre "Animation", or an
     explicit "cartoon"/"animation" subject) that aren't already animation.
  4. ADULT: title/subject/genre adult markers set isAdult so the default filter
     hides them (the collection-only filter misses these).
  5. GENRES: fill empty genres from subjects via the shared keyword map.
  6. RIGHTS: prove public_domain for US-gov collections + PD-by-age (<1929) so
     the Home rights gate stops excluding legitimate PD titles (e.g. NASA).
  7. WRONG EXTERNAL MATCH: a modern TMDb/OMDb poster+year landed on a vintage
     title (e.g. "CInderella" -> 2015 Disney; "The Pink Panther ~ 1963" -> 2006).
     Clear the bad artwork (-> ProceduralPoster) + correct/null the year.

Deliberately does NOT reclassify by runtime (audit found runtime data
unreliable — many real features report 1 min). Conservative on purpose.

Operates on catalog.json (root). Idempotent. `--dry-run` to preview.
"""

import argparse
import datetime as _dt
import html as _html
import json
import re
import unicodedata
import sys as _sys
from collections import Counter
from pathlib import Path

# Share the auditor's detectors so "what we detect is what we clean" (Tier 1).
_sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_metadata as _audit  # noqa: E402
import comment_fit as _comment_fit  # noqa: E402
import content_type as _content_type  # noqa: E402
import genre_names as _genre_names  # noqa: E402
import image_rejects as IR  # noqa: E402
import nasa_titles as _nasa_titles  # noqa: E402
import uploader_titles as _uploader_titles  # noqa: E402
from us_date import us_today  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
CATALOG = REPO / "catalog.json"
CURRENT_YEAR = 2026  # passed-in epoch is fixed; bump when re-running in a later year

# Subject-keyword -> genre fallback (Track B enrichment): fills genres for items
# OMDb/TMDb never reached, using subjects/title already in the catalog — no
# network. Map lives in the shared taxonomy so Swift + JS agree.
def _load_subject_genres():
    try:
        m = json.loads((REPO / "docs/taxonomy/collections.json").read_text())
        raw = m.get("subjectKeywordMap") or {}
    except Exception:
        raw = {}
    disp = {"sci-fi": "Science Fiction"}
    # "music" alone tagged Le Voyage dans la Lune (subject: music) a Musical;
    # the word for the genre is "musical". And uploaders tag in the plural —
    # 111 items with "cartoons" had no Animation, "westerns"/"comedies"/
    # "documentaries" likewise — so a keyword matches its plural too.
    raw = {k: v for k, v in raw.items() if k.lower() != "music"}
    # Family is an AUDIENCE, not a topic: "families" / "family" / "children"
    # as subjects sit on Prelinger home movies and sociology reels. Only a
    # subject that names the audience qualifies.
    raw = {k: v for k, v in raw.items() if v != "family"}
    family = (re.compile(r"\b(children'?s?|kids'?|family|families|juvenile)\s+"
                         r"(films?|movies?|features?|entertainment|programm?e?s?|"
                         r"television|tv|shows?|cartoons?|animation|series|classics?)\b"
                         r"|\bfor (the whole )?family\b|\bfor (children|kids)\b"), "Family")

    def plural(k):
        k = re.escape(k.lower())
        if k.endswith("y"):
            return k[:-1] + "(?:y|ies)"
        return k + "s?"
    return [family] + [(re.compile(r"\b" + plural(k) + r"\b"), disp.get(v, v.title()))
                       for k, v in raw.items()]

_SUBJECT_GENRES = _load_subject_genres()

# Keywords a TITLE may not vouch for even where the GENRE may: "The Adventures
# of Ozzie and Harriet" (29 episodes) and "The Adventures of Jim Bowie" wore
# Action because "adventure" maps to it; "Le Drapeau Noir" is a black flag, not
# film noir; "Western Railroad Trip" is a home movie. Measured 2026-09-17:
# 243 genre tags on no-id items rested on a title word alone, and these were
# the wrong ones. In a SUBJECT the same words are the uploader's own tag.
_TITLE_BLIND_KEYWORDS = re.compile(r"\b(adventures?|noir|westerns?|horrors)\b", re.I)


# Keywords a TITLE may not vouch for: "The Family Doctor" and "Tomorrow's
# Children — Eugenics in America" were both filed as Family films (2026-09-16).
# For these the word must be a SUBJECT the uploader tagged, not a word in
# the name.
_SUBJECT_ONLY_GENRES = {"Family", "Western", "Musical", "Romance"}


def genres_from_subjects(it):
    """Derive up to 3 genres from an item's subjects + title via the keyword map."""
    subj = " ".join(it.get("subjects") or []).lower()
    title = (it.get("title") or "").lower()
    # An uploader who tags the SHOW'S NAME as a subject ("The Adventures of
    # Ozzie and Harriet; Classic TV") has not tagged a genre; the name is
    # blind there too.
    for name in {title, re.sub(r"\s*[-:(].*$", "", title)}:
        if len(name) >= 8:
            subj = subj.replace(name, " ")
    title = _TITLE_BLIND_KEYWORDS.sub(" ", title)
    hay = subj + " " + title
    out = []
    for rx, genre in _SUBJECT_GENRES:
        if genre in out:
            continue
        if rx.search(subj if genre in _SUBJECT_ONLY_GENRES else hay):
            out.append(genre)
    return out[:3]


def _genres_title_blind_only(it):
    """Genres the old title-inclusive match produced that the map no longer
    vouches for — the tags that rested on a title-blind word alone."""
    subj = " ".join(it.get("subjects") or []).lower()
    hay = subj + " " + (it.get("title") or "").lower()
    old = {genre for rx, genre in _SUBJECT_GENRES
           if rx.search(subj if genre in _SUBJECT_ONLY_GENRES else hay)}
    return old - set(genres_from_subjects(it))

MOVIE_TYPES = {"feature-film", "silent-film", "animation", "short-film",
               "documentary", "newsreel", "ephemeral", "tv-special", "home-movie",
               "commercial"}

# Sound era begins ~1927 (The Jazz Singer); be generous and treat <1928 as silent.
SILENT_CUTOFF = 1928
SILENT_MAX = 1930  # a "silent-film" dated after this is almost certainly mislabeled

_PAREN_YEAR = re.compile(r"\((1[89]\d\d|20[0-2]\d)\)")
_BARE_YEAR = re.compile(r"\b(18[7-9]\d|19\d\d|20[0-2]\d)\b")
# Resolution/junk tokens that look like years — never read these as a year.
_NOT_YEAR_CTX = re.compile(r"(?:720|1080|2160|480|240)p?", re.I)

# Personal-upload junk: archiveID carries an email-provider token + digits
# (e.g. dipwad2_zoho_507, mary59_gmx_919) and the title is just a number.
# These are camera-roll/test uploads with garbage auto-enriched metadata.
_JUNK_ID = re.compile(r"_(zoho|gmx|gmail|yahoo|hotmail|outlook|aol|mail|qq|protonmail|icloud|web|live|msn)_?\d", re.I)
# A scraped uploader id left at the head of the title ("video52967: A Snack of
# the Show"). DELIBERATELY narrow to the literal `video<digits>:` form: a general
# "<digits>: " rule would eat "2001: A Space Odyssey", "1896: Director Unknown"
# and "911: the Road to Tyranny", which are real titles. Dry-run-checked against
# the live catalog — every hit is a g4tv.com scrape, no false positives.
_UPLOADER_ID_PREFIX = re.compile(r"^\s*video\d{3,}\s*:\s*", re.I)
_NUMERIC_TITLE = re.compile(r"^[\d\W]{1,6}$")
# Year-only "public domain animation" compilation reels (1941publicdomainanimation
# titled just "1941") — legit content, useless title.
_PD_ANIM = re.compile(r"^(\d{4})publicdomainanimation", re.I)

# Year-keyed compilation reels ("1941publicdomainanimation" titled "Public
# Domain Animation (1941)") are collections of many shorts, NOT a single film —
# so any TMDb/OMDb poster on them is a wrong match (the "foreign film with a year
# on it" posters the user saw). Detect by archiveID regardless of current title.
_PD_ANIM_ANY = re.compile(r"publicdomainanimation", re.I)

# #18: a single catalog item that is really a TV EPISODE — a hard SxE marker
# (S1E11, S01E05, s02.e18) in the title or the video filename. High-confidence:
# theatrical films don't carry season/episode numbers. (Looser "Part N / Episode
# N" is deliberately excluded — too many film "Part 1/2" and reel volumes.)
_SXE = re.compile(r"(?<![a-z])s(\d{1,2})\s*[._x -]?\s*e(\d{1,3})(?![a-z])", re.I)
_MOVIE_TYPES_FOR_TV = {"feature-film", "short-film", "silent-film", "animation"}


def looks_like_episode(it):
    name = (it.get("videoFile") or {}).get("name") or ""
    return bool(_SXE.search(it.get("title") or "") or _SXE.search(name))


# Unambiguous adult markers — safe to flag from title, subject, OR genre.
_ADULT_STRONG = re.compile(
    r"\b(erotic|erotica|nudie|sexploitation|soft\s?core|hard\s?core|pornograph"
    r"|porn|x-?rated|xxx|adults?\s+only|nudist|all naked and warm|strip\s?tease"
    r"|stag\s+film|skin\s?flick|blue\s+movie|girls\s+gone\s+wild)\b", re.I)
# Reliable only as SUBJECT/GENRE tags — too noisy in titles ("Lady of Burlesque"
# 1943 is a tame mystery; "The Naked Witch" a B-movie). An uploader who tags
# these means them. NOTE: bare "burlesque" is deliberately excluded (ambiguous).
_ADULT_SUBJECT = re.compile(
    r"\b(nudity|nude|topless|adult\s+film|adult\s+movie|softcore|sexploitation"
    r"|erotica|pornographic|striptease|playboy|playmate|penthouse"
    # 2026-09-06: a community upload whose TITLE and SUBJECT are both "incest"
    # (a modern activism video mis-dated 1929) was visible in the catalog and
    # was selected by the social programme for a Sunday post. As a subject tag
    # these are unambiguous — nobody tags a film this way casually — while as
    # title words they are not, which is why they sit in the SUBJECT tier.
    r"|incest|incestuous|bestiality|child\s+porn"
    # 2026-09-05: the Roku owner found stag reels in search. archive.org tags
    # them "Stripper - Strippers - Stag - Burlesque", "vintage stripper",
    # "fetishism; grind house" — subjects, never titles ("The Stripper" 1963
    # is a Joanne Woodward drama, so the title tier must not carry this).
    r"|strippers?|stag|fetish|fetishism|grind\s?house|bdsm)\b", re.I)
# Curated known-adult titles that evade the keyword tiers (extend as found).
# NOTE: a bare "playboy" title is NOT adult ("The Playboy of the Western World"),
# so the Playboy brand is caught by exact title here + the subject tier above.
_ADULT_TITLES = {
    "ubalda all naked and warm", "hysterical history",
    "from show girl to burlesque queen",
    "playboy after dark", "playboys penthouse", "playboy after dark complete",
    # Uploads whose only subject is "vintage" — the title is the tell.
    "vintage stripper", "trapeze stripper",
    "i dreamed of being a teen age stripper",
}
_CARTOON = re.compile(r"\b(cartoon|animation|animated)\b", re.I)


def title_year(item):
    """Confident release year from the title/archiveID, or None. Parenthesised
    years win; otherwise a single unambiguous bare year. Resolution tokens
    (720/1080) are stripped first so they can't masquerade as years."""
    for text in (item.get("title") or "", item.get("archiveID") or ""):
        m = _PAREN_YEAR.search(text)
        if m:
            return int(m.group(1))
    for text in (item.get("title") or "", item.get("archiveID") or ""):
        cleaned = _NOT_YEAR_CTX.sub(" ", text)
        yrs = [int(y) for y in _BARE_YEAR.findall(cleaned)]
        yrs = [y for y in yrs if 1878 <= y <= CURRENT_YEAR]
        if len(set(yrs)) == 1:
            return yrs[0]
    return None


def decade_of(y):
    return (y // 10 * 10) if y else None


def _years_from(text):
    """(paren_years, bare_years) from a string, with resolution tokens removed so
    '1920x1080' / '720p' can't masquerade as a release year."""
    if not text:
        return [], []
    t = re.sub(r"\b\d{3,4}\s*[xX×]\s*\d{3,4}\b", " ", text)   # WxH resolution
    t = _NOT_YEAR_CTX.sub(" ", t)
    paren = [int(m) for m in _PAREN_YEAR.findall(t)]
    bare = [int(y) for y in _BARE_YEAR.findall(t) if 1878 <= int(y) <= CURRENT_YEAR]
    return paren, bare


def source_year(item):
    """Confident release year pooled from the title, archiveID, AND the video
    filename. A parenthesised year anywhere wins; else a single distinct bare year
    across all sources; None when ambiguous/absent. Broader than title_year (which
    ignores the filename) — uploads are usually scene-named with the year, e.g.
    'The.Ten.Commandments.1923.720p.mp4'. This is the #20 wrong-match year signal."""
    parens, bares = [], []
    for s in (item.get("title"), item.get("archiveID"),
              (item.get("videoFile") or {}).get("name")):
        p, b = _years_from(s)
        parens += p
        bares += b
    if parens and len(set(parens)) == 1:
        return parens[0]
    if len(set(bares)) == 1:
        return bares[0]
    return None


_TITLE_STOP = {"the", "and", "show", "episode", "complete", "series", "season", "with", "from", "part"}


def _title_words(t):
    t = unicodedata.normalize("NFKD", t or "").encode("ascii", "ignore").decode().lower()   # Shōgun == Shogun
    return {w for w in re.findall(r"[a-z0-9]{3,}", t)} - _TITLE_STOP


_VERIFY_CACHE = None


def _verify_cache():
    global _VERIFY_CACHE
    if _VERIFY_CACHE is None:
        p = REPO / "shared/editorial/tmdb_verify_cache.json"
        try:
            vc = json.loads(p.read_text())
            _VERIFY_CACHE = vc.get("entries", vc)
        except Exception:
            _VERIFY_CACHE = {}
    return _VERIFY_CACHE


_OMDB_CACHE = None


def _omdb_cache():
    global _OMDB_CACHE
    if _OMDB_CACHE is None:
        try:
            oc = json.loads((REPO / "shared/editorial/omdb_cache.json").read_text())
            _OMDB_CACHE = oc.get("entries", oc)
        except Exception:
            _OMDB_CACHE = {}
    return _OMDB_CACHE


# A match whose FILM runs a length the FILE cannot be is the wrong film, when
# the item's own title does not name that film either. "Bomber" (1941), a
# 9-minute Office for Emergency Management short, wore Warner Bros.' Dive
# Bomber (1941, 132 min): poster, cast, studio, synopsis, and a place in the
# Home hero. Every existing tier abstained, because the years AGREE — the
# lookalike is a same-year film whose title contains the item's.
#
# Runtime alone is not the evidence: 578 visible matched items disagree
# grossly, and most are the RIGHT film — a surviving fragment of a silent
# feature (Tokyo March, 27 of 101 min), a serial chapter against the whole
# serial, a preview reel. Those keep the film's title (or one of its akas),
# or say they are a piece. So two signals must agree (the tmdb_verify_matches
# rule): the runtime, and a title that names none of the match's titles.
# `matchVerdict == "verified"` means the archive.org upload itself declared
# the id (Decision 026 Tier 1), and is never overruled here.
RUNTIME_SHORT_RATIO = 0.4
RUNTIME_LONG_RATIO = 2.5
RUNTIME_MIN_GAP = 1200          # seconds
_PIECE = re.compile(r"\b(chapters?|chap|episodes?|ep|parts?|pt|reels?|r\d+|excerpts?|"
                    r"clips?|previews?|fragments?|trailers?|outtakes?|serials?)\b", re.I)


def _fold_title(t):
    t = unicodedata.normalize("NFKD", t or "").encode("ascii", "ignore").decode().lower()
    t = re.sub(r"\s*&\s*", " and ", t)
    t = _LEAD_ARTICLE.sub("", " ".join(re.sub(r"[^a-z0-9 ]", " ", t).split()))
    return t.replace(" ", "")


def _own_runtime(it):
    for k in ("trueRuntimeSeconds", "fileRuntimeSeconds"):
        if it.get(k):
            return it[k]
    if it.get("runtimeSource") in ("archive_file", "measured-ffprobe"):
        return it.get("runtimeSeconds")
    return None


def _matched_runtime(it):
    rec = _omdb_cache().get(it.get("imdbID") or "")
    if isinstance(rec, dict) and rec.get("runtime_min"):
        return rec["runtime_min"] * 60
    return it.get("runtimeWasSeconds")


_RUNTIME_KEEP = None


def _runtime_keep():
    """archiveID -> reason: a human editor judged the match right despite the
    title check (usually a translated title the match does not carry)."""
    global _RUNTIME_KEEP
    if _RUNTIME_KEEP is None:
        try:
            _RUNTIME_KEEP = json.loads((REPO / "shared/editorial/runtime_match_keep.json").read_text())
        except Exception:
            _RUNTIME_KEEP = {}
    return _RUNTIME_KEEP


def runtime_contradicts_match(it):
    """(file seconds, matched film seconds) when the match is the wrong film by
    runtime AND title, else None. Pure; reads only the committed OMDb cache."""
    if not (it.get("imdbID") or it.get("tmdbID")) or it.get("contentType") == "tv-series":
        return None
    if it.get("matchVerdict") == "verified" or it.get("archiveID") in _runtime_keep():
        return None
    own, film = _own_runtime(it), _matched_runtime(it)
    if not (own and film):
        return None
    r = own / film
    if not ((r < RUNTIME_SHORT_RATIO or r > RUNTIME_LONG_RATIO) and abs(own - film) > RUNTIME_MIN_GAP):
        return None
    aid = re.sub(r"([a-z])([A-Z])", r"\1 \2", it.get("archiveID") or "")
    if _PIECE.search(f"{it.get('title') or ''} {re.sub(r'[_.-]', ' ', aid)}"):
        return None
    theirs = [it.get("canonicalTitle"), it.get("originalTitle"),
              (_verify_cache().get(str(it.get("tmdbID"))) or {}).get("title")]
    theirs = {_fold_title(t) for t in theirs + list(it.get("akaTitles") or []) if t} - {""}
    title = it.get("title") or ""
    bare = re.sub(r"\s*[(\[][^)\]]*[)\]]\s*$", "", title)
    mine = {_fold_title(t) for t in [title, bare] + re.split(r"\s+[-–]\s+", bare)} - {""}
    if not theirs or mine & theirs:
        return None
    return own, film


# A YEARLESS SEARCH that took a famous film of the same name. The year was
# the match's own (`yearSource == "omdb"`: omdb_lib.apply_identity filled it
# because the item had none), so nothing about the item corroborated the
# match, and the runtime contradicts it: "Silence" is a 19-second clip wearing
# Scorsese's 2016 film, "Evolution" a 14-minute Prelinger reel wearing Ivan
# Reitman's (2001), "Help!" (74Help) a 17-minute reel wearing the Beatles'
# 1965 feature. runtime_contradicts_match spares them all because the TITLES
# agree, which is how a title search finds anything. tmdb_lib/omdb_lib now
# refuse this match at the source; this clears what is already in the
# catalog. A piece of a pre-1978 film (a reel, a chapter, surviving footage)
# keeps its identity: that is a fragment of the right film (fragment_of).
YEARLESS_SHORT_RATIO = 0.5
YEARLESS_LONG_RATIO = 2.0
YEARLESS_MIN_GAP = 600          # seconds; OMDb rounds a 2-second film to 1 min
YEARLESS_PIECE_BEFORE = 1978
_FRAGMENT_WORDS = re.compile(r"\b(surviving|footage|abridg\w*|condensed|highlights?|"
                             r"rolls?|[ab]-roll|r\d+[a-z]?|cuts?|pt\d*|part\d*)\b", re.I)


def _is_piece(it):
    raw = it.get("archiveID") or ""
    camel = re.sub(r"([a-z])([A-Z])", r"\1 \2", raw)
    digits = re.sub(r"(\d)([A-Za-z])", r"\1 \2", camel)      # "all13Chapters"
    title = it.get("title") or ""
    return any(_PIECE.search(t) or _FRAGMENT_WORDS.search(t)
               for t in (f"{title} {re.sub(r'[_.-]', ' ', a)}" for a in (camel, digits)))


def yearless_match_conflict(it):
    """(own seconds, film seconds) when a match found by a yearless search is
    contradicted by the file's runtime, else None. Pure; reads the OMDb cache."""
    if not (it.get("imdbID") or it.get("tmdbID")) or it.get("contentType") in ("tv-series", "tv-episode"):
        return None
    # No year at all means nothing vouches for the match either.
    if it.get("yearSource") != "omdb" and it.get("year") is not None:
        return None
    if it.get("matchVerdict") == "verified" or it.get("archiveID") in _runtime_keep():
        return None
    rec = _omdb_cache().get(it.get("imdbID") or "")
    film = (rec.get("runtime_min") or 0) * 60 if isinstance(rec, dict) else 0
    own = _own_runtime(it) or it.get("runtimeSeconds")
    if not (own and film):
        return None
    r = own / film
    if not (r < YEARLESS_SHORT_RATIO or r > YEARLESS_LONG_RATIO) or abs(own - film) < YEARLESS_MIN_GAP:
        return None
    y = it.get("year")
    if _is_piece(it) and isinstance(y, int) and y < YEARLESS_PIECE_BEFORE:
        return None
    return own, film


def clear_yearless_match(it, conflict):
    """Clear the identity through the Decision 150 path, and the year with it:
    its provenance says the match supplied it."""
    _clear_wrong_artwork(it, None)
    it["matchVerdict"] = "cleared_yearless_runtime"
    it["matchVerified"] = True
    it["matchRuntimeConflict"] = [int(conflict[0]), int(conflict[1])]
    strip_unanchored_tmdb_residue(it)
    y = it.get("year")
    if it.get("yearSource") == "omdb" and y is not None and not _names_year(it, y):
        it["yearWas"] = y
        it["year"] = None
        it["decade"] = None
        it["isSilentFilm"] = False
        it["yearSource"] = None
        it["scrubbedFields"] = sorted(set(it.get("scrubbedFields") or []) | {"year"})
        if it.get("contentType") == "silent-film" and not it.get("contentTypeSource"):
            it["contentTypeWas"] = "silent-film"
            it["contentType"] = _content_type.classify(
                it.get("collections") or [], it.get("subjects") or [],
                _own_runtime(it) or it.get("runtimeSeconds"), None)


# A FRAGMENT of the right film. The identity is true (the title and the
# item's own year agree with the match), but the card plays a piece of it: 20
# minutes of Nosferatu, one reel of a serial, a file named "part 2" under a
# title that is not. Decisions 052/163 keep a surviving fragment as an
# archival object, and Decision 150 removes only what nothing vouches for, so
# the identity stays and the card is never CHOSEN for a viewer (Decision 149's
# noRecommend, reason "fragment"): it no longer headlines a most-voted row on
# the whole film's votes, and stays findable by search and browse.
FRAGMENT_RATIO = 0.6
FRAGMENT_MIN_GAP = 300          # seconds
_PART_FILE = re.compile(r"(?:\b|_)(?:part|pt|reel|cd|disc|disk|chapter)[ _.-]?0*\d+(?:\b|_|of)"
                        r"|\b\d+\s*of\s*\d+\b|_\d+of\d+", re.I)


def fragment_of(it):
    """-> a short reason when the card plays a piece of its matched film, else None."""
    if it.get("excluded") or not it.get("imdbID") or it.get("contentType") in ("tv-series", "tv-episode"):
        return None
    if it.get("archiveID") in _runtime_keep():
        return None
    own = _own_runtime(it)
    rec = _omdb_cache().get(it.get("imdbID") or "")
    omdb = (rec.get("runtime_min") or 0) * 60 if isinstance(rec, dict) else 0
    film = max(it.get("runtimeWasSeconds") or 0, omdb)
    if own and film and own / film < FRAGMENT_RATIO and film - own >= FRAGMENT_MIN_GAP:
        return f"{round(own / 60)} of {round(film / 60)} min"
    vf = (it.get("videoFile") or {}).get("name") or ""
    stem = re.sub(r"\.[A-Za-z0-9]{2,4}$", "", vf)
    title = it.get("title") or ""
    if stem and _PART_FILE.search(stem) and not _PART_FILE.search(title) \
            and not _PIECE.search(title) and not _PART_FILE.search(it.get("archiveID") or ""):
        return f"file {vf}"
    return None


def strip_named_wrong_film(it):
    """A match judged to be another work outright: what only that film could have
    given goes with it, without waiting for the item's own archive.org record
    (scrub_cleared_match does). A reviewed year, or one the title or id states,
    stays. The year is what had made these public domain by age."""
    if it.get("year") is not None and it.get("yearSource") != "agent-reviewed" and not _names_year(it, it["year"]):
        it["yearWas"] = it["year"]
        it["year"] = it["decade"] = it["yearSource"] = None
        it["isSilentFilm"] = False
        if it.get("contentType") == "silent-film":
            it["contentTypeWas"] = "silent-film"
            it["contentType"] = "short-film"
    if str(it.get("rightsEvidence") or "").startswith("pre_"):
        it["rightsEvidence"] = None
    if (it.get("synopsisSource") or "").lower() in ("wikipedia", "wikidata", "tmdb", "omdb"):
        it["synopsis"] = it["synopsisSource"] = None
    it["director"] = it["wikidataQID"] = None
    it["cast"] = []


# Rick Prelinger's collections are old advertising, industrial and home film.
# A match dating one of their reels to the 1990s or later is a title search
# landing on a modern release: a 1970s soap reel wore Radiohead's 1998 video
# "7 Television Commercials" and was the top-rated title of that decade.
_PRELINGER = {"prelinger", "prelingerhomemovies"}
PRELINGER_LATEST_MATCH = 1990


def prelinger_modern_match(it):
    y = it.get("year")
    return bool((it.get("imdbID") or it.get("tmdbID"))
                and isinstance(y, int) and y >= PRELINGER_LATEST_MATCH
                and it.get("matchVerdict") != "verified"
                and it.get("yearSource") != "agent-reviewed"
                and not _names_year(it, y)
                and _PRELINGER & {str(c).lower() for c in it.get("collections") or []})


_BUNDLE_LENGTHS = None


def _bundle_lengths():
    """{archiveID: (videos, total minutes)} for items whose files are a series."""
    global _BUNDLE_LENGTHS
    if _BUNDLE_LENGTHS is None:
        _BUNDLE_LENGTHS = {}
        try:
            scan = json.loads((REPO / "shared/editorial/bundle_scan.json").read_text())
        except Exception:
            scan = {}
        for aid, e in (scan.get("items", scan)).items():
            if not isinstance(e, dict) or e.get("verdict") != "bundle":
                continue
            videos = {}
            for f in e.get("files") or []:
                name = f.get("name") or ""
                if ".thumbs/" in name or not re.search(r"\.(mp4|mpe?g4?|avi|mkv|ogv|m4v|mov|webm)$", name, re.I):
                    continue
                raw = str(f.get("length") or "0").split(":")
                try:
                    secs = sum(float(x) * 60 ** k for k, x in enumerate(reversed(raw)))
                except ValueError:
                    continue
                stem = re.sub(r"(\.ia|_512kb)?\.[A-Za-z0-9]{2,5}$", "", name)
                videos[stem] = max(videos.get(stem, 0), secs)
            times = [v for v in videos.values() if v]
            if times:
                _BUNDLE_LENGTHS[aid] = (len(times), sum(times) / 60)
    return _BUNDLE_LENGTHS


def bundle_contradicts_match(it, lengths=None, omdb=None):
    """-> a reason when a whole-series upload wears the identity of a film of the
    same name, else None. A serial's chapters add up to its film record's length
    and a television record gives one episode's; "Drifters", twelve 24-minute
    episodes, was Grierson's 49-minute documentary of 1929: its poster, its
    synopsis, and by its year the public domain."""
    if not it.get("imdbID") or it.get("archiveID") in _runtime_keep():
        return None
    n, total = (lengths if lengths is not None else _bundle_lengths()).get(it.get("archiveID")) or (0, 0)
    rec = (omdb if omdb is not None else _omdb_cache()).get(it["imdbID"])
    film = (rec.get("runtime_min") or 0) if isinstance(rec, dict) else 0
    # Under 40 minutes a record is a short or one episode; near the files' own
    # length it is a version of the film, or again one episode.
    if n < 4 or film < 40 or total / film <= 1.8 or 0.65 <= total / n / film <= 1.5:
        return None
    return f"{n} files, {round(total)} min, matched to a {round(film)} min film"


def _clear_wrong_artwork(it, new_year):
    """Strip a wrong external (TMDb/OMDb) match: drop its poster/backdrop, NULL the
    wrong identity (imdbID/tmdbID — otherwise the next enrichment cron re-fetches
    the SAME wrong poster from the leftover wrong id), correct the year when we
    have a confident one, and drop the match's synopsis if it came from the same
    source. Shared by both #20 detectors + the #75 TMDb verifier."""
    it["posterURL"] = None
    it["backdropURL"] = None
    it["hasRealArtwork"] = False
    it["artworkSource"] = "archive"
    it["imdbID"] = None
    it["tmdbID"] = None
    if new_year is not None:
        it["year"] = new_year
        it["decade"] = decade_of(new_year)
        it["isSilentFilm"] = bool(new_year < SILENT_CUTOFF)
    if (it.get("synopsisSource") or "").lower() in ("tmdb", "omdb"):
        it["synopsis"] = None
        it["synopsisSource"] = None
    # The match's TITLE residue goes with its ids. Two 1950s game shows kept
    # `canonicalTitle: "Hi, Mom!"` (and De Palma's keywords and tagline) after
    # Tier 0b cleared their ids, so Detail read "Also known as Hi, Mom!" and
    # search for "porno" found them by keyword (2026-09-05).
    for k in ("canonicalTitle", "akaTitles", "keywords", "tagline", "originalTitle"):
        it.pop(k, None)
    # And the match's RATINGS and production credits. These are only ever
    # populated from a TMDb/OMDb film match, so when the match is wrong every
    # one of them describes somebody else's film. Left behind, a 1924 silent
    # short kept Scorsese's release date, studios (Columbia Pictures), Oscar,
    # cinematographer (Michael Ballhaus), composer (Elmer Bernstein) and
    # 73,037 IMDb votes — which on a web page is indistinguishable from us
    # serving the 1993 film.
    #
    # director / cast / genres are deliberately NOT cleared: they also arrive
    # from Wikidata and the Archive item itself, and the same item's director
    # (Wesley Ruggles) and lead (Edith Roberts) were the CORRECT 1924 credits.
    for k in ("imdbRating", "imdbVotes", "releaseDate", "awards", "studios",
              "contentRating", "cinematographer", "composer"):
        it.pop(k, None)


# A CLEARED MATCH LEAVES WHAT IT FILLED. Enrichment fills identity fields
# (year, director, genres) only where the Archive item had none
# (omdb_lib.apply_identity), so a value still standing after its match was
# cleared came from somebody else's film unless something independent vouches
# for it. Owner, 2026-09-28: "All inaccurate information should be scrubbed
# from the database. Unless it is somehow verified, keeping bad info on "junk
# uploads" doesn't seem helpful to anyone."
#
# The evidence is the archive.org item's OWN metadata, cached once by
# tools/fetch_archive_own_meta.py (the build has no network). An item not in
# that cache is unjudged and left alone: unknown is not wrong.
_OWN_META = None


def _own_meta():
    global _OWN_META
    if _OWN_META is None:
        try:
            _OWN_META = json.loads((REPO / "shared/editorial/archive_own_meta.json").read_text())
        except Exception:
            _OWN_META = {}
    return _OWN_META


# Year provenance that did not come from the cleared match.
_INDEPENDENT_YEAR = {"source_naming", "sibling-runtime", "agent-reviewed", "cast-anchored-tmdb", "archive"}


def is_cleared_match(it):
    """The item's external match was judged wrong and no new identity replaced it."""
    if it.get("imdbID") or it.get("tmdbID"):
        return False
    return bool((it.get("matchVerdict") or "").startswith("cleared")
                or it.get("modernPosterCleared") or it.get("matchResidueCleared"))


def _names_year(it, y):
    return str(y) in f"{it.get('title') or ''} {it.get('archiveID') or ''}"


def _norm_person(s):
    return re.sub(r"[^a-z]", "", unicodedata.normalize("NFKD", s or "")
                  .encode("ascii", "ignore").decode().lower())


def _surname(s):
    parts = re.findall(r"[a-z]+", unicodedata.normalize("NFKD", s or "")
                       .encode("ascii", "ignore").decode().lower())
    return parts[-1] if parts else ""


def sibling_index(items):
    """Title -> (years, director surnames) held by OTHER copies of the same
    film whose match is live: a second, independently matched upload is a
    witness. D.O.A.'s 1949 and Father's Little Dividend's Minnelli survive on
    it; a cable-outage clip's borrowed 1916 has none."""
    idx = {}
    for o in items:
        if not (o.get("imdbID") or o.get("tmdbID")) or \
                (o.get("matchVerdict") or "").startswith("cleared"):
            continue
        key = _fold_title(o.get("title"))
        if not key:
            continue
        ys, ds, gs = idx.setdefault(key, (set(), set(), set()))
        if isinstance(o.get("year"), int):
            ys.add(o["year"])
        if o.get("director"):
            ds.add(_surname(o["director"]))
        gs.update((g or "").strip().lower() for g in (o.get("genres") or []))
    return idx


def scrub_cleared_match(it, own_meta=None, siblings=None):
    """Remove what a cleared match filled and nothing independent verifies.
    Returns the fields scrubbed (also recorded in `scrubbedFields`)."""
    if not is_cleared_match(it):
        return []
    own = (own_meta if own_meta is not None else _own_meta()).get(it.get("archiveID") or "")
    wikidata = it.get("discoverySource") == "wikidata"   # anchored by P724, the Archive id
    sib_years, sib_dirs, sib_genres = (siblings or {}).get(_fold_title(it.get("title")),
                                                           (set(), set(), set()))
    done = []
    if own is not None:
        y, oy = it.get("year"), own.get("year")
        verified = (y is None or y == oy or wikidata or _names_year(it, y)
                    or y in sib_years
                    or y in (own.get("mentioned") or [])
                    or it.get("yearSource") in _INDEPENDENT_YEAR)
        if not verified:
            it["yearWas"] = y
            it["year"] = oy
            it["decade"] = decade_of(oy)
            it["isSilentFilm"] = bool(oy and oy < SILENT_CUTOFF)
            it["yearSource"] = "archive" if oy else None
            done.append("year")
            if it.get("contentType") == "silent-film" and not it.get("contentTypeSource") \
                    and (oy is None or oy >= SILENT_CUTOFF):
                it["contentTypeWas"] = "silent-film"
                it["contentType"] = _content_type.classify(
                    it.get("collections") or [], it.get("subjects") or [],
                    _own_runtime(it) or it.get("runtimeSeconds"), oy)
                done.append("contentType")
        d = it.get("director")
        if d and not wikidata:
            # By surname: the Archive's own credit is often misspelled
            # ("Vincent Minnelli").
            credits = _norm_person(f"{own.get('director') or ''} {own.get('creator') or ''}")
            sn = _surname(d)
            if not (sn and (sn in credits or sn in sib_dirs)):
                it["director"] = None
                done.append("director")
    # Genres: the Archive never supplies them (ingest writes []) and the
    # Wikidata tools never write them, so on a film with no identity they are
    # the cleared match's (or a Library of Congress record's) — kept only where
    # a live-matched copy of the same film carries the same genre.
    if it.get("genres") and not wikidata and it.get("discoverySource") != "loc" \
            and it.get("contentType") not in ("tv-series", "tv-episode"):
        # The Archive's own subjects vouch too (remediate step 5 fills from
        # them), as does its animation typing for "Animation".
        vouched = sib_genres | {g.lower() for g in genres_from_subjects(it)}
        # Its OWN animation evidence vouches for "Animation" — not its animation
        # TYPING, which the cleared match may have set (remediate step 3): that
        # was circular, and The Gaucho (1928, Fairbanks) and You And Me (1938,
        # Lang) sat in Cartoon Mode as animation.
        if _own_animation_evidence(it):
            vouched.add("animation")
        kept = [g for g in it["genres"] if (g or "").strip().lower() in vouched]
        if kept != it["genres"]:
            it["genres"] = kept
            done.append("genres")
    # And the typing goes with it: animation that nothing of the item's own
    # says, and no surviving genre carries, is re-typed by the one classifier.
    if it.get("contentType") == "animation" and not it.get("contentTypeSource") \
            and not _own_animation_evidence(it) \
            and not any((g or "").strip().lower() == "animation" for g in it.get("genres") or []):
        it["contentTypeWas"] = "animation"
        it["contentType"] = _content_type.classify(
            it.get("collections") or [], it.get("subjects") or [],
            _own_runtime(it) or it.get("runtimeSeconds"), it.get("year"))
        done.append("contentType")
    if done:
        it["scrubbedFields"] = sorted(set(it.get("scrubbedFields") or []) | set(done))
    return done


# A TV item carries a canonical title, keywords or a tagline ONLY from an
# external match; with both ids gone the rest is residue of a match that was
# cleared before _clear_wrong_artwork learned to take it. Films are left
# alone: many carry a legitimate release title with no surviving id.
_TV_RESIDUE_KINDS = {"tv-special", "tv-episode"}


# An item the verifier already judged a wrong modern match, still wearing that
# film's identity. `verify_external_match`'s Tier 0c called `adopt(it, {})` to
# clear the match — and `adopt` is a series of `if rec.get(...)` branches, so
# an EMPTY record clears nothing at all. 266 items were marked cleared while
# keeping the wrong film's synopsis (223), release date (221), studios (187)
# and vote count (121). The marker means the verifier will never revisit them,
# so the repair has to happen here, on every build.
_CLEARED = ("cleared_modern", "cleared_year", "cleared_bw", "cleared_era",
            "cleared_runtime", "cleared_editorial", "cleared_yearless_runtime")
_MATCH_ART = {"tmdb", "omdb", "fanart", "tvdb", "external"}
_MATCH_FIELDS = ("imdbID", "tmdbID", "backdropURL", "tagline", "keywords",
                 "canonicalTitle", "akaTitles", "originalTitle", "imdbRating",
                 "imdbVotes", "releaseDate", "awards", "studios",
                 "contentRating", "cinematographer", "composer")


def strip_cleared_match_residue(item):
    """Finish a clearing the verifier only marked."""
    if not (item.get("modernPosterCleared")
            or item.get("matchVerdict") in _CLEARED):
        return False
    if not any(item.get(k) for k in _MATCH_FIELDS):
        return False
    # Art that did NOT come from the match survives it. `_clear_wrong_artwork`
    # drops the poster unconditionally, which is right for its own callers —
    # they are looking at a poster that IS the wrong film. Here the match was
    # cleared some time ago and 241 items have since been re-sourced from
    # Commons or a frame cover, and that art is theirs.
    keep = None
    if item.get("posterURL") and (item.get("artworkSource") or "") not in _MATCH_ART:
        keep = (item.get("posterURL"), item.get("artworkSource"),
                item.get("hasRealArtwork"))
    fp = (item.get("imdbVotes"), item.get("anchorImdbID")) if item.get("footprintSource") == "cast-anchored" else None
    _clear_wrong_artwork(item, None)
    if keep:
        item["posterURL"], item["artworkSource"], item["hasRealArtwork"] = keep
    if fp:                      # the anchor's footprint is not the cleared match's residue
        item["imdbVotes"], item["anchorImdbID"] = fp
    return True


# The marker-based strip above only reaches items the verifier stamped. A
# NetZero commercial reel titled "501" carried director Jesper Maintz, writer
# Thomas Glud, studio Ja Film, a 2008 release date, 20 IMDb votes, Danish as
# its language and a ten-name cast with TMDb person ids and character names —
# the 2008 Danish film "501" — with NO marker and NO id (2026-09-16). 340
# visible items were in that state. The evidence is in the fields themselves:
# `metaSource = "tmdb"` is written only against a tmdbID
# (backfill_metadata.py), `languageSource = "tmdb"` likewise, and a cast row
# with `tmdbPersonID` or `character` can only be a TMDb credit. With both ids
# gone, every one of those describes the film the match pointed at, not this
# one. Cast rows that carry a bare name (the Archive item's own credits) stay.
_ALL_IDS = ("imdbID", "tmdbID", "tvmazeID", "tvdbID", "wikidataQID")
_TMDB_BACKFILL_FIELDS = ("canonicalTitle", "keywords", "originalTitle", "akaTitles",
                         "writer", "composer", "cinematographer", "studios",
                         "franchise", "tagline", "releaseDate", "awards")
# Filled by the SAME TMDb credits call that produces cast rows with a
# `character` — so a TMDb cast row on the item is the proof they came from it.
_TMDB_CREDITS_FIELDS = ("director", "countries", "imdbRating", "imdbVotes",
                        "contentRating")


def strip_unanchored_tmdb_residue(item):
    if any(item.get(k) for k in _ALL_IDS) or item.get("contentType") in ("tv-series", "tv-episode"):
        return False
    hit = False
    cast = item.get("cast")
    tmdb_cast = False
    if isinstance(cast, list):
        kept = [c for c in cast if not (isinstance(c, dict)
                                        and (c.get("tmdbPersonID") or c.get("character")
                                             or c.get("order") is not None))]
        if len(kept) != len(cast):
            item["cast"] = kept
            tmdb_cast = hit = True
    if (item.get("metaSource") or "") == "tmdb":
        for k in _TMDB_BACKFILL_FIELDS:
            if item.get(k):
                item.pop(k, None)
                hit = True
        item["metaSource"] = None
    # The Archive has no writer, studio, keyword, tagline or release-date
    # field: on an item with no id these can only be a match's residue, whether
    # or not `metaSource` survived to say so. Linda Woolverton (2010) was the
    # writer of the 1915 Alice in Wonderland, Kim Morgan (2021) of the 1947
    # Nightmare Alley, Kleber Mendonça Filho of Hitchcock's Secret Agent — 32
    # visible items, all with a cleared match and `metaSource: None`.
    if (item.get("matchVerdict") or "").startswith("cleared") or not item.get("cast"):
        for k in ("writer", "composer", "cinematographer", "studios", "keywords", "tagline",
                  "releaseDate", "franchise", "awards",
                  # ...and a rating nobody gave THIS file: a 2009 C-SPAN hearing carried 5.3 / 366 votes.
                  "imdbRating", "imdbVotes", "contentRating", "countries"):
            if item.get(k):
                item.pop(k, None)
                hit = True
    if tmdb_cast:
        for k in _TMDB_CREDITS_FIELDS:
            if item.get(k):
                item.pop(k, None)
        if item.get("genres"):
            item["genres"] = []
    if (item.get("languageSource") or "") == "tmdb":
        item["language"] = None
        item["languageSource"] = None
        hit = True
    if hit:
        item["matchResidueCleared"] = True
    return hit


# archive.org's `director` field sometimes arrives in library-catalog form
# ("Smith, Sinclair, 1899-", "Iwerks, Ub") or as a credit line ("dir. Gordon
# Weisenborn, prod. John Barnes"). Six on the live catalog (2026-09-16); the
# rule is narrow so "Milan Herzog, Pierre Malfille, Guy Jorré" (three
# directors) is untouched.
_DIR_CREDIT_PREFIX = re.compile(r"^\s*(dir(ector|ected by)?\.?:?)\s+", re.I)
_DIR_CREDIT_TAIL = re.compile(r",\s*(prod(ucer|uced by)?|writ(er|ten by)|ed(itor)?)\.?:?\s.*$", re.I)
_DIR_INVERTED = re.compile(r"^\s*([A-Z][\w'\-]+),\s+([A-Z][\w'\-\.]+(?:\s+[A-Z]\.?)?)"
                           r"(?:,\s*(?:1[89]\d\d|20\d\d)-?(?:\d{4})?\.?)?\s*$")


_HANDLE = re.compile(r"^[A-Za-z0-9_.\-]+$")   # "TheHalRoachCoach": an uploader, not a producer
_CREDIT_PLACEHOLDER = re.compile(r"^\s*(unknown|unk|n/?a|none|nil|various|anonymous|tbd|uncredited|no director|not (known|listed|credited))\s*\.?\s*$", re.I)


def normalize_director(item):
    hit = False
    for field in ("director", "producer"):
        d = item.get(field)
        if not isinstance(d, str):
            continue
        v = _DIR_CREDIT_TAIL.sub("", _DIR_CREDIT_PREFIX.sub("", d)).strip()
        m = _DIR_INVERTED.match(v)
        if m:
            v = f"{m.group(2)} {m.group(1)}"
        if field == "producer" and _HANDLE.match(v) and re.search(r"[a-z][A-Z]|\d|_", v):
            v = None
        # "Unknown", "n/a", "Uncredited": a placeholder is not a credit; a
        # parenthesised "(uncredited)" after a real name is a note, dropped.
        if v is not None:
            v = re.sub(r"\s*\((?:un)?credited\)\s*$", "", v, flags=re.I).strip() or None
        if v is not None and _CREDIT_PLACEHOLDER.match(v):
            v = None
        if v != d:
            item[field] = v
            hit = True
    return hit


def strip_orphan_match_residue(item):
    if item.get("contentType") not in _TV_RESIDUE_KINDS:
        return False
    if item.get("tmdbID") or item.get("imdbID"):
        return False
    hit = False
    for k in ("canonicalTitle", "akaTitles", "keywords", "tagline", "originalTitle"):
        if item.get(k):
            item.pop(k, None)
            hit = True
    return hit


def _own_animation_evidence(item):
    """The archive.org item's OWN word that it is animation: a cartoon subject or
    an animation/cartoon collection. Genres are not its own (they come from a
    match), so they do not count here."""
    if any(_CARTOON.search(s or "") for s in item.get("subjects") or []):
        return True
    cl = " ".join(item.get("collections") or []).lower()
    return "animation" in cl or "cartoon" in cl


def has_animation_signal(item):
    if any((g or "").strip().lower() == "animation" for g in (item.get("genres") or [])):
        return True
    for s in (item.get("subjects") or []):
        if _CARTOON.search(s or ""):
            return True
    return False


# A title that BEGINS with "Stripper" is a burlesque reel ("Stripper - Betty
# Rowland", "Stripper #1", thirteen of them in the Prelinger collection with
# no subjects at all). "The Stripper" (1963, Joanne Woodward) begins with
# "The" and is untouched — the anchor is the whole rule.
_ADULT_TITLE_START = re.compile(r"^\s*(vintage\s+)?strippers?\b", re.I)


# TMDb KEYWORDS are curated sub-genre tags and carry what neither the title
# nor the uploader's subjects say: "Betty's Bath" (1928) is subject "Short"
# and keywords ["erotic movie", "early pornographic film"]. Strict set only —
# bare "erotic" sits on Belle de Jour, and "pornography" on The Pornographers
# (Imamura) and Hardcore (Schrader), so neither is here.
# Measured on the live catalog before shipping: "erotic movie" also tags
# Pasolini's Arabian Nights and Invasion of the Bee Girls, "striptease" tags
# The Killing of a Chinese Bookie and two film noirs, "nudist camp" tags Carry
# On Camping — so none of those are here either.
_ADULT_KEYWORD = re.compile(
    r"\b(early pornographic film|pornographic|softcore|soft-core|nudie"
    r"|stag films?|sexploitation|adult films?|adult movies?)\b", re.I)


# A synopsis that NAMES an adult genre (owner, 2026-09-29: "Any 'mature movie'
# should be marked as such. If you have knowledge that a movie is 'mature' then
# it should be hidden from recommendations"). Genre names only: "burlesque" is
# usually parody here (Chaplin's A Burlesque on Carmen), bare "porn" matches
# films against it, and "erotic film" sits on Haxan (1922). Measured: 20 visible
# titles, every one a sex comedy, erotic drama or nudie reel.
_ADULT_SYNOPSIS = re.compile(
    r"\b(sex comed(y|ies)|soft-?core|sexploitation|erotic (drama|comedy|thriller|short)s?|nudie)\b", re.I)


_MATURE_PATH = REPO / "shared" / "editorial" / "mature.json"
_MATURE = None


def mature_listed(item, table=None):
    """A title marked mature on evidence a reader can open (shared/editorial/
    mature.json), keyed by its archiveID or its IMDb id (every upload)."""
    global _MATURE
    if table is None:
        if _MATURE is None:
            try:
                _MATURE = json.loads(_MATURE_PATH.read_text(encoding="utf-8")).get("titles") or {}
            except (OSError, ValueError):
                _MATURE = {}
        table = _MATURE
    return item.get("archiveID") in table or (item.get("imdbID") or "") in table


def is_adult_signal(item):
    title = item.get("title") or ""
    if mature_listed(item):
        return True
    # archive.org's own subject tag "Adult", whole (inside a tag it is noisy:
    # "adult education"). Messe noire (1928) carried it and was not marked.
    if any((s or "").strip().lower() in ("adult", "adults only") for s in item.get("subjects") or []):
        return True
    if _ADULT_SYNOPSIS.search(_synopsis_text(item) or ""):     # a list of notes is text too
        return True
    if _ADULT_TITLE_START.search(title):
        return True
    kw = item.get("keywords") or []
    if isinstance(kw, str):
        kw = [kw]
    if _ADULT_KEYWORD.search(" | ".join(str(k) for k in kw)):
        return True
    subj_genre = " ".join((item.get("subjects") or []) + (item.get("genres") or []))
    # strong markers anywhere; soft markers only in subject/genre tags
    if _ADULT_STRONG.search(title) or _ADULT_STRONG.search(subj_genre):
        return True
    if _ADULT_SUBJECT.search(subj_genre):
        return True
    norm = re.sub(r"\s+", " ", re.sub(r"[^a-z0-9 ]", " ", title.lower())).strip()
    return norm in _ADULT_TITLES


# --- Rights inference (#6) -------------------------------------------------
# Collections whose contents are unambiguously public domain: US-government
# works (PD by statute, any year) and Prelinger (explicitly PD/CC). Items in
# these get rightsStatus="public_domain" when it's missing/unknown, so the
# Home rights gate (CatalogDB.homeAnd) stops wrongly excluding e.g. post-1977
# NASA films from the hero/browse-home surfaces.
_GOV_PD_COLLECTIONS = {
    "fedflix", "nasa", "nasaeclips", "jsc-pao-video-collection", "usgovfilms",
    "prelinger", "prelingerhomemovies", "nationalarchives", "dl-archive",
}
_PD_BY_AGE = us_today().year - 95  # first year NOT yet PD by age (audit_rights.PD_BY_AGE)


def infer_rights(it):
    """Return 'public_domain' when we can prove it (gov collection or PD-by-age),
    else None. Conservative — never downgrades an existing status."""
    cur = (it.get("rightsStatus") or "").strip().lower()
    if cur in ("public_domain", "creative_commons"):
        return None
    colls = {str(c).lower() for c in (it.get("collections") or [])}
    if colls & _GOV_PD_COLLECTIONS:
        return "public_domain"
    y = it.get("year")
    if isinstance(y, int) and 1878 <= y < _PD_BY_AGE:
        return "public_domain"
    return None


# NOTE: an earlier draft also cleared any *designed* poster shared across
# differently-titled items. Measured against the real catalog it was far too
# blunt — most "collisions" are the SAME film (foreign-language titles, AKAs,
# "(1945)"/"colorized" variants, duplicate uploads, serial chapters) sharing a
# correct poster, so it would have stripped ~2,500 GOOD posters. Even an
# imdbID-conflict variant only cleanly caught a handful. Dropped: the precise
# wrong-external-match pass below covers the user's actual cases (Cinderella,
# Pink Panther) without the collateral damage.

# --- Wrong external-match detection (#3/#4) ---------------------------------
# Two signals that a TMDb/OMDb enrichment matched the WRONG film (a modern
# remake), giving a vintage Archive title a contemporary poster + year:
#   (a) a parenthesised release year in the title disagrees with the stored
#       year by >=2 (e.g. "The 50's Moments (1981)" stored 2019); or
#   (b) a modern stored year (>=1990) on an item that sits in a strictly
#       vintage collection or is a silent film (e.g. "CInderella" -> 2015
#       Disney; "The Pink Panther ~ 1963" -> 2006).
# Either way we clear the (wrong) poster so it falls back to ProceduralPoster,
# and correct the year to a confident title/archiveID year when there is one,
# else null it (better unknown than a 2015 on a 1907 film). tv-series excluded.
_STRICT_VINTAGE = {
    "silent_films", "vintage_cartoons", "classic_cartoons", "classiccartoons",
    "silenthalloffame", "georgesmelies",
}


def _is_vintage(it):
    colls = {str(c).lower() for c in (it.get("collections") or [])}
    if colls & _STRICT_VINTAGE:
        return True
    return bool(it.get("isSilentFilm")) or it.get("contentType") == "silent-film"


# The REVERSE of #20, and the one with a rights consequence. A silent-era year
# on an item whose OWN naming says a later year is the year of an old
# namesake: the match (or the uploader's tag) borrowed it, and a pre-1930 year
# is the whole case for "public domain by age". Measured 2026-09-29: The
# Court-Martial of Billy Mitchell (1955) served as "Court Martial" (1928),
# Miracle of the White Stallions (1963) as a 1919 film, Vengeance Is Mine (1979,
# a YTS rip) as 1917 — all public domain by age, all silent. Decision 114's id
# check only fired for ids of 1978+, so 1931-77 passed.
_AGE_LINE = us_today().year - 95
_REISSUE_MARK = re.compile(r"restor|remaster|re-?issue|re-?release|riedizione|anniversary|"
                           r"\bedition\b|criterion|\bkino\b", re.I)
_CAMERA_ID = re.compile(r"^(img|dsc|mvi|vid|pxl|gopr)[-_]?\d", re.I)


# A date in an id is date-shaped: "_1955", "-1933-720p", "Hill1968Ace", "Carlo1954"
# at the end. Not "2000sdvd", and not an accession number: "hsj2023-17_kntv", or a
# year with a serial after it. A range is the last year of what the item holds
# ("1907to1957", "1925-to-1968").
_ID_YEAR = re.compile(r"(?:(?<![0-9a-z])|(?<=[a-z])(?=\d{4}(?:[A-Z]|$)))(1[89]\d\d|20[0-2]\d)(?![0-9a-z])(?![-_]\d{2,3}(?:[-_]|$))")
_ID_RANGE = re.compile(r"(?<![0-9])(?:1[89]\d\d|20[0-2]\d)(?:-to-|to|[-_])(1[89]\d\d|20[0-2]\d)(?![0-9])")
_TITLE_DECADE = re.compile(r"^\W*(1[89]\d0|20[01]0)['\u2019]?s\b")
# The uploader saying when the film was MADE, not what it shows: "produced in 1967",
# "Made in 1954", "this 1950 Warner Brothers film", "Dating to 1930", "This late 1940s
# black and white travel film", "an early 1950s TV show". Not "compiled in 1959" or
# "restored": those date an older work's new copy.
_MADE_IN = re.compile(
    r"\b(?:produced|made|created|filmed|shot|released)\b[^.]{0,60}?\b(?:in|around|circa|c\.)\s+"
    r"(?:the\s+)?(?:(?:early|mid|late)[- ])?(1[89]\d\d|20[0-2]\d)(?!\d)|"
    r"\bdat(?:ing|es) (?:to|from)\s+(?:the\s+)?(1[89]\d\d|20[0-2]\d)(?!\d)|"
    r"\b(?:this|a|an)\s+(?:(?:early|mid|late)[- ])?(1[89]\d\d|20[0-2]\d)(?:['\u2019]?s)?\s+"
    r"(?:[\w,-]+\s+){0,5}?(?:film|movie|documentary|newsreel|short|tv show|program|production)\b", re.I)
_REDATES = re.compile(r"restor|remaster|re-?issue|re-?releas|re-?edit|colori[sz]|digiti[sz]|compiled", re.I)


def _year_is_title(y, t):
    """The year is part of the NAME, not a date: "Koko in 1999", "20,000 Leagues",
    "Space: 1999". A year in brackets is the title dating itself."""
    return str(y) in re.sub(r"\D", "", re.sub(r"[\[(]\s*\d{4}\s*[\])]", " ", t))


def own_later_year(it):
    """A date of the item's own, past the age line, later than the year it carries:
    that year is then not evidence (Decision 179). The stored year of an uploaded
    film is whatever the uploader typed in archive.org's date field, and a stock
    footage house types the subject's: Yesterday's Newsreel, a 1950s TV show, read
    1915. Space: 1999, Studio One's "1984" and KNTV's accession numbers read as
    years when the question was any number in a title (Decision 169), so this reads
    date-shaped tokens of the id, a decade that opens the title, and what the
    uploader says of the making, and never a number in a title."""
    y = it.get("year")
    aid = it.get("archiveID") or ""
    if not isinstance(y, int) or y >= _AGE_LINE or aid.startswith("series:") or it.get("yearSource") == "agent-reviewed":
        return None
    t = it.get("title") or ""
    found = []
    syn = _synopsis_text(it)
    if not it.get("imdbID"):     # a match to a film record outranks an uploader's aside
        for m in _MADE_IN.finditer(syn):
            if not _REDATES.search(syn[max(0, m.start() - 60):m.end()]):
                found.append(int(next(g for g in m.groups() if g)))
    d = _TITLE_DECADE.match(t)
    if d:
        found.append(int(d.group(1)))
    if not (_REISSUE_MARK.search(f"{aid} {t}") or _CAMERA_ID.search(aid)):
        ends = [int(v) for v in _ID_RANGE.findall(aid)]
        tokens = ends or [int(v) for v in _ID_YEAR.findall(aid)]
        if len(set(tokens)) == 1 and not _year_is_title(tokens[0], t):
            found.append(tokens[0])
    # Under the age line nothing turns on it, so a match to a film record stands.
    later = [v for v in found if v - y >= 3 and v >= _AGE_LINE - (0 if it.get("imdbID") else 1)]
    return max(later) if later else None


def old_year_on_newer_upload(it):
    """-> the item's own later year when its stored silent-era year is borrowed."""
    y = it.get("year")
    if not isinstance(y, int) or y >= SILENT_CUTOFF + 2 or it.get("yearSource") == "agent-reviewed":
        return own_later_year(it)
    return _borrowed_year(it) or own_later_year(it)


def _borrowed_year(it):
    y = it.get("year")
    # archive.org de-duplicates an identifier with an upload-month suffix
    # (macbeth_202004): a date the uploader never wrote.
    sy = source_year({**it, "archiveID": re.sub(r"_20\d{4}$", "", it.get("archiveID") or "")})
    if sy is None or sy < SILENT_CUTOFF + 1 or sy - y < 3:
        return None
    names = " ".join(str(v) for v in (it.get("title"), it.get("archiveID"),
                                      (it.get("videoFile") or {}).get("name")) if v)
    if _REISSUE_MARK.search(names) or _CAMERA_ID.search(it.get("archiveID") or ""):
        return None
    return None if _year_is_title(sy, it.get("title") or "") else sy


def fix_old_year_on_newer_upload(it):
    sy = old_year_on_newer_upload(it)
    if sy is None:
        return False
    it["yearWas"] = it.get("year")
    if it.get("imdbID") or it.get("tmdbID") or (it.get("artworkSource") or "") in ("tmdb", "omdb"):
        _clear_wrong_artwork(it, sy)
        it["matchVerdict"] = "cleared_old_year"
    it["year"] = sy
    it["decade"] = decade_of(sy)
    it["isSilentFilm"] = False
    it["yearSource"] = "source_naming"
    if it.get("contentType") == "silent-film" and not it.get("contentTypeSource"):
        it["contentTypeWas"] = "silent-film"
        it["contentType"] = _content_type.classify(
            it.get("collections") or [], it.get("subjects") or [],
            it.get("runtimeSeconds"), sy)
    return True


def fix_wrong_external_matches(it):
    """If `it` looks like a wrong TMDb/OMDb match, clear its artwork + correct
    the year. Returns a short reason string when it acted, else None."""
    if it.get("contentType") == "tv-series":
        return None
    # A person dated it (year_corrections.json): the year is theirs, not the
    # match's, so none of the match-suspicion rules below may undo it. The
    # B&W-and-modern rule was nulling hand-set years on 1970s films whose
    # copies measure black-and-white (Invasion of the Bee Girls, 1973;
    # Dan Candy's Law, 1974) the moment the correction landed (2026-09-30).
    if it.get("yearSource") == "agent-reviewed":
        return None
    src = (it.get("artworkSource") or "").lower()
    if src not in ("tmdb", "omdb"):
        return None
    y = it.get("year")
    sy = source_year(it)   # pooled title+archiveID+filename confident year
    wrong = False
    if sy is not None and isinstance(y, int) and (y - sy) >= 5:
        # #20: a confident source year (title/archiveID/filename) that is >=5y
        # OLDER than the matched year — the classic "2000s poster + 2000s synopsis
        # on a 1960s film". One-directional (only when the match is NEWER than the
        # source) so genuine re-releases/restorations aren't touched; the >=5y gap
        # + an independent confident year keeps false positives low (measured: 131
        # of 14,072 designed items, samples all genuine wrong matches).
        wrong = True
    elif isinstance(y, int) and y >= 1990 and _is_vintage(it):
        wrong = True
    elif it.get("colorMode") == "bw" and isinstance(y, int) and y >= 1970:
        # Color signal (Decision 025): a FRAME-VERIFIED black-and-white film whose
        # matched year is modern (>=1970) is a wrong match — B&W is a hard "old
        # film" signal, and modern B&W films are essentially absent from a PD
        # catalog. This catches the no-year-in-title / not-in-a-vintage-collection
        # cases the rules above miss, e.g. the 1946 Welles "The Stranger" (B&W)
        # pulling the 2025 TMDb film's poster + synopsis + year.
        wrong = True
    if not wrong:
        return None
    # Correct year: the confident source year when it's older than the suspect
    # stored year; else null and let enrichment re-resolve.
    new_y = sy if (sy is not None and (y is None or sy < y)) else None
    _clear_wrong_artwork(it, new_y)
    # B&W-vs-modern match: the stored modern year is definitely wrong and we have
    # no confident replacement, so drop it (better unknown than 2025 on a B&W film).
    if new_y is None and it.get("colorMode") == "bw":
        it["year"] = None
        it["decade"] = None
        it.pop("yearSource", None)      # don't leave a marker for a nulled year
    return "yearfix" if new_y is not None else "yearnull"


# --- Animation matched to a live-action film (#3a) -------------------------
# An `animation` item whose designed (TMDb/OMDb) poster carries strong
# live-action genres and NO "Animation" genre is matched to the wrong (usually
# live-action) film — e.g. the Popeye cartoons reel pulling the 1980 live-action
# "Popeye" (poster, 1980, 114-min runtime, genres Action/Adventure). Real
# cartoons carry "Animation" or family/comedy/musical/fantasy genres, so this is
# low-false-positive. Clear the wrong artwork + the live-action genres + the
# match's runtime/year (all from the wrong film). Language and true file length
# can't be verified from the catalog (runtime stored IS the match's, not the
# file's) — that needs a CI file probe; this catches the visible poster/genre/
# runtime mismatch.
_LIVE_ACTION_GENRES = {
    "action", "science fiction", "sci-fi", "horror", "western",
    "thriller", "war", "crime",
}

# One name per genre (tools/genre_names.py). Wikidata's "drama film" / "crime
# film" and the two other spellings of Science Fiction each split a filter.
# Subgenres ("comedy drama", "heist film", "giallo") are left as they are.
def normalize_genres(it):
    gs = it.get("genres")
    if not gs:
        return False
    out = _genre_names.canon_list(gs)
    if out != gs:
        it["genres"] = out
        return True
    return False


def fix_animation_liveaction_match(it):
    """Clear a live-action match wrongly applied to an animation item. Returns
    True if it acted."""
    if it.get("contentType") != "animation":
        return False
    if (it.get("artworkSource") or "").lower() not in ("tmdb", "omdb"):
        return False
    genres = [(g or "").lower() for g in (it.get("genres") or [])]
    if not genres or any(g == "animation" for g in genres):
        return False
    if not any(g in _LIVE_ACTION_GENRES for g in genres):
        return False
    it["posterURL"] = None
    it["backdropURL"] = None
    it["hasRealArtwork"] = False
    it["artworkSource"] = "archive"
    it["genres"] = []          # the live-action genres belong to the wrong film
    it["runtimeSeconds"] = None  # so does the runtime (often a feature length)
    it["year"] = None
    it["decade"] = None
    return True


# --- Tier 1: text sanitization (docs/architecture/metadata-audit.md) --------
# Deterministic cleaning of the two free-text fields users read, sharing the
# auditor's detectors. Synopsis: decode entities, strip HTML/mojibake, and drop
# whole sentences that are URL/social/email/uploader junk (keeps the plot, loses
# "Follow us on Instagram!"). If nothing meaningful survives, null it so Tier-2
# enrichment (Wikipedia/OMDb) can refill a real one. Title: strip codec/
# resolution/bracket junk + fix mojibake/ALL-CAPS, never emptying it.
_SENT_SPLIT = re.compile(r"(?<=[.!?])\s+")
_TAG = re.compile(r"<[^>]+>")
MIN_SYNOPSIS = 40

# IMDb-reference boilerplate the Tier-3 review surfaced as systematic (~280 items):
# a placeholder sentence pointing at IMDb (no plot), and a "From IMDb :" prefix
# pasted before a real plot. Drop the sentence; strip the prefix. (B6 finding.)
_BOILERPLATE_SENT = re.compile(
    r"you can find more information (regarding|about)"
    r"|you can read .*imdb page", re.I)
# Uploader voice, measured 2026-09-16 across the 10,152 synopses that are
# the uploader's own text (Decision 124): the fair-use disclaimer pasted whole
# ("Copyright Disclaimer Under Section 107..."), credits to the uploader's
# friends ("Special thanks to Jack A Sol"), a host's programme note ("The film
# is included in our program to illustrate..."), and opinion in the first
# person ("Enjoy this classic ... (IMHO) best vampire ever"). None of it is
# about the film, and a sentence that BEGINS in the first person is never a
# synopsis. Applied ONLY to archive-sourced text: an API's overview may open
# "I, Claudius..." and is not ours to edit. A sentence merely containing
# "stars" or "we" is left alone ("The film stars Hope Hampton").
_UPLOADER_VOICE = re.compile(
    # A collector's warnings to would-be complainers (the Bill Sprague
    # Collection, 65 served summaries on 2026-09-29): "Please no bad reviews",
    # "Complainers are whisked off to their nearest urgent care center".
    r"\b(?:please|stop|do not|don't|no)\s+(?:\w+\s+){0,4}?(?:complain\w*|negative)|complainers?\b"
    r"|negative comments|bad reviews|nameless souls|crazy doctor|keep the site free|hate speech of any kind"
    r"|bill sprague collection (?:thinks|does not|is not|asks|is happy|welcomes)|"
    r"copyright disclaimer|section 107|fair use|no copyright infringement"
    r"|special thanks|thanks? (you )?(to|for)|thank you"
    r"|included in our program|our program(me)? to illustrate|presented by silent hall of fame"
    r"|\benjoy\b|\bimho\b|in my (humble )?opinion|i highly recommend|must[- ]see"
    r"|please (like|share|rate|comment|subscribe)|check out (my|our)"
    # Sentences about the COPY, not the film (250 items, 2026-09-16): "This
    # one is 480p but is clearly not dvd quality", "Sorry for the tape
    # glitch", "This print is sharper than the existing IA copies",
    # "Download Options: High Definition 720p ProRes". Narrow on purpose —
    # "high-quality military trucks" is a plot.
    r"|\bsorry\b|\bapolog|\b\d{3,4}p\b|(dvd|vhs|video|picture|image|audio|sound) quality"
    r"|this (print|copy|version|upload|file|transfer|encode|rip)('s)? (is|was|has|isn't|comes|features)"
    r"|(sharper|cleaner|clearer|better|worse) than the (existing|other|previous)"
    r"|tape glitch|download options?:|recorded (from|off)|off[- ]air|\bripped\b|\bencoded\b"
    r"|upscaled|remastered by me|my (copy|print|transfer|rip)"
    # Exclamation, emoticons and instructions to the viewer are never a
    # plot: "VERY comic!!! =D", "Please, click in 'MPEG4' and save the
    # film!!", "a must watch", "10/10" (2026-09-16).
    r"|!{2,}|[:=;]-?[\)d]\b|\b[xX]d\b|please,? (click|download|save|watch|see|rate|comment|subscribe|leave)"
    r"|\bmust[- ]watch\b|\b(10|9|8)/10\b|\bhighly recommended\b|\bvery (funny|comic|entertaining|enjoyable)\b"
    # Ownership disclaimers in any language ("All musik, ljud och bild går
    # till dess rätta ägare" led 19 Swedish uploads' descriptions).
    r"|rätta ägare|derechos reservados|tous droits|alle rechte|diritti riservati|todos os direitos"
    r"|belongs? to (its|their) (rightful|respective) owners?|no copyright intended|i do not own|rights (are )?(reserved|held) by"
    # Licensing boilerplate and a postal address ("For any proposed commercial
    # use of the material please contact the BFI... 21 Stephen Street, London,
    # W1T 1LN"); notes to other editors ("suggestion; insert clip anywhere").
    r"|commercial use|obtain a licen[cs]e|footage sales|licensing (enquir|inquir)|\bcontact (the |us |me )"
    r"|\b[A-Z]{1,2}\d{1,2}[A-Z]? \d[A-Z]{2}\b|check out this|\binsert (clip|this)\b|\bsuggestion[;:]"
    # Project notes, file talk and promos (30-item post-rule sample, 2026-09-16):
    # "Work in progress. Corrections on copyright status welcome.", "The .mkv
    # (Matroska) file is the uploaded file. Download it if your player can
    # handle h.265 (HEVC).", "For more programming from C Berry ... visit
    # Seattle Community Media."
    r"|work in progress|\bcorrections\b[^.]{0,40}\bwelcome\b|\.(mkv|mp4|avi|m4v|webm)\b|uploaded file|\bh\.?26[45]\b|\bhevc\b"
    r"|\bmatroska\b|\bdownload it\b|^\s*upd(ate|ated)?\s*:|for more (programming|information|videos|content|episodes)\b"
    r"|\bvisit\b[^.]{0,50}\b(media|channel|website|site|page|\.com|\.org|\.net)\b|\bsubscribe\b"
    # "(uploaders note; This is a very bad encode.", "downloaded from Public
    # Domain Movie Torrents", "This is the best copy available. Thanks Dave
    # from San Francisco for the video. In the forum it was mentioned...",
    # "projection print somewhat scratched, HFA Item no: 9675" (40-item
    # post-rule sample, 2026-09-16).
    r"|uploader'?s'? note|\b(bad|good|poor|great|decent) (encode|rip|transfer)\b|\bdownloaded from\b|\btorrents?\b"
    r"|\bbest (copy|print|version) (available|i|we)\b|\bthanks\b[^.]{0,40}\bfor (the|this|his|her|their)\b|\bin the forum\b"
    r"|\bprojection print\b|\bitem no\.?:?\s*\d|\b(somewhat|slightly|badly|heavily) (scratched|faded|worn|damaged)\b"
    # Marketing superlatives are opinion, and the owner's bar is "unbiased":
    # "This riveting Russian documentary takes you inside...", "thrust Itto
    # Ogami into the ranks of the all-time great samurai" — 97 of 35,544
    # uploader sentences (2026-09-16). Broadcast logs ("Hoi Polloi -??? -???
    # Channel 49 - WNYB-TV") and "available for download" are not plot.
    r"|\b(riveting|masterpiece|tour de force|all-time (great|classic|best)|unmissable|breathtaking|dazzling|hilarious"
    r"|brilliant|superb|magnificent|gripping|spellbinding|unforgettable|a must for|highly entertaining|thoroughly enjoyable|delightful)\b"
    r"|\?{3}|\bchannel \d{1,2}\s*[-–]\s*[A-Z]{3,4}(-TV)?\b|available for download"
    # "Although I do receive great joy from sharing these uploads with you, I
    # have no wish to infringe", "This film can be purchased on DVD and higher
    # quality", "These are Excellent videos for those who would like", "This
    # cartoon might be her best from that year", "Information about this
    # serial can be found on its IMDb page" (seed-606 sample, 2026-09-16).
    r"|\bI (do|have|will|hope|receive|share|upload|apologi[sz]e|tried|decided|chose)\b|\bthese uploads\b|\binfringe"
    r"|\bcan be purchased\b|\bpurchased? (on|at|from)\b|\bhigher quality\b|\bfor sale\b"
    r"|\b(excellent|great|wonderful|fantastic|amazing|awesome|terrific) (toy |old |little )?(video|film|movie|print|copy|series|show|cartoon|episode|commercial|ad|clip|footage)s?\b|\bgreat for\b"
    r"|\b(might|may|could) be (her|his|the|their|its) best\b|\bone of the (best|greatest|finest)\b"
    r"|\bcan be found on\b|\bsee (its|the) imdb\b"
    # seed-707 sample: "These are DVDRips in pretty high quality", "please let
    # us know", "from my collection of banned cartoons", "Beautiful footage of
    # farm tractors", "nicktoons recorded between 2011-2012", "This is a
    # better copy than others of this movie i've found".
    r"|\bdvd ?rips?\b|\b(pretty |very |quite )?(high|low|decent|poor) quality\b|\blet us know\b|\b(somebody|anyone|anybody) knows?\b"
    r"|\bmy (collection|channel|library|archive|upload)s?\b|\bbeautiful (footage|film|print|transfer|copy)\b|\brecorded (between|in|on|during)\s+(19|20)\d\d"
    r"|\b(better|worse|best|cleaner) (copy|print|version|transfer) than\b"
    # seed-808: "The 1930's had a few bangers apparently, I wouldn't know",
    # "Here is one interesting Cartoon... A Good one for a dark rainy night",
    # "Another of those rabbit-like classic commercial uploads", "One of the
    # rarest (and most cheerful) S&M films ever made".
    r"|\bI (wouldn|couldn)'t\b|\bbangers?\b|^\s*here (is|are) (one|a|an|another) (interesting|great|good|nice|fun|rare|lost|wonderful)\b|\ba good one for\b"
    r"|\b(these|those|my|our|classic commercial) [^.]{0,30}uploads?\b|\bone of the (rarest|most|funniest|strangest|weirdest|oddest)\b"
    # seed-909: "Several episodes of JBVO I happen to have downloaded while
    # they were still on the archive under SandersPlanet's account", "You can
    # find other...", "These are missing in MP4 format from the POST".
    r"|\bI happen\b|\bhave downloaded\b|\bunder [\w']+'s account\b|\byou can (find|download|watch|see|buy|get)\b|\bin (mp4|mkv|avi|mpeg) format\b"
    # seed-1010: "The Bill Sprague Collection tolerates no complaints", "At
    # first I thought there was no audio", "No hate speech, no phony news, no
    # racist bullcrap of any kind. If you wish to engage...", "Hello again and
    # welcome to the Shocker Internet Drive In's 50th presentation!", "For
    # additional information see California Revealed."
    r"|\btolerates? no\b|\bno complaints\b|\bI (thought|assumed|guess(ed)?|figured)\b|\bno hate speech\b|\bbullcrap\b|\bif you wish to (engage|comment|complain|contact)\b"
    r"|^\s*(hello|hi|hey|greetings)\b|\bwelcome (to|back)\b|\bfor (additional|more|further) information,? (see|visit|contact|go to)\b"
    # seed-1111: "taped off of Television in the VHS era", "Overall, it's a
    # decent commercial", "Download all episodes for free!", "the MPEG4 file
    # is the smallest file, and it's the source file", "See Beta #69 for more
    # Frantics episodes. Arbitrary episode numbers assigned", "beautifully
    # remastered by Pioneer".
    r"|\btaped (off|from)\b|\boverall,? (it'?s|this is|a) (a )?(decent|good|great|fine|nice)\b|\bdownload (all|the|these|every)\b"
    r"|\b(source|smallest|largest|original) file\b|\bsee (beta|tape|disc|volume) #?\d+|\bepisode numbers (are |were )?assigned\b"
    r"|\b(beautifully|nicely|newly|recently) (remastered|restored|transferred|scanned)\b|\bremastered by\b"
    r"|^\s*[\"'(]*(i|i'm|i've|i'd|i'll|we|we're|we've|my|our)\b", re.I)
# "From IMDb :", "From IMDb:", "Taken from IMDB :" — a pasted-source prefix on a
# real plot (260 items measured). Strip the prefix, keep the plot.
_FROM_IMDB_PREFIX = re.compile(r"^\s*(taken\s+)?from\s+imdb\s*:?\s*", re.I)
# What an uploader typed INSTEAD of a description (2026-09-16 live sample of
# 30: "To come.", "Series", "510", the title repeated, "The Red Dragon 1929
# Warner Oland, Neil Hamilton", a list of quoted IMDb review titles). 770
# title echoes / placeholders, 93 single words, 55 title-plus-descriptors on
# the live catalog. None of it is information about the film; an empty
# synopsis is honest and the clients already render that state.
_PLACEHOLDER_RX = re.compile(
    r"^\s*for (academic|educational|research)( ?[-–/] ?(academic|educational|research))? use only\.?\s*$"
    r"|^\s*(this (film|series|movie|title|show) )?(has fallen into|is (now )?in) the public domain\.?\s*$"
    # One uploader's label on ~100 German features: "Film(Filmdokument) aus
    # dem deutschen dritten Reich von 1936.. Wenn wir alle Englein wären..
    # U.a mit Heinz Rühmann" — year, title and cast, no story.
    r"|^\s*\d?\s*Filme?(\s*\([^)]*\))?\s+aus dem deutschen dritten Reich\b", re.I)
_PLACEHOLDER = {"to come", "series", "n a", "none", "no description", "tbd", "coming soon",
                "description", "untitled", "test", "episode", "movie", "film", "video", "na",
                "unknown", "no synopsis", "no summary", "see title", "as titled"}
_SOURCE_PREFIX = re.compile(
    r"^\s*(taken\s+)?from\s+(the\s+)?[\w\s]{3,40}?(database|wikipedia|imdb|allmovie|tcm|afi)\b\s*[:\-–]\s*", re.I)
_NARA_STAMP = re.compile(
    r"\bARC Identifier:?\s*\d+\.?|\s*/?\s*\bLocal Identifier:?\s*[\w.-]+\.?\s*|\bNational Archives and Records Administration\b\s*[-–:]?\s*"
    r"|\bNTIS Price:\s*\$[\d.,]+\s*(Your Price:\s*\$[\d.,]+)?\s*([A-Z]{2,4}\d{4,6}-?[A-Z0-9]*)?\s*|\bgov\.[\w.]+\b\s*"
    r"|\s*[-–]?\s*(?:DVD )?Copied by (?:IASL |Master |Scanner )*(?:the Department[^.]{0,40})?(?:[A-Z][a-z]+ ?){1,3}\.?"
    r"|\(\d{1,2}/\d{1,2}/\d{4}\s*-\s*(\d{1,2}/\d{1,2}/\d{4})?\s*\)\.?|^\s*National Archives\s*-\s*", re.I)


_EP_MARK = re.compile(r"\b(ep(isode)?\.?\s*\d{1,3}|\bep\b|\bepisode\b|s\d{1,2}\s*e\d{1,3}|\d{1,2}x\d{2}|season\s*\d{1,2})\b", re.I)
_TECH_PAREN = re.compile(r"\(\s*\d+m\s*\d+s\s*,\s*\d{3,4}x\d{3,4}\s*\)|\b\d{3,4}x\d{3,4}\b")


def _is_placeholder_synopsis(s, it):
    # "1932 - Hitlerjugend in den Bergen (20m 15s, 512x384)": a year and a
    # tech stamp around the title.
    s = _TECH_PAREN.sub(" ", re.sub(r"^\s*(1[89]\d\d|20\d\d)\s*[-–:]\s*", "", s)).strip()
    n = re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()
    if _PLACEHOLDER_RX.match(s):
        return True
    # "Love That Bob Ep 5x02 Bob and the Dumb Blonde": a series name, an
    # episode marker and the episode title — a label, not a description.
    title_n = re.sub(r"[^a-z0-9]+", " ", (it.get("title") or "").lower()).strip()
    if _EP_MARK.search(s) and title_n and re.sub(r"\s+", " ", _EP_MARK.sub(" ", n)).strip() == title_n:
        return True
    if _EP_MARK.search(s) and len(n.split()) <= 18 and title_n and (n.endswith(title_n) or n.startswith(title_n) or (n.find(title_n) >= 0 and len(n.split()) <= 18 and re.search(r"first aired|air ?date|season", n))):
        return True
    if not n or n in _PLACEHOLDER or len(n.split()) == 1:
        return True
    title = (it.get("title") or "").strip()
    tn = re.sub(r"[^a-z0-9]+", " ", title.lower()).strip()
    if n == tn or n == re.sub(r"[^a-z0-9]+", " ", (it.get("archiveID") or "").lower()).strip():
        return True
    # The title, then a year and a few descriptors or names, and no sentence.
    if tn and n.startswith(tn):
        rest = n[len(tn):].strip()
        if len(rest.split()) <= 12 and not re.search(r"\b(is|was|are|were|has|have|about|when|who|his|her|their|after|tells|follows)\b", rest):
            return True
    # A run of quoted fragments — pasted review titles.
    if s.lstrip().startswith('"') and len(re.findall(r'"[^"]{3,80}"', s)) >= 3:
        return True
    narrative = re.search(r"\b(is|was|are|were|who|whom|when|after|before|tells|story|about|must|tries|finds|becomes|falls|his|her|their)\b", s, re.I)
    # A credits dump: "(1918) Starring: Roscoe Arbuckle, Buster Keaton...
    # Written and Directed by Buster Keaton... Camera by Elgin Lessley".
    credits = len(re.findall(r"\b(starring|cast|directed by|produced by|written by|written and directed|camera by|music by|photographed by|screenplay by)\b", s, re.I))
    if credits >= 2 and not narrative:
        return True
    if credits >= 1 and not narrative and title_n and n.startswith(title_n):   # "KNIGHT OF THE TRAIL (1915) Starring: William S."
        return True
    if credits >= 1 and not narrative and len(n.split()) <= 12:   # 'SPACE 1999 "Dragon's Domain" (1975) Directed by Michael Crichton'
        return True
    # A tag dump: "british, english, england, uk, black and white, film, crime, noir".
    parts = [p.strip() for p in re.split(r"[,;]", s) if p.strip()]
    if len(parts) >= 8 and sum(1 for p in parts if len(p.split()) <= 3) >= 0.8 * len(parts) and not narrative:
        return True
    return False


_DISC_MARK = re.compile(r"\s*[\(\[]?\b(disc|disk|reel|tape)\s*\d+\b[\)\]]?", re.I)

# Synopsis cleaners (owner 2026-06-29: descriptions must contain ONLY the plot — no taglines, cast
# lists, release/runtime info, or source notes). Dry-run-validated on the live catalog: 550 cleaned,
# 0 real-plot false positives (the only nulls are non-plot metadata strings). Precision over recall.
_PRINT_AD_PAREN = re.compile(r"\(\s*print\s+ad\b[^)]*\)", re.I)
# A capitalized PLOT/SYNOPSIS/STORYLINE section HEADER (case-sensitive so mid-prose "the plot:" /
# "Cinderella storyline:" is never matched). Keep the text after the LAST header — that's the plot.
_PLOT_HEADER = re.compile(
    r"(?:^|\s)(?:Plot Summary|PLOT SUMMARY|Plot|PLOT|Synopsis|SYNOPSIS|Storyline|STORYLINE)\s*:\s*")
_WIKI_BODY_PREFIX = re.compile(r"\bfrom\s+wikipedia\b[^:]{0,40}:\s*", re.I)
_TAGLINE_CLAUSE = re.compile(r'\bTaglines?\s*:\s*("[^"]*"|[^|]*?(?:[.!?](?:\s|$)|\s*\||$))', re.I)
_TAGLINE_GREEDY = re.compile(r"\bTaglines?\s*:\s*.*$", re.I | re.S)
_IMDB_TAIL = re.compile(
    r"\b(here'?s the imdb page\.?|information regarding this film[^.]*imdb[^.]*\.?)\s*$", re.I)
# IMDb-prefixed trailing dumps (a SECOND tagline list, trivia, user reviews) — cut to end. Require an
# IMDb/numbered-list anchor so prose "storyline:" is never matched.
_TRAIL_CRUFT = re.compile(
    r"\s*(?:[-_]+\s*IMDb\b.*|\bIMDb\s+(?:User\s+Review|Trivia|Storylines?)\b.*"
    r"|STORYLINES?\s*:\s*0?1\).*|information regarding this film.*?imdb.*"
    r"|more information on wikipedia.*|here'?s the imdb page.*)$", re.I | re.S)
# Pipe-delimited structured field (`| Cast: ... |`) — only the table form, never prose.
_PIPE_FIELD = re.compile(
    r"\|\s*(?:cast|starring|director|directed by|writer[s]?|producer[s]?|studio|genre[s]?|runtime|"
    r"run\s*time|countr(?:y|ies)|language[s]?|release\s*date|aspect\s*ratio|format|certificate|"
    r"sound\s*mix|color)\s*:[^|]*", re.I)
# A LEADING spec dump (Runtime:/Country:/Language:/... fields before any prose).
_LEAD_SPEC = re.compile(
    r"^(?:\s*(?:runtime|run\s*time|countr(?:y|ies)|language[s]?|release\s*date|aspect\s*ratio|"
    r"format|certificate|sound\s*mix|color|genre[s]?)\s*:[^|.]*?(?:\||\s{2,}|(?=[A-Z][a-z]+\s*:)))+",
    re.I)


def _extract_plot_body(s):
    """Strip non-plot cruft from a synopsis, preferring a labeled Plot:/Wikipedia: body. Returns the
    cleaned string (caller applies the MIN_SYNOPSIS null-out). Validated for zero false positives."""
    s = _PRINT_AD_PAREN.sub(" ", s)
    extracted = False
    headers = list(_PLOT_HEADER.finditer(s))
    if headers and len(s) - headers[-1].end() >= MIN_SYNOPSIS:
        s = s[headers[-1].end():]; extracted = True
    else:
        m = _WIKI_BODY_PREFIX.search(s)
        if m and len(s) - m.end() >= MIN_SYNOPSIS:
            s = s[m.end():]; extracted = True
    s = _TRAIL_CRUFT.sub("", s)
    s = _PIPE_FIELD.sub(" ", s)
    if not extracted:
        s2 = _LEAD_SPEC.sub("", s)
        if len(s2) >= MIN_SYNOPSIS:
            s = s2
        s = _TAGLINE_GREEDY.sub(" ", s)   # promotional tagline runs to end when no labeled plot follows
        s = _IMDB_TAIL.sub("", s)
    return re.sub(r"\s*\|\s*", " ", s)

# Slash-delimited format dump (the ptp_ collection's title style):
#   "The Love Nest / Blu-ray / / MKV / / Remux / Buster Keaton"
#   "Anna Christie / John Griffith Wray / Thomas H. Ince / DVD"
# The real title is the FIRST " / "-segment; the rest are format/source/credit
# annotations. Only collapse to the first segment when a LATER segment is a
# known format/container token (or empty) — so a legit "A / B" title that has
# no format token is never touched. 520 titles measured.
_FMT_TOKEN = re.compile(
    r"^(blu-?ray|dvd\d?|vhs|avi|mkv|mp4|mov|m4v|ogv|remux|web-?rip|br-?rip|"
    r"hdtv|x26[45]|h\.?26[45]|hevc|xvid|divx|aac|ac3|\d{3,4}x\d{3,4}|"
    r"\d{3,4}p|2160p|4k|hd)$", re.I)


# Trailing quality/format annotation on an otherwise-good title:
#   "The General (1926) HD with Score" / "The Stranger ( HD)" / "Last Man on
#   Earth-hd" / "Frankenstein (1931) English FULL HD".
# Strips trailing format/quality tokens ONLY — deliberately NOT colorized /
# restored / remastered (those are meaningful version markers a viewer chooses
# between). Word-boundaried; only runs when a token actually matched; never
# strips trailing periods/closers (so "Steamboat Bill, Jr." / "Crime, Inc." are
# untouched). 98 titles measured, 0 false positives.
_QUAL_TOK = (r"\b(full\s*hd|hi-?def|hd|blu-?ray|dvd-?rip|dvd|vhs-?rip|vhs|"
             r"web-?rip|br-?rip|hdtv|widescreen|1080p|720p|480p|2160p|4k|"
             r"with\s+(?:new\s+)?score)\b")
_QUAL_TAIL = re.compile(
    r"(?:\s*[-–—|.(\[]\s*" + _QUAL_TOK + r"\s*[)\]]?|\s+" + _QUAL_TOK +
    r"\s*[)\]]?)+\s*$", re.I)
_QUAL_DANGLE = re.compile(r"\s*[-–—|(\[]\s*$")  # opener/sep left behind, not periods/closers


def _strip_quality_tail(t):
    nt = _QUAL_TAIL.sub("", t)
    if nt == t:
        return t
    return _QUAL_DANGLE.sub("", nt).rstrip()


# Owner directive (2026-07-20): a title must be ONLY the film title — nothing about
# video quality, version, or "full movie" packaging. This REVERSES the earlier
# choice to keep colorized/restored/remastered as "version markers" (_QUAL_TAIL
# above): those ARE quality metadata and are now stripped. Matches a trailing RUN
# of version/packaging tokens, bare or separator-joined ("Stagecoach colorized",
# "… widescreen & quality upgrade.", "… - Film Noir Full Movie", "… - mp4 version").
# Trailing-only ($) + known tokens + _keep_if_lettered guard = a real title whose
# last word merely resembles one of these is never emptied; dry-run-checked for FPs.
_VERSION_TOK = (
    r"\b(?:colou?ri[sz]ed|colou?ri[sz]ation|restored|restoration|remastered|remaster|"
    r"uncut|uncensored|unedited|upscaled|ai[\s-]?upscaled|upscale|enhanced|"
    r"(?:video|image|picture|sound|audio|hd|full[\s-]?hd)[\s-]?quality(?:[\s-]?upgrades?)?|"
    r"high[\s-]?quality|hq[\s-]?version|quality[\s-]?upgrades?|new[\s-]?transfer|"
    r"new[\s-]?scan|new[\s-]?restoration|full[\s-]?movie|full[\s-]?film|"
    r"full[\s-]?length|feature[\s-]?length|complete[\s-]?film|complete[\s-]?version|"
    r"mp4[\s-]?version|digitally[\s-]?remastered|ipod[\s-]?version|"
    r"widescreen[\s-]?version|english[\s-]?sub(?:s|title|titles)?|vose|vosi|"
    r"subtitulad[oa])\b")
_VERSION_TAIL = re.compile(
    r"(?:\s*[-–—|,&/]+\s*" + _VERSION_TOK + r"|\s+" + _VERSION_TOK + r")+\s*\.?\s*$",
    re.I)
_VERSION_DANGLE = re.compile(r"\s*[-–—|,&/(\[]\s*$")
# A trailing parenthetical/bracket whose FIRST token is a version/quality word —
# "Notorious (restored)", "(Widescreen 1954)", "(colorized, uncut)". The _VERSION_TAIL
# separator class deliberately excludes '(' (so a mid-title paren is safe); this catches
# the paren case explicitly, only when the paren LEADS with a version word (extra words
# like a year inside are swept with it). Behind _keep_if_lettered.
_VERSION_PAREN = re.compile(
    r"\s*[\(\[]\s*(?:colou?ri[sz]ed|restored|remastered|remaster|widescreen|uncut|"
    r"uncensored|hd|hq|full\s*hd|1080p|720p|480p|4k|english\s+sub\w*|vose|"
    r"digitally\s+remastered|quality\s+upgrade|video\s+quality)\b[^)\]]*[\)\]]\s*$",
    re.I)


def _strip_version_tail(t):
    # Iterate: stripping one trailing version token can expose another that was not
    # trailing before ("… widescreen & quality upgrade" -> "… widescreen" -> "…"),
    # interleaving the existing format/quality tail (_QUAL_TAIL: widescreen/hd/dvd…).
    for _ in range(6):
        nt = _VERSION_PAREN.sub("", t).rstrip()
        nt = _VERSION_DANGLE.sub("", _VERSION_TAIL.sub("", nt)).rstrip()
        nt = _strip_quality_tail(nt)
        if nt == t:
            break
        t = nt
    return t


# Uploader cruft: site tags / handles / file extensions an uploader stamped onto
# the title ("Romance (1983) Musical Love Story { Brego}", "...HEVCBay.com",
# "FAASLE 1985@malikjee", "Tapasya 1976 ... .avi"). Conservative + per-pattern:
#   - curly-brace tokens ONLY when they contain a handle/URL ('{ Brego}',
#     '{www.desibbrg.com}') — NOT meaningful braces like '{The Whistler}' (series)
#   - explicit site/handle tokens (.com/.net/.org domains, @handles, the known
#     desi-upload signatures) — deliberately NOT '.in' (collides with the word "in")
#   - trailing file extensions
# Only cleans dangling separators when something was removed; never strips
# trailing periods/closers (abbreviations) and never nukes a title to empty.
_JUNK_BRACE = re.compile(
    r"\s*\{[^}]*(brego|www\.|https?://|\.com|\.net|desibbrg|xclusives)[^}]*\}", re.I)
_SITE_TAG = re.compile(
    r"\s*(?:@\w\S*|\bwww\.\S+|\b\S+\.(?:com|net|org|tv|pe|me)\b|\bda\s?xclusives\b|"
    r"\bhevcbay\b|\bamaderforum\b|\bdesibbrg\b|\bbrego\b|"
    r"\b(?:rarbg|yify|yts|ettv|eztv|galaxyrg|ntg)\b)", re.I)
_TITLE_EXT = re.compile(r"\.\s*(avi|wmv|flv|mpg|mpeg|mov|m4v|mp4|mkv|ogv|mxf|3gp)\s*$"
                        r"|\.\s*HD\s*(?:\([^)]{0,20}\))?\s*$", re.I)      # "Opus IV. 3gp", "Dorian Gray. HD (Español)"
# An uploader's collection brand ahead of the film's name — "Bill Sprague
# Collection-Alice The Dog Catcher", "… : Queen Kelly-Gloria Swanson" — and the
# PUBLIC DOMAIN / 9.5mm / rarity tags the same uploader appends (31 visible).
_BRAND_PREFIX = re.compile(r"^\s*(?:the\s+)?bill sprague collection\s*[-:–—]*\s*", re.I)
_BRAND_TAIL = re.compile(r"(?:\s*[-–—:,]*\s*(?:public\s*domai\s*n|public domain|pu\w*\s*$|9['.]?\.?5\s*mm(?:\s*film)?|16\s*mm\s*film|pathescope|rarity|rare|"
                         r"\d{4}))+\s*$", re.I)
# A trailing timecode / frame-count run an uploader left in the title ("… 01 00 45 10",
# "… 18 20 31") — 3+ space/underscore-separated two-digit groups at the end. Real titles never
# end this way; _keep_if_lettered guards it so a result without letters is rejected.
_TIMECODE_TAIL = re.compile(r"[ _]\d{2}(?:[ _]\d{2}){2,}\s*$")
# A QID ("Q3992547") or bare imdb id ("tt0403058") that leaked in as the whole title — never a real
# title (Decision 046 unresolved). Replaced with a slug derived from the archiveID.
_RAW_ID_TITLE = re.compile(r"^(?:Q\d+|tt\d+)$", re.I)


def _title_from_archiveid(aid):
    """A human-ish title slug from an archiveID for QID/junk-titled items: drop a leading reel/
    sequence number + a trailing timecode run, words from underscores/dashes."""
    s = re.sub(r"[._-]+", " ", aid or "").strip()
    s = re.sub(r"^\d{2,5}\s+", "", s)              # leading reel/sequence number
    s = _TIMECODE_TAIL.sub("", s)                  # trailing timecode run
    s = re.sub(r"\s+", " ", s).strip()
    return s


def _strip_uploader_cruft(t):
    nt = _JUNK_BRACE.sub("", t)
    nt = _SITE_TAG.sub("", nt)
    nt = _TITLE_EXT.sub("", nt)
    if _BRAND_PREFIX.match(nt):
        nt = _BRAND_PREFIX.sub("", nt)
        nt = _BRAND_TAIL.sub("", nt)
    if nt == t:
        return t
    nt = re.sub(r"\s+", " ", nt)
    nt = re.sub(r"[\s~\-–—|,]+$", "", nt)       # dangling sep, not '.'/')'
    nt = re.sub(r"^[\s~\-–—|,.]+", "", nt).strip()
    return nt if len(nt) >= 2 else t


# Filename-style title: underscores as word separators with NO spaces present
# ("St_Martins_Lane" -> "St Martins Lane", "Sita_Sings_the_Blues" ->
# "Sita Sings the Blues"). Only fires on pure-filename titles (no spaces, an
# underscore between word chars) so a title that already reads normally is never
# touched. Also un-inverts a trailing sort-article suffix ("Rawhide_Terror_The"
# -> "The Rawhide Terror").
def _underscore_filename(t):
    if " " in t or "_" not in t or not re.search(r"\w_\w", t):
        return t
    s = re.sub(r"_+", " ", t).strip()
    m = re.match(r"^(.*\S)\s+(The|A|An)$", s)
    if m:
        s = m.group(2) + " " + m.group(1)
    return s


# Sort-title comma inversion ("Little Princess, The" -> "The Little Princess",
# "Farewell to Arms, A" -> "A Farewell to Arms"). The trailing ", The/A/An" is an
# unambiguous library sort convention; require non-empty body so it can't empty a
# title. 126 measured.
_SORT_ART = re.compile(r"^(.+?)\s*,\s*(the|a|an)\.?\s*$", re.I)   # ", the." too (Dikanka)


def _invert_sort_article(t):
    m = _SORT_ART.match(t)
    if m and m.group(1).strip():
        return m.group(2).capitalize() + " " + m.group(1).strip()
    return t


def _strip_format_dump(t):
    if " / " not in t:
        return t
    segs = [s.strip() for s in t.split(" / ")]
    if len(segs) < 2 or not segs[0]:
        return t
    if any((not s) or _FMT_TOKEN.match(s) for s in segs[1:]):
        return segs[0]
    return t


# Source/transfer specs the uploader appended to the title that _strip_format_dump
# (which only handles " / "-delimited dumps) misses (#3, 275 measured):
#   - a trailing parenthetical that contains a pixel RESOLUTION — the whole paren is
#     transfer metadata (runtime + WxH + subtitle/colour note):
#       "1941 - Stukas (1h 31m, 512x384, CZ Untertitel)" -> "1941 - Stukas"
#   - a bare trailing resolution: "The White Sister 716x480" -> "The White Sister"
#   - a trailing run of container/codec/quality tokens (incl. containers the
#     quality-tail rule omits): "The First Auto (1927) DVD MKV" -> "The First Auto (1927)"
# Only touches trailing punctuation when a format token was actually removed, so
# titles without source cruft are never altered.
_RES_PAREN = re.compile(r"\s*[\(\[][^)\]]*\b\d{2,4}x\d{2,4}\b[^)\]]*[\)\]]\s*$")
_RES_BARE  = re.compile(r"\s*\b\d{2,4}x\d{2,4}\b\s*$")
_CONTAINER_TAIL = re.compile(
    r"(?:\s*[-–—|,]?\s*\b(?:dvd|vhs|mkv|mp4|avi|m4v|ogv|x26[45]|h\.?26[45]|hevc|xvid|divx|"
    r"bluray|blu-?ray|web-?rip|br-?rip|hdtv|dvd-?rip|720p|1080p|480p|576p|2160p|4k)\b[\s,)\]]*)+$",
    re.I)


def _strip_source_specs(t):
    nt = _RES_PAREN.sub("", t)
    nt = _RES_BARE.sub("", nt)
    nt = _CONTAINER_TAIL.sub("", nt)
    if nt == t:
        return t
    nt = re.sub(r"\s+", " ", nt).strip()
    nt = re.sub(r"[\s\-–—|,]+$", "", nt)
    return nt if len(nt) >= 2 else t


# --- Broader artifact strips (year / runtime / size / language / uploader note) ---
# The audit found MANY titles still carrying the YEAR and other file metadata that a
# viewer reads as part of the title. The app shows the year as its OWN field on Detail
# and in lists, so a parenthesised/leading year in the title is redundant noise — strip
# it. Every strip keeps letters in the result (never empties a title) and only fires when
# it actually changed something (titles without the artifact are untouched).

# Leading "1937 - " upload prefix (common on foreign scene rips:
# "1937 - You Only Live Once - ... - Fritz Lang - VOSE").
_LEAD_YEAR = re.compile(r"^\s*(?:19|20)\d{2}\s*[-–—.]\s+")
# Trailing parenthesised/bracketed year: "Carnival of Souls (1962)" -> "Carnival of Souls".
_TRAIL_YEAR = re.compile(r"\s*[\(\[]\s*(?:19|20)\d{2}\s*[\)\]]\s*$")
# A parenthetical that LEADS with a 4-digit year — a release-year stamp, often carrying uploader
# genre/credit junk ("(1940 Film Noir, Thriller, Hitchcock)") — stripped wherever it sits, not just
# as a bare trailing "(year)". Safe: a real title doesn't open a paren with its own release year.
# ("Westfront 1918 (1930)" -> "Westfront 1918"; the bare in-title 1918 is left alone.)
_PAREN_LEADING_YEAR = re.compile(r"\s*[\(\[]\s*(?:18[7-9]\d|19\d\d|20[0-2]\d)\b[^)\]]*[\)\]]")
# Same, but UNCLOSED to end-of-string — uploaders routinely drop the close paren ("Owd Bob (1995 UK",
# "… (1945, Dir: Fritz Lang, noir"). Trailing-only + year-led so a bare in-title year is never hit.
_TRAIL_OPEN_YEAR = re.compile(r"\s*[\(\[]\s*(?:18[7-9]\d|19\d\d|20[0-2]\d)\b[^)\]]*$")
# A parenthetical that is purely a language / subtitle / dub tag: "(ENG sub)", "(VOSE)".
_LANG_PAREN = re.compile(
    r"\s*[\(\[]\s*(?:eng(?:lish)?|fre(?:nch)?|spa(?:nish)?|ita(?:lian)?|ger(?:man)?|por|rus)?\s*"
    r"(?:sub(?:title)?s?|dub(?:bed)?|vose|legendado|subtitulad[oa])\b[^)\]]*[\)\]]", re.I)
# A trailing uploader CREDIT clause: "… directed by X" / "… a film by Y" / "… Dir: Z" / "… starring W".
# Anchored to the END with required following text, so a bare word ("The Director") is never hit;
# _keep_if_lettered protects a title that IS a credit ("Directed by John Ford").
# A parenthetical naming the SOURCE MEDIUM is not part of the title. "Zoom &
# Bored (Laserdisc)" went out on Bluesky with the medium in the film's name.
_MEDIUM_PAREN = re.compile(
    r"\s*[\(\[]\s*(?:laser\s*disc|laserdisc|ld|vhs|betamax|beta\s*max|dvd|blu-?ray|"
    r"bd|16\s*mm|35\s*mm|8\s*mm|super\s*8|vcd|telecine|tv\s*rip|web\s*rip|"
    r"dvd\s*rip|vhs\s*rip|transfer|restored\s*scan|scan)\s*[\)\]]", re.I)

_CREDIT_TAIL = re.compile(
    r"\s*[-–—,]?\s*(?:directed by|a film by|dir\.?\s*(?:by|:)|director|starring|"
    r"featuring|feat\.?|with cast|cast:)\s+\S.*$", re.I)
# Uploader credits packed into the title with PIPE separators ("Title |Fritz Lang| Glenn Ford …"):
# a "|" is essentially never in a real film title, so everything from the first "|" is credits.
_PIPE_CREDITS = re.compile(r"\s*[|｜].*$", re.S)   # ASCII bar or the fullwidth U+FF5C uploaders paste
# "A Bride For Henry COMEDY", "Road To Happiness DRAMA": an ALL-CAPS genre
# glued to a title that is not itself all caps. And "The Corpse Vanishes Bela
# Lugosi Horror" / "Bluebeard John Carradine Crime": a name from the item's
# OWN cast followed by a genre word — the cast field is the evidence.
_GENRE_WORD = (r"(?:film[ -]?noir|drama|comedy|romance|western|horror|sci[- ]?fi|science fiction|"
               r"thriller|mystery|documentary|adventure|musical|crime|fantasy|action|war)")
_CAPS_GENRE_TAIL = re.compile(r"\s+(?:DRAMA|COMEDY|ROMANCE|WESTERN|HORROR|SCI-?FI|THRILLER|MYSTERY|"
                              r"DOCUMENTARY|ADVENTURE|MUSICAL|CRIME|FANTASY|ACTION|NOIR)\s*$")


def _strip_cast_genre_tail(t, it):
    names = []
    for c in (it.get("cast") or []):
        n = c.get("name") if isinstance(c, dict) else c
        if isinstance(n, str) and len(n) >= 5 and " " in n:
            names.append(n)
    # Either a separator before the name(s), or a genre word after it; a
    # bare name at the end is often the title ("Asi Cantaba Carlos Gardel",
    # "A Kiss for Mary Pickford", "... With Norman Wilton") — unless a
    # comma-separated cast list was just stripped after it ("Try and Get Me
    # Frank Lovejoy, Lloyd Bridges").
    stripped_list = False
    for _ in range(3):
        before = t
        for n in names:
            nt = re.sub(r"\s*[-–—,|]\s*" + re.escape(n) + r"\s*$", "", t, flags=re.I)
            if nt == t:
                m = re.search(r"^(.*?)\s+" + re.escape(n) + r"(?:\s+" + _GENRE_WORD + r")?\s*$", t, flags=re.I)
                genre_after = bool(m and re.search(_GENRE_WORD + r"\s*$", t, re.I))
                if m and (genre_after or stripped_list) and not re.search(
                        r"\b(with|by|of|for|and|aka|starring|feat|featuring)\s*$", m.group(1), re.I):
                    nt = m.group(1)
            else:
                stripped_list = True
            if nt != t and len(re.sub(r"[^A-Za-z]", "", nt)) >= 4:
                t = nt.rstrip(" -–—,|")
        if t == before:
            break
    return t
# Trailing parenthetical that is a CAST/credit/alt-title/version list — a paren or bracket
# containing a comma, sitting at the very end ("Sie Und Die Drei( Hans Söhnker, Curt Vespermann)",
# "Frankenstein 1931 (Colin Clive, Boris Karloff)", "(restored, uncut)"). The comma is the tell:
# a primary film title is almost never "X (A, B)". Applied behind _keep_if_lettered, so a result
# without letters is rejected. Cast/alt-title/version notes are not the primary title — they live
# in dedicated fields (cast/year) everywhere in the app.
_CAST_PAREN = re.compile(r"\s*[\(\[]\s*[^)\]]*,[^)\]]*[\)\]]\s*$")
# Public-domain-fairy-tale KNOCK-OFF studios. These labels (in the title) only ever made cheap
# PD cartoon knock-offs, so a title-only matcher mapping them to the MAJOR studio film of the
# same name is always wrong — "Beauty En Het Beest (VHS, Bevanfield, Dutch)" got Disney's
# tt0101414/Gary Trousdale/502k-vote poster. Unambiguous studio names (never real film titles);
# "Films" required on Burbank/Golden so a generic word can't trip it.
_KNOCKOFF_LABEL = re.compile(
    r"\b(bevanfield|foxbridge|burbank films|golden films|goodtimes|"
    r"jetlag productions|dingo pictures)\b", re.I)
# Uploader title cruft that no real title contains: star ratings (★★★ / ☆) and closed-caption
# markers ("(CC)" / "[CC]" / "CC:"). Stripped anywhere, behind _keep_if_lettered.
_STAR_RATING = re.compile(r"[★✦⭐☆⭑✩✫✬✭]+")
_CC_MARK = re.compile(r"\s*(\(\s*cc\s*\)|\[\s*cc\s*\]|\bcc:)\s*", re.I)
# Trailing genre/format descriptor an uploader tacked on after a dash/comma ("Human Desire -
# Film Noir", "… , Comedy"). Only the FINAL segment and only KNOWN descriptors, so real subtitles
# ("First Blood - Part II") survive; applied behind _keep_if_lettered.
_GENRE_TAIL = re.compile(
    r"\s*[-–—,]\s*(?:film[ -]?noir|drama|comedy|romance|western|horror|sci[- ]?fi|"
    r"science fiction|thriller|mystery|documentary|adventure|musical|war film|crime|"
    r"fantasy|silent film|b[- ]?movie|classic film|full movie)\s*$", re.I)
# Trailing foreign subtitle/dub markers from scene rips ("- VOSE", "- Legendado", "ESub").
_LANG_TAIL = re.compile(
    r"(?:\s*[-–—|]\s*(?:vose|vosi|vos|vo|legendado|subtitulado|castellano|espa[nñ]ol|"
    r"latino|dublado|dubbed|sub\s*esp|esub|hq\s*line\s*audio)\b)+\s*$"
    # "Camille spanish subtitles", "Scared To Death (with spanish subtitles)", "October: sub esp",
    # "Gullivers Travels1939 Vostfr" — the language of the SUBTITLES is not part of the name.
    r"|\s*[-–—|:,.(]*\s*(?:with\s+)?(?:spanish|english|french|portuguese|italian|german|russian)\s+"
    r"(?:subtitles?|subs?)\.?\)?\s*$"
    r"|\s*[-–—|:,.(]*\s*(?:sub\s*esp|vostfr|vosta|legendado|dublado)\)?\.?\s*$", re.I)
# Trailing runtime stamp: a BRACKETED time ("[1:01:37", "{HD 1:42:23}") or a bare
# full H:MM:SS ("Steamboat Willie 1:05:50"). A bare 2-part M:SS is NOT stripped — it
# can be part of a real title ("At 3:25").
_RUNTIME_STAMP = re.compile(
    r"\s*(?:[\(\[{]\s*(?:hd\s*)?\d{1,2}:\d{2}(?::\d{2})?\s*[\)\]}]?"
    r"|(?:hd\s+)?\d{1,2}:\d{2}:\d{2})\s*$", re.I)
# Trailing file size / fps paren: "(1.4GB)", "(18 FPS)", "(750 MB)".
_SIZE_FPS = re.compile(r"\s*[\(\[]\s*[\d.]+\s*(?:gb|mb|fps)\s*[\)\]]\s*$", re.I)
# Rip/scan/source words the container-tail rule omits (separators may be space/dot/dash).
_RIP_TAIL = re.compile(
    r"(?:\s*[-–—|,.]?\s*\b(?:dvd[\s.-]?rip|dvd[\s.-]?scr|bd[\s.-]?rip|br[\s.-]?rip|web[\s.-]?dl|"
    r"hd[\s.-]?rip|cam[\s.-]?rip|dvd[\s.-]?iso|dvd[\s.-]?mkv|iso|scan|remux)\b\s*)+$", re.I)
# Trailing underscore sort-article ("Colonel Blimp_The" -> "The ... Colonel Blimp")
# and uploader notes ("Spooks Run Wild_Weirdness bad Movie", "_no subtitle").
_USCORE_ARTICLE = re.compile(r"^(.+?)_(the|a|an)$", re.I)
_USCORE_NOTE = re.compile(
    r"_\s*(?:weirdness\b.*|[^_]*\bbad movie\b.*|no\s*subtitle.*|persian\b.*|"
    r"updated\b.*|[^_]*\bupgrade\b.*)$", re.I)


def _keep_if_lettered(nt, t):
    """Adopt nt only if it still has a LETTER in any script (never empty a title to
    junk). `[^\\W\\d_]` matches any Unicode letter — Latin, Greek, Cyrillic, CJK — so a
    non-Latin title (e.g. 'Η ζαβολιάρα') isn't wrongly reverted by an ASCII-only check."""
    return nt if (nt and re.search(r"[^\W\d_]", nt)) else t


def _strip_leading_year(t):
    # Strip repeatedly so a leading year RANGE ("1940 - 1945 - Eva Braun …") is fully
    # removed, not just its first year.
    nt = t.strip()
    while True:
        s = _LEAD_YEAR.sub("", nt).strip()
        if s == nt:
            break
        nt = s
    return _keep_if_lettered(nt, t)


def _strip_leading_year_field(t, year):
    # A bare leading 4-digit year (no dash separator, so _strip_leading_year misses it)
    # is stripped ONLY when it EQUALS the item's own year field — precise, never a guess,
    # so "2001 A Space Odyssey" / "1917" / "1941" are safe unless the year field actually
    # matches. ("1935 Sie Und Die Drei" with year 1935 -> "Sie Und Die Drei".)
    if not year:
        return t
    m = re.match(r"^\s*" + str(year) + r"\b[ .\-–—]+(.+)$", t)
    if m and re.search(r"[A-Za-z]", m.group(1)):
        return _keep_if_lettered(m.group(1).strip(), t)
    return t


def _strip_trailing_year(t):
    # Allow a bare alphanumeric remainder (incl. a number) — a title that IS a year,
    # e.g. "1984 (1984)" -> "1984", is real, not junk.
    nt = _TRAIL_YEAR.sub("", t).rstrip()
    return nt if (nt and re.search(r"[^\W_]", nt)) else t


def _truncate_at_year_field(t, year):
    # The item's own year as the TITLE/CRUFT BOUNDARY: 'Real Title YYYY <cruft>' -> 'Real Title'.
    # The single most common uploader pattern for unmatched films (the mid-string year is followed by
    # ratings/CC/genre/cast). Precise: only the item's OWN year, only when real title text precedes
    # it; a date-range ('… 1945 to 1946 …') is skipped so it isn't truncated mid-range. (Matched
    # films never reach here — they adopt the canonical title.)
    if not year:
        return t
    m = re.search(r"^(.+?)\s+" + str(year) + r"\b(.+)$", t)
    if not m:
        return t
    before = m.group(1).strip()
    if not re.search(r"[A-Za-z]", before):
        return t
    if re.search(r"(?:18|19|20)\d\d\s*$", before):     # 'Berlin 1945 to 1946 …' → leave it
        return t
    # When the year COMPLETES a phrase ('Amazing China in 1917 in color', 'Wonderful Berlin in
    # 1927') it's part of the descriptive title, not a boundary — the text before it ends in a
    # preposition/article/conjunction. Don't truncate those (travelogue/amateur-film naming).
    if re.search(r"(?i)\b(in|of|the|a|an|to|from|and|or|at|on|during|for|with|year|no|vol|part|chapter|by|circa|around)$", before):
        return t
    return _keep_if_lettered(before, t)


def _strip_trailing_year_field(t, year):
    # A bare trailing 4-digit year (no parens, so _strip_trailing_year misses it) is
    # stripped ONLY when it EQUALS the item's own year field — precise, never a guess,
    # so "Blade Runner 2049" / "Space 1999" / "Class of 1984" survive unless the year
    # field actually matches. ("Bombay Talkie 1970" with year 1970 -> "Bombay Talkie".)
    if not year:
        return t
    # Capture ANY trailing 4-digit year, then keep it only if it's within ±2 of the item's own
    # year field — a real release-year stamp (uploader years often disagree with TMDb's by a
    # year, e.g. "Chhoti Si Baat 1975" with field 1976), while a number that's PART of the title
    # ("Blade Runner 2049" field 2017, "Space 1999") is far off and survives.
    m = re.match(r"^(.+?)[ .\-–—]+((?:18|19|20)\d\d)\s*$", t)
    if not m or not re.search(r"[A-Za-z]", m.group(1)):
        return t
    if abs(int(m.group(2)) - year) > 2:
        return t
    head = m.group(1).strip()
    # Don't split a date RANGE ("… 1939-1941" with year 1941 -> a dangling "… 1939")
    # or a title that genuinely ends in a 4-digit number — bail if the remainder
    # itself ends in a year.
    if re.search(r"(?:18|19|20)\d\d$", head):
        return t
    # When the year completes a PHRASE ("Class of 1984", "Summer of 1942"), it IS the title —
    # the preceding word is a preposition/article. Only strip a year that trails a COMPLETE
    # title ("Chhoti Si Baat 1975").
    if re.search(r"\b(of|the|a|an|in|to|for|from|at|on|and|or|no|year)$", head, re.I):
        return t
    return _keep_if_lettered(head, t)


def _strip_lang_tail(t):
    return _keep_if_lettered(_LANG_TAIL.sub("", t).rstrip(" -–—|"), t)


def _strip_runtime_size(t):
    nt = _SIZE_FPS.sub("", t)
    nt = _RUNTIME_STAMP.sub("", nt)
    nt = _RIP_TAIL.sub("", nt)
    if nt == t:
        return t
    nt = re.sub(r"\s+", " ", nt).rstrip(" -–—|,")
    return _keep_if_lettered(nt, t)


def _strip_uscore_suffix(t):
    if "_" not in t:
        return t
    m = _USCORE_NOTE.search(t)
    if m:
        t = _keep_if_lettered(t[:m.start()].strip(), t)
    m = _USCORE_ARTICLE.match(t)
    if m and m.group(1).strip():
        t = m.group(2).capitalize() + " " + m.group(1).strip().replace("_", " ")
    return t


def _is_human_caption(c):
    return c.get("source") != "archive-asr" and "(auto)" not in (c.get("label") or "")


def _is_archive_autogenerated(c):
    """archive.org's own ASR output, which it names `<file>.autogenerated.vtt`.

    NOT the same marker as Decision 043's `source == "archive-asr"`. Measured
    on the live catalog 2026-09-11: that marker matches ZERO items, while
    `.autogenerated.` matches 1,720 caption entries across 1,719 items — so
    043's predicate has been inert and the population it described is now 22%
    of every captioned film in the app (1,334 of 5,943).
    """
    u = (c.get("url") or "") + (c.get("vttURL") or "")
    return ".autogenerated." in u


def fix_autogenerated_caption_language(items):
    """An archive.org auto-transcript is English; its LABEL sometimes is not.

    Measured across every visible film carrying one (2026-09-11): 1,683 are
    labelled `en`, and 34 are labelled ar/de/it/es/ja/ru/zh/fr. All 34 were
    fetched and scored — 33 are English-dominant text (English stopword ratio
    0.15-0.22) and the 34th holds a single word. A French policier offering a
    "Deutsch" track that reads "ed / Rot / O", and an English sitcom offering
    "Italiano" that is English, are both a caption menu lying to the viewer.

    The transcripts themselves are GOOD — sampled cues read as clean,
    punctuated English ("As the red noose is drawn closer about the western
    sector of the capital...") — so the label is corrected rather than the
    track dropped. Dropping would take captions from 1,661 visible films to
    fix 34, which is a content decision, not a remediation.

    REVISIT IF archive.org ships multilingual ASR: this normalises on the
    evidence that its auto output is English in every case measured here.
    """
    fixed = 0
    for it in items:
        for c in (it.get("captions") or []):
            if not _is_archive_autogenerated(c):
                continue
            if (c.get("lang") or "en") != "en":
                c["lang"] = "en"
                c["label"] = "English"
                fixed += 1
    return fixed


_SUBTITLE_DENYLIST = REPO / "shared" / "editorial" / "subtitle_denylist.json"


def drop_denylisted_subtitles(items):
    """Strip subtitle claims from ids whose published track was measured to be
    LAUNDERED ASR — the archive item's own hallucinated .asr.srt re-uploaded to
    a subtitle site under a human label (>=85% word-identical both directions;
    Till the Clouds Roll By was 100%). Provenance says human, content is junk,
    so neither the source-keyed ASR drop below nor the harvest filters catch
    it. Runs EVERY build so a concurrent writer that clobbers a manual purge
    heals on the next publish; `subtitlesMismatched` keeps free_subtitles from
    re-harvesting the same file."""
    try:
        deny = set(json.loads(_SUBTITLE_DENYLIST.read_text()).get("ids", []))
    except Exception:  # noqa: BLE001
        return 0
    n = 0
    for it in items:
        if it.get("archiveID") in deny:
            had = bool(it.get("captions") or it.get("subtitleHLS"))
            it.pop("captions", None)
            it.pop("subtitleHLS", None)
            it["subtitlesMismatched"] = True
            n += had
    return n


def drop_wrong_film_subtitles(items):
    """Drop a provider subtitle fetched for an IMDb id the item no longer
    carries. free_subtitles harvests by imdbID and records it as
    `matchedIMDb`, so when the match is cleared or replaced the file is
    another film's dialogue (a 1951 Sherlock Holmes pilot kept Abbott and
    Costello Meet the Invisible Man's). The HLS track was built from the
    captions, so it goes too and is rebuilt from whatever remains."""
    n = 0
    for it in items:
        caps = it.get("captions") or []
        kept = [c for c in caps
                if not (c.get("matchedIMDb") and c["matchedIMDb"] != it.get("imdbID"))]
        if len(kept) != len(caps):
            n += len(caps) - len(kept)
            it["captions"] = kept or None
            it.pop("subtitleHLS", None)
    return n


def drop_asr_captions(items):
    """archive.org auto-ASR captions (label 'English (auto)', source 'archive-asr')
    are hallucinated word-salad on the catalog's old-film audio — the SAME failure
    that retired whisper (Decision 039b: auto speech-to-text is not shippable, a wrong
    subtitle is worse than none). Drop them; keep human/uploader captions (SubDL,
    SubSource, uploader .srt). Reversible: re-running enrich refills only human subs.

    ALSO clears an orphaned `subtitleHLS` (the Apple HLS subtitle track): when an item's
    auto caption was already burned into an HLS rendition, dropping the caption left the
    HLS still serving the hallucinated subtitle, which the Apple apps play. If no human
    caption remains, the HLS is stale — drop it too. Returns (captions_dropped, hls_cleared)."""
    dropped = 0
    hls_cleared = 0
    for it in items:
        caps = it.get("captions") or []
        if caps:
            kept = [c for c in caps if _is_human_caption(c)]
            if len(kept) != len(caps):
                dropped += len(caps) - len(kept)
                it["captions"] = kept or None
        # An HLS subtitle track with no surviving HUMAN caption is the orphaned auto track.
        if it.get("subtitleHLS") and not any(_is_human_caption(c) for c in (it.get("captions") or [])):
            it.pop("subtitleHLS", None)
            hls_cleared += 1
    return dropped, hls_cleared


_CREDIT_LINE = re.compile(r"\b(producer|director|writer|photograph|camera|music|animation|narrat|editor|advisor)\w*\s*[,:]", re.I)


def _synopsis_text(it):
    v = it.get("synopsis")
    if isinstance(v, list):
        # A library record arrives as a list of NOTES ("With teacher's guide",
        # "Also issued as videocassette", "Producer, Joseph Koenig; director,
        # William Mason; ...") with the description among them. Keep the
        # elements that read as description; a lone element keeps itself.
        parts = [str(x).strip() for x in v if str(x).strip()]
        if len(parts) > 1 and (it.get("synopsisSource") or "archive") == "archive":
            kept = [x for x in parts if len(x) >= 40 and len(_CREDIT_LINE.findall(x)) < 2]
            parts = kept or parts[-1:]
        return " ".join(parts).strip()
    return (v or "").strip()


def _fix_mojibake(s):
    if not _audit.MOJIBAKE.search(s):
        return s
    try:
        return s.encode("latin-1").decode("utf-8")
    except (UnicodeDecodeError, UnicodeEncodeError):
        return s


# IMDb-scrape dump shape (609 measured on the live catalog, 2026-08-27 — found
# on the Google TV's Home hero): "Title: <title> Summary: <plot> Directed by:
# <names> Actors: <names> Production Company: <name> Release Date: <date>
# Aspect Ratio: 1.37 : 1 <longer plot…>". Strip the Title/Summary header
# (609/609 match) and the labeled credit run bounded by Directed by: →
# the Aspect Ratio VALUE (587/609, always in that order) so the summary and
# the long plot join. Gated on the header so no other synopsis shape is
# touched; a result under MIN_SYNOPSIS nulls out below, which beats a dump.
_TITLE_SUMMARY_HEAD = re.compile(r"^\s*(Title|Category):.{0,300}?\b(Summary|Description):\s*", re.S)
_ASPECT_TAIL = re.compile(r"Aspect Ratio:\s*[\d.]+\s*:\s*[\d.]+\s*")


def _strip_title_summary_dump(s):
    if not _TITLE_SUMMARY_HEAD.match(s):
        return s
    s = _TITLE_SUMMARY_HEAD.sub("", s)
    d = s.find("Directed by:")
    m = _ASPECT_TAIL.search(s)
    if d >= 0 and m and d < m.start():
        s = s[:d] + " " + s[m.end():]
    return s



# A stray space before a comma or full stop, and Wikipedia citation residue.
# Measured on 565 published synopses: 45 (7%) carry the first — "A for
# Andromeda , again written by", "Der Student von Prag , also known as" — and a
# handful the second ("Harold Lloyd . [ 1 ]"). It reaches every Detail screen
# on every platform, and now every social post, because the writers can only be
# as good as their input.
#
# ELLIPSES ARE NOT THE DEFECT and must survive: a first, blunter version of
# this counted "kicked out . . . it looks pretty bad" and "Murphy. ... After"
# as faults, which would have mangled 10 legitimate passages to fix 45. The
# full-stop rule therefore refuses to fire when another dot follows, and
# abbreviations like "R.C.M.P." are untouched because they carry no space.
_CITATION = re.compile(r"\s*\[\s*\d+\s*\]")
_SPACE_PUNCT = re.compile(r"\s+([,;:!?])")
_SPACE_STOP = re.compile(r"(\w)\s+\.(?!\s*\.)")


def _tidy_punctuation(s):
    s = _CITATION.sub("", s)
    s = _SPACE_PUNCT.sub(r"\1", s)
    s = _SPACE_STOP.sub(r"\1.", s)
    return re.sub(r"\s{2,}", " ", s).strip()


# An OMDb "plot" is IMDb's user-submitted summary, and for obscure shorts a
# user REVIEW gets pasted instead: "The Terrytoons are oddly interesting,
# mainly for anybody wanting to see (generally) older cartoons..." on sixty
# Terrytoons items, "The only review I can offer is based on the fragmentary
# version I watched on a DVD". 112 on the live catalog (2026-09-16). Narrow
# markers — "We see birth, life and death" is a plot.
_OMDB_REVIEW = re.compile(
    r"\bi (watched|saw|found|recommend|rate|give|loved|liked|enjoyed|own|assumed|came across|can't say|can offer)\b"
    r"|the only review|\bmy review\b|\bthis review\b|\bimho\b|in my (humble )?opinion|\bmust[- ]see\b|highly recommend"
    r"|\b(\d|10)/10\b|\bworth (a )?(watch|seeing)\b|\bthis (dvd|blu-ray|print|copy)\b|\b(dvd|blu-ray) (issued|released|set)\b"
    r"|\bthe print i\b|\bprint (i|we) (saw|watched)|\boddly interesting\b|\bextremely variable\b|\bmixed bag\b"
    r"|\bnot for all tastes\b|\bwill admit\b|\bas much as it pains me\b|\bnot consistently bad\b|\bwildly varied in quality\b"
    # 2026-09-17: OMDb's "plot" for an obscure silent is often an IMDb user
    # review — "This was an interesting experience, as this was the longest
    # film I've yet seen without subtitles", "I strongly suspect that some of
    # this film is missing", "*** (out of 4)", "This isn't bad for a Biograph".
    r"|(?:^|[.!?]\s+)I(?:'ve|'m|'d| have| had| think| strongly| suspect| love| wanted| just saw| feel| usually| never| look| return)\b"
    r"|\bI've (?:yet |ever |never )?seen\b|\(out of 4\)|\b(?:isn't|is not|wasn't) bad for an?\b|\byou'll (?:be interested|definitely|love|enjoy)\b"
    r"|\b(?:whenever|every time) I (?:look|watch|see|return)\b|(?:^|[.!?]\s+)(?:This is a really|So many early cartoons|No matter how many times)\b"
    r"|\bthought[- ]provoking film\b|\bpleasant enough\b|\bI usually try to\b|\bjust plain irritating\b"
    r"|\bdeserves a (?:look|watch|viewing)\b|\b(?:it's|it is) on youtube\b|\b(?:both|all the) (?:actors|actresses) excel\b"
    r"|\bthis was an interesting experience\b|\blast night in\b|\b(?:oldest|first) (?:\w+ ){0,3}film I've seen\b", re.I)


# The uploader's own words claiming copyright ("This film and all of the
# films in the Penn Museum collection are copyrighted by the Penn Museum,
# and are not in the public domain" — 30 items served as public domain,
# 2026-09-16). Recorded as a marker BEFORE the disclaimer sentence is
# stripped, so audit_rights can hide on it every build. A CC/PD licence
# statement in the same text is not a claim.
_COPYRIGHT_CLAIM = re.compile(
    r"(?<!works )(?<!work )\bnot (in the )?public domain\b|\b(is|are) copyrighted\b|\bremains? under copyright\b"
    r"|\b(this|these) (film|work|footage|video|recording)s?\b[^.]{0,80}\b(copyright|all rights reserved)"
    # "These rights are reserved explicitly for the BBC" — a fan-edit of all
    # 26 seasons of Doctor Who, dated 1963 by its first serial (2026-09-16).
    r"|\brights are reserved (explicitly )?for\b", re.I)
_LICENCE_GRANT = re.compile(
    r"creative ?commons|\bcc[- ]?(by|0|zero)\b|public domain mark|dedicated to the public domain|\bno known copyright\b"
    r"|\b(is )?now (in the )?public domain\b|\b(is|are) in the public domain\b|copyright was not renewed|\bno renewal registration was filed\b|entered the public domain|\bpublic domain day\b", re.I)


# A Wikipedia lead names its film and year: "The Twin Pawns is a 1919
# American silent drama film..." on an item titled The Curse of Greed (1914)
# is the wrong article. Cleared only when BOTH the lead's title and its year
# disagree with the item — a year alone is often the uploader's slip
# (Gösta Berling 1928/1924), a title alone an alternate release title.
_WIKI_LEAD = re.compile(r"^\s*(?P<title>[^.]{2,80}?)\s+(?:is|was)\s+(?:an?\s+)?(?:\w+[\s-]+){0,6}?(?P<year>1[89]\d\d|20\d\d)\b")


def _wiki_lead_is_another_film(it, raw):
    m = _WIKI_LEAD.match(raw)
    if not m:
        return False
    iy = it.get("year")
    ly = int(m.group("year"))
    if not (isinstance(iy, int) and abs(ly - iy) > 2):
        return False
    id_years = [int(y) for y in _ID_YEARS.findall(it.get("archiveID") or "")]
    if any(abs(ly - y) <= 2 for y in id_years):
        return False         # "1943-Wien-1910" IS the 1943 film the lead describes
    if id_years and all(abs(ly - y) > 15 for y in id_years):
        return True          # "pentru-patrie-1977" is not the 1917 French Patrie
    # Inside fifteen years a differing title is a release title (The Curse
    # of Greed IS Perret's The Twin Pawns, 1919) — not evidence.
    return abs(ly - iy) > 15   # a 2022 public-access "A Heart of Gold!" is not the 1923 film


_AVAIL_WORD = re.compile(r"\b(?:viewable|available|watch(?:ed)?|streams?|found)\b")


def _drop_youtube_availability(s):
    """Drop each SENTENCE that says the film is on YouTube. Linear: split at
    periods, test each piece — any single regex spanning the sentence
    backtracks on long period-free text."""
    parts = re.split(r"(?<=\.)", s)
    keep = [p for p in parts if not ("YouTube" in p and p.rstrip().endswith(".")
                                     and _AVAIL_WORD.search(p))]
    return "".join(keep)


class _CleanTimeout(Exception):
    pass


_GUARDED_FIELDS = ("title", "synopsis", "synopsisSource", "descriptionClaimsCopyright")
CLEAN_SECONDS = 5.0


def _guarded(fn, it, stats):
    """Run one per-item cleaner under a time limit. A single pathological
    uploader description made two regexes backtrack and held remediate — and
    the catalog lock every writer shares — for 25+ minutes (2026-09-25). Any
    item that takes longer than CLEAN_SECONDS is left exactly as it was and
    named in the log; the run carries on. SIGALRM is Unix-only; elsewhere the
    cleaner runs unguarded."""
    import signal
    if not hasattr(signal, "setitimer"):
        return fn(it)
    snap = {k: it.get(k) for k in _GUARDED_FIELDS}
    def _alarm(_sig, _frame):
        raise _CleanTimeout()
    prev = signal.signal(signal.SIGALRM, _alarm)
    signal.setitimer(signal.ITIMER_REAL, CLEAN_SECONDS)
    try:
        return fn(it)
    except _CleanTimeout:
        for k, v in snap.items():
            if v is None:
                it.pop(k, None)
            else:
                it[k] = v
        stats["clean_timeouts"] += 1
        print(f"[remediate] {fn.__name__} gave up on {it.get('archiveID')} after "
              f"{CLEAN_SECONDS:.0f}s — left unchanged", flush=True)
        return None
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, prev)


# A stock-footage house's shot log: SMPTE timecodes, shot codes (VS, CU) and
# its own cataloguing notes ("Some excellent shots to be logged."). 137 served
# summaries carried one on 2026-09-29, the Periscope/Gould reels above all.
_TIMECODE = re.compile(r"\b\d{2}:\d{2}:\d{2}[:;]\d{2}\b")
_TO_BE_LOGGED = re.compile(r"\b(?:(?:some|good|excellent|great|more)\s+)*(?:shots\s+)?to be logged\b\.?\s*", re.I)
_SHOT_CODE = re.compile(r"(?<![\w'])(?:VS|CU|ECU|MCU|MS|LS|WS|POV)\b\.?\s+")


def _strip_shot_log(s):
    """Keep the summary that precedes a timecoded log; with no summary ahead
    of it, keep the log's words and drop the timecodes and shot codes."""
    s = _TO_BE_LOGGED.sub("", s)
    m = _TIMECODE.search(s)
    if m:
        head = s[:m.start()].strip()
        if len(head) >= 60:
            s = head
        else:
            s = _TIMECODE.sub(" ", s)
    if m or _SHOT_CODE.search(s):
        s = _SHOT_CODE.sub("", s)
    s = re.sub(r"\s+", " ", s).strip()
    return re.sub(r"^[-–—,;:]+\s*", "", s) if m else s   # "06:00:39:28 - 06:51:56:07 color silent"


# An uploader's or a library's word on the RIGHTS is not a summary, and on a
# detail page it reads as ours: "THIS FILM IS SAFELY IN THE PUBLIC DOMAIN. YOU
# ARE LUCKY TO BE ABLE TO VIEW THIS FILM AT ALL", "Works not in the public
# domain cannot be commercially exploited ...", "Rights: ...". 105 served
# summaries carried one (2026-09-30). Rights are the audit's to state.
_RIGHTS_SENTENCE = re.compile(
    r"\b(?:is|are|was|were|be|been|now|fell|falls|entered|remains?|classed)\b[^.!?]{0,60}\bpublic[\s-]domain\b"
    r"|\bnot in the public[\s-]domain\b|^\s*(?:rights?|copyright(?: status)?|licen[cs]e)\s*:"
    r"|\bpublic[\s-]domain\s+(?:staple|status)\b|^\s*(?:\d{4},\s*)?public[\s-]domain\b", re.I)
_PD_ADJECTIVE = re.compile(
    r"\b(silent\s+)?public[\s-]domain\s+(?=(?:silent\s+)?(?:short|film|comed|cartoon|feature|movie|serial|western)s?\b)", re.I)


def _strip_rights_assertions(s):
    # A library catalog record: "Description: <text> Source: 1 Reel of 1: Film:
    # 16mm Accession Number: ... Rights: ... Digitized by ..." — keep <text>.
    s = re.sub(r"^\s*Description:\s*", "", s)
    s = re.sub(r"\s+Source:\s*\d+\s*Reels?\s+of\s+\d+\b.*$", "", s, flags=re.S)
    # Split at sentence ends, not at "Sr." or "Dr." or an initial: a split
    # there dropped half of False Faces' summary with its rights sentence.
    parts = re.split(r"(?<!\bSr)(?<!\bJr)(?<!\bDr)(?<!\bMr)(?<!\bMrs)(?<!\bMs)(?<!\bSt)(?<!\bvs)(?<!\b[A-Z])(?<=[.!?])\s+", s)
    kept = [p for p in parts if not _RIGHTS_SENTENCE.search(p)]
    out = " ".join(kept)
    out = _PD_ADJECTIVE.sub(lambda m: m.group(1) or "", out)
    return re.sub(r"\s+", " ", out).strip()


def sanitize_synopsis(it):
    """Returns 'cleaned', 'nulled', or None."""
    raw = _synopsis_text(it)
    if isinstance(it.get("synopsis"), list):
        it["synopsis"] = raw or None          # a list of notes becomes its description, always
    if not raw:
        if it.get("synopsis"):                # whitespace only — a "\xa0" placeholder the client would draw as a blank line
            it["synopsis"] = None
            it["synopsisSource"] = None
            return "nulled"
        return None
    if (it.get("synopsisSource") or "") == "wikipedia":
        if _wiki_lead_is_another_film(it, raw):
            # The article arrived with the same identity chain — imdb, tmdb,
            # wikidata all for the other film — so the whole match goes.
            _clear_wrong_artwork(it, None)
            it["wikidataQID"] = None
            it["matchVerdict"] = "cleared_wikipedia_lead"
            it["matchVerified"] = True
            strip_unanchored_tmdb_residue(it)     # the credits go in the same pass
            it["synopsis"] = None
            it["synopsisSource"] = None
            it["wikipediaLeadMismatch"] = True
            return "nulled"
        # The mirror case: the lead names THIS film with a different year —
        # Wikipedia is the checked source, the item's year the uploader's
        # ("The Saga of Gösta Berling is a 1924 Swedish..." on an item dated
        # 1928). Never when the archive id names the item's own year.
        m = _WIKI_LEAD.match(raw)
        iy = it.get("year")
        if m and isinstance(iy, int) and not it.get("yearSource"):
            ly = int(m.group("year"))
            id_years = [int(y) for y in _ID_YEARS.findall(it.get("archiveID") or "")]
            if 2 < abs(ly - iy) <= 15 and not id_years:
                it["year"] = ly
                it["decade"] = decade_of(ly)
                it["isSilentFilm"] = bool(ly < SILENT_CUTOFF)
                it["yearSource"] = "wikipedia-lead"
    if ((it.get("synopsisSource") or "archive") == "archive" and _COPYRIGHT_CLAIM.search(raw)
            and not _LICENCE_GRANT.search(raw)):
        it["descriptionClaimsCopyright"] = True
    if (it.get("synopsisSource") or "") == "omdb" and _OMDB_REVIEW.search(raw):
        it["synopsis"] = None
        it["synopsisSource"] = None
        return "nulled"
    s = _TAG.sub(" ", _fix_mojibake(_html.unescape(raw)))
    # A Wikipedia lead's availability sentence ("The film is viewable free of
    # charge on YouTube.") is about a website, not the film — any source.
    #
    # LINEAR. The regex form ("\s*[^.]*\b(...)\b[^.]*\bYouTube...") backtracked
    # catastrophically on a 9,911-character description of Google-search URLs
    # (oswald-the-lucky-rabbit-1927-1928_202307) and held remediate — and the
    # catalog lock — for 25+ minutes before it was cancelled (2026-09-25).
    if "youtube" in s.lower():
        s = _drop_youtube_availability(s)
    s = _strip_title_summary_dump(s)   # IMDb-scrape "Title: … Summary: …" dump
    s = _extract_plot_body(s)          # drop taglines/cast/release/source cruft, prefer a labeled plot
    s = _FROM_IMDB_PREFIX.sub("", s)   # "From IMDb : <plot>" -> "<plot>" (B6)
    uploader_text = (it.get("synopsisSource") or "archive") == "archive"
    if uploader_text:
        # "Aired 18 Feb. 1963 Season 1, Episode 22 Actors: Victor Buono; Tracy
        # Stratford Runtime: 23:16 <plot>" — the label ahead of the plot.
        s = re.sub(r"^\s*Aired\b.{0,80}?(?:Season\s*\d+,?\s*Episode\s*\d+)?.{0,160}?Runtime:\s*\d+:\d+\s*", "", s)
        s = re.sub(r"^\s*Aired\b[^.(]{0,60}\(Season\s*\d+,?\s*Episode\s*\d+\)\.?\s*", "", s)   # "Aired 29 November 1962 (Season 11, Episode 10)."
        s = re.sub(r"^\s*Search\b.{0,100}?references to this film\s*(Summary)?\s*", "", s)         # a Media History Project stub
        s = re.sub(r"^\s*[-–—]+\s*", "", s)                                                        # "- Transitional Helicopter Flight Training..."
        s = re.sub(r"\s*\[[^\]]{0,200}\]\s*", " ", s)                                              # a bracketed note: [The "MPEG4" file is the source file.]
        # A run of quoted review titles pasted ahead of the plot: “Hollywood
        # hooey from Gainsborough” “Amiable tosh” “What a hoot!” (IMDB reviews
        # quotes). A dashing young... — the quotes go, the plot stays.
        s = re.sub(r'^\s*(?:[“"][^”"]{3,80}[”"]\s*){2,}(?:\([^)]{0,40}(?:review|quote)[^)]{0,40}\)\.?)?\s*', "", s)
        s = _SOURCE_PREFIX.sub("", s)                     # "From The Public Domain Movie Database: "
        # The two-byte mojibake pairs a Latin-1 round trip leaves in an
        # uploader's apostrophes and quotes ("companyÃs", "ÂMr. ManÂ");
        # "DIREÇÃO" and "L'Âge" are untouched.
        s = re.sub(r"(?<=[A-Za-z])Ã(?=s\b)", "'", s).replace("Â_", "").replace("(Â", "(\u201c").replace("Â)", "\u201d)")
        # Collapse whitespace FIRST: several _NARA_STAMP branches open with
        # \s*, and the long blank runs left by tag removal made it quadratic
        # (the same 9,911-char description as the YouTube sentence above).
        s = re.sub(r"\s+", " ", s)
        s = _NARA_STAMP.sub(" ", s)                       # "ARC Identifier 91500", agency date ranges
        s = _strip_shot_log(s)                            # "06:40:55:18 CU sign ..." stock-footage logs
        s = _strip_rights_assertions(s)                   # "THIS FILM IS SAFELY IN THE PUBLIC DOMAIN"
        if _is_placeholder_synopsis(s, it):
            it["synopsis"] = None
            it["synopsisSource"] = None
            return "nulled"
        # A catalogue entry that opens by repeating the title ("Family
        # Portrait - A Film on the Theme of the Festival of Britain 1951
        # Documentary short directed by Humphrey Jennings.") keeps what
        # follows the title.
        title = (it.get("title") or "").strip()
        # An uploader dropped the first letter of their own text ("he Golem is
        # a silent horror film", archive.org's <em>he Golem</em>) — the title
        # has it.
        if len(title) >= 4 and s[:1].islower() and s.lower().startswith(title[1:].lower()) and title[:1].isupper():
            s = title[0] + s
        s = re.sub(r"^\s*['\"“‘]+", "", s)              # "'Unicycle: Looking at My World' (1976) 15m..."
        if len(title) >= 8 and s.lower().startswith(title.lower()):
            after = re.sub(r"^['\"”’]+", "", s[len(title):])
            after = re.sub(r"^['\"”’]*\s*(summary|description|synopsis)\s*[:\-–]?\s*", " - ", after, flags=re.I)   # "Freeway Phobia Summary Demonstrates..."
            # Only a catalogue echo — the title then a separator or a year —
            # never a sentence that begins with the title ("Little Big Man
            # is a 1970 film...").
            if re.match(r"\s*[-–—:,.]\s*\S|\s+\(?\d{4}\)?\b", after):
                rest = after.lstrip(" -–—:,.")
                if len(rest) >= MIN_SYNOPSIS and not re.match(r"(is|was|are|were|and|or)\b", rest, re.I):
                    s = rest[0].upper() + rest[1:]
        # A leading credit stub "(1976) 15m, dir. Dan Bessie." ahead of the text.
        s = re.sub(r"^\s*\(?(1[89]\d\d|20\d\d)\)?[\s,]*(\d+\s*m(in)?[\s,]*)?(dir\.?|directed by)\s+[A-Z][\w'\-]+(\s+[A-Z]\.)?(\s+[A-Z][\w'\-]+)?\.?\s*", "", s)
    # UPLOADER and TECH are uploader-text filters: on a checked source they
    # only ever misfire — TMDb's "a buggy ride through the heavens courtesy
    # of the Devil" (The Merry Frolics of Satan) was nulled on every publish
    # since June by "courtesy of" (found 2026-09-16).
    if not uploader_text:
        # A checked source's URL is a citation, not a promo: "(via
        # https://catalogue-lumiere.com/...)" comes off inline and the
        # sentence stays. SOCIAL is an uploader-text filter too — "donate his
        # savings", "an unsigned telegram" are plots.
        s = re.sub(r"\s*\((?:via |see |source: )?https?://[^)]*\)", "", s)
        s = re.sub(r"\s*(?:via |see )?https?://\S+", "", s)
    sents = [x for x in _SENT_SPLIT.split(s)
             if not (_audit.EMAIL.search(x) or _BOILERPLATE_SENT.search(x)
                     or (uploader_text and (_audit.URL.search(x) or _audit.SOCIAL.search(x)
                                            or _audit.UPLOADER.search(x) or _audit.TECH.search(x)
                                            or _UPLOADER_VOICE.search(x))))]
    # A trailing country token left after its address went ("UK." after
    # "21 Stephen Street, London, W1T 1LN."). Narrow on purpose: the
    # splitter also breaks on initials ("J. P. Sullivan."), so a general
    # one-word rule mangles names in checked-source text.
    if uploader_text and len(sents) > 1 and re.fullmatch(r"\s*[A-Z]{2,3}\.?\s*", sents[-1] or ""):
        sents = sents[:-1]
    s = re.sub(r"\s+", " ", " ".join(sents)).strip()
    s = _tidy_punctuation(s)
    if s == raw:
        return None
    if len(s) < MIN_SYNOPSIS:
        it["synopsis"] = None
        it["synopsisSource"] = None
        return "nulled"
    it["synopsis"] = s
    return "cleaned"


def _norm_words(s):
    return [w for w in re.split(r"[^0-9a-z]+", (s or "").lower()) if w]


def _accent_dropped(title, canonical):
    """An uploader title that is the canonical title with its NON-ASCII letters
    DELETED — "La fe des roches noires" for "La fée des roches noires",
    "Le mystre des roches de Kador" for "Le mystère…". Measured on the
    published index: 28 titles, every one a `silent-*` ingest whose source
    lost the accented characters outright (the archive ids carry the same
    holes). Deleting a letter makes a different word, so this is a WRONG
    title, not a variant, and the canonical is adopted whole. The test is
    exact equality after the deletion, so a canonical that merely shares
    words cannot get in through this door."""
    if not canonical or not any(ord(ch) > 127 for ch in canonical):
        return False
    stripped = "".join(ch for ch in canonical if ord(ch) < 128)
    t = re.sub(r"\s+", " ", (title or "")).strip().lower()
    return bool(t) and t == re.sub(r"\s+", " ", stripped).strip().lower()


def _canonical_clean(it):
    """The AUTHORITATIVE title (TMDb/OMDb `canonicalTitle`) to ADOPT over the uploader title — but
    only when it's clearly a clean version of what the uploader typed: every significant word of the
    canonical appears in the uploader title (the uploader title = the real title + appended cruft).
    This guards against a wrong match injecting a wrong title, and is the principled fix (Decision
    046) for long uploader titles like "The Web Ella Raines, Edmond O'Brien, …" → "The Web". Returns
    the canonical string to use, or None to fall through to regex cleaning."""
    c = (it.get("canonicalTitle") or "").strip()
    if not c:
        return None
    cn = _norm_words(c)
    un = set(_norm_words(it.get("title") or ""))
    if not cn:
        return None
    if _accent_dropped(it.get("title") or "", c):
        return c
    if len(cn) >= 2 and set(cn).issubset(un):   # multi-word canonical fully present → adopt
        if _PART_MARKER.search(it.get("title") or ""):
            return None                        # part markers are identity, not cruft
        return c
    uw = _norm_words(it.get("title") or "")
    if len(cn) == 1:
        if uw == cn:                            # already that single word
            return c
        # A SINGLE-WORD canonical could not clean anything before this: adoption
        # required the uploader title to ALREADY equal it, so every one-word film
        # kept its cruft while "The Web" (two words) was cleaned. That is why the
        # damaged set was exactly Shakedown / Boomerang! / Nightfall / Framed /
        # Moonrise / Pursued / Intrigue / Ivy / Blackmail — all one-word titles
        # (owner, 2026-08-29: "Shakedown Howard Duff, Brian Donlevy, …").
        #
        # Adopt it only when it is the FIRST word — a title starts with itself —
        # AND the remainder is plainly cruft rather than the rest of a real name.
        # Without that second test a wrong match on "Ivy" would truncate a film
        # genuinely called "Ivy League".
        # …and only when the MATCH itself is corroborated. Truncating a long
        # descriptive title down to one word makes a wrong match look
        # authoritative: an Atari speedrun ("checkers-a2600-tas-…") matched to
        # a 1919 short became "Checkers", and a military training film became
        # "Camouflage". Both were `matchVerified`, so that flag cannot separate
        # them — the audience can. A real film carries real votes; these
        # spurious matches to obscure shorts carried 12-17.
        if (uw and uw[0] == cn[0]
                and _looks_like_cruft_tail(it.get("title") or "", uw)
                and _match_is_corroborated(it)):
            return c
    return None


# A multi-part upload's part marker is IDENTITY, not cruft: "AMERICA part 1 of 2"
# and "part 2 of 2" both reduce to the canonical "America", leaving two items a
# viewer cannot tell apart. Adoption is refused while one is present.
_PART_MARKER = re.compile(
    r"\b(?:part|pt\.?|disc|disk|vol\.?|volume|reel|chapter|ch\.?|episode|ep\.?)\s*"
    r"(?:\d{1,2}|[ivxl]{1,5})\b", re.I)



# Votes on the MATCHED work. 100 is deliberately low — it only has to separate
# a real film from an obscure short nobody has rated (measured: the genuine
# single-word cases run 773-37,853; the wrong ones 12-17).
_MIN_MATCH_VOTES = 100


def _match_is_corroborated(it):
    v = it.get("imdbVotes")
    return isinstance(v, int) and v >= _MIN_MATCH_VOTES


def _looks_like_cruft_tail(raw, uw):
    """Is what follows the first word appended metadata rather than title words?

    Demands a positive signal, never mere length: a comma (cast lists are
    comma-separated), a year in the title, or a long tail no real title carries.
    "Ivy League" has none of these and is left alone; "Ivy Joan Fontaine, Patric
    Knowles, Herbert Marshall, Richard Ney" has two of them.
    """
    if _PART_MARKER.search(raw):
        return False
    if "," in raw:
        return True
    if re.search(r"\b(?:18[7-9]\d|19\d\d|20[0-2]\d)\b", raw):
        return True
    # "Nosferatu DVD quality": every word after the title is a copy/format
    # token — a positive signal a real title never carries (2026-09-16).
    if len(uw) >= 2 and all(w in _COPY_TOKENS for w in uw[1:]):
        return True
    return len(uw) >= 5


_COPY_TOKENS = {"dvd", "vhs", "bluray", "blu", "ray", "quality", "hd", "4k", "uhd", "720p", "1080p", "480p",
                "rip", "full", "movie", "film", "restored", "restoration", "colorized", "colorised", "copy",
                "print", "version", "upscaled", "remastered", "complete", "uncut", "widescreen", "silent",
                "sound", "english", "subtitles", "subtitled", "subs", "mp4", "mkv", "avi", "x264", "h264",
                "hq", "hevc", "upload", "reupload", "edition", "cut", "release", "official", "trailer"}


def _audited_clean(it):
    """An LLM-audited title (`auditedTitle`) to ADOPT for items with NO external id, where
    canonical + regex can't reach the real title (actor names glued mid-title, description-
    titles). Trusted but GUARDED against hallucination: every word of the audited title must
    appear in the uploader title — the audit may only REMOVE text (strip actors/quality/
    description), never invent or rename to an AKA. A rename would fail this and fall through."""
    a = (it.get("auditedTitle") or "").strip()
    if not a:
        return None
    an = _norm_words(a)
    if not an:
        return None
    un = set(_norm_words(it.get("title") or ""))
    if set(an).issubset(un):
        return a
    return None


def _title_case(t):
    """str.title() capitalizes after an apostrophe ("You'Re Fired",
    "Mabel'S Strategem"); a word owns its apostrophe."""
    small = {"a", "an", "and", "as", "at", "but", "by", "for", "from", "in", "into", "nor",
             "of", "on", "or", "the", "to", "vs", "with"}          # "East of Borneo", not "East Of Borneo"
    words = re.split(r"(\s+)", t)
    out = []
    for i, w in enumerate(words):
        cw = re.sub(r"[A-Za-z]+(?:'[A-Za-z]+)*", lambda m: m.group(0).capitalize(), w)
        if i not in (0, len(words) - 1) and cw.lower() in small:
            cw = cw.lower()
        out.append(cw)
    return "".join(out)


# An apostrophe-cased title that already shipped: "Mabel'S", "You'Re", "I'Ll".
_APOS_CASED = re.compile(r"(?<=[a-z])'(S|T|Re|Ll|Ve|D|M)\b")   # never inside an ALL-CAPS word


_WRAPPED_QUOTES = re.compile(r"^\s*(?:\"|''|'|“|‘)\s*(.+?)\s*(?:\"|''|'|”|’)\s*$")


# The Bill Sprague / home-movie collector convention: the film's title in
# CAPITALS, then its credits in mixed case — "A SAILOR MADE MAN Harold Lloyd
# Silent A Hal Roach Comedy", "FICKLE FLORA Our Gang Silent (9.5mm ...)". 161
# served titles (2026-09-29). The capitals are the title, but only when what
# follows is credits or format words, so "NASA SCI Files - ..." is left alone.
_CREDIT_TAIL_WORDS = re.compile(
    r"\b(silent|comedy|western|hal roach|selig|sennett|keystone|our gang|\d+(?:\.\d)?mm|"
    r"public domai?n|short|feature|essanay|vitagraph|pathe|educational|christie|universal|"
    r"condensation|abridged|footage|full series|biograph|kalem|reelcraft|animation)\b", re.I)
_CAPS_HEAD = re.compile(r"^((?:[A-Z0-9'’&!?,.:\-]+\s+)+?[A-Z0-9'’&!?,.:\-]*[A-Z][A-Z0-9'’&!?,.:\-]*)"
                        r"\s+(?=[A-Z][a-z]|\(|[a-z])")


def _caps_title_before_credits(t):
    m = _CAPS_HEAD.match(t or "")
    if not m:
        return t
    head = m.group(1)
    # Greedy to the last capitals word before the credits start, then give back
    # what belongs to the credits: a lone article ("... A Stan Laurel Reelcraft
    # Comedy") and a person's initials ("CAPTAIN BLOOD J. Warren Kerrigan").
    full = re.match(r"^((?:[A-Z0-9'’&!?,.:\-]+\s+)*[A-Z0-9'’&!?,.:\-]*[A-Z][A-Z0-9'’&!?,.:\-]*)\s+(?=[A-Z][a-z]|\(|[a-z])", t)
    if full:
        head = full.group(1)
    tail = t[len(head):]
    if not _CREDIT_TAIL_WORDS.search(tail):
        return t
    words = head.split()
    while len(words) > 1 and (words[-1] in ("A", "AN", "AQ") or re.fullmatch(r"[A-Z]\.", words[-1])):
        words.pop()
    head = " ".join(words).strip(" -:,(")
    if sum(ch.isalpha() for ch in head) < 4:
        return t
    return _title_case(head)


# An uploader's shelf label in front of the title ("Fifties Television:
# ''Howdy Doody''", "Artistic Masterpiece: ...", "Classic TV Comedy: ...") and
# its notes after it ("(Format: iPod)", "- Misc episode"). Show names that
# precede an episode ("Diver Dan: Ep 22 ...") are not labels and stay.
_EDITORIAL_PREFIX = re.compile(
    r"^(?:classic tv(?: comedy)?|old[- ]time television|artistic masterpiece|"
    r"(?:fifties|sixties|forties|seventies|(?:19)?\d0'?s)\s+(?:television|tv|advertising|pop culture|music))\s*:\s+",
    re.I)


def _strip_editorial_prefix(t):
    t = _EDITORIAL_PREFIX.sub("", t or "")
    t = re.sub(r"\s*\((?:format|title)\s*:[^)]*\)?\s*$", "", t, flags=re.I)
    t = re.sub(r"\s+-\s+misc(?:\s+episode)?\b.*$", "", t, flags=re.I)
    return t.strip()


def sanitize_title(it):
    """The cleaning chain, then what an uploader left that the chain does not know."""
    if it.get("titleSource") == "agent-reviewed":     # the corrections table has the last word
        return False
    before = it.get("title")
    _clean_title(it)
    it["title"] = _uploader_titles.clean(it.get("title"), it)
    return it["title"] != before


def _clean_title(it):
    raw = (it.get("title") or "").strip()
    if not raw or it.get("titleSource") == "agent-reviewed":   # the corrections table has the last word
        return False
    orig = raw
    nasa = _nasa_titles.clean(raw, it.get("archiveID"))
    if nasa:
        it["title"] = nasa
        return True
    # An uploader who QUOTES the whole name ('"Intolerance"', "''The Bing
    # Crosby Show''", '" Girl To Woman "') — 60 visible. Only a wrap: a title
    # with quotes inside ('"Ten Pretty Girls" and "I\'ll Make You Mine"') keeps them.
    m = _WRAPPED_QUOTES.match(raw)
    if m and not re.search(r"[\"“”]|''", m.group(1)):
        raw = m.group(1).strip()
        it["title"] = raw
    # UNIFIED TITLE RESOLUTION (Decision 046): a matched film's title should BE its authoritative
    # canonical title, not a regex-cleaned uploader string — adopt it when it's a clean version of
    # the uploader title (guarded), else fall through to the cleaning chain below for unmatched films.
    canon = _canonical_clean(it) or _audited_clean(it)
    if canon:
        # An audited title can itself be in sort form ("Ravager, The"), and
        # this early return skipped the inversion the chain below applies.
        canon = _invert_sort_article(canon)
        if canon.isupper() and len(canon.split()) > 1:    # an audited title typed in caps ("EAST OF BORNEO")
            canon = _title_case(canon)
        if canon != (it.get("title") or ""):
            it["title"] = canon
            return True
        return raw != orig
    # A QID / bare-imdb-id title is never real — derive a slug from the archiveID (match_unmatched
    # may later upgrade it to a canonical title; until then a readable slug beats "Q3992547").
    if _RAW_ID_TITLE.match(raw):
        slug = _title_from_archiveid(it.get("archiveID") or "")
        if len(slug) >= 3 and re.search(r"[A-Za-z]", slug):
            it["title"] = slug
            return True
        return False
    t = _fix_mojibake(_html.unescape(raw))
    # Two apostrophes standing in for a double quote ("''Candid Camera'' - Misc",
    # 184 served titles): a pair of pairs becomes a pair of quotes.
    if t.count("''") and t.count("''") % 2 == 0:
        t = t.replace("''", '"')
    t = _keep_if_lettered(_UPLOADER_ID_PREFIX.sub("", t), t)   # leading scraped "videoNNNNN:" id
    t = _keep_if_lettered(_TIMECODE_TAIL.sub("", t), t)   # trailing timecode run an uploader left in
    t = _strip_format_dump(t)
    t = _strip_source_specs(t)
    t = _strip_runtime_size(t)        # file size / fps / runtime stamp / rip words
    t = _strip_quality_tail(t)
    t = _keep_if_lettered(_strip_version_tail(t), t)   # colorized/restored/full movie/mp4 version …
    # Star ratings + closed-caption markers an uploader stuck in the title ("… ★★★ CC: …", "(CC)").
    t = _keep_if_lettered(_STAR_RATING.sub(" ", t), t)
    t = _keep_if_lettered(_CC_MARK.sub(" ", t), t)
    t = _strip_uploader_cruft(t)
    t = _strip_lang_tail(t)           # trailing foreign sub/dub marker (VOSE / Legendado …)
    # Pipe-delimited uploader credits ("Title |Director| Cast - Genre") → keep only the real title.
    t = _keep_if_lettered(_PIPE_CREDITS.sub("", t).rstrip(" -–—,|"), t)
    # Trailing genre descriptor ("… - Film Noir") an uploader appended (known descriptors only).
    t = _keep_if_lettered(_GENRE_TAIL.sub("", t).rstrip(" -–—,|"), t)
    if _CAPS_GENRE_TAIL.search(raw) and not re.search(r"\b[A-Z]{2,}\s+[A-Z]+\s*$", raw):
        t = _keep_if_lettered(re.sub(r"\s+" + _GENRE_WORD + r"\s*$", "", t, flags=re.I), t)
    t = _keep_if_lettered(_strip_cast_genre_tail(t, it), t)
    t = _keep_if_lettered(_caps_title_before_credits(t), t)
    t = _keep_if_lettered(_strip_editorial_prefix(t), t)
    # Trailing cast/credit/alt-title parenthetical ("Title( Actor, Actor)") — the comma is the tell.
    t = _keep_if_lettered(_CAST_PAREN.sub("", t).rstrip(" -–—,|"), t)
    # Trailing " - Director Name" on scene-rip dash dumps, but ONLY when it matches the
    # item's OWN director field — precise, never a guess. ("… - Earl McEvoy" -> "…").
    director = (it.get("director") or "").strip()
    if director and len(director) > 3 and "-" in t:
        nt = re.sub(r"\s*[-–—|]\s*" + re.escape(director) + r"\s*$", "", t, flags=re.I).rstrip(" -–—|")
        t = _keep_if_lettered(nt, t)
    # Uploader credit clause ("… directed by X" / "… starring Y") — generic, not tied to the item's
    # own director field, so it catches the "(1913) director Victor Sjöström" collection style.
    t = _keep_if_lettered(_CREDIT_TAIL.sub("", t).rstrip(" -–—,|"), t)
    # Genre/credit removal can expose a version token that was not trailing before
    # ("… - Film Noir Full Movie" -> "… - Film Noir" -> "…"): strip once more.
    t = _keep_if_lettered(_strip_version_tail(t), t)
    t = _strip_uscore_suffix(t)       # "Title_The" / "Title_Weirdness bad Movie"
    t = _underscore_filename(t)
    t = _invert_sort_article(t)
    # A title that is ENTIRELY bracketed ("[Amateur film: New Orleans Carnival]")
    # is the Prelinger amateur-film naming — UNWRAP it (blanket bracket-stripping
    # would empty it, so it was being left bracketed). Then strip inner/partial
    # bracketed junk.
    m = re.match(r"^\s*\[(.+)\]\s*$", t)
    if m:
        t = m.group(1).strip()
    # ...and one followed only by part/reel markers: "[Amateur film: Medicus
    # collection: New York World's Fair, 1939-40] (Reel 2) (Part I)". The
    # bracket-strip below deleted the real title and left 42 visible cards
    # called "(Part I)" (2026-09-25).
    m = re.match(r"^\s*\[([^\]]+)\]\s*((?:\([^)]*\)\s*)+)$", t)
    if m:
        t = f"{m.group(1).strip()} {m.group(2).strip()}"
    t = _audit.T_BRACKET.sub(" ", t)
    t = _audit.T_RES.sub(" ", t)
    # Drop "(Disc 2)"/"Reel 5"/"(Tape 1)" volume markers when real text remains.
    disc_stripped = _DISC_MARK.sub(" ", t)
    if re.search(r"[A-Za-z]", disc_stripped):
        t = disc_stripped
    # The year is its own field everywhere in the app — strip it from the title last,
    # after quality/rip/bracket strips have peeled off whatever followed it. A paren that LEADS
    # with a year (incl. genre junk, or a year-paren followed by another paren) goes first, then
    # the bare leading/trailing year forms.
    # A part marker is identity (see _PART_MARKER): the year steps below cut
    # 'Title, 1939-40 (Part I)' at the year and took the marker with it, so
    # every part of a reel set came out with the same title. Put it back.
    part = _PART_MARKER.search(t)
    part = part.group(0).strip() if part else None
    t = _keep_if_lettered(_PAREN_LEADING_YEAR.sub(" ", t), t)
    t = _keep_if_lettered(_TRAIL_OPEN_YEAR.sub("", t), t)
    t = _keep_if_lettered(_LANG_PAREN.sub(" ", t), t)
    t = _keep_if_lettered(_MEDIUM_PAREN.sub(" ", t), t)
    t = _truncate_at_year_field(t, it.get("year"))   # 'Real Title YYYY <cruft>' -> 'Real Title'
    t = _strip_leading_year(t)
    t = _strip_leading_year_field(t, it.get("year"))
    t = _strip_trailing_year(t)
    t = _strip_trailing_year_field(t, it.get("year"))
    t = re.sub(r"\s+", " ", t).strip(" -_|")
    if part and part.lower() not in t.lower():
        t = f"{t.rstrip(' ,;:')} {part}"
    if t and t.isupper() and len(t.split()) > 1:
        t = _title_case(t)
    elif t and t == t.lower() and len(t.split()) > 1 and re.search(r"[a-z]", t):
        t = _title_case(t)                 # "danger ahead", "la madre"
    t = _APOS_CASED.sub(lambda m: "'" + m.group(1).lower(), t)
    if t and t != raw:
        it["title"] = t
        return True
    return False


def is_junk(it):
    """Personal-upload garbage: junk-uploader archiveID + a numeric/short
    title. Conservative — needs BOTH so real films (e.g. titled "1917") and
    series are never dropped."""
    if it.get("contentType") == "tv-series":
        return False
    aid = it.get("archiveID") or ""
    if not _JUNK_ID.search(aid):
        return False
    return bool(_NUMERIC_TITLE.match((it.get("title") or "").strip()))


# --- Overt hate propaganda / CSAM-advertising uploads -----------------------
# archive.org hosts modern propaganda alongside public-domain film, and a few
# such uploads reached the catalog with contentType='feature-film' and no adult
# flag, so they were fully browsable. These are not PD films and have no place
# in a cinematheque app.
#
# WORD-BOUNDARY matching is mandatory here: a naive substring test for "pedo"
# matches TORPEDO and would have excluded eight legitimate films (Torpedo
# Flotilla Visit to Manchester, "Secret Agent X-9: Torpedo Rendezvous", the
# Dutch submarine reels...). Markers are deliberately narrow — phrases whose
# presence in a title is unambiguous — not a general content classifier.
_HATE_MARKERS = re.compile(
    r"\bholohoax\b"
    r"|\bchild\s+pornography\b"
    r"|\bwhite\s+genocide\b"
    r"|\bjewish\s+question\b",
    re.I)


# A racial slur that has no other reading in an English title (Decision 209). The
# archive's own id counts too: an uploader's id keeps the word when TMDb's title
# drops it. NOT here, because the visible catalog holds an innocent one: "coon"
# (raccoon hunting), "chink", "spic", "spook", "negro" (the word of the time, on
# films by and about Black Americans). akaTitles are not read: "And Then There
# Were None" was published in Britain under a slur and is not that film's title.
_SLUR_TITLE = re.compile(
    r"(?<![a-z])(?:n[i1]gg(?:er|a|ah|uh|az|let)s?|dark(?:ie|ey|y)s?|darkies"
    r"|pick?an+inn?(?:y|ie|ies)|jigaboos?|gooks?|kikes?)(?![a-z])", re.I)
# Read in titles only, and not as "JAP": that is how uploaders write the country, on
# Ozu's "A Straightforward Boy" among others. Wartime reels (Decision 211).
_SLUR_TITLE_ONLY = re.compile(r"(?<![A-Za-z])(?:Jap|J(?:ap|AP)[sS]|[Ww]etbacks?|WETBACKS?)(?![A-Za-z])")
_SLUR_KEEP_PATH = REPO / "shared" / "editorial" / "slur_titles.json"


def slur_in_title(it):
    """The matched word when a title this app would print, or the item's id, is a slur."""
    for k in ("title", "canonicalTitle", "originalTitle", "archiveID"):
        s = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", str(it.get(k) or ""))
        m = _SLUR_TITLE.search(s) or (k != "archiveID" and _SLUR_TITLE_ONLY.search(s))
        if m:
            return m.group(0).lower()
    return None


def exclude_slur_titles(items, stats, keep=None):
    """Hidden on every surface, every build, whoever wrote the item and whatever
    its type. `keep` (slur_titles.json) names the titles a person looked at."""
    if keep is None:
        keep = json.loads(_SLUR_KEEP_PATH.read_text(encoding="utf-8")).get("keep") or {}
    for it in items:
        hit = it.get("archiveID") not in keep and slur_in_title(it)
        if hit and not (it.get("excluded") is True and it.get("excludedReason")):
            it["excluded"] = True
            it["excludedReason"] = "slur_title"
            stats["slur_title_excluded"] += 1
        elif not hit and it.get("excludedReason") == "slur_title":
            it["excluded"] = False
            it.pop("excludedReason", None)
            stats["slur_title_restored"] += 1


def stamp_reviewed_provenance(items, stats):
    """A synopsis the agent read and kept, on an item that arrived after the
    provenance pass, carries no source: 16 returnees on 2026-09-17. It is the
    uploader's text, and Decision 124 says the client must say so."""
    for it in items:
        if it.get("synopsis") and it.get("agentReviewHash") and not it.get("synopsisSource"):
            it["synopsisSource"] = "archive"
            stats["reviewed_provenance_stamped"] += 1


def refilter_reviews(items, stats):
    """The harvested reviews were filtered once, at harvest; comment_fit's
    rules have grown since (2026-09-17: file-quality verdicts, "thank you for
    posting"). Re-judge what is stored so a tightened rule reaches the shelf
    without a re-harvest. The stored shape is {reviewer,title,body,stars,date}."""
    for it in items:
        rv = it.get("reviews")
        if not isinstance(rv, list) or not rv:
            continue
        # Mojibake (comment_fit.clean_text): a garbled review is cleaned, and
        # dropped only when cleaning left too little to read — the "too_short"
        # floor every review shares. NOT the full keep_review: it is stricter
        # today than the rule that admitted these, and applying it only to the
        # cleaned ones would judge them harder than every other review
        # (measured: it dropped 24 plainly genuine reviews).
        cleaned = []
        for r in rv:
            if isinstance(r, dict):
                t0, b0 = r.get("title") or "", r.get("body") or ""
                t1, b1 = _comment_fit.clean_text(t0), _comment_fit.clean_text(b0)
                if (t1, b1) != (t0, b0):
                    stats["reviews_mojibake_cleaned"] += 1
                    if _comment_fit.score_review({"reviewtitle": t1, "reviewbody": b1})[1] == "too_short":
                        stats["reviews_mojibake_dropped"] += 1
                        continue
                    r = {**r, "title": t1, "body": b1}
            cleaned.append(r)
        if len(cleaned) != len(rv) or any(a is not b for a, b in zip(cleaned, rv)):
            it["reviews"] = cleaned
            it["reviewsKept"] = len(cleaned)
        rv = cleaned
        kept = [r for r in rv if not isinstance(r, dict)
                or not (_comment_fit.file_complaint({"reviewtitle": r.get("title") or "", "reviewbody": r.get("body") or ""})
                        or _comment_fit.not_a_review({"reviewtitle": r.get("title") or "", "reviewbody": r.get("body") or ""}))]
        if len(kept) != len(rv):
            stats["reviews_refiltered"] += len(rv) - len(kept)
            it["reviews"] = kept
            it["reviewsKept"] = len(kept)


def exclude_not_films(items, stats):
    """Uploads the review pass found to be no film at all — a music video
    catalogued as a 1924 silent by title. The table names each with its
    evidence; `excludedReason` is a marker the rights reconcile keeps."""
    p = REPO / "shared/editorial/not_films.json"
    table = json.loads(p.read_text()) if p.exists() else {}
    for it in items:
        # The Great 78 Project's record transfers (collection `78rpm`) are
        # audio: their "video" is a label photograph wrapped as an mp4, 0 s
        # long. 44 were served as feature films (2026-09-29).
        if it.get("archiveID") in table or "78rpm" in (it.get("collections") or []):
            # The MARKER is written even on an item another rule already hid:
            # a rights hide is recomputed every build, and when a corrected
            # year moved 20 compilation reels to a keep bucket the reconcile
            # re-showed them, since nothing said they were not films.
            if it.get("excludedReason") in (None, "not_a_film"):
                if it.get("excludedReason") != "not_a_film":
                    stats["not_film_excluded"] += 1
                it["excluded"] = True
                it["excludedReason"] = "not_a_film"


_AUDIO_COLLECTIONS = {"folksoundomy", "acidplanet", "opensource_audio", "audio_music", "audio_religion", "audio_sermons",
                      "audio_bookspoetry", "audio_news", "audio_podcast", "audio_tech", "audio_foreign", "netlabels", "etree"}
_OWN_AUDIO_ID = re.compile(r"(?:^|[-_])audio(?:[-_]|$)", re.I)
_VIDEO_RIP = re.compile(r"x-?26[45]|[-._]h26[45]|xvid|divx|dvd|blu-?ray|bdrip|web-?dl|\d{3,4}p\b", re.I)
_SERMONS = {"audio_religion", "audio_sermons"}
_SONG_SECONDS = 540


def audio_track(it):
    """An upload archive.org files as AUDIO that has taken a film's identity from its
    title alone: ACIDplanet's "Othello", Deep Purple's "Speed King". The MP4 is a song
    with a still. The collection alone is not enough, because Wings (1927) sits in
    folksoundomy too: it takes the item's own word (`-audio-`), a song's length, or a
    collection of sermons, and only with a film's identity on it; a file that names
    its own year or is plainly a video rip is left alone."""
    if not (set(it.get("collections") or []) & _AUDIO_COLLECTIONS):
        return False
    aid = it.get("archiveID") or ""
    if _OWN_AUDIO_ID.search(aid):
        return True
    if not it.get("imdbID") or _VIDEO_RIP.search(aid) or str(it.get("year")) in aid:
        return False
    if set(it.get("collections") or []) & _SERMONS:
        return True          # a sermon runs a feature's length, and its title is a film's by chance
    secs = it.get("fileRuntimeSeconds")
    return isinstance(secs, (int, float)) and 0 < secs <= _SONG_SECONDS


def exclude_audio_tracks(items, stats):
    for it in items:
        if not it.get("excluded") and audio_track(it):
            it["excluded"] = True
            it["excludedReason"] = "not_a_film"
            stats["audio_track_excluded"] += 1


def exclude_takedowns(items, stats):
    """Removal requests (docs/TAKEDOWNS.md, Decision 175). Whatever
    shared/editorial/takedowns.json lists is hidden on every surface, every
    build: a card by id, every episode or file of a listed item, a whole show
    by `series:<slug>`. `excludedReason` is a marker the rights reconcile keeps
    (Decision 083), so a removal holds. Episodes are not catalog items, so they
    leave their spines here; every reader of series/*.json then agrees."""
    import takedown_lib
    table = takedown_lib.load(REPO)
    spines = takedown_lib.strip_spines(table, REPO)
    stats["takedown_episodes"] += spines["episodes"]
    emptied = set(spines["emptied"])
    for it in items:
        aid = it.get("archiveID")
        gone = (takedown_lib.blocked(aid, table, it.get("sourceID"))
                or (str(aid).startswith("series:") and it.get("seriesID") in emptied))
        # Asked of `excluded` too: the playback checks clear it when a file answers
        # again and leave the marker, and a marker alone hides nothing.
        if gone and not (it.get("excluded") is True and it.get("excludedReason") == "takedown"):
            it["excluded"] = True
            it["excludedReason"] = "takedown"
            stats["takedown_excluded"] += 1
        elif not gone and it.get("excludedReason") == "takedown" and (
                not str(aid).startswith("series:") or (REPO / "series" / f"{it.get('seriesID')}.json").exists()):
            # "Delete a line to restore the title." The rights audit re-hides what it must.
            it["excluded"] = False
            it.pop("excludedReason", None)
            stats["takedown_restored"] += 1


def exclude_sources_of_claimed_series(items, stats):
    """A whole-series upload keeps a card of its own beside its series (Decision
    166), under a title the Copyright Office never knew: "Banacek - Complete
    Series" stayed up after Banacek was hidden. A claim on the show reaches the
    uploads that are the show."""
    by_id = {it.get("archiveID"): it for it in items}
    for card in items:
        if not (str(card.get("archiveID") or "").startswith("series:")
                and card.get("excluded") and card.get("copyrightClaimEvidence")):
            continue
        f = REPO / "series" / f"{card.get('seriesID')}.json"
        if not f.exists():
            continue
        spine = json.loads(f.read_text(encoding="utf-8"))
        for src in [spine.get("sourceID"), *(spine.get("sourceIDs") or [])]:
            it = by_id.get(src)
            if it and not it.get("excluded"):
                it["excluded"] = True
                it["excludedReason"] = "series_claim"
                it["copyrightClaimFrom"] = card["archiveID"]
                stats["series_claim_sources"] += 1


def exclude_hate_propaganda(items, stats):
    """Reversibly exclude uploads whose own title advertises Holocaust denial or
    child sexual abuse material (Decision 027's `excluded` mechanism)."""
    for it in items:
        if it.get("excluded"):
            continue
        text = f"{it.get('archiveID') or ''} {it.get('title') or ''}"
        subjects = " ".join(str(x) for x in it.get("subjects") or [])
        # Its uploader may say so only in the subjects: "The Last Days of the Big
        # Lie" was live as a 1918 film. "Holocaust" and "denier" together, because
        # a film ABOUT either word alone is a film we want.
        said = re.search(r"\bholocaust\b", subjects, re.I) and re.search(r"\bdeniers?\b", subjects, re.I)
        if _HATE_MARKERS.search(text) or said:
            it["excluded"] = True
            it["excludedReason"] = "hate_propaganda"
            stats["hate_propaganda_excluded"] += 1


# --- Propaganda: never recommended, always findable (Decision 149) -----------
# Owner, 2026-09-28: "All true propaganda should be hidden from recommendations,
# but avaialble via search." So propaganda is NOT `excluded`: Search, Detail and
# Browse still reach it, and every surface that CHOOSES a film for the viewer
# (Home, the hero, More Like This, channels, Top Shelf, Tonight, Surprise,
# social) skips `noRecommend`.
#
# "True propaganda" is the Nazi state's, on evidence a reader can open — a
# plain "propaganda" tag is not enough: measured 2026-09-28 it sits on 200
# visible items, including Battleship Potemkin, Why We Fight and the Disney
# war cartoons. The evidence, any one of which flags:
#   1. Germany's own restricted list (Vorbehaltsfilme), matched on title + year;
#   2. the item's own data: German-language, 1933-1945, AND tagged propaganda
#      (genre, keyword or archive.org subject);
#   3. a Nazi party producer in its studios;
#   4. an entry in shared/editorial/propaganda.json `add`, with its source.
# `not` names the exceptions (Death Mills: Allied evidence in a German print).
# The title-marker rule above is different in kind — modern Holocaust-denial and
# CSAM uploads that are not films — and stays an exclusion.
_PROPAGANDA_PATH = REPO / "shared/editorial/propaganda.json"
_NAZI_PRODUCER = re.compile(r"nsdap|reichspropaganda", re.I)


def _fold_title(s):
    s = unicodedata.normalize("NFKD", (s or "").lower().replace("ß", "ss"))
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", "", s)


def propaganda_evidence(it, table):
    """The reason `it` is propaganda under Decision 149, or None."""
    aid = it.get("archiveID") or ""
    if aid in table.get("not", {}):
        return None
    if aid in table.get("add", {}):
        return "editorial: " + table["add"][aid].split(" — ")[0]
    title, year = _fold_title(it.get("title")), it.get("year")
    for name, vy in table.get("vorbehaltsfilme", {}).get("titles", []):
        n = _fold_title(name)
        if len(n) >= 5 and (title == n or title.startswith(n)) \
                and (not year or abs(int(year) - vy) <= 2):
            return f"Vorbehaltsfilm: {name} ({vy})"
    if _NAZI_PRODUCER.search(json.dumps(it.get("studios") or [], ensure_ascii=False)):
        return "producer: Nazi party"
    lang = (it.get("language") or "").lower()
    tagged = any("propaganda" in json.dumps(it.get(f) or "", ensure_ascii=False).lower()
                 for f in ("genres", "keywords", "subjects"))
    if lang in ("de", "german", "deu", "ger") and year and 1933 <= int(year) <= 1945 and tagged:
        return "German 1933-1945, tagged propaganda"
    return None


# URAA (owner, 2026-09-29: "Recommend never, keep findable"). The Uruguay Round
# Agreements Act restored US copyright, from 1996, to foreign works still
# protected at home that had lost it here only by a missed US formality — so a
# foreign film published after the age line is under US copyright whatever
# its renewal record (Fritz Lang's M, 1931, until 2027). Like propaganda
# (Decision 149), such a film is never CHOSEN for the viewer and stays
# findable. Origin is evidence the build can read: the matched film's TMDb
# production countries (tools/fetch_origin_countries.py -> origin_cache.json),
# and with no country known, a non-English original language. A US co-
# production, a government work, or a corroborated free licence is exempt.
_ORIGIN = None
_ENGLISH = {"en", "eng", "english"}
_NO_LANGUAGE = {"", "none", "zxx", "silent", "und", "mis", "mul"}


def _origin_cache():
    global _ORIGIN
    if _ORIGIN is None:
        try:
            _ORIGIN = json.loads((REPO / "shared/editorial/origin_cache.json").read_text())
        except Exception:
            _ORIGIN = {}
    return _ORIGIN


def uraa_restored(it):
    """-> a short reason when the item is a foreign work URAA restored, else None."""
    y = it.get("year")
    import datetime as _dt
    if not isinstance(y, int) or y <= us_today().year - 96:
        return None
    if it.get("rightsCorroborated") or set(it.get("collections") or []) & _GOV_PD_COLLECTIONS:
        return None
    rec = _origin_cache().get(str(it.get("tmdbID"))) if it.get("tmdbID") else None
    countries = (rec or {}).get("c") or []
    if countries:
        if "US" in countries:
            return None
        return "made in " + ", ".join(countries)
    lang = (rec or {}).get("l") or (it.get("language") or "")
    lang = str(lang).strip().lower()
    if lang in _ENGLISH or lang in _NO_LANGUAGE or lang.startswith("en"):
        return None
    return "original language " + lang


# Decision 210. A film whose whole PREMISE is racist caricature is hidden from every
# surface; one title is kept for people who look it up by name (search_only below).
# The CLEAR tags name the caricature itself. The WEAK ones also sit on a cartoon with
# one bad scene ("Santa's Surprise"), so on their own they only keep a cartoon from
# being recommended (Decision 174). Bare "banned" is in neither: it also tags Betty
# Boop shorts cut for the Hays Code and wartime shorts. Tags are read on cartoons
# only: on live action they sit on films ABOUT racism and on "The Jazz Singer".
CLEAR_RACIST_TAGS = {"racist stereotype", "racial stereotype", "racial stereotypes",
                     "african americans (racial stereotypes)", "censored eleven",
                     "racist caricature"}
RACIST_TAGS = CLEAR_RACIST_TAGS | {"racism", "racist", "ethnic stereotype", "japanese stereotype",
                                   "blackface", "minstrel show", "stereotype cartoons"}
_RACIST_PATH = REPO / "shared" / "editorial" / "racist_caricature.json"
_RACIST = None


def _racist_table():
    """Read without a fallback: an unreadable table would show every hidden film again."""
    global _RACIST
    if _RACIST is None:
        _RACIST = json.loads(_RACIST_PATH.read_text(encoding="utf-8"))
    return _RACIST


def _title_key(t):
    t = re.sub(r"[^a-z0-9]+", " ", (t or "").lower().replace("\u2019", "'").replace("'", "")).strip()
    return re.sub(r"^the ", "", t)


def _titled(it, titles):
    """The listed title this item carries, or None. The year is within one of the
    list's; without a year only the exact title counts. "<listed title>: ..." is a
    chapter of it. An uploader's longer title
    ("Merrie Melodies - ...", "... 1931 Hugh Harman") counts on a cartoon when the
    listed one stands whole in it and is long enough to be nobody else's."""
    key, year = _title_key(it.get("title")), it.get("year")
    for t, y in titles:
        want = _title_key(t)
        if isinstance(year, int) and abs(year - y) > 1:
            continue
        if key == want or (isinstance(year, int) and ":" in str(it.get("title"))
                           and _title_key(it["title"].split(":")[0]) == want):
            return t
        if isinstance(year, int) and it.get("contentType") == "animation" \
                and len(want) >= 10 and f" {want} " in f" {key} ":
            return t
    return None


def _racist_tags(it):
    tags = set()
    for v in (it.get("keywords") or []) + (it.get("subjects") or []):
        tags.update(p.strip().lower() for p in re.split(r"[;,]", str(v)) if p.strip())
    return tags & RACIST_TAGS


def _as_its_file(it):
    """The cartoon by the name of the file it plays. "Classic Toon Fest" and "A Tale
    of Two Kitties" each played a hidden one. The file's own year wins: the 1950
    "All This and Rabbit Stew" is another film."""
    name = re.sub(r"[_\-.+]", " ", re.sub(r"\.\w{2,4}$", "", (it.get("videoFile") or {}).get("name") or ""))
    year = re.search(r"\b(19\d\d)\b", name)
    return {**it, "title": name, "videoFile": None, "year": int(year.group(1)) if year else it.get("year")}


def racist_film(it, table=None):
    """-> a reason when the film's whole premise is racist caricature, else None."""
    table = table if table is not None else _racist_table()
    aid = it.get("archiveID")
    if aid in (table.get("not") or {}):
        return None
    if aid in (table.get("add") or {}):
        return table["add"][aid]
    for name, lst in (table.get("lists") or {}).items():
        if (t := _titled(it, lst.get("titles") or [])):
            return f"{name.replace('-', ' ')} ({(lst.get('sources') or {}).get(t) or lst.get('source')})"
    cartoon = it.get("contentType") == "animation"
    for name, ser in (table.get("series") or {}).items():
        if _titled(it, ser.get("films") or []) or (cartoon and re.search(
                ser.get("pattern") or "(?!)", it.get("title") or "", re.I)):
            return f"{name} series ({ser.get('source')})"
    hit = sorted(_racist_tags(it) & CLEAR_RACIST_TAGS) if cartoon else []
    if not hit and cartoon and it.get("videoFile") and (why := racist_film(_as_its_file(it), table)):
        return f"plays {why}"
    return ("tagged " + ", ".join(hit)) if hit else None


def exclude_racist_films(items, stats, table=None):
    """Hidden on every surface, every build, and shown again when its line goes."""
    for it in items:
        why = racist_film(it, table)
        if why and not (it.get("excluded") is True and it.get("excludedReason")):
            it["hiddenBefore"] = bool(it.get("excluded"))   # a rights hide, which must outlive this one
            it["excluded"] = True
            it["excludedReason"] = "racist_film"
            it["excludedEvidence"] = why
            stats["racist_film_excluded"] += 1
        elif not why and it.get("excludedReason") == "racist_film":
            it["excluded"] = it.pop("hiddenBefore", False)
            it.pop("excludedReason", None)
            it.pop("excludedEvidence", None)
            stats["racist_film_restored"] += 1


def search_only(it, table=None):
    """-> a reason when a person must look this film up by name to reach it, else None.
    Matched on title or IMDb id, so the next upload of it is covered too."""
    table = table if table is not None else _racist_table()
    for rule in (table.get("search_only") or {}).values():
        if it.get("imdbID") in (rule.get("imdb") or []):
            return rule.get("source")
        year = it.get("year")
        if isinstance(year, int) and year >= rule.get("before", 9999):
            continue
        for k in ("title", "canonicalTitle", "originalTitle"):
            key = _title_key(it.get(k))
            if any(key == w or key.startswith(w + " ") for w in map(_title_key, rule.get("titles") or [])):
                return rule.get("source")
    return None


def racist_caricature(it, table=None):
    """-> a reason when a CARTOON carries any tag of racist caricature, else None."""
    table = table if table is not None else _racist_table()
    if it.get("contentType") != "animation" or it.get("archiveID") in (table.get("not") or {}):
        return None
    hit = sorted(_racist_tags(it))
    return ("tagged " + ", ".join(hit)) if hit else None


def flag_propaganda(items, stats, table=None):
    """Set (and clear) `noRecommend` every build, so evidence added or withdrawn
    takes effect on the next publish."""
    if table is None:
        table = json.loads(_PROPAGANDA_PATH.read_text()) if _PROPAGANDA_PATH.exists() else {}
    for it in items:
        only = search_only(it)
        why = None if only else propaganda_evidence(it, table)
        racist = None if (only or why) else racist_caricature(it)
        uraa = None if (only or why or racist) else uraa_restored(it)
        frag = None if (only or why or racist or uraa) else fragment_of(it)
        if only:
            it["searchOnly"] = True
        else:
            it.pop("searchOnly", None)
        if only:
            if not it.get("noRecommend"):
                stats["search_only_flagged"] += 1
            it["noRecommend"] = True
            it["noRecommendReason"] = "search only — " + only
        elif why:
            if not it.get("noRecommend"):
                stats["propaganda_flagged"] += 1
            it["noRecommend"] = True
            it["noRecommendReason"] = "propaganda — " + why
        elif racist:
            if not it.get("noRecommend"):
                stats["racist_caricature_flagged"] += 1
            it["noRecommend"] = True
            it["noRecommendReason"] = "racist caricature — " + racist
        elif uraa:
            if not it.get("noRecommend"):
                stats["uraa_flagged"] += 1
            it["noRecommend"] = True
            it["noRecommendReason"] = "URAA — " + uraa
        elif frag:
            if not it.get("noRecommend"):
                stats["fragment_flagged"] += 1
            it["noRecommend"] = True
            it["noRecommendReason"] = "fragment — " + frag
            it["fragmentOf"] = it.get("imdbID")
        elif _uploader_titles.is_untitled(it):
            # "Prelinger Archives 000714": footage nobody has named.
            if not it.get("noRecommend"):
                stats["untitled_flagged"] += 1
            it["noRecommend"] = True
            it["noRecommendReason"] = "untitled footage"
        elif it.get("noRecommend"):
            it.pop("noRecommend", None)
            it.pop("noRecommendReason", None)
            stats["propaganda_unflagged"] += 1
        if not frag:
            it.pop("fragmentOf", None)


# --- Trailers posing as the feature -------------------------------------------
#
# Owner 2026-08-09: the Serpico TRAILER was in the app carrying the full film's
# synopsis, so it read as the feature — and Serpico (1973) is still under
# copyright. The app is for public-domain films and TV, not promos for
# copyrighted films.
#
# `tools/detect_trailers.py` already existed and could never have caught it, for
# two independent reasons:
#   1. its FILM_TYPES was {feature-film, tv-special, feature} — a trailer for a
#      feature is classified `short-film` PRECISELY BECAUSE IT IS SHORT, so the
#      detector skipped exactly the class it was meant to find; and
#   2. it gates on `runtimeSeconds >= 1800`, but by then the runtime had already
#      been corrected to the FILE's 237 s, erasing the very discrepancy it looks
#      for.
# It also only ever reclassified to contentType="trailer" — and no client
# filters that type (the app surfaces use deny-lists), so 19 already-detected
# trailers were still shipping.
#
# This rule needs NO network: the catalog already stores both numbers —
# `runtimeWasSeconds` (the matched film's canonical runtime) and
# `fileRuntimeSeconds` (what the file actually is). A recognized feature that
# runs 70-300 s is a trailer.
#
# The bounds are set from the live catalog, not guessed, and each one prevents a
# measured false positive:
#   actual <= 300 s   a real Popeye cartoon (736 s) wrongly matched to Altman's
#                     1980 "Popeye" (114 min) is a WRONG MATCH, not a trailer.
#   year >= 1930 and not silent
#                     a 4-minute silent is far more likely a surviving FRAGMENT
#                     of a lost film than a trailer — "The Case of Lena Smith"
#                     (1929) survives only as a fragment, "So This Is Paris"
#                     (Lubitsch, 1926) likewise. Those are archival treasures.
#                     The trailer as a mass-produced form belongs to the sound era.
#   canonical >= 2400 s
#                     only fragments of FEATURES qualify; a short matched to a
#                     short is just a short.
# Measured on the live catalog: 63 hidden, 30 silent-era fragments held back.
# Anything held back is still reachable by the network detector, which can read
# the archive.org metadata this rule deliberately does not fetch.
TRAILER_MAX_ACTUAL = 300        # seconds — above this it is a real short
TRAILER_MIN_CANONICAL = 2400    # the matched title must be feature-length
TRAILER_MAX_FRACTION = 0.25     # ...and the file must be a small piece of it
TRAILER_SOUND_ERA = 1930

# archive.org's OWN trailer collection is evidence the era guard above cannot
# outweigh (2026-10-08, the first iPhone Duo screenshots): Turner Classic
# Movies' promos for silent restorations sit in `movie_trailers`, and with the
# matched film's identity a 119-second "turner_video_9" was the catalog's only
# "The Kid" (144k votes), first in every most-voted list. Measured: 64 visible
# items in that collection. Kept on purpose: anything longer than
# TRAILER_MAX_ACTUAL (Abraham Lincoln, 85 min; The Great Train Robbery, 12
# min), anything dated before 1905, when a whole film ran a minute (Sherlock
# Holmes Baffled, 1900), anything whose title SAYS it is a trailer (a vintage
# trailer that says so is not posing as the feature), and commercials.
TRAILER_COLLECTION = "movie_trailers"
TRAILER_COLLECTION_FROM_YEAR = 1905


def _archive_trailer(it, actual) -> bool:
    """In archive.org's trailer collection and posing as the feature?"""
    if TRAILER_COLLECTION not in (it.get("collections") or []):
        return False
    if (it.get("contentType") or "") == "commercial":
        return False
    if not actual or actual > TRAILER_MAX_ACTUAL:
        return False
    if (it.get("year") or 0) < TRAILER_COLLECTION_FROM_YEAR:
        return False
    return not re.search(r"trailer|preview|teaser", it.get("title") or "", re.I)


# Markers owned by the playback/codec/duplicate verifiers. An item carrying one
# was hidden for a reason this rule cannot see, so restoring it would silently
# overrule that tool — and Decision 083's FOREIGN list means the rights
# reconcile SKIPS such items rather than re-hiding them, so nothing downstream
# would catch it. Speedy_940 is the live case: a 50-second stub of an 86-minute
# feature, spared by the silent-era guard and `persistently_unavailable`.
_FOREIGN_EXCLUSION = ("playbackDead", "playbackReason", "strictFail",
                      "needsReSource", "codecUnsupported", "livenessDead",
                      "livenessReason", "episodeDuplicate", "duplicateOf",
                      "duplicateMergedInto")


def _foreign_exclusion(it) -> bool:
    """Is this item ALSO held excluded by a tool other than the trailer rule?"""
    return any(it.get(m) for m in _FOREIGN_EXCLUSION)


def _trailer_test(it) -> bool:
    """Would the CURRENT rule judge this item a trailer? Pure, no mutation.

    Extracted so an already-excluded item can be re-judged by exactly the same
    evidence as a fresh one, rather than inheriting a verdict from a detector
    that no longer exists.
    """
    ct = it.get("contentType") or ""
    if ct in ("tv-episode", "tv-series", "commercial"):
        return False
    canonical = max(it.get("runtimeWasSeconds") or 0,
                    it.get("runtimeSeconds") or 0 if it.get("trueRuntimeSeconds") else 0)
    actual = (it.get("trueRuntimeSeconds") or it.get("fileRuntimeSeconds")
              or it.get("runtimeSeconds") or 0)
    year = it.get("year") or 0
    if not actual or actual > TRAILER_MAX_ACTUAL:
        return False
    if _archive_trailer(it, actual):
        return True
    if it.get("isSilentFilm") or (year and year < TRAILER_SOUND_ERA):
        return False
    if ct == "trailer":
        return True
    if not year or canonical < TRAILER_MIN_CANONICAL:
        return False
    return actual < TRAILER_MAX_FRACTION * canonical


def flag_trailers(items, stats):
    """Reclassify + reversibly exclude trailers/clips posing as the feature."""
    for it in items:
        if it.get("excluded"):
            # An item the OLD detector excluded carries `excluded=True` but NO
            # `excludedReason`. audit_rights --apply reconciles exclusions and
            # UN-EXCLUDES anything without a foreign marker it recognises
            # (Decision 044) — so a 38-second "13 Ghosts" trailer and Harold
            # Lloyd's "Speedy" walked back into the published DB after every
            # single publish, while a fresh local build (which does not run the
            # rights apply) showed zero. Stamping the reason is what makes the
            # exclusion stick. 17 items were unprotected this way.
            if (it.get("contentType") == "trailer" or it.get("isTrailer")) \
                    and not it.get("excludedReason"):
                it["excludedReason"] = "trailer"
                stats["trailer_reason_stamped"] += 1
            # RE-JUDGE an old exclusion instead of only labelling it. Stamping
            # the reason made these stick, which was the point — but it also
            # froze the OLD detector's verdicts forever, and that detector ran
            # before the silent-era guard existed. Measured on the live catalog:
            # 227 items hidden as trailers, 140 of which the CURRENT test would
            # NOT hide, almost all silent — Chaplin's "Police", Keaton's "The
            # Cameraman", "The Golem", Méliès' "À La Conquête Du Pôle". Decision
            # 052's own rule says a short silent is likelier a surviving
            # FRAGMENT than a trailer, and that the test decides "for every item
            # alike"; an exclusion nobody re-examines is the one population
            # exempt from that.
            if (it.get("excludedReason") == "trailer" and not _trailer_test(it)
                    and not _foreign_exclusion(it)):
                it["excluded"] = False
                it.pop("excludedReason", None)
                it["isTrailer"] = False
                if it.get("contentTypeWas"):
                    it["contentType"] = it["contentTypeWas"]
                stats["trailer_exclusion_restored"] += 1
            continue
        ct = it.get("contentType") or ""
        if ct in ("tv-episode", "tv-series", "commercial"):
            continue
        # NOTE: items already typed "trailer" are NOT trusted and NOT excluded
        # wholesale — they run the same measured test as everything else. The
        # previous detector used the flawed comparison described above and
        # mislabelled real films: Ozu's "Tokkan kozô" (1929, the surviving 13-min
        # fragment), a 13-min "King of the Rocket Men" SERIAL CHAPTER compared
        # against the whole 12-chapter serial, and "Häxan". Blanket-excluding
        # that bucket would have hidden them. They stay visible; the test below
        # decides, on evidence, for every item alike.
        # The file's REAL duration, from whichever pass measured it:
        # `trueRuntimeSeconds` is what detect_trailers wrote after reading
        # archive.org (for those items `runtimeSeconds` still holds the film's
        # canonical length), `fileRuntimeSeconds` is what the runtime-correction
        # pass measured, and otherwise the stored runtime is the best we have.
        canonical = max(it.get("runtimeWasSeconds") or 0,
                        it.get("runtimeSeconds") or 0 if it.get("trueRuntimeSeconds") else 0)
        actual = (it.get("trueRuntimeSeconds") or it.get("fileRuntimeSeconds")
                  or it.get("runtimeSeconds") or 0)
        year = it.get("year") or 0
        if not actual:
            continue
        if actual > TRAILER_MAX_ACTUAL:
            continue                      # long enough to be a real short
        if _archive_trailer(it, actual):
            it["trailerEvidence"] = f"archive.org collection {TRAILER_COLLECTION}"
            it["contentTypeWas"] = it.get("contentTypeWas") or ct
            it["contentType"] = "trailer"
            it["isTrailer"] = True
            it["trueRuntimeSeconds"] = int(actual)
            it["excluded"] = True
            it["excludedReason"] = "trailer"
            stats["trailer_flagged_by_collection"] += 1
            continue
        # A silent, or an explicitly pre-1930 title, is held back — see above.
        # An item with NO year is allowed through only when it was ALREADY judged
        # a trailer, since the era guard cannot speak for it either way.
        if it.get("isSilentFilm") or (year and year < TRAILER_SOUND_ERA):
            continue
        if ct == "trailer":
            # Prior judgment PLUS a runtime no complete sound-era film has. The
            # label alone is not trusted (it mislabelled Ozu and a serial
            # chapter) — but those are 800 s and 815 s, so the length settles it.
            pass
        else:
            if not year:
                continue                  # unjudged and undateable — leave alone
            if canonical < TRAILER_MIN_CANONICAL:
                continue                  # the matched title is not a feature
            if actual >= TRAILER_MAX_FRACTION * canonical:
                continue
        it["contentType"] = "trailer"
        it["isTrailer"] = True
        it["trueRuntimeSeconds"] = int(actual)
        it["excluded"] = True
        it["excludedReason"] = "trailer"
        stats["trailer_flagged"] += 1


def restore_mistyped_trailers(items, stats):
    """Give back a real contentType to films the OLD detector mislabelled.

    `detect_trailers.py` used to overwrite contentType with "trailer" — and it
    never recorded what the type had been, so there is nothing to roll back to.
    Its comparison was wrong for a whole class of items (it measured a 13-minute
    SERIAL CHAPTER against the whole 12-chapter serial, and Ozu's surviving
    13-minute fragment against the feature it was cut from), so the label is on
    real films: "King of the Rocket Men", "Tokkan kozô", "West Virginia, the
    State Beautiful", "Häxan".

    Anything still typed "trailer" AFTER flag_trailers has had its say is, by
    construction, an item our runtime evidence does NOT consider a trailer. It is
    reclassified with `ingest_candidates.classify` — the SAME function fresh
    ingests use, so the type it gets is the type it would have been given on the
    way in — using the file's TRUE duration rather than the matched film's.

    This matters because contentType is not cosmetic: the film surfaces filter on
    it, so a mistyped item is missing from Movies, from the category grids and
    from every Home shelf even though it is in the database and plays fine.
    """
    # From the dependency-free module, NOT ingest_candidates: that one imports
    # `requests` at module level, and this step runs in CI as a bare `python
    # tools/remediate_catalog.py`, so the import failed there and this rule
    # silently did nothing on the first publish (caught only because it says so).
    try:
        _sys.path.insert(0, str(Path(__file__).resolve().parent))
        from content_type import classify               # noqa: PLC0415
    except Exception as e:                               # noqa: BLE001
        print(f"[remediate] classify() unavailable ({e}) — mistyped trailers left as-is")
        return
    for it in items:
        if it.get("contentType") != "trailer" or it.get("excluded"):
            continue
        runtime = (it.get("trueRuntimeSeconds") or it.get("fileRuntimeSeconds")
                   or it.get("runtimeSeconds") or 0)
        new = classify([str(c) for c in (it.get("collections") or [])],
                       [str(s) for s in (it.get("subjects") or [])],
                       runtime, it.get("year"))
        if new == "trailer":
            continue
        it["contentTypeWas"] = "trailer"
        it["contentType"] = new
        it.pop("isTrailer", None)
        # The runtime shown must be the FILE's, not the feature it was cut from —
        # these carry the canonical length (Häxan: 6300 s on a 490 s excerpt).
        if runtime and it.get("runtimeSeconds") != runtime:
            it["runtimeWasSeconds"] = it.get("runtimeSeconds")
            it["runtimeSeconds"] = runtime
            it["runtimeSource"] = "archive_file"
        stats[f"trailer_restored_{new}"] += 1


# "Meet John Doe GARY COOPER" — an uploader appends the star's name in caps.
# The caps alone are NOT evidence: sometimes they ARE the title (Ida Lupino's
# NOT WANTED, Do ANKHEN BARA HAATH). Two corroborations are accepted, either
# sufficient: the stripped title matches a SIBLING item of the same year, or
# the tail names someone in the item's own cast/director. Measured 2026-08-26:
# 59 caps-tail candidates; the sibling anchor is what lets the duplicate
# merge finally see "Meet John Doe GARY COOPER" and "Meet John Doe" as one
# film. Same pass: a no-imdb card whose title AND runtime (±2s) exactly match
# an imdb-anchored sibling adopts that sibling's year — doa_ipod said 1955
# on a byte-identical-runtime copy of the 1949 D.O.A., and the wrong year is
# what kept the merge apart.
_CAPS_TAIL = re.compile(
    r"^(.*?[a-z].*?)[\s,–—-]+((?:[A-Z][A-Z.'’]{2,}\s+){1,2}[A-Z][A-Z.'’]{2,})$")


def _norm_title_key(t):
    return " ".join(re.sub(r"[^a-z0-9 ]", " ", (t or "").lower()).split())


def sibling_anchored_fixes(items, stats):
    by_key = {}
    for it in items:
        if it.get("excluded") or it.get("contentType") not in MOVIE_TYPES:
            continue
        k = _norm_title_key(it.get("title"))
        if k:
            by_key.setdefault(k, []).append(it)
    for it in items:
        if it.get("excluded") or it.get("contentType") not in MOVIE_TYPES:
            continue
        t = (it.get("title") or "").strip()
        m = _CAPS_TAIL.match(t)
        if m and "," not in m.group(1):
            stripped, tail = m.group(1).strip(" ,–—-"), m.group(2)
            tail_key = " ".join(tail.replace(".", " ").replace("'", " ").lower().split())
            people = list(it.get("cast") or []) + [it.get("director")]
            names = {" ".join(str(p.get("name", p) if isinstance(p, dict) else p)
                              .lower().split()) for p in people if p}
            cast_hit = any(tail_key == n for n in names)
            year = it.get("year")
            sib_hit = any(s is not it and abs((s.get("year") or 0) - (year or -9)) <= 1
                          for s in by_key.get(_norm_title_key(stripped), []))
            if cast_hit or sib_hit:
                it["title"] = stripped
                stats["title_caps_tail_stripped"] += 1
    # year adoption: exact-runtime + same-title corroboration from an
    # imdb-anchored sibling. Runtime equal to within 2 seconds is the same
    # encode lineage, not a coincidence. The anchor must be matchVerified
    # (D026) — an UNVERIFIED anchor can itself be the wrong match, and then
    # adoption propagates the error: motherhood_by_choice_fadiman_2004 would
    # have adopted 1917 from its "remove2" twin, whose tt0007097 match is
    # wrong (a 2004 documentary matched to a 1917 film, same encode, same
    # 1720s runtime).
    for it in items:
        if (it.get("excluded") or it.get("imdbID")
                or it.get("contentType") not in MOVIE_TYPES):
            continue
        rt, year = it.get("runtimeSeconds"), it.get("year")
        if not rt:
            continue
        anchors = [s for s in by_key.get(_norm_title_key(it.get("title")), [])
                   if s is not it and s.get("imdbID") and s.get("matchVerified")
                   and s.get("runtimeSeconds")
                   and abs(s["runtimeSeconds"] - rt) <= 2
                   and isinstance(s.get("year"), int)]
        # Anchors may disagree by ONE year (copyright vs release — five D.O.A.
        # anchors say 1949, a sixth says 1950); a wider spread means the
        # anchors are not one film and nothing is adopted. Majority wins.
        yrs = [s["year"] for s in anchors]
        if yrs and max(yrs) - min(yrs) <= 1:
            best = Counter(yrs).most_common(1)[0][0]
            if best != year:
                it["year"] = best
                it["yearSource"] = "sibling-runtime"
                stats["year_adopted_from_sibling"] += 1


# ---------------------------------------------------------------------------
# Cast residue from a cleared match (Decision 124's second finding, 2026-09-16)
# ---------------------------------------------------------------------------
# A cast list is only ever written from an external match. When a verifier
# later clears that match's ids, the cast, director and ratings it brought
# stay behind — a 1910 Frankenstein wearing Guillermo del Toro, a 1954
# Sherlock Holmes short listing Robert Downey Jr., Nightmare Alley (1947)
# with the 2021 remake's cast. "No id" alone is not evidence: Squirm and Chi
# sei? have correct casts and no surviving id. So each leftover cast is
# matched BACK to the TMDb film it came from (name + profile path against the
# cast cache), and the residue is cleared only when that film's year
# contradicts both the item's year and every year in its archive id by more
# than five. The two caches live beside the catalog and are committed; when
# they are absent this rule does nothing rather than guessing.
_ID_YEARS = re.compile(r"(?<!\d)(1[89]\d\d|20\d\d)(?!\d)")


_LEAD_ARTICLE = re.compile(r"^(the|a|an|der|die|das|le|la|les|el|il|los|las|un|une)\s+")


def _bare_title(t):
    return _LEAD_ARTICLE.sub("", _norm_title_key(t) or "").strip()


def _titles_agree(film, own):
    """A TMDb title and one of the item's titles name the same work: equal
    once articles go, or one contains the other ("Lady Snowblood 2: Love
    Song of Vengeance" / "Lady Snowblood: Love Song of Vengeance"). A
    three-name cast agreement is what carries the weight; this is the guard
    against a shared cast across a director's unrelated films."""
    return any(f and o and (f == o or f in o or o in f) and min(len(f), len(o)) >= 5
               for f in [film] for o in own)


def cast_residue_fixes(items, stats):
    """Returns the archiveIDs whose leftover cast points at a TMDb film with
    THIS item's title and a year it does not contradict — the credits are the
    film's own and only the id is missing (Three Ages, 1923, whose uploader
    dated it 2006). Those keep their credits; strip_unanchored_tmdb_residue
    skips them. Everything else with TMDb credit rows and no id is residue."""
    title_anchored = set()
    cast_cache = REPO / "shared/editorial/tmdb_cast_cache.json"
    verify_cache = REPO / "shared/editorial/tmdb_verify_cache.json"
    if not (cast_cache.exists() and verify_cache.exists()):
        return title_anchored
    cc = json.loads(cast_cache.read_text()); cc = cc.get("entries", cc)
    vc = json.loads(verify_cache.read_text()); vc = vc.get("entries", vc)
    rev, by_name = {}, {}
    for tid, cast in cc.items():
        for name, info in (cast or {}).items():
            rev.setdefault((name, (info or {}).get("p")), set()).add(tid)
            by_name.setdefault(name, set()).add(tid)
    for it in items:
        # A Wikidata QID is an identity, not a source of cast — so a
        # Wikidata-only item still has residue to judge (and a year to adopt).
        # An EXCLUDED item is judged too: the renewal-zone hide that the
        # anchor's footprint earned (Eraserhead, Suspiria, 2026-09-17) made
        # the item excluded, the next build skipped it here, the residue
        # strip took its cast and votes, and the reconcile un-hid it — 49 in
        # one build. Visibility is not evidence.
        if (not it.get("cast")
                or any(it.get(k) for k in ("imdbID", "tmdbID", "tvmazeID", "tvdbID"))):
            continue
        votes, name_votes = Counter(), Counter()
        for c in it["cast"]:
            nm = (c.get("name") or "").lower()
            for tid in rev.get((nm, c.get("profilePath")), ()):
                votes[tid] += 1
            for tid in by_name.get(nm, ()):
                name_votes[tid] += 1
        id_years = [int(y) for y in _ID_YEARS.findall(it.get("archiveID") or "")]
        iy = it.get("year")
        own = {_bare_title(t) for t in ([it.get("title"), it.get("canonicalTitle"),
                                         it.get("originalTitle")] + list(it.get("akaTitles") or []))
               if t}
        # KEEP: three or more of these names are the cast of a TMDb film that
        # carries this item's own title, and no year says otherwise. Names
        # alone (no profile path) are enough here because the title has to
        # agree too — a 1925 Cold Turkey and a 1971 Cold Turkey share no cast.
        if name_votes:
            tid, n = name_votes.most_common(1)[0]
            film = vc.get(tid) or {}
            fy = film.get("year")
            # Same title, three shared names, within fifteen years: the same
            # film with a production-vs-release year (Die Sister, Die! is
            # 1972 and 1978; I Eat Your Skin 1964 and 1971). A remake is
            # decades away (Godzilla 1954 / 2014, Panique 1946 / 1977).
            # A YEARLESS item cannot be anchored: a Follow That Man (1953)
            # episode titled "A Family Affair" reverse-matches the 2024 film
            # of that name on three names, because that is where the cast
            # came from — the agreement is circular. Only a year the ITEM
            # holds (or its archive id names) can break the tie.
            if isinstance(iy, int):
                year_ok = (not isinstance(fy, int) or abs(fy - iy) <= 15
                           or any(abs(fy - y) <= 5 for y in id_years))
            else:
                year_ok = bool(id_years) and isinstance(fy, int) and any(abs(fy - y) <= 5 for y in id_years)
            if n >= 3 and film.get("title") and _titles_agree(_bare_title(film["title"]), own):
                # The same evidence dates the film. Six pre-1961 features
                # ("Smart Alecks" 1942, "Atom Age Vampire" 1960, Keaton's
                # "Three Ages" 1923) carried their UPLOAD year, which the
                # rights audit then read as a modern release; the Archive's
                # own `date` repeats the upload year, so only the cast can
                # say otherwise. Adopted only when the archive id names no
                # year and the item's year is the modern one.
                if (isinstance(fy, int) and isinstance(iy, int) and not id_years
                        and iy - fy > 5 and iy >= 1978 and not it.get("yearSource")):
                    it["year"] = fy
                    it["decade"] = decade_of(fy)
                    it["isSilentFilm"] = bool(fy < SILENT_CUTOFF)
                    it["yearSource"] = "cast-anchored-tmdb"
                    stats["year_from_cast_anchor"] += 1
                    year_ok = True
                if year_ok:
                    title_anchored.add(it["archiveID"])
                    continue
        if not votes:
            continue
        tid, n = votes.most_common(1)[0]
        if n < 2:
            continue
        film = vc.get(tid) or {}
        fy = film.get("year")
        if not (isinstance(fy, int) and isinstance(iy, int)):
            continue
        if abs(fy - iy) <= 5 or any(abs(fy - y) <= 5 for y in id_years):
            continue
        it["cast"] = []
        # The director arrived with the same match (metaSource tmdb) or with
        # nothing that could have set it otherwise; every one in the measured
        # set belonged to the other film.
        if (it.get("metaSource") or "") in ("tmdb", "") and it.get("director"):
            it["director"] = None
            it.pop("directorProfilePath", None)
        if (it.get("metaSource") or "") == "tmdb":
            it["genres"] = []
            it["metaSource"] = None
        for k in ("imdbRating", "imdbVotes", "releaseDate", "awards", "studios",
                  "contentRating", "cinematographer", "composer", "canonicalTitle",
                  "akaTitles", "keywords", "tagline", "originalTitle"):
            it.pop(k, None)
        if (it.get("artworkSource") or "") in ("tmdb", "omdb"):
            it["posterURL"] = None; it["backdropURL"] = None
            it["hasRealArtwork"] = False; it["artworkSource"] = "archive"
        it["castResidueFrom"] = f"{film.get('title')} ({fy})"
        stats["cast_residue_cleared"] += 1
    return title_anchored


def _load_year_corrections():
    p = REPO / "shared/editorial/year_corrections.json"
    if not p.exists():
        return {}
    return {k: (int(v) if v is not None else None) for k, v in json.loads(p.read_text()).items()}


def _load_match_rejects():
    """{archiveID: reason} — an external match a person has named wrong."""
    p = REPO / "shared/editorial/match_rejects.json"
    if not p.exists():
        return {}
    return {k: v for k, v in json.loads(p.read_text()).items() if not k.startswith("_")}


def _load_likely_modern():
    p = REPO / "shared/editorial/likely_modern.json"
    return json.loads(p.read_text()) if p.exists() else {}


def _load_synopsis_rejects():
    p = REPO / "shared/editorial/synopsis_rejects.json"
    if not p.exists():
        return {}
    return {k: v for k, v in json.loads(p.read_text()).items() if not k.startswith("_")}


def _load_director_corrections():
    """Directors judged by hand against a checked source — the summary's own
    lead (Oh, Susanna! is Joseph Kane's, not its star Gene Autry's)."""
    p = REPO / "shared/editorial/director_corrections.json"
    if not p.exists():
        return {}
    return {k: v for k, v in json.loads(p.read_text()).items() if not k.startswith("_")}


def _load_type_corrections():
    p = REPO / "shared/editorial/type_corrections.json"
    if not p.exists():
        return {}
    return {k: v for k, v in json.loads(p.read_text()).items() if not k.startswith("_")}


def _load_title_corrections():
    p = REPO / "shared/editorial/title_corrections.json"
    if not p.exists():
        return {}
    return json.loads(p.read_text())


def restore_footprint_cast(items, stats):
    """A footprinted film whose cast was stripped (the excluded-skip above,
    one build on 2026-09-17) gets it back from the cast cache — the same
    rows the anchor was built from — so the anchor and the votes hold."""
    fp = _load_anchor_footprint()
    if not fp:
        return
    p = REPO / "shared/editorial/tmdb_cast_cache.json"
    try:
        cc = json.loads(p.read_text()); cc = cc.get("entries", cc)
    except Exception:
        return
    for it in items:
        rec = fp.get(it.get("archiveID"))
        if not rec or it.get("cast") or not rec.get("tmdbID"):
            continue
        if any(it.get(k) for k in ("imdbID", "tmdbID", "tvmazeID", "tvdbID")):
            continue
        rows = cc.get(str(rec["tmdbID"])) or {}
        if len(rows) < 3:
            continue
        it["cast"] = [{"name": n.title() if n == n.lower() else n, "character": (v or {}).get("c"),
                       "order": i, "profilePath": (v or {}).get("p")} for i, (n, v) in enumerate(rows.items())][:12]
        stats["footprint_cast_restored"] += 1


def _load_anchor_footprint():
    p = REPO / "shared/editorial/anchor_footprint.json"
    if not p.exists():
        return {}
    return json.loads(p.read_text())


# A same-named aristocrat's Wikidata label on an actor ("Charles Middleton,
# 1st Baron Barham" in The Flying Deuces) — the linker took the wrong person,
# and with him possibly his portrait.
_PEERAGE = re.compile(r",\s+(?:\d+(?:st|nd|rd|th)\s+)?(?:Duke|Marquess|Marquis|Earl|Viscount|Baron|Baroness|Baronet|Count|Countess)\b.*$")


def tidy_credits(items, stats):
    """Credits as a viewer reads them, every build: an actor named once (two
    roles become "A / B"), no peerage labels borrowed from a namesake, and a
    director field that is names only (not "A/B", not a URL)."""
    for it in items:
        cast = it.get("cast")
        if isinstance(cast, list) and cast:
            out, seen = [], {}
            for p in cast:
                if not isinstance(p, dict):
                    out.append(p)
                    continue
                name = p.get("name") or ""
                m = _PEERAGE.search(name)
                if m:
                    p = {**p, "name": name[:m.start()].strip(), "profilePath": None}
                    stats["cast_peerage_stripped"] += 1
                key = (p.get("name") or "").strip().lower()
                if key and key in seen:
                    first = seen[key]
                    chars = [c for c in (first.get("character"), p.get("character")) if c]
                    if chars:
                        first["character"] = " / ".join(dict.fromkeys(" / ".join(chars).split(" / ")))
                    stats["cast_duplicate_merged"] += 1
                    continue
                p = dict(p)
                seen[key] = p
                out.append(p)
            it["cast"] = out
        d = it.get("director")
        if isinstance(d, str) and d:
            nd = re.sub(r"\s*https?://\S*", "", d)
            nd = re.sub(r"\s*/\s*(?=[A-Z])", ", ", nd).strip(" ,/")
            nd = re.sub(r"\s*/\s*[^\x00-\x7F].*$", "", nd).strip(" ,/")   # "Y.C. Zai/謝雲卿"
            if nd != d:
                it["director"] = nd or None
                stats["director_tidied"] += 1


def remediate(items):
    stats = Counter()
    siblings = sibling_index(items)
    # A later rule can null a year this pass filled (e.g. the B&W-vs-modern
    # wrong-match check); sweep any marker left without a year at the end so
    # the catalog never carries a provenance claim for a value that is gone.
    def _drop_stale_year_markers():
        for it in items:
            if it.get("yearSource") and not isinstance(it.get("year"), int):
                it.pop("yearSource", None)
    sibling_anchored_fixes(items, stats)
    restore_footprint_cast(items, stats)
    tidy_credits(items, stats)
    title_anchored = cast_residue_fixes(items, stats)
    # Years judged by hand during the 2026-09 metadata review (the uploader's
    # own naming was wrong: "1943 Buckskin Frontier" dated 2010, Flash Gordon
    # 1936 dated 1969). The table is the record; every build re-applies it.
    year_fixes = _load_year_corrections()
    title_fixes = _load_title_corrections()
    image_rejects = IR.load()
    # A cast anchor proves the film's IDENTITY, and the identity carries a
    # commercial footprint the rights audit already knows how to judge:
    # Eraserhead, Suspiria and A Bridge Too Far were visible with
    # `rightsAudit: None` because no id meant no `imdbVotes`. The table is
    # written by tools/anchor_rights_footprint.py (TMDb -> OMDb, run locally);
    # the id fields stay cleared (Decision 125), only the votes ride along.
    footprint = _load_anchor_footprint()
    for it in items:
        ct = it.get("contentType")
        if ct == "tv-series" or ct not in MOVIE_TYPES:
            continue

        fp = footprint.get(it.get("archiveID")) if it.get("archiveID") in title_anchored else None
        # A NASA short titled "Avatar" (James Cameron on Earth-observing
        # satellites, 74 s) reverse-matched Avatar on the residue of the
        # title match that put Sam Worthington on it — a government film is
        # never a studio feature, so it is not anchored and the credits go.
        if fp and set(it.get("collections") or []) & _GOV_PD_COLLECTIONS:
            title_anchored.discard(it["archiveID"])
            strip_unanchored_tmdb_residue(it)
            stats["anchor_refused_gov"] += 1
            fp = None
        # An item far shorter than the feature it is anchored to is an EXCERPT
        # of that feature (Close Encounters' "Mothership Scene", 35 min of a
        # 138-min film) — the credits are right and the footprint travels, but
        # the type says what the file is, which is what the promo rule reads.
        rt = it.get("runtimeSeconds")
        try:
            rt = int(rt)
        except (TypeError, ValueError):
            rt = None
        if (fp and isinstance(fp.get("runtime"), int) and fp["runtime"] >= 60 and rt
                and rt < fp["runtime"] * 60 * 0.5 and ct in ("feature-film", "short-film", "silent-film")):
            it["contentType"] = "excerpt"
            stats["anchor_excerpt_typed"] += 1
        if fp and isinstance(fp.get("imdbVotes"), int) and not isinstance(it.get("imdbVotes"), int):
            it["imdbVotes"] = fp["imdbVotes"]
            it["footprintSource"] = "cast-anchored"
            it["anchorImdbID"] = fp.get("imdbID")
            stats["footprint_from_cast_anchor"] += 1

        # Titles judged by hand during the 2026-09 review — an uploader's
        # brand, cast and format tags ("Bill Sprague Collection : Queen
        # Kelly-Gloria Swanson 1928-29", "REBECCA OF SUNNYBROOK FARM Mary
        # Pickford") that the cleaning chain cannot separate from a name.
        # Applied after the chain, so the table has the last word.
        ft = title_fixes.get(it.get("archiveID"))
        if ft and it.get("title") != ft:
            it["title"] = ft
            it["titleSource"] = "agent-reviewed"
            stats["title_corrected"] += 1

        # Types judged by hand: a collection rule cannot know that FedFlix's
        # copy of The Great Train Robbery (filed under news and public affairs)
        # is a narrative film, not a newsreel.
        # A summary a person found describing ANOTHER work (a same-titled
        # Wikipedia article: the Terrytoons cartoon "Romance" wore the Garbo
        # film's). Dropped every build, or the title lookup puts it back.
        if it.get("archiveID") in _load_synopsis_rejects() and it.get("synopsis") \
                and it.get("synopsisSource") != "agent-reviewed":
            it["synopsis"] = None
            it["synopsisSource"] = None
            stats["synopsis_rejected"] += 1

        df = _load_director_corrections().get(it.get("archiveID"))
        if df and it.get("director") != df:
            it["director"] = df
            it["directorSource"] = "agent-reviewed"
            stats["director_corrected"] += 1

        tf = _load_type_corrections().get(it.get("archiveID"))
        if tf and it.get("contentType") != tf:
            it["contentTypeWas"] = it.get("contentType")
            it["contentType"] = tf
            it["contentTypeSource"] = "agent-reviewed"
            stats["type_corrected"] += 1

        fy = year_fixes.get(it.get("archiveID"), False)
        if fy is not False and it.get("year") != fy:
            # A null in the table: the year is known to be WRONG and the right
            # one is not known ("The White House Story", early 1960s by its own
            # description, dated 1897; a 2000s USDA wildfire video dated 1929).
            # No year beats a false one; the silent-film type it earned goes too.
            it["year"] = fy
            it["decade"] = decade_of(fy) if fy else None
            it["yearSource"] = "agent-reviewed"
            if fy is None:
                it["isSilentFilm"] = False
                if it.get("contentType") == "silent-film":
                    it["contentType"] = "short-film" if (it.get("runtimeSeconds") or 0) and int(it.get("runtimeSeconds") or 0) < 2400 else "feature-film"
            stats["year_corrected"] += 1

        for field in ("backdropURL", "posterURL"):
            url = it.get(field)
            right = IR.allowed(image_rejects, url, it.get("archiveID"), it.get("tmdbID"))
            if right != url:
                it[field] = right
                if field == "posterURL":
                    it["hasRealArtwork"] = bool(right)
                    it["artworkSource"] = "tmdb" if right else "archive"
                stats["image_rejected"] += 1

        # 0z) FILL A MISSING YEAR from the item's own naming. source_year() is
        # the vetted extractor already used to CORRECT wrong matches (paren years
        # win; resolution tokens like 720p/1920x1080 are stripped first) — it was
        # simply never applied when the year was absent rather than wrong.
        # Recovers ~450 items. Deliberately NOT sourced from the Archive `date`
        # field: that is usually the UPLOAD date, not the release year (measured:
        # 30/30 no-year items had a date, but e.g. `ThePink.Panther1963` reports
        # 2015 for a 1963 film). Stamping a modern year would corrupt decade
        # browse AND could push a PD title into the rights audit's post-1978
        # bucket, hiding it.
        if not isinstance(it.get("year"), int) or (it.get("year") or 0) <= 0:
            sy = source_year(it)
            if sy is not None and 1888 <= sy <= CURRENT_YEAR:
                it["year"] = sy
                it["decade"] = decade_of(sy)
                it["yearSource"] = "source_naming"
                stats["year_filled"] += 1

        # 0y) FORM vs RUNTIME: a "feature film" that is actually 12 minutes is
        # mis-categorised — the owner's "wrong category". Only acts on a
        # FILE-VERIFIED duration (fileRuntimeSeconds, written by check_liveness
        # from archive.org's own per-derivative length), never on a runtime that
        # came from an external match, since that is exactly the value that can
        # describe a different cut or a different film. 40 min is the Academy
        # short-film boundary. Measured on the live catalog: 520 items, e.g.
        # "Malice in the Palace" (15m Stooges short), "The Battle Of Midway"
        # (18m), "Hemp for Victory" (13m) — all typed feature-film.
        #
        # Deliberately ONE-DIRECTIONAL (feature -> short only). The reverse is
        # not safe: a short-film item whose file is long is usually a compilation
        # reel of several shorts, which is not a feature.
        if it.get("contentType") == "feature-film":
            fr = it.get("fileRuntimeSeconds")
            if isinstance(fr, int) and 60 <= fr < 2400:
                it["contentType"] = "short-film"
                it["contentTypeWas"] = "feature-film"
                it["contentTypeSource"] = "file_runtime"
                stats["contenttype_short"] += 1

        # 0x) DOCUMENTARY PRECISION (owner 2026-07-19: "fix documentary so that
        # everything that is in that category actually belongs there"). An item
        # typed `documentary` whose own genres say otherwise is mis-categorised
        # — measured: Fantasia (Animation/Family/Fantasy) and Morgan the
        # Bushranger (Western) were 2 of the 8 members. Re-type from the genres
        # the item actually carries.
        #
        # Only fires when the item HAS genres and none of them is Documentary,
        # so an unenriched item (no genres) is never re-typed on absence of
        # evidence.
        if it.get("contentType") == "documentary":
            gs = {g for g in (it.get("genres") or []) if g}
            if gs and "Documentary" not in gs:
                if "Animation" in gs:
                    it["contentType"] = "animation"
                else:
                    rt = it.get("fileRuntimeSeconds") or it.get("runtimeSeconds") or 0
                    it["contentType"] = "short-film" if 0 < rt < 2400 else "feature-film"
                it["contentTypeWas"] = "documentary"
                it["contentTypeSource"] = "genres"
                stats["documentary_retyped"] += 1

        # Retitle year-only PD-animation compilation reels (#7).
        m = _PD_ANIM.match(it.get("archiveID") or "")
        if m and _NUMERIC_TITLE.match((it.get("title") or "").strip()):
            yr = int(m.group(1))
            it["title"] = f"Public Domain Animation ({yr})"
            it["year"] = yr
            it["decade"] = decade_of(yr)
            it["contentType"] = "animation"
            if "Animation" not in (it.get("genres") or []):
                it.setdefault("genres", []).append("Animation")
            stats["pd_anim_retitled"] += 1
            continue

        # 0a) PD-ANIMATION COMPILATION posters (#4): a year-compilation reel can't
        # have a single-film poster — strip any designed artwork so it falls back
        # to its own Archive frame.
        if _PD_ANIM_ANY.search(it.get("archiveID") or "") \
                and (it.get("artworkSource") or "").lower() not in ("", "archive"):
            it["posterURL"] = None
            it["backdropURL"] = None
            it["hasRealArtwork"] = False
            it["artworkSource"] = "archive"
            stats["pd_anim_poster_cleared"] += 1
        # ...nor a single film's identity: nine year-reels carried TMDb ids
        # whose credits were Chinese generals (聂荣臻, 杨成武) and Mao Zedong.
        # With the ids gone the residue strip below removes those credits.
        if _PD_ANIM_ANY.search(it.get("archiveID") or "") and (it.get("tmdbID") or it.get("imdbID")):
            it["tmdbID"] = None
            it["imdbID"] = None
            it["matchVerdict"] = "cleared_pd_anim_compilation"
            it["matchVerified"] = True
            stats["pd_anim_match_cleared"] += 1

        # 0b0) A TELEVISION item wearing an UNVERIFIED film match whose title
        # shares no word with the item's own: "The Betty White Show" wore
        # Planet of the Apes, "The Price Is Right" Katyi, "The Betty Hutton
        # Show" Xanadu, "The Johnny Carson Show" McLintock!, three Armstrong
        # Circle Theatres War and Peace. The verifier had said "unverifiable"
        # and the poster stayed. An alternate title is a FILM phenomenon (The
        # Phantom Fiend / The Lodger); a broadcast episode has no aka, so the
        # disagreement is the evidence. Measured 2026-09-17: 17 of 144.
        if (ct in ("tv-special", "tv-episode") and it.get("tmdbID")
                and it.get("matchVerdict") in ("unverifiable", None) and it.get("canonicalTitle")
                and not (_title_words(it.get("title")) & _title_words(it["canonicalTitle"]))):
            _clear_wrong_artwork(it, None)
            it["matchVerdict"] = "cleared_tv_title_disagrees"
            it["matchVerified"] = True
            strip_unanchored_tmdb_residue(it)
            stats["tv_wrong_film_match_cleared"] += 1

        # 0b1) An UNVERIFIED match whose film is more than ten years from the
        # item's own year is the wrong film: "The Early Worm Gets the Bird"
        # (1940, in the id) wore a 1969 "Early Bird Gets the Worm"; a 2007
        # "The Big Bang" wore The Big Boss (1971). A re-release date is a
        # few years off (Nosferatu dated 1929), never ten. Measured 2026-09-17:
        # 16 visible with any gap over three, 4 over ten, all four wrong.
        if it.get("tmdbID") and it.get("matchVerdict") == "unverifiable" and isinstance(it.get("year"), int):
            fy = (_verify_cache().get(str(it["tmdbID"])) or {}).get("year")
            if isinstance(fy, int) and abs(fy - it["year"]) > 10:
                _clear_wrong_artwork(it, None)
                it["matchVerdict"] = "cleared_year_far"
                it["matchVerified"] = True
                strip_unanchored_tmdb_residue(it)
                stats["far_year_match_cleared"] += 1

        # 0b2) A match whose film's runtime the file cannot be, and whose
        # titles the item does not carry (see runtime_contradicts_match).
        # 0b1) A match a person has named wrong, with the reason, in
        # shared/editorial/match_rejects.json (the runtime rule cannot see a
        # match whose film runtime the OMDb cache lacks: "Women @ NASA", a
        # 4-minute NASA short, wore the 2021 horror film "Women").
        if it.get("archiveID") in _load_match_rejects() and (it.get("imdbID") or it.get("tmdbID")):
            _clear_wrong_artwork(it, None)
            it["matchVerdict"] = "cleared_editorial"
            it["matchVerified"] = True
            # Judged modern as well (likely_modern.json), or re-dated by hand
            # (year_corrections.json): the match was another film, so its year,
            # director, cast and QID go too. Other entries may be old shorts
            # with a year of their own.
            if it.get("archiveID") in _load_likely_modern() or it.get("archiveID") in year_fixes:
                strip_named_wrong_film(it)
            strip_unanchored_tmdb_residue(it)
            stats["editorial_match_cleared"] += 1

        # SermonIndex is recordings of preachers: "A Final Warning to the
        # Indulgent Church by Carter Conlon" wore the 1928 film The Warning.
        if (it.get("imdbID") or it.get("tmdbID")) \
                and any(str(c).lower().startswith("sermonindex") for c in it.get("collections") or []):
            _clear_wrong_artwork(it, None)
            it["matchVerdict"] = "cleared_sermon"
            it["matchVerified"] = True
            strip_named_wrong_film(it)
            strip_unanchored_tmdb_residue(it)
            stats["sermon_match_cleared"] += 1

        bm = bundle_contradicts_match(it)
        if bm:
            _clear_wrong_artwork(it, None)
            it["matchVerdict"] = "cleared_bundle_length"
            it["matchVerified"] = True
            strip_named_wrong_film(it)
            it["matchBundleConflict"] = bm
            strip_unanchored_tmdb_residue(it)
            stats["bundle_match_cleared"] += 1

        yc = yearless_match_conflict(it)
        if yc:
            clear_yearless_match(it, yc)
            stats["yearless_match_cleared"] += 1

        rc = runtime_contradicts_match(it)
        if rc:
            _clear_wrong_artwork(it, None)
            it["matchVerdict"] = "cleared_runtime"
            it["matchVerified"] = True
            it["matchRuntimeConflict"] = [int(rc[0]), int(rc[1])]
            strip_unanchored_tmdb_residue(it)
            stats["runtime_match_cleared"] += 1

        if prelinger_modern_match(it):
            _clear_wrong_artwork(it, None)
            it["matchVerdict"] = "cleared_modern"
            it["matchVerified"] = True
            strip_named_wrong_film(it)
            strip_unanchored_tmdb_residue(it)
            stats["prelinger_modern_match_cleared"] += 1

        # 0b) WRONG EXTERNAL MATCH (#3/#4): a modern TMDb/OMDb poster+year on a
        # vintage title. Clear the bad artwork + fix the year before anything
        # downstream reads it.
        wm = fix_wrong_external_matches(it)
        if wm:
            stats[f"wrong_match_{wm}"] += 1
        if fix_old_year_on_newer_upload(it):
            stats["old_year_on_newer_upload"] += 1

        # 0c) ANIMATION matched to a live-action film (#3a): clear the wrong
        # poster/genres/runtime (e.g. Popeye cartoons -> 1980 live-action film).
        if fix_animation_liveaction_match(it):
            stats["anim_liveaction_cleared"] += 1

        # 0d) UNANCHORED EXTERNAL POSTER: a designed poster (tvdb/tmdb/omdb, or a
        # TVmaze image classified `tvmaze`/`external`) adopted by a TITLE-ONLY
        # match with zero corroboration — no imdbID, no tmdbID, AND no year — is
        # as likely wrong as right (the yearless 1979 "The Swap" pulled a modern
        # Disney film's poster; the One Step Beyond episode "The Devil's Laughter"
        # pulled a foreign film's TVmaze poster). Strip the POSTER ONLY so it
        # falls back to a real Archive frame / generated cover; keep the synopsis
        # + cast (those were often sourced correctly from elsewhere). The TVDB
        # movie enricher refuses yearless matches, so this is durable.
        if (it.get("artworkSource") or "").lower() in ("tvdb", "tmdb", "omdb", "tvmaze", "external") \
                and it.get("posterURL") \
                and not it.get("imdbID") and not it.get("tmdbID") \
                and it.get("year") is None:
            it["posterURL"] = None
            it["backdropURL"] = None
            it["hasRealArtwork"] = False
            it["artworkSource"] = "archive"
            stats["unanchored_poster_cleared"] += 1

        # 0e) DEAD POSTER RESTORED: validate_posters demotes a 404'd poster
        # (posterDead=True, hasRealArtwork=False), but an enricher run afterward
        # (omdb apply_rich keys off the cache and only refuses DESIGNED sources,
        # not the "archive" fallback) RE-APPLIES the exact dead URL with
        # hasRealArtwork=True — so 2,090 dead omdb posters were leading Home. Any
        # build, re-demote an item whose current posterURL is the known-dead one:
        # drop it so the #8 artwork floor falls back to the Archive thumbnail and
        # the designed-art Home gate skips it. (omdb_lib.apply_rich now also
        # refuses the dead URL at the source; this is the cross-tool backstop.)
        if it.get("posterDead") and it.get("posterURL") \
                and it.get("posterURL") == it.get("posterDeadURL"):
            it["posterURL"] = None
            it["backdropURL"] = None
            it["hasRealArtwork"] = False
            it["artworkSource"] = "archive"
            stats["dead_poster_redemoted"] += 1

        # 0f) KNOCK-OFF STUDIO matched to the MAJOR film of the same name: a title naming a
        # PD-cartoon knock-off label (Bevanfield, Foxbridge, Burbank/Golden Films…) can only
        # be that knock-off, never the Disney/major work a title search resolves to. Clear the
        # whole wrong external identity (ids/poster/synopsis via _clear_wrong_artwork, plus the
        # leftover director/rating/votes). Self-heals each build even if a title-matcher re-adds
        # it. Keep the Archive year (don't trust the matched film's).
        if _KNOCKOFF_LABEL.search(it.get("title") or "") \
                and (it.get("imdbID") or it.get("tmdbID")
                     or (it.get("artworkSource") or "").lower() in ("tmdb", "omdb")):
            _clear_wrong_artwork(it, None)
            it["director"] = None
            it["imdbRating"] = None
            it["imdbVotes"] = None
            stats["knockoff_match_cleared"] += 1

        # 0g) SHORT-FILM matched to a MAJOR THEATRICAL FEATURE: an Archive item classified
        # short-film but matched to a film with blockbuster vote counts is an abridged excerpt
        # of that feature, NOT the feature — it was title-matched and wrongly inherited the
        # feature's poster/identity (the 25-min educational "Twelve Angry Men" carried the
        # 981k-vote 1957 feature's art on Home). A genuine short has its OWN low-vote IMDb entry,
        # so high votes on a short = a wrong match. Clear the wrong identity → no designed poster
        # → drops off Home, but stays browsable (it may be a real PD educational short).
        # (Promotional types — trailer/clip/teaser/featurette — are HIDDEN by audit_rights
        # 'copyrighted_trailer' instead; don't clear their votes here or that vote-gated hide
        # can't fire.)
        if it.get("contentType") == "short-film" \
                and (it.get("imdbVotes") or 0) >= 150000 \
                and (it.get("imdbID") or it.get("tmdbID")):
            _clear_wrong_artwork(it, None)
            it["director"] = None
            it["imdbRating"] = None
            it["imdbVotes"] = None
            stats["short_of_feature_cleared"] += 1

        # 0h) What a cleared match filled and nothing independent verifies
        # (scrub_cleared_match): its year, director, genres, and the type the
        # borrowed year gave it.
        for f in scrub_cleared_match(it, siblings=siblings):
            stats[f"scrubbed_{f}"] += 1

        y = it.get("year")
        ty = title_year(it)

        # 1) YEAR — only OVERRIDE when the stored year is implausible (the
        # upload-date leak: missing, in the future, or a 2020+ value on an item
        # whose title carries a pre-2020 release year). Deliberately do NOT
        # "correct" merely-disagreeing years — a film TITLED with a year
        # ("2001: A Space Odyssey", "1917") would be wrecked by that.
        new_y = y
        if ty is not None and (y is None or y > CURRENT_YEAR or
                               (y > 2019 and ty <= 2019)):
            new_y = ty
            stats["year_from_title"] += 1
        elif y is not None and y > CURRENT_YEAR:
            new_y = None
            stats["year_nulled_future"] += 1
        elif ct == "silent-film" and y is not None and y > SILENT_MAX and ty is None:
            if it.get("yearSource") == "agent-reviewed":
                # A person dated it (year_corrections.json): the TYPE is what
                # is wrong. Oliver Twist 1933, Svengali 1931 and Viy 1967 are
                # sound films typed silent, and this rule wiped the corrected
                # year every build.
                rt = int(it.get("runtimeSeconds") or 0)
                it["contentType"] = "short-film" if rt and rt < 2400 else "feature-film"
                it["isSilentFilm"] = False
                stats["silent_retyped_hand_year"] += 1
            else:
                new_y = None
                stats["year_nulled_silent"] += 1
        if new_y != y:
            it["year"] = new_y
            it["decade"] = decade_of(new_y)
            it["isSilentFilm"] = bool(new_y and new_y < SILENT_CUTOFF)
            y = new_y

        # 2) SILENT vs SOUND (by corrected year)
        if y is not None:
            if y < SILENT_CUTOFF and ct in ("feature-film", "short-film"):
                it["contentType"] = "silent-film"; it["isSilentFilm"] = True
                stats["to_silent"] += 1
            elif ct == "silent-film" and y >= SILENT_MAX:
                it["contentType"] = "feature-film"; it["isSilentFilm"] = False
                stats["silent_demoted"] += 1

        # 3) ANIMATION (hard signal only)
        if it.get("contentType") in ("feature-film", "silent-film", "short-film") \
                and has_animation_signal(it):
            it["contentType"] = "animation"
            stats["to_animation"] += 1

        # 3b) MISLABELED TV EPISODE (#18): a movie-typed item with a hard SxE
        # marker is an episode — move it off the movie shelves to tv-special so it
        # routes to the TV tab. (Full season placement is the canonical TV
        # pipeline's job — see #18b; this stops the "episode shows as a film" bug.)
        if it.get("contentType") in _MOVIE_TYPES_FOR_TV and looks_like_episode(it):
            it["contentType"] = "tv-special"
            it["isSilentFilm"] = False
            stats["episode_to_tv_special"] += 1

        # 4) ADULT
        if not it.get("isAdult") and is_adult_signal(it):
            it["isAdult"] = True
            stats["adult_flagged"] += 1
        if normalize_director(it):
            stats["director_normalized"] += 1
        if strip_orphan_match_residue(it):
            stats["match_residue_stripped"] = stats.get("match_residue_stripped", 0) + 1
        if strip_cleared_match_residue(it):
            stats["cleared_match_residue"] = stats.get("cleared_match_residue", 0) + 1
        if it.get("archiveID") not in title_anchored and strip_unanchored_tmdb_residue(it):
            stats["unanchored_tmdb_residue"] += 1

        # 5a) A subject-derived Family tag the map no longer vouches for
        # (the word was in the TITLE, not a subject) comes off. Only where no
        # external match could have set it.
        # Only Family is DROPPED retroactively: every unvouched Family was a
        # home movie or a title word. Western / Musical / Romance are
        # subject-only for NEW fills, but an existing tag may be a cleared
        # match's correct genre (Gone with the West, Joshua) — left alone.
        if ("Family" in (it.get("genres") or [])
                and not any(it.get(k) for k in ("imdbID", "tmdbID", "tvmazeID", "tvdbID"))
                and (it.get("metaSource") or "") not in ("tmdb", "omdb")
                and "Family" not in genres_from_subjects(it)):
            it["genres"] = [g for g in it["genres"] if g != "Family"]
            stats["subject_only_genre_dropped"] += 1
        # ...and a tag that rested on a title-blind word alone ("Adventures
        # of" -> Action). A cleared match's own genre is not in that set and
        # stays.
        if (it.get("genres") and not any(it.get(k) for k in ("imdbID", "tmdbID", "tvmazeID", "tvdbID"))
                and (it.get("metaSource") or "") not in ("tmdb", "omdb")):
            blind = _genres_title_blind_only(it) & set(it["genres"])
            if blind:
                it["genres"] = [g for g in it["genres"] if g not in blind]
                stats["title_blind_genre_dropped"] += 1

        # 5) GENRES from subjects (Track B): fill empty genres with no network.
        if not it.get("genres"):
            g = genres_from_subjects(it)
            if g:
                it["genres"] = g
                stats["genres_from_subject"] += 1

        # 5b) GENRE VOCAB: collapse Wikidata "-film" variants to the canonical
        # browse vocabulary so genre filters/shelves stop fragmenting.
        if normalize_genres(it):
            stats["genres_normalized"] += 1

        # 6) RIGHTS: prove public-domain for gov collections / PD-by-age so the
        # Home rights gate stops excluding legitimate PD titles.
        r = infer_rights(it)
        if r:
            it["rightsStatus"] = r
            stats["rights_inferred_pd"] += 1

        # 7) TEXT SANITIZATION (Tier 1): clean the free-text fields users read.
        sy = _guarded(sanitize_synopsis, it, stats)
        if sy:
            stats[f"synopsis_{sy}"] += 1
        if _guarded(sanitize_title, it, stats):
            stats["title_cleaned"] += 1

        # 8) ARTWORK FLOOR (#13): every Archive item should show at least its
        # Archive thumbnail rather than a procedural placeholder. When no poster
        # exists (incl. titles whose wrong match was just cleared by #20/#75),
        # point at the deterministic services/img thumbnail. hasRealArtwork stays
        # false — designed art (TMDb/Commons) still wins and outranks this floor.
        # loc: items use a different host, so skip them. Frame-extracted, face-
        # scored covers (the fancy version) need a macOS+video pipeline -> #13b.
        aid = it.get("archiveID") or ""
        if not it.get("posterURL") and aid and not aid.startswith("loc:"):
            it["posterURL"] = f"https://archive.org/services/img/{aid}"
            if not it.get("artworkSource"):
                it["artworkSource"] = "archive"
            stats["archive_thumb_filled"] += 1

    # Universal ADULT pass: the loop above skips tv-series + non-movie types, but
    # a series CARD (e.g. "Playboy After Dark") must be flagged so the mature
    # filter hides it from the TV tab too. Cheap re-check of everything; items the
    # loop already flagged short-circuit on `not it.get("isAdult")`.
    for it in items:
        if not it.get("isAdult") and is_adult_signal(it):
            it["isAdult"] = True
            stats["adult_flagged"] += 1

    # Universal TITLE pass: the main loop only sanitizes MOVIE_TYPES, but every OTHER
    # display type shows its title too — tv-series / tv-special / trailer / commercial
    # ("Checkmate: The Human Touch (1961)", "One Flew Over the Cuckoo's Nest (1975)"
    # trailer). sanitize_title is conservative + idempotent, so this only cleans artifacts.
    for it in items:
        if it.get("contentType") not in MOVIE_TYPES and _guarded(sanitize_title, it, stats):
            stats["other_title_cleaned"] += 1

    _drop_stale_year_markers()
    exclude_hate_propaganda(items, stats)
    exclude_slur_titles(items, stats)
    exclude_racist_films(items, stats)
    flag_propaganda(items, stats)
    exclude_not_films(items, stats)
    exclude_audio_tracks(items, stats)
    exclude_takedowns(items, stats)
    exclude_sources_of_claimed_series(items, stats)
    refilter_reviews(items, stats)
    stamp_reviewed_provenance(items, stats)
    # After the year/runtime rules above have settled — flag_trailers reads both.
    flag_trailers(items, stats)
    # ...then give a real type back to whatever it did NOT judge a trailer.
    restore_mistyped_trailers(items, stats)
    encode_download_urls(items, stats)
    retype_seriesless_series(items, stats)
    apply_series_years(items, stats)
    clear_impossible_film_years(items, stats)
    clear_impossible_tv_years(items, stats)
    fix_artwork_flag(items, stats)
    return stats


# --- The artwork flag must describe the POSTER, not the attempt --------------
def fix_artwork_flag(items, stats):
    """`hasRealArtwork` claims designed art while the poster is an Archive
    auto-thumbnail.

    Home and Browse sort designed-art-first, and the Classic TV grid GATES on
    this flag, so an item that claims designed art jumps ahead of items that
    actually have it. Measured: 43 series cards whose TVmaze lookup found no
    poster still carry `artworkSource="tvmaze"` and `hasRealArtwork=1` over an
    `archive.org/services/img/` thumbnail — and 1,230 of their episodes inherit
    it, so the whole TV tab is ordered by a claim rather than by the art.

    The flag should describe what the poster IS. A `services/img` URL is the
    Archive's generated thumbnail by definition, whatever source was attempted.

    Generated frame covers (Decision 023) are DESIGNED and must keep the flag:
    they live on `archive.org/download/archivewatch-covers/`, a different path,
    so this test cannot reach them. Verified on the live catalog — 11,508
    generated covers, all flagged, none matching `services/img`.
    """
    fixed = 0
    for it in items:
        p = it.get("posterURL") or ""
        if "services/img" not in p:
            continue
        if not it.get("hasRealArtwork") and (it.get("artworkSource") or "") == "archive":
            continue
        it["hasRealArtwork"] = False
        it["artworkSource"] = "archive"
        fixed += 1
    if fixed:
        stats["artwork_flag_corrected"] = fixed
    return fixed


# --- A television programme cannot predate television -----------------------
_TV_TYPES = ("tv-special", "tv-episode", "tv-series")
_FIRST_TELEVISION_YEAR = 1928        # first experimental broadcasts; regular service 1936
_FIRST_FILM_YEAR = 1888              # Roundhay Garden Scene


def apply_series_years(items, stats):
    """Decision 178. A series card is rebuilt from its spine, so the year found for
    it (tools/enrich_series_years.py, or a person) is put on here, every build."""
    p = REPO / "shared/editorial/series_years.json"
    table = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}
    for it in items:
        if not str(it.get("archiveID") or "").startswith("series:"):
            continue
        e = table.get(it.get("seriesID")) or {}
        y = e.get("year")
        if not y:
            continue
        reviewed = e.get("how") == "reviewed"
        if it.get("year") != y:
            stats["series_years_applied"] += 1
        it["year"] = y
        it["decade"] = y // 10 * 10
        if e.get("yearEnd"):
            it["yearEnd"] = e["yearEnd"]
        it["yearSource"] = "agent-reviewed" if reviewed else "series-evidence"
        if e.get("source"):
            it["yearEvidence"] = e["source"]
        # A card is built with no collections, so a government work reads as an
        # unlicensed modern one until the entry says whose it is.
        if e.get("collections"):
            it["collections"] = e["collections"]


def untag_hearings_as_ads(items, stats):
    """A congressional hearing about commercial anything matched the commercial
    sweep's title search and was tagged `aw_commercials`, so it showed as a
    vintage commercial."""
    for it in items:
        cl = it.get("collections") or []
        if "us_congress" not in cl or "aw_commercials" not in cl:
            continue
        it["collections"] = [c for c in cl if c != "aw_commercials"]
        if it.get("contentType") == "commercial":
            it["contentType"] = _content_type.classify(
                it["collections"], it.get("subjects") or [], it.get("runtimeSeconds"), it.get("year"))
        stats["hearings_untagged_as_commercials"] += 1


def clear_impossible_film_years(items, stats):
    """A date before film existed is an uploader's placeholder, and it passed as
    public domain by age: Brother Elias's lecture series read 1801."""
    for it in items:
        y = it.get("year")
        if isinstance(y, int) and y < _FIRST_FILM_YEAR:
            it["yearWas"] = y
            it["year"] = None
            it["decade"] = None
            it["yearSource"] = None
            stats["impossible_film_years_cleared"] += 1



def clear_impossible_tv_years(items, stats):
    """Clear a year that television had not been invented for yet.

    Seen on the owner's Apple TV: the 1950s Television shelf displayed "The
    Highlander 1899". It is an episode of The Adventures of Robin Hood (1955)
    whose episode title collided with an old film, so the matcher took the film
    and its year — Decision 026's wrong-match class, arriving on a TV shelf.
    Others in the same shelf are simply garbage defaults (a run of 1924s on
    items whose own titles say 1994 and 2016).

    The year is CLEARED, not corrected. What the evidence supports is that 1899
    is wrong, not what the right year is, and a card showing no year reads as
    unknown while a card showing 1899 reads as a fact. Guessing would be the
    wrong-match failure repeated in the opposite direction. `yearWas` keeps the
    original so a later pass with real evidence can re-resolve it.

    NOT extended to films: a film CAN be from 1899. The rule holds only because
    a television programme cannot be.
    """
    fixed = cleared_art = cleared_ids = 0
    for it in items:
        if it.get("contentType") not in _TV_TYPES:
            continue
        y = it.get("year")
        if not isinstance(y, int) or y >= _FIRST_TELEVISION_YEAR:
            continue
        # A silent serial is filed as a series and is not television.
        if it.get("yearSource") == "agent-reviewed" and str(it.get("archiveID") or "").startswith("series:"):
            continue
        if it.get("yearSource") == "agent-reviewed":
            # A person dated it before television existed, so the TV TYPE is
            # the error, not the year: Ravished Armenia (1919) was typed
            # tv-special, lost its year here and was then hidden as undated.
            rt = int(it.get("runtimeSeconds") or 0)
            it["contentType"] = ("silent-film" if y < SILENT_CUTOFF else
                                 "short-film" if rt and rt < 2400 else "feature-film")
            it["isSilentFilm"] = y < SILENT_CUTOFF
            continue
        it["yearWas"] = y
        # The POSTER came from the same match as the impossible year, so it is
        # no more trustworthy — seen on the device: a 1950s game show wearing
        # the poster of the 2012 anime "Another", and "Hey Duggee Series 1"
        # carrying a 1923 imdb id. Decision 026's helper already clears the
        # artwork AND the external ids together, and it must be used here: the
        # ids alone would let the next enrichment run re-fetch the same wrong
        # poster. Only where an external match actually supplied the art —
        # an Archive thumbnail or a generated cover is the item's own frame and
        # is innocent of the match.
        if (it.get("artworkSource") or "") in ("tmdb", "tvdb", "omdb", "external",
                                               "tvmaze", "fanart"):
            _clear_wrong_artwork(it, None)
            cleared_art += 1
        elif it.get("imdbID") or it.get("tmdbID"):
            # No external ARTWORK, but still the wrong IDENTITY. Leaving the id
            # is not harmless: the next enrichment cron re-fetches from it and
            # the wrong poster arrives tomorrow. 152 items were in exactly this
            # state after the first pass, which only cleared items whose art had
            # already come from the match.
            it["imdbID"] = None
            it["tmdbID"] = None
            cleared_ids += 1
        it["year"] = None
        it["decade"] = None
        fixed += 1
    if fixed:
        stats["impossible_tv_years_cleared"] = fixed
    if cleared_art:
        stats["impossible_tv_artwork_cleared"] = cleared_art
    if cleared_ids:
        stats["impossible_tv_ids_cleared"] = cleared_ids
    return fixed


# --- A series card never owns a video --------------------------------------
def retype_seriesless_series(items, stats):
    """A `tv-series` item that carries its OWN downloadURL is a contradiction.

    Real series cards are SYNTHESIZED from a spine (Decision 016): their id is
    `series:<slug>` and they hold no video, because the video lives on their
    episodes. An item typed `tv-series` that does have a video is therefore a
    single programme the old filename-clustering mislabelled — and the app routes
    a `tv-series` card to SeriesDetail, which finds no episodes and shows an
    empty page. The film plays perfectly and cannot be reached: exactly the
    "everything visible should play" complaint, arriving as a dead end rather
    than an error.

    Measured on the live catalog: 291 spine cards, none with a video; 3 items
    with one — 26 Men "Dead Man in Tucson", Checkmate "The Human Touch",
    Ironside Season 7, all 26-49 minutes and all verified playable. The
    separation is total, so the test needs nothing cleverer than the
    contradiction itself.

    They are retyped to `tv-special`, which Decision 036 puts on the TV tab's
    TV Specials grid and keeps out of Movies. Reversible via `contentTypeWas`.

    VERIFIED OUTCOME, better than the intent: once they stop claiming to be
    series, the spines claim them — all three landed as `tv-episode` (26 Men
    S1E8, Checkmate S1E15, Ironside S7E4), each playable, each with a Detail
    page linking back to a browsable series card. Being typed `tv-series` was
    what kept them OUT of the episode path in the first place, so the rule
    returns them to the spine that already owned them rather than stranding
    them as one-offs. `tv-special` remains the landing place for a stray with
    no spine.
    """
    fixed = 0
    for it in items:
        if it.get("contentType") != "tv-series" or not it.get("downloadURL"):
            continue
        if it.get("seriesID"):
            continue                      # belongs to a spine; not a stray card
        it["contentTypeWas"] = it.get("contentType")
        it["contentType"] = "tv-special"
        fixed += 1
    if fixed:
        stats["seriesless_series_retyped"] = fixed
    return fixed


# --- Percent-encode downloadURLs ------------------------------------------
# archive.org filenames routinely contain spaces, parentheses, and commas
# ("Ladies in Retirement (1941, USA) - Film Noir Full Movie.mp4"). A downloadURL
# baked with those RAW characters is not a valid URL: the app's URL(string:)
# rejects it (or the request 400s), so the title "does not play" — while the
# liveness probe marked it playable because Python `requests` silently
# percent-encodes before sending, so it verified a DIFFERENT (encoded) URL than
# the one the app actually uses. Measured 2026-07-20: 9,821 items marked
# playable had raw-space URLs. Encoding the stored URL makes it exactly what the
# probe already verified, so it plays.
_UNSAFE_URL = re.compile(r"[ \"<>\\^`{|}]")  # chars that are invalid in a bare URL


_URL_HOST = re.compile(r"^(https?://[^/]+)(/.*)$", re.I)


def encode_download_urls(items, stats):
    from urllib.parse import quote
    for it in items:
        url = it.get("downloadURL")
        if not url or not _UNSAFE_URL.search(url):
            continue
        m = _URL_HOST.match(url)
        if not m:
            continue
        host, path = m.groups()
        # Encode EVERYTHING after the host as the path. `safe="/%"` keeps path
        # separators and existing %XX escapes (no double-encoding) but encodes
        # spaces, parens, commas — AND a literal `#`/`?` in the filename (the
        # DeOldify restorations have `#` in their names; urlsplit would wrongly
        # treat it as a fragment and leave the tail unencoded).
        fixed = host + quote(path, safe="/%")
        if fixed != url:
            it["downloadURL"] = fixed
            stats["download_url_encoded"] += 1


def fix_tmdb_collisions(items, stats):
    """#20, year-independent: catch wrong matches that have a CORRECT stored year
    but the WRONG poster. When several designed items share one tmdbID, the group's
    dominant confident source_year is the real film's year; a member whose own
    confident source_year differs by >=5 is matched to the wrong film (e.g. a
    'Ghost Busters (1975)' episode wearing the 1925 'Phantom of the Opera' poster).
    Requires a clear majority (>=2 agreeing) so ambiguous 2-way splits are left
    untouched — keeps false positives low (measured: ~36 groups)."""
    from collections import defaultdict, Counter
    groups = defaultdict(list)
    for it in items:
        if it.get("contentType") == "tv-series":
            continue
        if (it.get("artworkSource") or "").lower() not in ("tmdb", "omdb"):
            continue
        t = it.get("tmdbID")
        if t:
            groups[t].append(it)
    for members in groups.values():
        if len(members) < 2:
            continue
        years = [source_year(it) for it in members]
        known = [s for s in years if s is not None]
        if len(known) < 2:
            continue
        dom, domn = Counter(known).most_common(1)[0]
        if domn < 2:                      # need a trustworthy majority year
            continue
        for it, sy in zip(members, years):
            if sy is not None and abs(sy - dom) >= 5:
                _clear_wrong_artwork(it, sy)   # sy is this item's own (correct) year
                stats["tmdb_collision_fixed"] = stats.get("tmdb_collision_fixed", 0) + 1


TV_TYPED_AS_FILM = REPO / "shared" / "editorial" / "tv_typed_as_film.json"


def retype_tv_typed_as_film(items, stats):
    """Owner, 2026-09-25: television that entered as FILM (Roots, The World at
    War, Alistair Cooke's America) is retyped as TV, so it leaves Movies and
    falls under the TV rights decision. A curated id list — a pattern caught
    Mickey Mouse "Season" compilations and educational films. Idempotent;
    removing an entry reverses it on the next run."""
    try:
        listed = json.loads(TV_TYPED_AS_FILM.read_text(encoding="utf-8")).get("items", {})
    except (OSError, ValueError):
        return
    for it in items:
        aid = it.get("archiveID")
        if aid in listed and it.get("contentType") != "tv-special":
            it["contentTypeWas"] = it.get("contentType")
            it["contentType"] = "tv-special"
            it["retypedAsTV"] = listed[aid]
            stats["retyped_tv_as_film"] += 1
        elif aid not in listed and it.get("retypedAsTV"):
            it["contentType"] = it.pop("contentTypeWas", None) or "short-film"
            it.pop("retypedAsTV", None)
            stats["retype_reversed"] += 1


_EDITORIAL_ID_TABLES = ("title_corrections", "year_corrections", "director_corrections", "type_corrections",
                        "synopsis_rejects", "match_rejects", "not_films",
                        "copyright_evidence_overrides", "likely_modern", "false_dates")


def report_unknown_editorial_ids(items):
    """An entry keyed on an id the catalog does not have does nothing, silently.
    (2026-09-29: five title fixes were keyed on ids a listing had truncated.)"""
    ids = {it.get("archiveID") for it in items}
    # An item that became a series episode (Decisions 045/167) is not a card:
    # its spine gives it TVmaze's or its own file's title, so a card-era
    # correction is dormant, not mistyped (2026-10-27: 109 such ids).
    served = set()
    for f in (REPO / "series").glob("*.json"):
        try:
            d = json.loads(f.read_text())
        except Exception:  # noqa: BLE001
            continue
        for se in d.get("seasons") or []:
            for e in se.get("episodes") or []:
                served.update(x for x in (e.get("archiveID"), e.get("sourceID"),
                                          str(e.get("archiveID") or "").split("@")[0]) if x)
    for name in _EDITORIAL_ID_TABLES:
        p = REPO / f"shared/editorial/{name}.json"
        if not p.exists():
            continue
        keys = [k for k in json.loads(p.read_text()) if not k.startswith("_") and k not in ids]
        unknown = [k for k in keys if k not in served]
        if unknown:
            print(f"::warning::{name}.json has {len(unknown)} id(s) not in the catalog: {', '.join(unknown[:5])}")
        eps = [k for k in keys if k in served]
        if eps and name == "not_films":   # never to be served: build_canonical_tv drops them
            print(f"::warning::not_films.json names {len(eps)} id(s) a series spine still serves: {', '.join(eps[:5])}")
        elif eps:
            print(f"[remediate] {name}.json: {len(eps)} id(s) are series episodes")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    # Drop personal-upload junk (#7) before remediating the rest.
    before = len(cat["items"])
    cat["items"] = [it for it in cat["items"] if not is_junk(it)]
    junk_removed = before - len(cat["items"])
    if isinstance(cat.get("stats"), dict):
        cat["stats"]["totalItems"] = len(cat["items"])
    stats = remediate(cat["items"])
    report_unknown_editorial_ids(cat["items"])
    retype_tv_typed_as_film(cat["items"], stats)
    untag_hearings_as_ads(cat["items"], stats)
    fix_tmdb_collisions(cat["items"], stats)   # #20 year-independent wrong-poster pass
    # NOT called from the build. `subtitleDead` is a marker this pass cannot
    # verify, and it is STALE for 35 of the 43 items carrying it — their files
    # answer 200 today. Acting on it offline would delete working captions.
    # Liveness belongs where the probe is: audit_dead_subtitles, which now
    # re-checks and revives.
    from bake_fallbacks import drop_misfits
    misfits = drop_misfits(cat["items"])
    if misfits:
        print(f"[remediate] fallback copies that were not the film's length, cleared: {misfits}")
    langfix = fix_autogenerated_caption_language(cat["items"])
    if langfix:
        stats["autogenerated_caption_lang_fixed"] = langfix
    asr, hls = drop_asr_captions(cat["items"])   # hallucinated archive.org ASR captions (039b)
    if asr:
        stats["asr_captions_dropped"] = asr
    if hls:
        stats["orphan_subtitleHLS_cleared"] = hls
    denied = drop_denylisted_subtitles(cat["items"])   # laundered-ASR provider tracks
    if denied:
        stats["denylisted_subtitles_dropped"] = denied
    wrong_subs = drop_wrong_film_subtitles(cat["items"])
    if wrong_subs:
        stats["wrong_film_subtitles_dropped"] = wrong_subs
    stats["junk_removed"] = junk_removed
    print("[remediate] " + (", ".join(f"{k}={v}" for k, v in sorted(stats.items())) or "no changes"))
    if not args.dry_run:
        CATALOG.write_text(json.dumps(cat, ensure_ascii=False), encoding="utf-8")
        print(f"[remediate] wrote {CATALOG.name}")
    else:
        print("[remediate] dry-run, nothing written")
    return 0


if __name__ == "__main__":
    import sys
    sys.exit(main())
