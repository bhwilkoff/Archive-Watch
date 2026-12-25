"""image_rejects.py: a wrong picture on a correct match, named by a person.

shared/editorial/image_rejects.json holds, under an upload ("SelfCons1951"), a show
("series:<id>"), or a TMDb film ("tmdb:390226"), the exact image and why. "image:<file>"
takes a box set's cover off every film that carries it. "use" may name
the right TMDb image to show in its place. A TMDb key covers every upload matched to the
film and its page on archivewatch.org/<year>/, now or later (Decision 206)."""
import json
from pathlib import Path

PATH = Path(__file__).resolve().parent.parent / "shared/editorial/image_rejects.json"


def load():
    if not PATH.exists():
        return {}
    return {k: v for k, v in json.loads(PATH.read_text()).items() if not k.startswith("_")}


def allowed(rejects, url, archive_id=None, tmdb_id=None):
    """The image to show where `url` (or TMDb's bare path) would go: itself, the one
    a person chose instead, or None."""
    for key in (archive_id, f"tmdb:{tmdb_id}", "image:" + (url or "").rsplit("/", 1)[-1]):
        r = rejects.get(key) or {}
        bad = (r.get("url") or "").rsplit("/", 1)[-1]
        if not url or not bad or not url.endswith("/" + bad):
            continue
        use = r.get("use")
        if not use:
            return None
        if url.startswith("/"):
            return use
        return (url.rsplit("/", 1)[0] if "image.tmdb.org" in url else "https://image.tmdb.org/t/p/w500") + use
    return url
