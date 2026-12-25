#!/usr/bin/env python3
"""check_liveness.py hides a title only on a definite answer. If this fails, a
busy archive.org or a slow node takes live films out of the catalog, or a dead
one stays and will not play. Fix the verdict, not the test.

    python3 tools/test_liveness_verdicts.py
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import requests
import check_liveness as L

L.time.sleep = lambda _: None


class Reply:
    def __init__(self, status=200, body=None, head=b"", ctype="video/mp4"):
        self.status_code, self.body, self.headers = status, body, {"Content-Type": ctype}
        self.raw = type("Raw", (), {"read": lambda _, *a, **k: head})()

    def json(self):
        return self.body

    def close(self):
        pass


class Session:
    """The metadata answer, then the answer for the file's first bytes."""
    def __init__(self, meta, file=None):
        self.meta, self.file = meta, file

    def get(self, url, **kw):
        reply = self.file if kw.get("stream") else self.meta
        if isinstance(reply, Exception):
            raise reply
        return reply


GOOD = {"files": [{"name": "film.mp4", "format": "h.264", "length": "600", "size": "9000000"}],
        "metadata": {}}
MP4 = b"\x00\x00\x00\x18ftypmp42" + b"\x00" * 64
ITEM = {"archiveID": "film", "title": "Film",
        "downloadURL": "https://archive.org/download/film/film.mp4"}


def verdict(meta, file=None, probe=True):
    return L.classify(dict(ITEM), Session(meta, file), probe=probe)[0]


cases = [
    ("a 503 is unreachable, never dead", verdict(Reply(503)), "unreachable"),
    ("a timeout is unreachable", verdict(requests.Timeout()), "unreachable"),
    ("a darkened item is dead", verdict(Reply(body={"is_dark": True})), "dead"),
    ("no files is dead", verdict(Reply(body={"files": []})), "dead"),
    ("a playable film is alive", verdict(Reply(body=GOOD), Reply(206, head=MP4)), "alive"),
    ("404 on the file is unplayable", verdict(Reply(body=GOOD), Reply(404)), "unplayable"),
    ("an error page served as the film is unplayable",
     verdict(Reply(body=GOOD), Reply(200, head=b"<html>", ctype="text/html")), "unplayable"),
    ("503 on the file says nothing about it", verdict(Reply(body=GOOD), Reply(503)), "alive"),
]


def probed(item, file):
    """The stored item after check_liveness.py --ids, the check every new film gets."""
    import json
    import tempfile
    old = L.CATALOG, L.requests.Session, sys.argv
    with tempfile.TemporaryDirectory() as d:
        L.CATALOG, ids = Path(d) / "catalog.json", Path(d) / "ids"
        L.CATALOG.write_text(json.dumps({"items": [item]}))
        ids.write_text(item["archiveID"])
        L.requests.Session = lambda: Session(Reply(body=GOOD), file)
        sys.argv = ["check_liveness.py", "--ids", str(ids)]
        try:
            L.main()
            return json.loads(L.CATALOG.read_text())["items"][0]
        finally:
            L.CATALOG, L.requests.Session, sys.argv = old


HELD = {**ITEM, "excluded": True, "heldForYear": 1931}
good = probed(HELD, Reply(206, head=MP4))
broken = probed(HELD, Reply(404))
mended = probed(broken, Reply(206, head=MP4))
cases += [
    ("a film held for its January 1 is checked", good.get("playbackVerified"), True),
    ("and the check does not open it", good.get("excluded"), True),
    ("a held film that will not play is marked", broken.get("playbackDead"), True),
    ("a mended held film is still held", (mended.get("playbackDead"), mended.get("excluded")), (None, True)),
]
failed = 0
for name, got, want in cases:
    print("PASS" if got == want else "FAIL", name, "" if got == want else f"(got {got})")
    failed += got != want
sys.exit(bool(failed))
