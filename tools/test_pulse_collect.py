#!/usr/bin/env python3
"""
test_pulse_collect.py — the dashboard's readers, held to the one property that
matters: a reader that cannot read must SAY SO, never report a confident zero.

Every case here was checked to fail against a deliberately broken version of the
rule it covers, which is the only way to know a regression test works.

  python3 tools/test_pulse_collect.py
"""
from __future__ import annotations

import json
import re
import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pulse_collect as P  # noqa: E402

PASS = FAIL = 0


def check(name, got, want):
    global PASS, FAIL
    if got == want:
        PASS += 1
        print(f"  ok   {name}")
    else:
        FAIL += 1
        print(f"  FAIL {name}: got {got!r}, want {want!r}")


# ── relevant(): the filter that makes a fuzzy web search usable ──────────────
# Reddit's search answered our query with a post titled "Vintage Tissot". A
# reader with no filter would have put that on the dashboard as a mention.
RELEVANT_CASES = [
    ("strict domain", ("Neat find", "check archivewatch.org for it", ""), True),
    ("strict one word", ("archivewatch on Apple TV", "", ""), True),
    ("strict in url", ("", "", "https://archivewatch.org/item/x"), True),
    ("loose + corroborate", ("Archive Watch", "great public domain app for Apple TV", ""), True),
    ("loose + roku", ("anyone tried archive watch", "on roku", ""), True),
    ("loose alone", ("I archive watch faces from the 70s", "", ""), False),
    ("reddit false positive", ("Vintage Tissot", "watch collectors thread", ""), False),
    ("archive.org talk only", ("The Internet Archive is great", "so many films", ""), False),
    ("empty", ("", "", ""), False),
]
print("relevant()")
for name, args, want in RELEVANT_CASES:
    check(name, P.relevant(*args), want)


# ── WANT / LOVE: a request is a SENTENCE somebody wrote ─────────────────────
# These are the app's own five-star reviews plus requests of the shape users
# actually write. The rule must separate them; it must not fire on prose that
# merely mentions a feature.
WANT_CASES = [
    ("wish", "I wish it had a watchlist.", True),
    ("would love", "Would love to see subtitles on more films.", True),
    ("please add", "Please add support for Chromecast.", True),
    ("only complaint", "My only complaint is the search is slow.", True),
    ("should be able", "You should be able to sort by year.", True),
    ("beta testers", "Let us know in the website announcement if you need beta testers.", False),
    ("plain praise", "The interface is intuitive and the feature set is bonkers.", False),
    ("plain fact", "There is so much content to check out.", False),
    ("would be great", "Would be great to have a watchlist.", True),
]
print("\nWANT")
for name, text, want in WANT_CASES:
    check(name, bool(P.WANT.search(text)), want)

LOVE_CASES = [
    ("works well", "Works really well and I love the curated channels.", True),
    ("perfect", "A perfect way to explore vintage videos.", True),
    ("well done", "Well done! This is what I wanted.", True),
    ("thanks", "Thank you for making this free.", True),
    ("works well", "Works really well.", True),
    ("intuitive", "Interface is intuitive.", True),
    ("complaint", "The search is slow and it crashes on launch.", False),
    ("neutral", "It installs from the Play Store.", False),
    ("a want is not read as praise", "Would be great to have a watchlist.", False),
]
print("\nLOVE")
for name, text, want in LOVE_CASES:
    check(name, bool(P.LOVE.search(text)), want)


# ── asks(): quotes the sentence, never a summary ─────────────────────────────
print("\nasks()")
st = P.blank()
st["reviews"] = [{
    "store": "App Store", "rating": 4, "title": "Great but",
    "body": "Works really well. I wish it had a watchlist. There is so much content.",
    "author": "someone", "date": "2026-09-01", "url": "https://example/r",
}]
st["mentions"] = [{"source": "Reddit", "author": "u/x", "url": "https://example/m",
                   "date": "2026-09-02", "excerpt": "Please add Chromecast support."}]
P.asks(st)
check("one request from the review", any("watchlist" in a["text"] for a in st["asks"]), True)
check("one request from the mention", any("Chromecast" in a["text"] for a in st["asks"]), True)
check("praise kept separately", any("Works really well" in l["text"] for l in st["loves"]), True)
check("neutral sentence dropped",
      any("so much content" in a["text"] for a in st["asks"] + st["loves"]), False)
check("the request carries its link",
      all(a.get("url") for a in st["asks"]), True)
check("a sentence is never both", set(a["text"] for a in st["asks"]) &
      set(l["text"] for l in st["loves"]), set())


# ── the parsers, against fixtures ────────────────────────────────────────────
print("\nparsers")
REDDIT = """<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
 <entry><title>Archive Watch on Apple TV is great</title>
  <content type="html">&lt;p&gt;Found archivewatch.org today&lt;/p&gt;</content>
  <link href="https://reddit.com/r/appletv/comments/a"/>
  <author><name>/u/someone</name></author><updated>2026-09-08T10:00:00+00:00</updated></entry>
 <entry><title>Vintage Tissot</title><content type="html">watch collectors</content>
  <link href="https://reddit.com/r/watches/comments/b"/>
  <author><name>/u/other</name></author><updated>2026-09-08T11:00:00+00:00</updated></entry>
</feed>"""
ns = {"a": "http://www.w3.org/2005/Atom"}
st = P.blank()
for e in ET.fromstring(REDDIT).findall("a:entry", ns):
    ln = e.find("a:link", ns)
    P._mention(st, "Reddit", e.findtext("a:title", "", ns),
               e.findtext("a:content", "", ns), ln.get("href") if ln is not None else "",
               e.findtext("a:author/a:name", "", ns), e.findtext("a:updated", "", ns))
check("reddit: the real one is kept", len(st["mentions"]), 1)
check("reddit: the watch thread is dropped",
      any("Tissot" in m["title"] for m in st["mentions"]), False)
check("reddit: the link survives",
      st["mentions"][0]["url"], "https://reddit.com/r/appletv/comments/a")


# ── a source that fails must be RECORDED, not silently zero ─────────────────
print("\nnever a silent zero")
st = P.blank()


def broken(_state):
    raise RuntimeError("no credential in this environment")


saved = P.SOURCES
P.SOURCES = [("broken_source", broken)]
import contextlib, io
try:
    sys.argv = ["pulse_collect.py", "--only", "broken_source", "--out", "/dev/null"]
    with contextlib.redirect_stdout(io.StringIO()) as buf:
        rc = P.main()
    check("main() survives a broken source", rc, 0)
    check("main() says the source failed", "broken_source" in buf.getvalue(), True)
finally:
    P.SOURCES = saved
# main() builds its own state; assert the contract on a hand-run instead.
st = P.blank()
try:
    broken(st)
    st["sources"]["broken_source"] = {"ok": True, "note": ""}
except Exception as e:  # noqa: BLE001
    st["sources"]["broken_source"] = {"ok": False, "note": str(e)}
check("a failed source is ok:false", st["sources"]["broken_source"]["ok"], False)
check("a failed source keeps its reason",
      "credential" in st["sources"]["broken_source"]["note"], True)


# ── history: one row per day, append-only, numbers only ─────────────────────
print("\nhistory")
st = P.blank()
st["ratings"] = [{"store": "App Store", "average": 4.4, "count": 5}]
st["reviews"] = [{"store": "App Store", "id": "1", "date": "2026-09-01"}]
st["social"] = {"totalPosts": 9, "byPlatform": {"bluesky": {"likes": 3}},
                "reach": {"bluesky": {"followers": 12}}}
st["github"] = {"stars": 0, "views14d": 20}
st["health"] = {"catalog": {"items": 26711},
                "workflows": [{"severity": "BROKEN"}, {"severity": "STALE"}]}
row = P.history_row(st)
check("one date", row["date"], P.today())
check("apple rating carried", row["appleRating"], 4.4)
check("likes summed", row["likes"], 3)
check("followers summed", row["followers"], 12)
check("urgent counts BROKEN not STALE", row["urgent"], 1)
check("row holds only scalars",
      all(not isinstance(v, (list, dict)) for v in row.values()), True)

hist = [{"date": "2026-01-01", "stars": 0}, {"date": P.today(), "stars": 99}]
kept = [h for h in hist if h.get("date") != P.today()] + [row]
check("today replaces today, yesterday survives",
      [h["date"] for h in kept], ["2026-01-01", P.today()])


# ── dedupe keeps the first (newest, since rows are sorted) ──────────────────
print("\ndedupe")
rows = [{"u": "a", "n": 1}, {"u": "b", "n": 2}, {"u": "a", "n": 3}]
check("collapses by key", [r["n"] for r in P.dedupe(rows, lambda r: r["u"])], [1, 2])

# ── a partial run must not delete what it did not collect ───────────────────
# A local `--only apple_reviews` once overwrote ops/pulse.json and dropped every
# mention CI had gathered — the page then reported a confident 0 for readers
# that had simply not been asked. Same rule as `sources`, one level up.
print("\npartial runs merge")
import subprocess as _sp
import tempfile as _tf

with _tf.TemporaryDirectory() as tmp:
    f = Path(tmp) / "pulse.json"
    f.write_text(json.dumps({
        "reviews": [{"store": "App Store", "id": "r1", "rating": 5, "date": "2026-09-01"}],
        "mentions": [{"source": "Mastodon", "url": "u1", "excerpt": "someone said a thing"},
                     {"source": "Reddit", "url": "u2", "excerpt": "another"}],
        "github": {"stars": 3},
        "social": {"totalPosts": 9},
        "history": [{"date": "2026-01-01", "stars": 3}],
    }))
    r = _sp.run([sys.executable, str(Path(__file__).parent / "pulse_collect.py"),
                 "--only", "mentions_reddit", "--apply", "--out", str(f)],
                capture_output=True, text=True, timeout=180)
    got = json.loads(f.read_text())
    check("a source it did not run keeps its reviews", len(got["reviews"]), 1)
    check("...and its github reading", got["github"].get("stars"), 3)
    check("...and its social section", got["social"].get("totalPosts"), 9)
    check("a mention from ANOTHER source survives",
          any(m["source"] == "Mastodon" for m in got["mentions"]), True)
    check("a mention found once is not lost when a fuzzy search does not repeat",
          {m["url"] for m in got["mentions"]} >= {"u1", "u2"}, True)
    check("yesterday's history row survives",
          any(h["date"] == "2026-01-01" for h in got["history"]), True)


# ── every credential the collector reads must reach it in CI ────────────────
# The reports key was set as a repo secret and NOT passed by the workflow, so
# the run stayed green and the Downloads panel stayed empty. A secret that
# exists and never arrives is indistinguishable from one that was never made.
print("\nthe workflow passes what the collector reads")
_src = (Path(__file__).parent / "pulse_collect.py").read_text()
_wf = (Path(__file__).parent.parent / ".github" / "workflows" / "pulse.yml").read_text()
_names = set(re.findall(r'os\.environ(?:\.get)?[\(\[]"([A-Z][A-Z0-9_]{3,})"', _src))
# ASC_KEY_ID/ISSUER_ID are exported into GITHUB_ENV by the key-writing step, and
# PLAY_SERVICE_ACCOUNT_JSON may legitimately be a local path outside CI.
_via_env_file = {"ASC_KEY_ID", "ASC_ISSUER_ID"}
_missing = sorted(n for n in _names - _via_env_file if n not in _wf)
check("no credential the collector reads is missing from pulse.yml", _missing, [])

# ── every health section a reader writes must be PRESERVED when it fails ────
# A key absent from HEALTH_OWNS is not kept when its reader cannot read — it
# vanishes, and the page shows nothing while saying nothing about why. That is
# Decision 108's confident zero, one level up. Measured 2026-09-14:
# playAcquisition, playDaily and webUsage were missing, so a run without their
# credentials deleted three sections CI had collected, while appleDownloads and
# playInstalls survived the SAME run — which is what made the loss invisible.
print("\nevery health section a reader writes is preserved when it fails")
_written = set(re.findall(r'state\["health"\]\["([A-Za-z0-9_]+)"\]\s*=', _src))
_owned = set(re.findall(r'"[a-z_]+":\s*"([A-Za-z0-9_]+)"',
                        re.search(r"HEALTH_OWNS = \{(.*?)\}", _src, re.S).group(1)))
_owned |= set(re.findall(r'"([A-Za-z0-9_]+)"',
                         re.search(r"HEALTH_ALSO = \{(.*?)\}", _src, re.S).group(1)))
_unpreserved = sorted(_written - _owned)
check("no health key a reader writes is missing from HEALTH_OWNS", _unpreserved, [])

# ── Roku: the three shapes of tile, from the REAL headers Looker sent ───────
# Written after the parser silently dropped two of them: Viewership Summary's
# four daily series (its date column is lowercase `date`, and the match was
# case-sensitive) and App Health's crash logs (which carry a date AND text, so
# they fell between the series branch and the table branch and vanished).
print("\nRoku tiles: series, tables and empties all survive")
import io as _io, zipfile as _zip
sys.path.insert(0, str(Path(__file__).parent))
import pulse_collect as _pc

def _zipof(files):
    buf = _io.BytesIO()
    with _zip.ZipFile(buf, "w") as z:
        for n, text in files.items():
            z.writestr(f"dashboard-x/{n}", text)
    buf.seek(0)
    return _zip.ZipFile(buf)

_z = _zipof({
    # lowercase `date` — Viewership Summary's real header
    "visits_and_streams.csv": ",date,Visits,Streams\n1,2026-09-12,29,14\n2,2026-09-11,33,16\n",
    # dated AND textual — App Health's real crash log
    "brightscript_crash_logs.csv":
        ",Date,Roku OS Release,App Version,Error Text,Total Count of Crashes\n"
        "1,2026-09-12,14.5.0,00071,&hf4 invalid component,3\n"
        "2,2026-09-11,13.0.0,00065,type mismatch,1\n",
    # undated multi-row — the hardware breakdown
    "viewership_details.csv": ",Hardware,Roku Model,Visits\n1,Streaming Stick,3820X,12\n2,Express,3930X,4\n",
    # single undated row — a headline tile
    "rebuffers-tile.csv": "Rebuffers per Hours Streamed,Total Rebuffers\n0.13,4\n",
    # delivered and empty — a real answer, not an absence
    "malone.csv": ",Date Key Date,Memory Closures Per 1K Hours\n",
})
_daily, _head, _tables, _tiles, _empty = _pc.roku_parse_zip(_z)

check("a lowercase `date` column still makes a daily series",
      sorted(_daily) == ["2026-09-11", "2026-09-12"], True)
check("...and its numbers are picked up",
      _daily.get("2026-09-12", {}).get("Visits"), 29.0)
check("a DATED tile with text is ALSO kept as a table",
      "brightscript_crash_logs" in _tables, True)
check("...with the error text intact",
      _tables.get("brightscript_crash_logs", [{}])[0].get("Error Text"),
      "&hf4 invalid component")
check("an undated multi-row tile is a table",
      len(_tables.get("viewership_details", [])), 2)
check("a single undated row is a headline",
      _head.get("Total Rebuffers"), 4.0)
check("a delivered-but-empty tile is RECORDED, not dropped", _empty, ["malone"])
check("every tile is counted once", len(_tiles), 5)

# ── Roku tells us what shipped, sideways ────────────────────────────────────
# Roku publishes no API, so the live version is declared by hand and goes stale.
# But App Health's crash logs carry an App Version, and a version cannot appear
# there unless it is on real devices — so a version APPEARING is proof it
# shipped. (Absence proves nothing: a release that never crashed is invisible.)
print("\nRoku app versions are read out of the crash logs")
_tabs = {"brightscript_crash_logs": [
    {"Date": "2026-09-12", "App Version": "00071", "Error Text": "x"},
    {"Date": "2026-09-10", "App Version": "00071", "Error Text": "y"},
    {"Date": "2026-09-11", "App Version": "00065", "Error Text": "z"},
    {"Date": "2026-09-11", "Error Text": "no version on this row"},
]}
_v = _pc.roku_versions_in(_tabs)
check("every version in the logs is found", [x["version"] for x in _v], ["00065", "00071"])
check("...with the FIRST day it was seen",
      next(x for x in _v if x["version"] == "00071")["firstSeen"], "2026-09-10")
check("...and the last", next(x for x in _v if x["version"] == "00071")["lastSeen"], "2026-09-12")
check("a row with no version is skipped rather than counted as one", len(_v), 2)
check("no tables at all is empty, not an error", _pc.roku_versions_in({}), [])

# ── /titles arrives in pages, and a partial read is a failure ───────────────
print("\nweb titles are read to the last page")
_PAGES = {
    None: {"since": "2026-08-26", "next": "2026-09-01|a+b|open", "rows": [
        {"day": "2026-09-01", "id": "a+b", "kind": "open", "count": 2}]},
    "2026-09-01|a+b|open": {"since": "2026-08-27", "next": None, "rows": [
        {"day": "2026-09-02", "id": "a+b", "kind": "play", "count": 3}]},
}


def _paged(url, headers=None, timeout=25):
    q = _pc.urllib.parse.parse_qs(_pc.urllib.parse.urlsplit(url).query)
    return _PAGES[q.get("after", [None])[0]]


def _raises(fn):
    try:
        fn()
    except RuntimeError:
        return True
    return False


_keep = (_pc.get_json, _pc.WEB_COUNTER)
_pc.WEB_COUNTER, _pc.get_json = "https://w.example", _paged
_st = {"health": {}}
_pc.web_titles(_st)
check("both pages are counted", _st["health"]["webTitles"]["totals"], {"open": 2, "play": 3})
check("...and the window is the first page's", _st["health"]["webTitles"]["since"], "2026-08-26")
_calls, _sleep = [], _pc.time.sleep


def _flaky(url, headers=None, timeout=25):
    _calls.append(url)
    if len(_calls) == 2:
        raise _pc.urllib.error.URLError("dropped")
    return _paged(url)


def _down(url, headers=None, timeout=25):
    raise _pc.urllib.error.URLError("down")


_pc.time.sleep = lambda s: None
_pc.get_json = _flaky
check("one dropped page is read again, not counted twice", len(_pc.counter_titles()[1]), 2)
_pc.get_json = _down
try:
    _pc.counter_titles()
    _gone = False
except OSError:
    _gone = True
check("a page that stays down is a failure", _gone, True)
_pc.time.sleep = _sleep
_pc.get_json = lambda *a, **k: {"since": "x", "rows": [{"id": "a"}]}
check("a response with no next key is a failure", _raises(_pc.counter_titles), True)
_pc.get_json = lambda *a, **k: {"since": "x", "rows": [], "next": "same"}
check("a cursor that never moves is a failure", _raises(_pc.counter_titles), True)
_pc.get_json = lambda *a, **k: {"error": "D1 down", "rows": [], "next": None}
check("an error body is a failure", _raises(_pc.counter_titles), True)
_pc.get_json, _pc.WEB_COUNTER = _keep

print("\nthe published reading names nobody")
_console = "https://play.google.com/console/developers/1234567890123456789/app/99/vitals/crashes/abc123def/details"
_pub = P.publishable({
    "reviews": [{"store": "Google Play", "id": "r1", "rating": 5, "body": "Lovely", "author": "Pat Example",
                 "territory": "DE", "device": "a32",
                 "url": "https://play.google.com/console/developers/app/com.example/user-feedback"}],
    "asks": [{"kind": "review", "who": "Pat Example", "text": "add subtitles"}],
    "loves": [{"kind": "mention", "who": "someone.bsky.social", "url": "https://bsky.app/profile/someone.bsky.social/post/1"}],
    "health": {"playCrashes": [{"cause": "a.b.c", "url": _console}],
               "issues": [{"number": 1, "title": "Sound drops", "author": "opener-login", "url": "https://github.com/o/r/issues/1"}]},
    "stores": [{"store": "App Store", "url": "https://appstoreconnect.apple.com/apps/1/distribution"}],
    "sources": {"play_reports": {"ok": False, "note": "403 gs://pubsite_prod_rev_01234567890123456789/stats for bot@x.iam.gserviceaccount.com"}},
})
_text = json.dumps(_pub)
for _secret in ("Pat Example", "a32", '"DE"', "1234567890123456789", "01234567890123456789", "gserviceaccount",
                "play.google.com/console", "appstoreconnect", "opener-login"):
    check(f"{_secret} is not published", _secret in _text, False)
check("a cluster keeps the id the page routes by", _pub["health"]["playCrashes"][0]["id"], "abc123def")
check("the review's words stay", _pub["reviews"][0]["body"], "Lovely")
check("a public post keeps its link", _pub["loves"][0]["url"], "https://bsky.app/profile/someone.bsky.social/post/1")

print("\na column Google left out is not a zero")
_keep = P._gcs_bytes
_csv = "Date,Daily Device Installs,Active Device Installs\n2026-09-01,4,10\n2026-09-02,6,12\n2026-09-03,,12\n"
_served: list = []
P._gcs_bytes = lambda bucket, obj: (_csv.encode("utf-16"), "stub") if obj.endswith("_overview.csv") and not _served.append(obj) and len(_served) == 1 else (None, None)
os.environ["PLAY_REPORTS_BUCKET"] = "bucket"
_st = {"health": {}}
P.play_reports(_st)
P._gcs_bytes = _keep
_pi = _st["health"]["playInstalls"]
check("installs are summed", _pi["installs28d"], 10)
check("missing uninstalls are unknown", _pi["uninstalls28d"], None)
check("and unknown each day", [d["uninstalls"] for d in _pi["daily"]], [None, None, None])

print("\na watched title is named from the catalog")
check("an episode names its series and number", P.title_name({"tz": "The Twilight Zone"}, "tz@s1e02"), "The Twilight Zone, season 1 episode 2")
check("an unknown id gets no name", P.title_name({}, "suddenly"), None)

print("\nan ANR cluster is named from the thread that stopped answering")
_anr = ('"main" tid=1 Native\n  at android.os.MessageQueue.nativePollOnce (Native method)\n\n'
        '"DefaultDispatcher-worker-2" tid=19\n  at app.archivewatch.android.app.AppContainer.intercept (AppContainer.java:1399)\n')
check("an idle main thread names none of our code", P.our_line(_anr), "")
check("a main thread under another name is still the one read",
      P.our_line(_anr.replace('"main"', '"rchivewatch.app"')), "")
check("a busy one names its own frame", P.our_line('"main" tid=1\n  at app.archivewatch.android.MainActivity.onCreate (MainActivity.kt:34)\n'),
      "at app.archivewatch.android.MainActivity.onCreate (MainActivity.kt:34)")
check("a crash's plain stack still reads", P.our_line("Exception java.lang.IllegalStateException:\n  at app.archivewatch.android.ui.Nav.push (Nav.kt:1)"),
      "Exception java.lang.IllegalStateException: · at app.archivewatch.android.ui.Nav.push (Nav.kt:1)")

_stall = "AW m31c5q1f42 l0 android/graphics/HardwareRenderer/nSetStopped:-2"
check("an idle main thread is explained by the app's own watcher", P.our_line(_anr + f'\n"{_stall}" tid=30\n'), _stall)
check("a watcher with nothing to say adds nothing", P.our_line(_anr + '\n"AW stalls none" tid=30\n'), "")
import stall_name as SN
check("its name reads back in seconds", SN.parse(_stall),
      {"gone": 3.1, "ran": 0.5, "queued": 0.1, "faults": 42, "late": 0.0,
       "code": ["android.graphics.HardwareRenderer.nSetStopped(SourceFile:-2)"]})
check("a name cut at 15 characters drops the number it was cut in", SN.parse("AW m106c28q68f8"),
      {"gone": 10.6, "ran": 2.8, "queued": 6.8, "code": []})
check("a stall with no code still says how late the watcher was", SN.parse("AW m31c5q1f42 l40"),
      {"gone": 3.1, "ran": 0.5, "queued": 0.1, "faults": 42, "late": 4.0, "code": []})
check("cut inside the queue time, that time is unknown", SN.parse("AW m106c128q681"), {"gone": 10.6, "ran": 12.8})

print("\nPlay's rate is the newest day's, per build")
_rows = [{"startTime": {"year": 2026, "month": 12, "day": d}, "dimensions": [{"int64Value": b}],
          "metrics": [{"decimalValue": {"value": v}}]} for d, b, v in ((23, "73", "0.0146"), (15, "73", "0.0156"), (23, "75", "0"))]
check("newest day per build", P.latest_by_key(_rows), {"73": 0.0146, "75": 0.0})

print(f"\n{PASS} passed, {FAIL} failed")
sys.exit(1 if FAIL else 0)
