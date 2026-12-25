#!/usr/bin/env python3
"""test_held_for_year.py: a film added ahead of its January 1 is hidden until then,
opens by itself on the day, and keeps the name, year, and file it was checked under
(Decision 205).

If a case here fails: a film under copyright would play early, a promised film would
stay hidden after January 1, or an uploader's words would replace what was checked."""
import json
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_rights as AR  # noqa: E402
import build_arriving as L  # noqa: E402
import ingest_candidates as I  # noqa: E402

failed = []


def check(name, got, want):
    if got != want:
        failed.append(name)
        print(f"FAIL {name}: {got!r}, not {want!r}")


META = {"metadata": {"mediatype": "movies", "title": "ALAM ARA full HD", "year": "2019", "collection": ["opensource_movies"]},
        "files": [{"name": "trailer.mp4", "format": "h.264", "source": "derivative", "size": "900", "length": "120"},
                  {"name": "film.mp4", "format": "MPEG4", "source": "original", "size": "500", "length": "4800"}]}
CAND = {"iaid": "x-1", "title": "A Film", "year": 1931, "imdbID": "tt1", "heldForYear": 1931, "file": "film.mp4",
        "rightsConfidence": "high"}


def ingest(cand):
    return I.build_item(cand, META, None, None, {"entries": {}}, "2026-12-25T00:00:00Z")[0]


def published(item, line):
    """The item after the publish that hides and restores films, with `line` the first year not yet free."""
    old = AR.CATALOG, AR.PD_BY_AGE, AR.REPO, sys.argv
    with tempfile.TemporaryDirectory() as d:
        AR.CATALOG, AR.PD_BY_AGE, AR.REPO = Path(d) / "catalog.json", line, Path(d)
        (Path(d) / "tools").mkdir()
        AR.CATALOG.write_text(json.dumps({"items": [item]}))
        sys.argv = ["audit_rights.py", "--apply"]
        try:
            AR.main()
            return json.loads(AR.CATALOG.read_text())["items"][0]
        finally:
            AR.CATALOG, AR.PD_BY_AGE, AR.REPO, sys.argv = old


it = ingest(CAND)
check("named as checked", (it["title"], it["year"]), ("A Film", 1931))
check("the file that was checked", it["videoFile"]["name"], "film.mp4")
check("hidden from the first write", it.get("excluded"), True)
before = published(it, 1931)
check("still hidden by a publish in 2026", before.get("excluded"), True)
after = published(before, 1932)
check("open once the year turns", after.get("excluded"), None)

# "Copyrighted in 1931, but no renewal registration was filed" hid two held Westerns past January 1.
import remediate_catalog as RC  # noqa: E402
for words, claim in (("This film was copyrighted in 1931, but no renewal registration was filed.", None),
                     ("This film is protected by copyright.", True)):
    said = {"archiveID": "x-2", "title": "A Film", "year": 1931, "synopsis": words, "synopsisSource": "archive"}
    RC.sanitize_synopsis(said)
    check(f"a claim in {words!r}", said.get("descriptionClaimsCopyright"), claim)


# TMDb's popularity order shifts between pages: 66 of 1931's films were lost without a word.
class Short(L.TMDb):
    def __init__(self, given):
        self.given = given

    def get(self, path, **params):
        return {"total_pages": 1, "total_results": 3, "results": [{"id": n} for n in range(self.given)]}


check("a whole year is taken", len(Short(3).pool(1931)), 3)
try:
    Short(2).pool(1931)
    check("a year with films missing stops the build", "built", "stopped")
except SystemExit:
    pass
dated = {**ingest({**CAND, "iaid": "2022-11-07-a-film"}), "archiveID": "2022-11-07-a-film"}
check("an upload date in the id does not keep it hidden", published(dated, 1932).get("excluded"), None)
# Without the hold the same film is shown at once, which is what the hold is for.
check("the hold is what hides it", published({k: v for k, v in it.items() if k != "heldForYear"}, 1931).get("excluded"), None)
# A copy that is also broken stays hidden after the day.
check("a dead copy does not open", published({**before, "playbackDead": True}, 1932).get("excluded"), True)
check("promised on the arriving page once its file answers", L.opens_with({**before, "playbackVerified": True}, 1931), True)
check("not promised before that", L.opens_with(before, 1931), False)

print("FAILED" if failed else "held-for-year: all cases pass")
sys.exit(1 if failed else 0)
