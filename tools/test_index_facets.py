#!/usr/bin/env python3
"""The public index's filters say what the apps' database says (2026-12-17): one name per
genre, no forms, only real themes, and a title carries a theme by name, not by text."""
import json, sys, tempfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_catalog_index as B  # noqa: E402


def film(i, **k):
    return {"archiveID": i, "title": i, "year": 1940, "contentType": "feature-film", "downloadURL": "https://x/" + i,
            "posterURL": "https://p/" + i, "artworkSource": "tmdb", "hasRealArtwork": True, "playbackVerified": True,
            "rightsBucket": "safe_pd_age", "runtimeSeconds": 4000, **k}


long = ["Drama", "Romance", "Adventure", "Science Fiction", "Documentary", "Musical", "Mystery", "Thriller", "Western"]
items = [film("a", genres=["Sci-Fi", "silent film", "Drama"], keywords=["love", "silent film", "train"], studios=["UFA"]),
         film("b", genres=["Science-Fiction"], keywords=["train"], writer="Bessie Love"),
         film("c", genres=long, collections=["film_noir"]), film("d")]
items += [film(f"n{i}", collections=["film_noir"]) for i in range(130)]
with tempfile.TemporaryDirectory() as d:
    d = Path(d)
    for name in ("CATALOG", "OUT", "TONIGHT_OUT", "TOPSHELF_OUT", "CATALOG_DB"):
        setattr(B, name, d / Path(getattr(B, name)).name)
    B.CATALOG.write_text(json.dumps({"items": items}))
    B.bif_ids = lambda *a, **k: set()
    B._previous_tonight = lambda *a, **k: {}
    B.write_topshelf_feed = lambda: None
    B.main()
    idx = json.loads(B.OUT.read_text())
row = {r[0]: r for r in idx["items"]}
at = {f: i for i, f in enumerate(idx["fields"])}
names, studios = idx["facets"]["keywords"], idx["facets"]["studios"]


def carries(aid, col, pool):
    v = row[aid][at[col]] if len(row[aid]) > at[col] else None
    return sorted(pool[int(x)] for x in (v or "").split("|") if x)


assert row["a"][at["genres"]] == "Science Fiction|Drama", row["a"][at["genres"]]
assert row["b"][at["genres"]] == "Science Fiction"
assert set(row["c"][at["genres"]].split("|")) <= set(long), "a genre was cut in half"
assert "silent film" not in names and set(names) == {"love", "train"}, names
assert carries("a", "themes", names) == ["love", "train"] and carries("a", "studios", studios) == ["UFA"]
assert carries("b", "themes", names) == ["train"], "a writer's name is not a theme"
assert len(row["d"]) == at["ratingRank100"] + 1, "a title with neither carries no extra columns"
noir = [a for a in row if "film_noir" in {c.lower() for c in carries(a, "collections", idx["collectionIds"])}]
assert len(noir) == 131, f"every member, past the list's 120: {len(noir)}"
print("PASS: genres, themes and studios in the index")
