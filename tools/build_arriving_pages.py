#!/usr/bin/env python3
"""build_arriving_pages.py: archivewatch.org/<year>/ and a page for each film that
enters the public domain with it (WEB-DESIGN 3.2b).

Called by build_share_pages.py, so the pages are in the sitemap and dated like every
other page. Reads shared/editorial/arriving.json (build_arriving.py) and the visible
catalog. Before January 1 no page links to anything that plays, whatever the catalog
holds; from January 1, in US time, a film the catalog shows gets its Watch now.
arriving.js changes the date's own sentences on a page that was built before the day
and is read after it.
"""
from __future__ import annotations

import html
import json
import re
from datetime import date
from pathlib import Path

import build_share_pages as B
from build_arriving import same_length, upload_keys
from us_date import us_today

REPO = Path(__file__).resolve().parent.parent
LIST = REPO / "shared" / "editorial" / "arriving.json"
IMG = "https://image.tmdb.org/t/p/"
KINDS = {"feature": "Feature", "short": "Short", "cartoon": "Cartoon"}
MONTHS = ("January February March April May June July August September October November December").split()
LEAD = 8       # stills at the top of the list
MORE = 6       # films at the foot of a film's page

FOOT = """</main>
<footer>This product uses the TMDB API but is not endorsed or certified by TMDB.
<a href="/films/">All Films A&ndash;Z</a> &middot; <a href="/privacy.html">Privacy Policy</a></footer>
</body>
</html>
"""


def esc(s):
    return html.escape(str(s))


def long_date(iso):
    if len(iso) == 4:           # a film TMDb does not know: the year is what we have
        return iso
    y, m, d = iso.split("-")
    return f"{MONTHS[int(m) - 1]} {int(d)}, {y}"


def picture(path, width):
    return f"{IMG}w{width}{path}" if path else None


def playing(film, year, rows):
    """The catalog's row for this film, or None: a film of that year and that length
    with the same title, or, failing a title, the same poster. TMDb gives two of Ub
    Iwerks's cartoons one poster, so a poster alone never beats a title. A colorized
    copy answers only when there is no other."""
    names = {B.title_key(film["title"]), B.title_key(film.get("original") or ""), *film.get("called", [])} - {""}
    found = []
    for r in rows:
        rid, title, minutes = str(B.at(r, B.I_ID) or ""), str(B.at(r, B.I_TITLE) or ""), B.at(r, 17)
        if rid.startswith("series:") or B.at(r, B.I_YEAR) not in (year, int(film["date"][:4])) or not minutes \
                or not same_length(minutes, film.get("minutes")):
            continue
        named = bool(names & upload_keys(title))
        if named or (film.get("poster") and str(B.at(r, B.I_POSTER) or "").endswith(film["poster"])):
            found.append((not named, bool(re.search(r"colou?ri[sz]", f"{rid} {title}", re.I)), r))
    # The index is in order of popularity, and min keeps the first of equals.
    return min(found, key=lambda t: t[:2], default=(0, 0, None))[2]


def when(before, after, opened, tag="p", cls=""):
    """A sentence about the date. Built before the day it carries the words for after
    it, which arriving.js puts in place."""
    c = f' class="{cls}"' if cls else ""
    if opened:
        return f"<{tag}{c}>{esc(after)}</{tag}>"
    return f'<{tag}{c} data-after="{B.e(after)}">{esc(before)}</{tag}>'


def head(page, year, opens):
    return page.replace('<link rel="stylesheet" href="/share.css">',
                        '<link rel="stylesheet" href="/share.css">\n'
                        '<link rel="stylesheet" href="/arriving.css">\n'
                        '<script src="/arriving.js" defer></script>', 1).replace(
        '<html lang="en">', f'<html lang="en" data-opens="{opens}" data-year="{year}">', 1)


def build_one(**kw):
    return B.build_page(app_arg=f"{B.SITE}/", foot=FOOT, **kw)


def related(film, films):
    """Films that share a director or a leading player, best known first."""
    people = {n.strip() for n in (film.get("director") or "").split(",")} - {""}
    cast = {c[0] for c in film.get("cast", [])[:4]}
    scored = []
    for n, f in enumerate(films):
        if f is film:
            continue
        same = 2 * bool(people & {x.strip() for x in (f.get("director") or "").split(",")})
        same += len(cast & {c[0] for c in f.get("cast", [])[:4]})
        scored.append((-same, f["kind"] != film["kind"], n, f))
    return [f for *_, f in sorted(scored, key=lambda t: t[:3])[:MORE]]


def poster(f, width, w, h):
    src = picture(f.get("poster"), width)
    if src:
        return f'<img src="{src}" alt="" width="{w}" height="{h}" loading="lazy" decoding="async">'
    return f'<span class="ph" aria-hidden="true"><b>{esc(f["title"])}</b></span>'


def fold(s):
    """arriving.js folds what is typed the same way."""
    import unicodedata
    s = "".join(c for c in unicodedata.normalize("NFD", s.lower()) if not unicodedata.combining(c))
    return " ".join(re.sub(r"[^\w]+", " ", re.sub("['’]", "", s)).split())


def haystack(f):
    return fold(" ".join([f["title"], f.get("original") or "", f.get("director") or "", f.get("writer") or "",
                          " ".join(c[0] for c in f.get("cast", [])[:8]), " ".join(f.get("studios", [])),
                          " ".join(f.get("genres", []))]))


def evidence_line(f, year, sources):
    renewal = next((e for e in f["evidence"] if "renewal" in e), None)
    if renewal:
        return esc(f"{year}, renewed as {renewal['renewal']} (Catalog of Copyright Entries)" if "registered" not in renewal
                   else f"{year}, registered as {renewal['registered']} and renewed (Catalog of Copyright Entries)")
    links = [f'<a href="{B.e(sources[x["list"]]["url"])}" rel="noopener">{esc(sources[x["list"]]["name"])}</a>'
             for x in f["evidence"]]
    return f"{year}, listed by " + " and ".join(links)


def film_page(f, data, films, row, opened):
    year, opens = data["class"], data["opens"]
    url = f"{B.SITE}/{year}/{f['slug']}/"
    day = long_date(opens)
    kind = KINDS[f["kind"]]
    bits = [f["date"][:4], kind] + ([f"{f['minutes']} min"] if f.get("minutes") else [])
    bits += [f"dir. {f['director']}"] if f.get("director") else []
    out = ['<article class="ar">',
           f'<p class="back"><a href="/{year}/">Public Domain Day {opens[:4]}</a></p>', '<section class="hero">']
    art = picture(f.get("poster"), 342)
    out.append(f'<img src="{art}" alt="Poster for {B.e(f["title"])}" width="220" height="330" decoding="async">'
               if art else poster(f, 342, 220, 330))
    out.append(f"<div><h1>{esc(f['title'])}</h1>")
    if f.get("original"):
        out.append(f'<p class="aka">Also known as {esc(f["original"])}</p>')
    out.append(f'<p class="m">{esc("  ·  ".join(bits))}</p>')
    if f.get("genres"):
        out.append('<ul class="gen">' + "".join(f"<li>{esc(g)}</li>" for g in f["genres"]) + "</ul>")
    since = f"In the US public domain since {day}"
    out.append('<div class="day">')
    if row:
        out.append(f'<p class="on">{esc(since)}</p><div class="acts">'
                   f'<a class="b" href="{B.SITE}/#/item/{B.e(row[0])}">Watch now</a></div>')
    elif f.get("ready"):
        out.append(when(f"Plays here {day}", since, opened, cls="on"))
        out.append(when("That is the day it enters the US public domain.",
                        "We have a copy, and it will play here soon.", opened))
    else:
        out.append(when(f"Enters the US public domain {day}", since, opened, cls="on"))
        out.append(when("We don’t have a good copy yet. It will play here when we find one.",
                        "We’re still looking for a good copy. It will play here when we find one.", opened))
    out.append("</div></div></section>")
    if f.get("synopsis"):
        out.append(f'<h2>Synopsis</h2><p class="syn">{esc(f["synopsis"])}</p><p class="src">Synopsis from TMDb</p>')
    if f.get("backdrop"):
        out.append(f'<img class="still" src="{picture(f["backdrop"], 1280)}" alt="" width="1280" height="720" '
                   'loading="lazy" decoding="async">')
    facts = [("Director", f.get("director")), ("Writer", f.get("writer")), ("Studio", ", ".join(f.get("studios", []))),
             ("Released", long_date(f["date"])), ("Running time", f"{f['minutes']} minutes" if f.get("minutes") else None)]
    out.append("<h2>Details</h2><dl>" + "".join(f"<dt>{k}</dt><dd>{esc(v)}</dd>" for k, v in facts if v)
               + f"<dt>Copyright</dt><dd>{evidence_line(f, year, data['sources'])}</dd></dl>")
    if f.get("cast"):
        li = []
        for name, role, photo in f["cast"]:
            pic = (f'<img src="{picture(photo, 185)}" alt="" width="56" height="56" loading="lazy" decoding="async">'
                   if photo else f'<span class="ini" aria-hidden="true">{esc(name[:1])}</span>')
            li.append(f"<li>{pic}<span>{esc(name)}" + (f' <span class="m">{esc(role)}</span>' if role else "")
                      + "</span></li>")
        out.append('<h2>Cast</h2><ul class="cast">' + "".join(li) + "</ul>")
    tiles = "".join(f'<li><a href="/{year}/{r["slug"]}/">{poster(r, 185, 150, 225)}<span>{esc(r["title"])}</span></a></li>'
                    for r in related(f, films))
    out.append(f'<h2>More Films from {year}</h2><ul class="rel">{tiles}</ul></article>\n')

    state = ("Free to watch on Archive Watch." if row else since + "." if opened
             else f"Plays free on Archive Watch {day}." if f.get("ready")
             else f"Enters the US public domain {day}.")
    desc = (B.clip(f["synopsis"], 180).rstrip() + " " if f.get("synopsis") else "") + state
    ld = {"@context": "https://schema.org", "@type": "Movie", "name": f["title"], "url": url,
          "datePublished": f["date"]}
    if f.get("tmdb"):
        ld["sameAs"] = f"https://www.themoviedb.org/movie/{f['tmdb']}"
    if row:
        ld["isAccessibleForFree"] = True
        ld["potentialAction"] = {"@type": "WatchAction", "target": f"{B.SITE}/#/item/{row[0]}"}
    for key, val in (("description", f.get("synopsis") and B.clip(f["synopsis"], 500)), ("genre", f.get("genres")),
                     ("image", art), ("duration", f.get("minutes") and f"PT{f['minutes']}M")):
        if val:
            ld[key] = val
    if f.get("director"):
        ld["director"] = [{"@type": "Person", "name": n} for n in f["director"].split(", ")]
    if f.get("cast"):
        ld["actor"] = [{"@type": "Person", "name": c[0]} for c in f["cast"]]
    headline = f"{f['title']} ({f['date'][:4]})"
    image = picture(f.get("backdrop"), 1280) or picture(f.get("poster"), 500)
    return url, head(build_one(
        url=url, title_tag=f"{headline}, public domain {day} | Archive Watch", og_title=headline, desc=desc,
        image=image, wide=bool(f.get("backdrop")), og_type="video.movie", body="\n".join(out), ld=ld), year, opens)


def list_page(data, films, rows, opened):
    year, opens = data["class"], data["opens"]
    day, short = long_date(opens), f"{MONTHS[0]} 1"
    url = f"{B.SITE}/{year}/"
    name = f"Public Domain Day {opens[:4]}"
    n = len(films)
    have = [f for f in films if (rows.get(f["slug"]) if opened else f.get("ready"))]
    plays = "Playing Now" if opened else f"Playing {short}"
    # Read on the day but built before it: a copy in hand is still only promised.
    copies, rest = f"We have good copies of {len(have)} so far, and they", "The rest will follow as we find good copies."
    soon = "" if opened else ' data-after="Playing Soon"'
    out = ['<div class="ar wall">', f"<h1>{name}</h1>",
           when(f"On {day}, these {n} films from {year} enter the US public domain, free for anyone to watch and share.",
                f"These {n} films from {year} entered the US public domain on {day}, free for anyone to watch and share.",
                opened, cls="lede"),
           when(f"{copies} start playing here that day. {rest}",
                f"{copies} {'play here now' if opened else 'will play here soon'}. {rest}", opened, cls="lede")]
    lead = [f for f in have if f.get("backdrop")][:LEAD]
    if lead:
        out.append(f'<h2{soon}>{plays}</h2><ul class="stills">' + "".join(
            f'<li><a href="/{year}/{f["slug"]}/"><img src="{picture(f["backdrop"], 780)}" alt="" width="780" height="439" '
            f'loading="{"eager" if i < 2 else "lazy"}" decoding="async"><span>{esc(f["title"])}</span></a></li>'
            for i, f in enumerate(lead)) + "</ul>")
    kinds = [("", "All"), ("ready", plays), ("feature", "Features"), ("short", "Shorts"), ("cartoon", "Cartoons")]
    out.append(
        f'<h2 id="all">All {n} Films</h2>'
        '<form class="find" role="search" hidden>'
        '<input type="search" name="q" placeholder="Title or name" aria-label="Search these films" '
        'autocomplete="off" enterkeyhint="search">'
        '<select name="sort" aria-label="Sort"><option value="">Best Known</option><option value="title">Title</option>'
        f'<option value="date">{year} Release Date</option></select>'
        '<div class="chips">' + "".join(
            f'<button type="button" data-kind="{k}" aria-pressed="{"true" if not k else "false"}"{soon if k == "ready" else ""}>{esc(label)}</button>'
            for k, label in kinds) + '</div></form>'
        f'<p class="m count" role="status"></p>')
    cards = []
    for f in films:
        on = f["slug"] in rows if opened else f.get("ready")
        cards.append(
            f'<li data-kind="{f["kind"]}"{" data-ready" if on else ""} data-date="{f["date"]}" '
            f'data-title="{B.title_key(f["title"])}" data-hay="{B.e(haystack(f))}">'
            f'<a href="/{year}/{f["slug"]}/">{poster(f, 342, 200, 300)}<span class="t">{esc(f["title"])}</span>'
            f'<span class="y">{esc(f.get("director") or KINDS[f["kind"]])}</span></a></li>')
    out.append(f'<ul class="films">{"".join(cards)}</ul>')
    src = [f'<a href="{B.e(s["url"])}" rel="noopener">{esc(s["name"])}</a>' for s in data["sources"].values()]
    out.append(
        f'<h2>How We Made This List</h2><p class="syn">Every film here was released or copyrighted in {year}. Either its US copyright was '
        f'renewed, and the record is on its page, or it is on the list from {" or ".join(src)}. '
        f'Films from {year} that already play on Archive Watch are not repeated here.</p></div>\n')
    ld = {"@context": "https://schema.org", "@type": "CollectionPage", "name": name, "url": url,
          "mainEntity": {"@type": "ItemList", "numberOfItems": n, "itemListElement": [
              {"@type": "ListItem", "position": i + 1, "name": f["title"], "url": f"{url}{f['slug']}/"}
              for i, f in enumerate(films)]}}
    desc = (f"{n} films from {year} {'entered' if opened else 'enter'} the US public domain on {day}, "
            f"with {' and '.join(f['title'] for f in lead[:2])} among them. Search the full list.")
    face = next((f for f in lead), films[0])
    return url, head(build_one(
        url=url, title_tag=f"{name}: {n} Films from {year} | Archive Watch", og_title=f"{name}: {n} Films from {year}",
        desc=desc, image=picture(face.get("backdrop"), 1280), wide=True, og_type="website",
        body="\n".join(out), ld=ld), year, opens)


def build(out: Path, index_rows, today: date | None = None, source: Path = LIST) -> list:
    if not source.exists():
        return []
    data = json.loads(source.read_text(encoding="utf-8"))
    films, year = data["films"], data["class"]
    opened = (today or us_today()).isoformat() >= data["opens"]
    rows = {}
    if opened:
        years = {int(f["date"][:4]) for f in films}
        same = [r for r in index_rows if B.at(r, B.I_YEAR) in years]
        rows = {f["slug"]: r for f in films if (r := playing(f, year, same))}
    pages = [list_page(data, films, rows, opened)]
    pages += [film_page(f, data, films, rows.get(f["slug"]), opened) for f in films]
    for url, text in pages:
        d = out / url[len(B.SITE) + 1:]
        d.mkdir(parents=True, exist_ok=True)
        (d / "index.html").write_text(text, encoding="utf-8")
    # What the viewer's search reads. A film that plays is in the catalog and is found there.
    (out / "arriving.json").write_text(json.dumps({
        "class": year, "opens": data["opens"], "count": len(films),
        "films": [[f["slug"], f["title"], picture(f.get("poster"), 342), haystack(f)]
                  for f in films if f["slug"] not in rows]},
        ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"[share] /{year}/: {len(films)} films, "
          + (f"{len(rows)} playing" if opened else f"none playable before {data['opens']}"))
    return [url for url, _ in pages]
