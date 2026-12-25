#!/usr/bin/env python3
"""check_poster_titles.py: posters on the arriving page a person should look at. Mac only (Vision).

TMDb served a Daredevil poster for The Kick-Off! (Decision 206). A wrong poster seldom
says the film's name, and nobody has voted on it or given it a language. This prints the
posters where no word of the title can be read and TMDb has no votes or no language. Of
398 posters for 1931 it named 21, and the three wrong ones were among them. The other 18
were right, so it never removes one: look, and put a wrong one in image_rejects.json.
It cannot judge a backdrop, which has no words. Look at those by eye.

With --catalog it lists every picture that different visible films share, on any machine.
On 2026-12-25 that was 31: mostly box sets' covers, and some honest series posters.

  python3 tools/check_poster_titles.py [--catalog catalog.json]
"""
import concurrent.futures as cf
import difflib
import json
import re
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


def fold(s):
    s = "".join(c for c in unicodedata.normalize("NFD", s.lower()) if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]", "", s)


def names_film(text, titles):
    """True when one real word of a title is in the words read, give or take a misread letter."""
    seen = fold(text)
    for t in titles:
        every = re.findall(r"[^\W_]+", (t or "").lower())
        for w in map(fold, [w for w in every if len(w) > 2 and w not in ("the", "and", "for")] or every):
            n = len(w)
            if w and (w in seen or (n >= 5 and any(
                    difflib.SequenceMatcher(None, w, seen[i:i + n]).ratio() >= .75
                    for i in range(max(1, len(seen) - n + 1))))):
                return True
    return False


def doubtful(text, titles, language, votes):
    return not names_film(text, titles) and (not language or not votes)


def shared(items):
    """{picture: [one item per film]} where different visible films carry the same poster."""
    by = {}
    for it in items:
        url, film = it.get("posterURL") or "", it.get("imdbID") or it.get("tmdbID")
        if (film and url and not it.get("excluded") and "archive.org" not in url
                and not str(it.get("contentType")).startswith("tv")):
            by.setdefault(url.rsplit("/", 1)[-1], {}).setdefault(film, it)
    return {k: list(v.values()) for k, v in by.items() if len(v) > 1}


def main():
    if sys.argv[1:2] == ["--catalog"]:
        found = shared(json.loads(Path(sys.argv[2]).read_text())["items"])
        for v in sorted(found.values(), key=len, reverse=True):
            print(f"{len(v)}  {v[0]['posterURL']}  " + "; ".join(f"{x['title']} ({x.get('year')})" for x in v[:6]))
        return print(f"{len(found)} pictures shared by different films")
    import requests
    from build_arriving import OUT, TMDb
    api = TMDb()
    films = [f for f in json.loads(OUT.read_text())["films"] if f.get("poster") and f.get("tmdb")]
    with tempfile.TemporaryDirectory() as td:
        ocr = Path(td) / "ocr"
        subprocess.run(["swiftc", "-O", str(REPO / "tools/ScreenOCR/main.swift"), "-o", str(ocr)], check=True)

        def fetch(f):
            r = requests.get("https://image.tmdb.org/t/p/w500" + f["poster"], timeout=30)
            r.raise_for_status()
            (Path(td) / f"{f['tmdb']}.jpg").write_bytes(r.content)
            return {i["file_path"]: i for i in api.get(f"/movie/{f['tmdb']}/images")["posters"]}.get(f["poster"]) or {}

        with cf.ThreadPoolExecutor(6) as ex:
            info = list(ex.map(fetch, films))
        out = subprocess.run([str(ocr)] + [str(Path(td) / f"{f['tmdb']}.jpg") for f in films],
                             capture_output=True, text=True, check=True).stdout
    read = {Path(r["file"]).stem: " ".join(x["text"] for x in r["allText"]) for r in map(json.loads, out.splitlines())}
    look = [(f, read.get(str(f["tmdb"]), "")) for f, i in zip(films, info)
            if doubtful(read.get(str(f["tmdb"]), ""), (f["title"], f.get("original")), i.get("iso_639_1"), i.get("vote_count"))]
    print(f"{len(films)} posters, {len(look)} to look at:")
    for f, text in look:
        print(f"  {f['title']} (tmdb:{f['tmdb']}) https://image.tmdb.org/t/p/w500{f['poster']}  reads: {text[:60]!r}")


if __name__ == "__main__":
    main()
