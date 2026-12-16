"""One name per genre, and which labels are not genres at all.

Every platform filters on `item_genres.genre`, so a genre spelled three ways is
three filters that each show a part of it: on 2026-12-16 "Science Fiction" held
229 titles, "Sci-Fi" 218 (our own subject map wrote that one) and
"Science-Fiction" 28 (TVmaze's spelling).
"""
import re

CANON = {
    "action", "adventure", "animation", "comedy", "crime", "documentary",
    "drama", "family", "fantasy", "history", "horror", "music", "musical",
    "mystery", "romance", "science fiction", "thriller", "war", "western",
}
ALIASES = {"sci-fi": "Science Fiction", "science-fiction": "Science Fiction",
           "scifi": "Science Fiction", "film noir": "Film Noir",
           "children": "Family"}
# How a work was made or shown, which the Type filter already answers.
FORMS = {"short", "silent", "tv movie"}
NOT_THEMES = {"silent film", "silent", "silent cinema", "short film", "documentary short",
              "black and white", "color", "colorized", "cartoon", "animation",
              "ephemeral film", "film", "movie"}
_FILM_SUFFIX = re.compile(r"\s+films?$", re.I)


def canon(genre):
    """`genre` under its one name; an unknown label comes back unchanged."""
    raw = (genre or "").strip()
    low = raw.lower()
    if low in ALIASES:
        return ALIASES[low]
    base = _FILM_SUFFIX.sub("", low).strip()
    return ALIASES.get(base) or (base.title() if base in CANON else raw)


def canon_list(genres):
    out = []
    for g in genres or []:
        name = canon(g)
        if name and name not in out:
            out.append(name)
    return out


def is_form(genre):
    return _FILM_SUFFIX.sub("", (genre or "").strip().lower()).strip() in FORMS
