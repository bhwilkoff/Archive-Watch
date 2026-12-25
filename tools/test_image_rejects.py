#!/usr/bin/env python3
"""test_image_rejects.py: a picture a person named as wrong is gone from every place that would show it.

If a case fails: a viewer sees another film's poster again (Daredevil on The Kick-Off!, 2026-12-25),
or a right picture is taken away. Fix the rule or the entry, not the case."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_poster_titles as P  # noqa: E402
import fill_backdrops_tmdb as F  # noqa: E402
import image_rejects as IR  # noqa: E402

failed = []


def check(name, got, want):
    if got != want:
        failed.append(name)
        print(f"FAIL {name}: {got!r}, not {want!r}")


R = {"tmdb:7": {"url": "https://image.tmdb.org/t/p/original/bad.jpg"},
     "tmdb:8": {"url": "/bad.jpg", "use": "/good.jpg"}, "upload": {"url": "https://x.org/ad.jpg", "use": "/good.jpg"},
     "image:box.jpg": {"url": "https://x.org/box.jpg"}}
T = "https://image.tmdb.org/t/p/"
check("gone for every upload of the film", IR.allowed(R, T + "w500/bad.jpg", "any", 7), None)
check("a corrected image is shown", IR.allowed(R, T + "w500/new.jpg", "any", 7), T + "w500/new.jpg")
check("another film may use the file", IR.allowed(R, T + "w500/bad.jpg", "any", 9), T + "w500/bad.jpg")
check("the right one takes its place, same size", IR.allowed(R, T + "w1280/bad.jpg", "any", 8), T + "w1280/good.jpg")
check("on the page too, as TMDb's bare path", IR.allowed(R, "/bad.jpg", tmdb_id=8), "/good.jpg")
check("an image from elsewhere gets the TMDb one", IR.allowed(R, "https://x.org/ad.jpg", "upload"), T + "w500/good.jpg")
check("a box set's cover is gone from every film", IR.allowed(R, T + "w500/box.jpg", "any", 9), None)
check("the backdrop job never sets it again",
      F.judge({"archiveID": "a", "tmdbID": 7, "year": 1931}, {"year": 1931, "backdrop_url": T + "w1280/bad.jpg"}, R),
      (None, "rejected"))

rejects = IR.load()
arriving = json.loads((IR.PATH.parent / "arriving.json").read_text())["films"]
check("no rejected picture on the arriving page",
      [f["title"] for f in arriving for k in ("poster", "backdrop")
       if IR.allowed(rejects, f.get(k), tmdb_id=f.get("tmdb")) != f.get(k)], [])

check("Daredevil is sent to a person", P.doubtful("DAREDEVIE", ("The Kick-Off!", None), None, 0), True)
check("a DVD set's cover is", P.doubtful("VITAPHONE VARIETTES VOLUME TWO", ("Crimes Square", None), None, 0), True)
check("a misread title is not", P.doubtful("THE RECKLE5S HOUR", ("The Reckless Hour", None), None, 0), False)
check("the original title counts", P.doubtful("KAMERADSCHAFT", ("Comradeship", "Kameradschaft"), None, 0), False)

same = [{"title": t, "imdbID": t, "posterURL": T + "w500/set.jpg"} for t in "AB"]
check("one picture on two films is listed", [[f["title"] for f in v] for v in P.shared(same).values()], [["A", "B"]])
check("two copies of one film are not", P.shared([same[0], dict(same[0])]), {})

print("image rejects: all cases pass" if not failed else f"{len(failed)} failed")
sys.exit(bool(failed))
