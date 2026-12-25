#!/usr/bin/env python3
"""
pulse_collect.py — one place that knows how Archive Watch is doing.

Reads every channel the project actually has a route to — the three Apple
platforms, Play, the social programme, the open web — and writes ONE file,
`ops/pulse.json`, that the /pulse page renders. Run daily from CI.

Three rules the whole tool is built on:

* **A source that will not answer costs one line, never the run.** Every
  collector is wrapped; a failure is recorded as a note IN the output, so the
  page can say "Play: no credential in CI" instead of showing a confident zero.
  A dashboard that silently reports 0 for a broken reader is worse than no
  dashboard, because it reads as good news.

* **Numbers are kept; text is capped.** `history` holds one compact row per
  day forever (that is the whole point — progress over time). Reviews and
  mentions are capped, newest first, because they are a window and not an
  archive.

* **A request is QUOTED, never summarized.** `asks` extracts the sentence a
  person actually wrote and links to it. There is no model in this loop and
  no sentiment score: the owner reads what a user said, in their words.

Run:
  python3 tools/pulse_collect.py                 # collect, print, write nothing
  python3 tools/pulse_collect.py --apply         # write ops/pulse.json
  python3 tools/pulse_collect.py --only apple_reviews,mentions_hn
"""
from __future__ import annotations

import argparse
import base64
import csv
import datetime as dt
import io
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import keychain as _kc  # noqa: E402  (the login Keychain, never CI)

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / "ops" / "pulse.json"

APPLE_APP_ID = "6776697407"
PLAY_PACKAGE = "com.archivewatch.app"
GH_REPO = "bhwilkoff/Archive-Watch"

UA = "ArchiveWatchPulse/1.0 (+https://archivewatch.org)"

# What we are looking for when we search the open web. Deliberately narrow:
# "archive watch" as two words matches a great deal of unrelated talk about
# the Internet Archive, so a hit must carry one of the STRICT terms, or the
# loose term AND a corroborating word.
STRICT = ("archivewatch.org", "archivewatch", "archive watch app")
LOOSE = "archive watch"
CORROBORATE = ("apple tv", "tvos", "roku", "fire tv", "android tv", "public domain",
               "internet archive", "app store", "google play", "sideload", "streaming app")

MAX_REVIEWS = 200
MAX_MENTIONS = 150
MAX_HISTORY = 800          # ~2 years of daily rows


def now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def today() -> str:
    return dt.datetime.now(dt.timezone.utc).date().isoformat()


def get(url, headers=None, timeout=25):
    req = urllib.request.Request(url, headers={"User-Agent": UA, **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def get_json(url, headers=None, timeout=25):
    return json.loads(get(url, headers, timeout).decode("utf-8", "replace"))


def clamp(s, n):
    s = re.sub(r"\s+", " ", (s or "")).strip()
    return s if len(s) <= n else s[: n - 1].rstrip() + "…"


def relevant(*fields) -> bool:
    """Does this text plausibly talk about US, and not about the Archive at large?"""
    blob = " ".join(f for f in fields if f).lower()
    if any(t in blob for t in STRICT):
        return True
    if LOOSE in blob and any(c in blob for c in CORROBORATE):
        return True
    return False


# ─────────────────────────────────────────────────────────────── Apple

def _asc():
    sys.path.insert(0, str(REPO / "tools"))
    import asc_release  # noqa: E402  (needs the env vars loaded first)
    return asc_release


def apple_stores(state):
    """Where each of the three Apple platforms stands right now."""
    A = _asc()
    aid = A.app_id()
    mv, bn = A.repo_version()
    rows = []
    for platform, label in (("TV_OS", "Apple TV"), ("IOS", "iPhone & iPad"), ("MAC_OS", "Mac")):
        vs = A.versions(aid, platform)
        if not vs:
            continue
        # The live one is READY_FOR_SALE; anything else is the one in flight.
        live = next((v for v in vs if v["attributes"]["appStoreState"] == "READY_FOR_SALE"), None)
        flight = next((v for v in vs if v["attributes"]["appStoreState"] != "READY_FOR_SALE"), None)
        cur = flight or live
        rows.append({
            "store": "App Store",
            "platform": label,
            "state": cur["attributes"]["appStoreState"] if cur else "NONE",
            "version": cur["attributes"]["versionString"] if cur else None,
            "live": live["attributes"]["versionString"] if live else None,
            **({"inFlight": {"version": flight["attributes"]["versionString"],
                             "state": flight["attributes"]["appStoreState"]}}
               if flight and live else {}),
            "repoVersion": mv,
            "repoBuild": bn,
            "url": f"https://appstoreconnect.apple.com/apps/{aid}/distribution",
        })
    state["stores"] += rows
    return f"{len(rows)} Apple platform(s)"


def apple_reviews(state):
    """Every customer review, all territories, newest first."""
    A = _asc()
    aid = A.app_id()
    out, cursor, pages = [], None, 0
    while pages < 6:
        ep = (f"v1/apps/{aid}/customerReviews?limit=200&sort=-createdDate"
              "&include=response")
        if cursor:
            ep += f"&cursor={urllib.parse.quote(cursor)}"
        d = A.call(ep)
        replies = {i["id"]: i for i in d.get("included", []) if i["type"] == "customerReviewResponses"}
        for r in d.get("data", []):
            a = r["attributes"]
            rid = ((r.get("relationships") or {}).get("response") or {}).get("data") or {}
            out.append({
                "store": "App Store",
                "id": r["id"],
                "rating": a.get("rating"),
                "title": clamp(a.get("title"), 120),
                "body": clamp(a.get("body"), 1200),
                "author": a.get("reviewerNickname"),
                "territory": a.get("territory"),
                "date": a.get("createdDate"),
                "responded": bool(replies.get(rid.get("id"))),
                "url": f"https://appstoreconnect.apple.com/apps/{aid}/distribution/reviews",
            })
        cursor = ((d.get("links") or {}).get("next") or "")
        cursor = urllib.parse.parse_qs(urllib.parse.urlparse(cursor).query).get("cursor", [None])[0]
        pages += 1
        if not cursor:
            break
    state["reviews"] += out
    return f"{len(out)} review(s)"


def apple_rating(state):
    """The public ratings summary — no auth, so it works anywhere."""
    d = get_json(f"https://itunes.apple.com/lookup?id={APPLE_APP_ID}&country=us")
    if not d.get("resultCount"):
        raise RuntimeError("iTunes lookup returned no result")
    r = d["results"][0]
    state["ratings"].append({
        "store": "App Store",
        "average": r.get("averageUserRating"),
        "count": r.get("userRatingCount"),
        "version": r.get("version"),
        "releasedAt": r.get("currentVersionReleaseDate"),
        "url": r.get("trackViewUrl"),
    })
    return f"{r.get('averageUserRating')} from {r.get('userRatingCount')}"


# ─────────────────────────────────────────────────────────────── Google Play

def _play():
    from google.oauth2 import service_account
    from googleapiclient.discovery import build
    key = _kc.play_key()
    if key.strip().startswith("{"):          # the secret may arrive as JSON itself
        info = json.loads(key)
        creds = service_account.Credentials.from_service_account_info(
            info, scopes=["https://www.googleapis.com/auth/androidpublisher"])
    else:
        if not os.path.exists(key):
            raise RuntimeError("no Play service-account key (set PLAY_SERVICE_ACCOUNT_JSON)")
        creds = service_account.Credentials.from_service_account_file(
            key, scopes=["https://www.googleapis.com/auth/androidpublisher"])
    return build("androidpublisher", "v3", credentials=creds, cache_discovery=False)


def play_stores(state):
    svc = _play()
    ed = svc.edits().insert(packageName=PLAY_PACKAGE, body={}).execute()
    try:
        tracks = svc.edits().tracks().list(packageName=PLAY_PACKAGE, editId=ed["id"]).execute()
    finally:
        try:
            svc.edits().delete(packageName=PLAY_PACKAGE, editId=ed["id"]).execute()
        except Exception:
            pass
    rows = []
    for t in tracks.get("tracks", []):
        # A track can hold a COMPLETED release and a newer one in progress or in
        # review at the same time. Reading only releases[0] showed whichever
        # Google listed first, so the morning after a promotion the row still
        # said the old build and `playLiveBuild` (which play_crashes reads) was
        # sometimes the NEW one. Live is the completed release; the other is in
        # flight, the same split apple_stores makes.
        rels = [r for r in (t.get("releases") or []) if r.get("status")]
        if not rels:
            continue
        done = next((r for r in rels if r.get("status") == "completed"), None)
        flight = next((r for r in rels if r.get("status") != "completed"), None)
        cur = flight or done
        row = {
            "store": "Google Play",
            "platform": t["track"].title(),
            "state": (cur.get("status") or "").upper(),
            "version": cur.get("name"),
            "live": done.get("name") if done else None,
            "build": ", ".join((done or cur).get("versionCodes") or []),
            "url": f"https://play.google.com/console/developers/app/{PLAY_PACKAGE}",
        }
        if flight and done:
            row["inFlight"] = {"version": flight.get("name"),
                               "build": ", ".join(flight.get("versionCodes") or []),
                               "state": (flight.get("status") or "").upper()}
        rows.append(row)
    state["stores"] += rows
    return f"{len(rows)} track(s)"


def play_reviews(state):
    """Play only serves reviews from roughly the last week — an empty answer is
    normal, and is NOT the same as 'no reviews exist'."""
    svc = _play()
    r = svc.reviews().list(packageName=PLAY_PACKAGE, maxResults=100).execute()
    out = []
    for v in r.get("reviews", []):
        c = (v.get("comments") or [{}])[0].get("userComment", {}) or {}
        dev = any("developerComment" in c2 for c2 in v.get("comments", []))
        ts = c.get("lastModified", {}).get("seconds")
        out.append({
            "store": "Google Play",
            "id": v.get("reviewId"),
            "rating": c.get("starRating"),
            "title": "",
            "body": clamp(c.get("text"), 1200),
            "author": v.get("authorName"),
            "territory": (c.get("reviewerLanguage") or "").upper(),
            "date": dt.datetime.fromtimestamp(int(ts), dt.timezone.utc).isoformat() if ts else None,
            "responded": dev,
            "device": c.get("device"),
            "appVersion": c.get("appVersionName"),
            "url": f"https://play.google.com/console/developers/app/{PLAY_PACKAGE}/user-feedback",
        })
    state["reviews"] += out
    return f"{len(out)} review(s) in Play's 7-day window"


def _reporting():
    from google.oauth2 import service_account
    from googleapiclient.discovery import build
    key = _kc.play_key()
    scopes = ["https://www.googleapis.com/auth/playdeveloperreporting"]
    if key.strip().startswith("{"):
        creds = service_account.Credentials.from_service_account_info(json.loads(key), scopes=scopes)
    else:
        if not os.path.exists(key):
            raise RuntimeError("no Play service-account key")
        creds = service_account.Credentials.from_service_account_file(key, scopes=scopes)
    return build("playdeveloperreporting", "v1beta1", credentials=creds, cache_discovery=False)


def _window(days=28):
    end = dt.date.today()
    start = end - dt.timedelta(days=days)
    return start, end


def play_vitals(state):
    """Crash and ANR rate — the signal that says something needs fixing before a
    user bothers to write it down.

    The metric set ADVERTISES the window it actually holds, and querying past it
    is a 400 that reads like a malformed request. Ask, then query to that date;
    never guess at 'today'."""
    svc = _reporting()
    got, errs, notes = {}, [], []
    # Google's published limits (1.09% crashes, 0.47% ANRs) are for the USER-PERCEIVED rates only.
    for res, metric, mset, perceived in (
            ("crashrate", "crashRate", "crashRateMetricSet", "userPerceivedCrashRate"),
            ("anrrate", "anrRate", "anrRateMetricSet", "userPerceivedAnrRate")):
        api = getattr(svc.vitals(), res)()
        try:
            fresh = api.get(name=f"apps/{PLAY_PACKAGE}/{mset}").execute()
            daily = next((f for f in (fresh.get("freshnessInfo") or {}).get("freshnesses", [])
                          if f.get("aggregationPeriod") == "DAILY"), None)
            if not daily:
                notes.append(f"{metric}: Play reports no daily window yet")
                continue
            le = daily["latestEndTime"]
            end = dt.date(le["year"], le["month"], le["day"])
        except Exception as e:                       # noqa: BLE001
            errs.append(f"{metric}: {str(e)[:90]}")
            continue
        begin = end - dt.timedelta(days=27)
        body = {"timelineSpec": {"aggregationPeriod": "DAILY",
                                 "startTime": {"year": begin.year, "month": begin.month,
                                               "day": begin.day},
                                 "endTime": {"year": end.year, "month": end.month,
                                             "day": end.day}},
                "metrics": [metric, perceived]}
        try:
            d = api.query(name=f"apps/{PLAY_PACKAGE}/{mset}", body=body).execute()
            for name_ in (metric, perceived):
                vals = [float(m["decimalValue"]["value"])
                        for r in d.get("rows", []) for m in r.get("metrics", [])
                        if m.get("metric") == name_ and m.get("decimalValue")]
                if vals:
                    got[name_] = round(sum(vals) / len(vals), 5)
                    got[name_ + "Days"] = len(vals)
                else:
                    notes.append(f"{name_}: too few users for Play to publish a rate")
        except Exception as e:                       # noqa: BLE001
            errs.append(f"{metric}: {str(e)[:90]}")
            continue
        try:
            got.update(_judged_rate(api, f"apps/{PLAY_PACKAGE}/{mset}", body["timelineSpec"], perceived))
        except Exception as e:                       # noqa: BLE001 — the plain mean stands
            notes.append(f"{perceived}: no 28-day figure ({str(e)[:60]})")
    state["health"]["playVitals"] = got
    if notes:
        state["health"]["playVitalsNote"] = "; ".join(notes)
    if errs and not got:
        raise RuntimeError("; ".join(errs))
    return (", ".join(f"{k}={v}" for k, v in got.items() if not k.endswith(("Days", "ByBuild")))
            or "; ".join(notes) or "no data yet")


def _judged_rate(api, name, timeline, perceived):
    """The figure Play holds against its bad-behavior line: 28 days, weighted by
    users, on the newest day. Overall under `perceived`, and per build beside it,
    so a fix can be seen in the build that carries it."""
    metric = perceived + "28dUserWeighted"

    def latest(dims):
        body = {"timelineSpec": timeline, "metrics": [metric]}
        if dims:
            body["dimensions"] = dims
        return latest_by_key(api.query(name=name, body=body).execute().get("rows", []))

    out = {}
    overall = latest([])
    if "" in overall:
        out[perceived] = overall[""]
    by_build = latest(["versionCode"])
    if by_build:
        out[perceived + "ByBuild"] = by_build
    return out


def latest_by_key(rows):
    """Each dimension value's figure on its newest day ('' when not split)."""
    newest = {}
    for r in rows:
        value = (r.get("metrics") or [{}])[0].get("decimalValue", {}).get("value")
        if value is None:
            continue
        t = r.get("startTime", {})
        day = (t.get("year", 0), t.get("month", 0), t.get("day", 0))
        dim = (r.get("dimensions") or [{}])[0]
        key = str(dim.get("stringValue") or dim.get("int64Value") or "")
        if key not in newest or day > newest[key][0]:
            newest[key] = (day, round(float(value), 5))
    return {k: v for k, (_, v) in newest.items()}


def play_crashes(state):
    """The actual crash clusters, worst first — a named stack beats a rate.

    And the axis that decides whether one MATTERS: the last build it was seen
    on, against the build in production. Two clusters here account for 15 of the
    24 affected users and were last seen on build 34 against a live build of 54
    — reporting those as urgent is how a dashboard trains its reader to ignore
    it. Each cluster carries `stale`, and the page acts on it."""
    svc = _reporting()
    start, end = _window()
    iv = {"interval_startTime_year": start.year, "interval_startTime_month": start.month,
          "interval_startTime_day": start.day,
          "interval_endTime_year": end.year, "interval_endTime_month": end.month,
          "interval_endTime_day": end.day}
    d = svc.vitals().errors().issues().search(
        parent=f"apps/{PLAY_PACKAGE}", pageSize=20, orderBy="distinctUsers desc",
        sampleErrorReportLimit=1, **iv).execute()

    live_vc = None                                   # the build actually in production
    for row in state.get("stores", []):
        if row.get("store") == "Google Play" and (row.get("platform") or "").lower() == "production":
            try:
                live_vc = int((row.get("build") or "").split(",")[0])
            except (TypeError, ValueError):
                pass
    rows = []
    for i in d.get("errorIssues", []):
        last_vc = i.get("lastAppVersion", {}).get("versionCode")
        try:
            last_vc = int(last_vc)
        except (TypeError, ValueError):
            last_vc = None
        stale = bool(live_vc and last_vc and last_vc < live_vc)
        rows.append({
            "type": i.get("type"), "cause": clamp(i.get("cause"), 160),
            "location": clamp(i.get("location"), 160),
            "users": int(i.get("distinctUsers") or 0),
            "reports": int(i.get("errorReportCount") or 0),
            "lastSeen": i.get("lastErrorReportTime"),
            "firstBuild": i.get("firstAppVersion", {}).get("versionCode"),
            "lastBuild": str(last_vc) if last_vc is not None else None,
            "api": f"{i.get('firstOsVersion', {}).get('apiLevel')}"
                   f"-{i.get('lastOsVersion', {}).get('apiLevel')}",
            "stale": stale,
            "url": i.get("issueUri"),
            "fixedIn": _fixed_in(i.get("issueUri")),
            "ours": _our_frame(svc, i, iv),
        })
    state["health"]["playCrashes"] = rows
    state["health"]["playLiveBuild"] = live_vc
    fresh = [r for r in rows if not r["stale"]]
    return (f"{len(rows)} cluster(s), {len(fresh)} still on build {live_vc}"
            if live_vc else f"{len(rows)} cluster(s)")


_FIXED: dict | None = None


def _fixed_in(issue_uri):
    """Has this cluster's CAUSE already been fixed in the repo?

    A crash with a fix in hand is a different thing from one nobody has looked
    at — the action is no longer "fix it", it is "ship it" — and a dashboard
    that cannot tell those apart asks for the same work twice. `ops/fixed-in.json`
    records the build that carries the fix; the page compares it to what is
    actually in production."""
    global _FIXED
    if _FIXED is None:
        try:
            _FIXED = json.loads((REPO / "ops" / "fixed-in.json").read_text()).get("clusters", {})
        except (OSError, ValueError):
            _FIXED = {}
    cid = (issue_uri or "").rstrip("/").split("/")[-2] if "/details" in (issue_uri or "") \
        else (issue_uri or "").rstrip("/").split("/")[-1]
    return _FIXED.get(cid)


def _our_frame(svc, issue, iv):
    """The first line of the stack that is OUR code, which is the whole
    difference between 'Compose threw' and 'this list has a duplicate key'."""
    try:
        rep = svc.vitals().errors().reports().search(
            parent=f"apps/{PLAY_PACKAGE}", pageSize=1,
            filter=f'errorIssueId = "{issue["name"].split("/")[-1]}"', **iv).execute()
    except Exception:                                # noqa: BLE001
        return None
    for r in rep.get("errorReports", [])[:1]:
        return clamp(our_line(r.get("reportText") or ""), 300) or None
    return None


def our_line(text):
    """The exception and our first frame, from one report's text.

    An ANR report carries every thread, and only the MAIN one is what stopped
    answering. Read across all of them, a network thread's interceptor was
    published as the cause of ANRs whose main thread was idle."""
    # The first thread listed is the main one, and it is not always called "main":
    # some reports name it by the tail of the package, "rchivewatch.app".
    main = re.search(r'^"[^\n]*?" [^\n]*tid=.*?(?=\n[ \t]*\n|\Z)', text, re.M | re.S)
    lines = (main.group(0) if main else text).splitlines()
    head = next((ln.strip() for ln in lines if ln.strip().startswith("Exception ")), None)
    mine = next((ln.strip() for ln in lines if "app.archivewatch" in ln), None)
    # The app's own watcher, when the report holds it (Decision 207, tools/stall_name.py).
    stall = re.search(r'"(AW m\d[^"\n]*)"', text)
    return " · ".join(x for x in (head, mine, stall and stall.group(1)) if x)


# Play's dimensions, in the order they are worth reading. Every one of these is
# ACCEPTED by the API today and returns nothing, because Play withholds a
# per-dimension figure below a minimum audience — the readers are proven, the
# audience is not there yet, and those are very different sentences.
PLAY_DIMENSIONS = ("countryCode", "deviceModel", "deviceBrand", "versionCode",
                   "apiLevel", "deviceType", "deviceRamBucket")


def play_users(state):
    """Distinct users per day, and the same split every way Play allows.

    This is the usage number Android has been missing. It comes off the same
    metric set as the crash rate — `distinctUsers` is a metric there, not a
    separate API — so it costs one more query and no new credential."""
    svc = _reporting()
    api = svc.vitals().crashrate()
    fresh = api.get(name=f"apps/{PLAY_PACKAGE}/crashRateMetricSet").execute()
    daily = next((f for f in (fresh.get("freshnessInfo") or {}).get("freshnesses", [])
                  if f.get("aggregationPeriod") == "DAILY"), None)
    if not daily:
        raise RuntimeError("Play reports no daily window yet")
    le = daily["latestEndTime"]
    end = dt.date(le["year"], le["month"], le["day"])
    begin = end - dt.timedelta(days=27)

    def q(dims=None):
        body = {"timelineSpec": {"aggregationPeriod": "DAILY",
                                 "startTime": {"year": begin.year, "month": begin.month,
                                               "day": begin.day},
                                 "endTime": {"year": end.year, "month": end.month,
                                             "day": end.day}},
                "metrics": ["distinctUsers"]}
        if dims:
            body["dimensions"] = list(dims)
        return api.query(name=f"apps/{PLAY_PACKAGE}/crashRateMetricSet", body=body).execute()

    def val(row):
        m = (row.get("metrics") or [{}])[0]
        try:
            return float(m.get("decimalValue", {}).get("value") or 0)
        except (TypeError, ValueError):
            return 0.0

    series = []
    for r in q().get("rows", []):
        t = r.get("startTime", {})
        series.append({"date": f"{t.get('year')}-{t.get('month'):02d}-{t.get('day'):02d}",
                       "users": round(val(r), 1)})
    breakdown = {}
    for dim in PLAY_DIMENSIONS:
        try:
            agg = {}
            for r in q([dim]).get("rows", []):
                d0 = (r.get("dimensions") or [{}])[0]
                k = d0.get("stringValue") or d0.get("int64Value") or d0.get("valueLabel")
                if k is None:
                    continue
                agg[str(k)] = round(agg.get(str(k), 0) + val(r), 1)
            if agg:
                breakdown[dim] = dict(sorted(agg.items(), key=lambda kv: -kv[1])[:12])
        except Exception:                            # noqa: BLE001 — one dimension, never the run
            continue
    state["health"]["playUsers"] = {"daily": series, "byDimension": breakdown,
                                    "window": f"{begin.isoformat()}..{end.isoformat()}"}
    if not series and not breakdown:
        return ("every dimension query was accepted and returned nothing — "
                "Play withholds per-user figures below a minimum audience")
    return f"{len(series)} day(s) of users, {len(breakdown)} dimension(s)"


PLAY_REPORT_FILES = ("overview", "country", "device", "os_version",
                     "app_version", "language", "carrier")


def _gcs_bytes(bucket, obj):
    """Read one object as the service account, falling back to the owner's
    gcloud. Play grants bucket access through the CONSOLE, and that grant takes
    hours to reach the bucket's ACLs — so a freshly-permitted service account
    reads 403 while `gcloud` (already the account owner) reads fine. The
    fallback is local-only by nature and simply does not fire in CI."""
    from google.oauth2 import service_account
    from googleapiclient.discovery import build as _build
    key = _kc.play_key()
    scopes = ["https://www.googleapis.com/auth/devstorage.read_only"]
    try:
        if key.strip().startswith("{"):
            creds = service_account.Credentials.from_service_account_info(json.loads(key), scopes=scopes)
        else:
            creds = service_account.Credentials.from_service_account_file(key, scopes=scopes)
        gcs = _build("storage", "v1", credentials=creds, cache_discovery=False)
        return gcs.objects().get_media(bucket=bucket, object=obj).execute(), "service account"
    except Exception:                                # noqa: BLE001
        pass
    try:
        out = subprocess.run(["gcloud", "storage", "cat", f"gs://{bucket}/{obj}"],
                             capture_output=True, timeout=120)
        if out.returncode == 0 and out.stdout:
            return out.stdout, "gcloud"
    except Exception:                                # noqa: BLE001
        pass
    return None, None


def _gcs_updated(bucket, obj):
    """When Google last wrote an object, or None. The newest ROW says how far
    the data reaches; only the object's own write time says whether Google is
    still writing it (play_bucket_probe.py, 2026-09-14 and 2026-10-07)."""
    from google.oauth2 import service_account
    from googleapiclient.discovery import build as _build
    key = _kc.play_key()
    scopes = ["https://www.googleapis.com/auth/devstorage.read_only"]
    try:
        if key.strip().startswith("{"):
            creds = service_account.Credentials.from_service_account_info(json.loads(key), scopes=scopes)
        else:
            creds = service_account.Credentials.from_service_account_file(key, scopes=scopes)
        gcs = _build("storage", "v1", credentials=creds, cache_discovery=False)
        return (gcs.objects().get(bucket=bucket, object=obj).execute().get("updated") or "")[:10] or None
    except Exception:                                # noqa: BLE001
        return None


def _play_csv(raw):
    """Play writes these as UTF-16 with a BOM, which reads as mojibake if you
    assume UTF-8 and produces a header nothing matches."""
    import csv
    import gzip
    import io
    # The objects are stored gzip-encoded. `gcloud storage cp` decompresses on
    # download and `cat` does NOT, so the same file arrives either way depending
    # on how it was fetched — and gzipped bytes parse as a one-column CSV of
    # mojibake rather than failing, which is why this cost a debugging round.
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        text = raw.decode("utf-16", "ignore")
    else:
        text = raw.decode("utf-8-sig", "replace")
    # Normalise the line endings BEFORE the reader sees them: these files are
    # UTF-16 with CRLF, and a stray CR inside a decoded field makes csv report
    # "new-line character seen in unquoted field" for the whole file.
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    return list(csv.DictReader(io.StringIO(text)))


def num_or_none(v):
    """A missing or blank cell is NULL, never zero. A reader that defaults a missing
    column to 0 reports uninstalls that nobody measured."""
    try:
        return int(float(str(v).replace(",", "").strip()))
    except (TypeError, ValueError):
        return None


def total(vals):
    """Sum what exists; None when nothing did."""
    xs = [v for v in vals if v is not None]
    return sum(xs) if xs else None


def play_reports(state):
    """Installs, uninstalls, active devices and their splits, from the Play
    Console's Cloud Storage reports bucket.

    This is the robust half of Play's data and it is in NO API: the Console
    writes monthly CSVs to `gs://pubsite_prod_rev_<id>/stats/`, and unlike the
    Reporting API they carry no minimum-audience threshold — which is why
    installs are readable here while `distinctUsers` is withheld.

    The bucket id is NOT the developer id in the Console URL and cannot be
    derived from it; the Console names it under Download reports -> Statistics
    ("Copy Cloud Storage URI"). The bucket also holds OTHER apps' reports, so
    every object name is package-scoped."""
    bucket = os.environ.get("PLAY_REPORTS_BUCKET", "").strip().replace("gs://", "").strip("/").split("/")[0]
    if not bucket:
        raise RuntimeError("set PLAY_REPORTS_BUCKET (Play Console -> Download reports "
                           "-> Statistics -> Copy Cloud Storage URI)")
    today_ = dt.date.today()
    months, m = [], today_.replace(day=1)
    for _ in range(4):
        months.append(m.strftime("%Y%m"))
        m = (m - dt.timedelta(days=1)).replace(day=1)

    got, how = {}, set()
    for kind in PLAY_REPORT_FILES:
        rows = []
        for ym in months:
            raw, via = _gcs_bytes(bucket, f"stats/installs/installs_{PLAY_PACKAGE}_{ym}_{kind}.csv")
            if not raw:
                continue
            how.add(via)
            try:
                rows.extend(_play_csv(raw))
            except Exception:                        # noqa: BLE001 — one file, never the set
                continue
        if rows:
            got[kind] = rows
    if not got:
        raise RuntimeError(f"no reports readable in gs://{bucket} — a Console grant "
                           f"can take hours to reach the bucket's ACLs")

    daily = [{"date": r.get("Date"),
              "installs": num_or_none(r.get("Daily Device Installs")),
              "uninstalls": num_or_none(r.get("Daily Device Uninstalls")),
              "upgrades": num_or_none(r.get("Daily Device Upgrades")),
              "activeDevices": num_or_none(r.get("Active Device Installs")),
              "userInstalls": num_or_none(r.get("Daily User Installs"))}
             for r in got.get("overview", []) if r.get("Date")]
    daily.sort(key=lambda r: r["date"])

    def split(kind, col):
        agg = {}
        for r in got.get(kind, []):
            k = (r.get(col) or "").strip()
            v = num_or_none(r.get("Daily Device Installs"))
            if not k or v is None:
                continue
            agg[k] = agg.get(k, 0) + v
        return dict(sorted(agg.items(), key=lambda kv: -kv[1])[:12])

    recent = daily[-28:]
    # The install export is the ONE thing in this bucket that can silently go
    # stale: there is no installs metric in ANY version of the Reporting API
    # (v1beta1 and v1alpha1 both expose 25 methods, all vitals), so this CSV is
    # the only route — the same one every third-party analytics service uses.
    # On 2026-09-09 it had not been written since 26 August while `ratings` in
    # the same bucket was written that morning, so 584 installs was a figure
    # from a fortnight ago wearing today's date. Carry the as-of date.
    newest = recent[-1]["date"] if recent else None
    stale_days = None
    if newest:
        try:
            stale_days = (dt.date.today() - dt.date.fromisoformat(newest)).days
        except ValueError:
            stale_days = None
    found_months = {r["date"][:7] for r in recent if r.get("date")}
    state["health"]["playInstalls"] = {
        "asOf": newest,
        "daily": recent,
        "installs28d": total(r["installs"] for r in recent),
        "uninstalls28d": total(r["uninstalls"] for r in recent),
        "activeDevices": (recent[-1]["activeDevices"] if recent else None),
        "byCountry": split("country", "Country"),
        "byDevice": split("device", "Device"),
        "byOs": split("os_version", "Android OS Version"),
        "byVersion": split("app_version", "App Version Code"),
        "byLanguage": split("language", "Language"),
        "readVia": ", ".join(sorted(how)),
        "staleDays": stale_days,
        "monthsFound": sorted(found_months),
        # The export's own column names: the only way to tell a column of zeros from a missing one.
        "columns": sorted({str(k) for r in got.get("overview", []) for k in r}),
    }
    # PLAY'S INSTALL DATA LAGS ~6 DAYS. That is normal and is NOT staleness.
    #
    # Measured 2026-09-14 by listing the bucket (tools/play_bucket_probe.py):
    # the September file was written 09-13 20:40 holding data to 09-08, and the
    # August file's LAST write was 08-26 holding data to 08-21. Two ordinary
    # lags stack — the daily reporting lag, and the fact that the current
    # month's file does not appear until part-way through the month — so early
    # in a month the newest data available can still come from the previous
    # month's file. A reading of "08-21" on 09-13 was both correct and normal.
    #
    # An earlier version of this code called that "Google has stopped writing
    # this export", which was never measured — it was inferred from the newest
    # ROW, which cannot tell a lag from a break. Only the OBJECT's update time
    # can, and it said the export was healthy the whole time.
    #
    # So the alarm is set past both lags: about two weeks with no newer row is
    # genuinely wrong, and anything less is Google being Google.
    if stale_days is not None and stale_days > 14:
        return (f"NO NEW INSTALL ROW IN {stale_days} DAYS — newest is "
                f"{state['health']['playInstalls']['asOf']}. Past the normal ~6-day "
                f"lag and past the monthly-file delay, so check the bucket with "
                f"tools/play_bucket_probe.py before assuming it is a lag. "
                f"{total(r['installs'] for r in recent)} install(s) over {len(recent)} day(s)")
    if stale_days is not None and stale_days > 3:
        return (f"{total(r['installs'] for r in recent)} install(s) over {len(recent)} day(s) "
                f"to {state['health']['playInstalls']['asOf']} "
                f"({stale_days}d behind — Play's normal reporting lag), "
                f"{len(got)} report(s)")
    return (f"{total(r['installs'] for r in recent)} install(s) over {len(recent)} day(s), "
            f"{len(got)} report(s), via {', '.join(sorted(how))}")


def play_daily_exports(state):
    """The Play exports that are still being written — crashes and ratings.

    Worth its own reader because it is the control for the install export:
    same bucket, same account, so if ratings arrives and installs does not, the
    difference is Google's and not ours.

    NOTE, 2026-09-14: that control was once read as proof the install export
    was BROKEN. It was not. Listing the bucket showed installs being written
    daily all along; what looked like a two-week gap was the install file's
    ~6-day data lag plus the current month's file not existing until part-way
    through the month. The control is real; the conclusion drawn from it was
    not, because a file's newest ROW cannot distinguish a lag from a break and
    only its update TIME can. It also fills a gap the APIs cannot: `androidpublisher` serves
    a 7-day review window and the Play listing publishes no rating below a
    minimum audience, but this CSV carries the running average anyway."""
    bucket = os.environ.get("PLAY_REPORTS_BUCKET", "").strip().replace("gs://", "").strip("/").split("/")[0]
    if not bucket:
        raise RuntimeError("set PLAY_REPORTS_BUCKET")
    today_ = dt.date.today()
    months, m = [], today_.replace(day=1)
    for _ in range(3):
        months.append(m.strftime("%Y%m"))
        m = (m - dt.timedelta(days=1)).replace(day=1)

    def num(v, cast=float):
        try:
            return cast(v)
        except (TypeError, ValueError):
            return None

    got = {}
    for kind, folder in (("ratings", "ratings"), ("crashes", "crashes")):
        rows = []
        for ym in months:
            raw, _ = _gcs_bytes(bucket, f"stats/{folder}/{kind}_{PLAY_PACKAGE}_{ym}_overview.csv")
            if not raw:
                continue
            try:
                rows.extend(_play_csv(raw))
            except Exception:                        # noqa: BLE001
                continue
        if rows:
            got[kind] = rows

    out = {}
    for r in got.get("ratings", []):
        if not r.get("Date"):
            continue
        out.setdefault("ratings", []).append({
            "date": r["Date"],
            "daily": num(r.get("Daily Average Rating")),
            "total": num(r.get("Total Average Rating")),
        })
    for r in got.get("crashes", []):
        if not r.get("Date"):
            continue
        out.setdefault("crashes", []).append({
            "date": r["Date"],
            "crashes": num(r.get("Daily Crashes"), int),
            "anrs": num(r.get("Daily ANRs"), int),
        })
    for k in out:
        out[k].sort(key=lambda x: x["date"])
    if not out:
        raise RuntimeError("no ratings or crashes exports readable")
    state["health"]["playDaily"] = {
        k: v[-60:] for k, v in out.items()
    }
    # The freshest date across these IS the control for the install export.
    fresh = max((v[-1]["date"] for v in out.values() if v), default=None)
    state["health"]["playDaily"]["asOf"] = fresh
    return ", ".join(f"{k}: {len(v)} day(s) to {v[-1]['date']}" for k, v in out.items())


def play_acquisition(state):
    """Store-listing acquisitions, visitors and conversion — the FRESH Play
    install signal, and the answer to a broken export rather than a wait for it.

    On 2026-09-09 the installs export had not been written since 26 August,
    while three other report types in the same bucket were written that day
    (ratings 08:32, crashes 14:42, store_performance 15:31). Same bucket, same
    account, same permissions — so it is Google's installs job, not ours, and
    nothing on this side can restart it. The fix is therefore not to wait: this
    report carries an install signal that IS current.

    It is not the same number and must not be labelled as one. "Store listing
    acquisitions" counts installs that came THROUGH the listing; Daily Device
    Installs counts every route. It also carries something the install export
    never had — visitors, and therefore a conversion rate, which is the one
    Play metric that says whether the LISTING is working as opposed to the
    marketing."""
    bucket = os.environ.get("PLAY_REPORTS_BUCKET", "").strip().replace("gs://", "").strip("/").split("/")[0]
    if not bucket:
        raise RuntimeError("set PLAY_REPORTS_BUCKET")
    today_ = dt.date.today()
    months, m = [], today_.replace(day=1)
    for _ in range(3):
        months.append(m.strftime("%Y%m"))
        m = (m - dt.timedelta(days=1)).replace(day=1)

    by_day, by_country, by_source = {}, {}, {}
    written = None
    for ym in months:
        for dim, sink in (("country", by_country), ("traffic_source", by_source)):
            # TWO families live here and only one is current: `total_*` is a
            # rollup that stalled in August alongside the install export, while
            # the plain one was written today. Prefer the plain name; fall back
            # to the rollup for older months where only it exists.
            raw = None
            for stem in ("store_performance", "total_store_performance"):
                obj = f"stats/store_performance/{stem}_{PLAY_PACKAGE}_{ym}_{dim}.csv"
                raw, _ = _gcs_bytes(bucket, obj)
                if raw:
                    break
            if not raw:
                continue
            if dim == "country":
                written = max(filter(None, (written, _gcs_updated(bucket, obj))), default=None)
            try:
                rows = _play_csv(raw)
            except Exception:                        # noqa: BLE001
                continue
            for r in rows:
                day = r.get("Date")
                try:
                    acq = int(float(r.get("Store listing acquisitions") or 0))
                    vis = int(float(r.get("Store listing visitors") or 0))
                except (TypeError, ValueError):
                    continue
                key = (r.get("Country / region") or r.get("Traffic source") or "?").strip()
                if dim == "country" and day:
                    d0 = by_day.setdefault(day, {"acquisitions": 0, "visitors": 0})
                    d0["acquisitions"] += acq
                    d0["visitors"] += vis
                sink[key] = sink.get(key, 0) + acq

    if not by_day:
        raise RuntimeError("no store-performance reports readable")
    daily = [{"date": k, **v} for k, v in sorted(by_day.items())][-60:]
    acq = sum(r["acquisitions"] for r in daily[-28:])
    vis = sum(r["visitors"] for r in daily[-28:])
    top = lambda d: dict(sorted(d.items(), key=lambda kv: -kv[1])[:12])  # noqa: E731
    state["health"]["playAcquisition"] = {
        "daily": daily, "asOf": daily[-1]["date"], "exportWritten": written,
        "acquisitions28d": acq, "visitors28d": vis,
        "conversion28d": round(acq / vis, 4) if vis else None,
        "byCountry": top(by_country), "bySource": top(by_source),
    }
    return (f"{acq} acquisition(s) from {vis} visitor(s) to {daily[-1]['date']}"
            + (f", {acq / vis:.0%} conversion" if vis else ""))


PLAY_LISTING_MANUAL = REPO / "ops" / "play-listing-manual.json"


def play_listing_manual(state):
    """Google's CURRENT store-listing metrics (unique user install clicks,
    visitors), read by hand from the Play Console into
    ops/play-listing-manual.json. Nothing else carries them: the bucket's
    store_performance export holds the legacy acquisitions and stopped at
    09-24, the Console's own legacy series stops at 09-28, the Reporting API
    is vitals only, and the Console's stats service refuses every credential
    a program can hold (PULSE-ANALYTICS §11b). Install clicks are NOT
    acquisitions (09-24: 37 clicks, 27 acquisitions), so they are their own
    series and never spliced into playAcquisition."""
    if not PLAY_LISTING_MANUAL.exists():
        raise RuntimeError("no ops/play-listing-manual.json")
    doc = json.loads(PLAY_LISTING_MANUAL.read_text(encoding="utf-8"))
    daily = sorted((r for r in doc.get("daily") or [] if r.get("date")), key=lambda r: r["date"])
    if not daily:
        raise RuntimeError("ops/play-listing-manual.json has no days")
    state["health"]["playListing"] = {"daily": daily, "asOf": daily[-1]["date"],
                                      "readAt": doc.get("readAt"), "source": "Play Console, read by hand"}
    return (f"{sum(r.get('clicks') or 0 for r in daily[-28:])} install click(s) to "
            f"{daily[-1]['date']}, read by hand on {doc.get('readAt')}")


def play_rating(state):
    """Public Play listing rating, scraped from the store page's own JSON-LD-ish
    payload. Best effort: Play has no public ratings API."""
    html = get(f"https://play.google.com/store/apps/details?id={PLAY_PACKAGE}&hl=en&gl=US").decode("utf-8", "replace")
    m = re.search(r'\[\[\["([0-9]\.[0-9])"\]\],\[\[', html)
    avg = float(m.group(1)) if m else None
    c = re.search(r'(\d[\d,]*)\s*(?:reviews|ratings)', html)
    cnt = int(c.group(1).replace(",", "")) if c else None
    via = "the store page"
    if avg is None:
        # The listing's markup moves, and a missed scrape read as "no rating
        # yet" while Play's own daily export held 3.25. The export's `total`
        # is Play's cumulative average; use it, and say that is the source.
        rs = [r for r in (((state.get("health") or {}).get("playDaily") or {}).get("ratings") or [])
              if isinstance(r.get("total"), (int, float))]
        if rs:
            avg, via = round(float(rs[-1]["total"]), 2), f"Play's daily export to {rs[-1].get('date')}"
    if avg is None and cnt is None:
        raise RuntimeError("Play listing carries no rating yet")
    state["ratings"].append({
        "store": "Google Play", "average": avg, "count": cnt, "via": via,
        "url": f"https://play.google.com/store/apps/details?id={PLAY_PACKAGE}",
    })
    return f"{avg} from {cnt if cnt is not None else 'an uncounted number of'} rating(s), via {via}"

# ─────────────────────────────────────────────────── Who is talking about us

def _mention(state, source, title, body, url, author=None, date=None, extra=None):
    if not relevant(title, body, url):
        return False
    state["mentions"].append({
        "source": source, "title": clamp(title, 160), "excerpt": clamp(body, 400),
        "url": url, "author": author, "date": date, **(extra or {}),
    })
    return True


def mentions_reddit(state):
    """Reddit's JSON search refuses an unauthenticated caller (403); the RSS of
    the SAME search answers 200. It is rate-limited hard, so one query, and the
    results are fuzzy — `relevant()` is what makes them usable."""
    import xml.etree.ElementTree as ET
    ns = {"a": "http://www.w3.org/2005/Atom"}
    q = urllib.parse.quote('archivewatch OR "archive watch" apple tv')
    xml = get(f"https://www.reddit.com/search.rss?q={q}&sort=new&limit=50")
    kept = 0
    for e in ET.fromstring(xml).findall("a:entry", ns):
        title = e.findtext("a:title", "", ns)
        body = re.sub(r"<[^>]+>", " ", e.findtext("a:content", "", ns) or "")
        ln = e.find("a:link", ns)
        link = ln.get("href") if ln is not None else ""
        auth = e.findtext("a:author/a:name", "", ns)
        kept += _mention(state, "Reddit", title, body, link, auth, e.findtext("a:updated", "", ns))
    return f"{kept} kept"


def mentions_hn(state):
    d = get_json("https://hn.algolia.com/api/v1/search?query=" +
                 urllib.parse.quote("archivewatch OR \"archive watch\"") + "&hitsPerPage=40")
    kept = 0
    for h in d.get("hits", []):
        title = h.get("title") or h.get("story_title") or ""
        url = h.get("url") or f"https://news.ycombinator.com/item?id={h.get('objectID')}"
        kept += _mention(state, "Hacker News", title, h.get("comment_text") or h.get("story_text") or "",
                         url, h.get("author"), h.get("created_at"),
                         {"points": h.get("points"), "comments": h.get("num_comments")})
    return f"{kept} kept of {d.get('nbHits', 0)}"


def mentions_lemmy(state):
    kept = 0
    for host in ("lemmy.world", "lemmy.ml"):
        try:
            d = get_json(f"https://{host}/api/v3/search?q=archivewatch&type_=All&limit=20")
        except Exception:
            continue
        for p in d.get("posts", []):
            po = p.get("post", {})
            kept += _mention(state, "Lemmy", po.get("name", ""), po.get("body", ""),
                             po.get("ap_id") or f"https://{host}/post/{po.get('id')}",
                             (p.get("creator") or {}).get("name"), po.get("published"))
        for c in d.get("comments", []):
            co = c.get("comment", {})
            kept += _mention(state, "Lemmy", (c.get("post") or {}).get("name", ""), co.get("content", ""),
                             co.get("ap_id", ""), (c.get("creator") or {}).get("name"), co.get("published"))
    return f"{kept} kept"


def mentions_news(state):
    """Google News RSS — the only free route to press coverage."""
    import xml.etree.ElementTree as ET
    q = urllib.parse.quote('"Archive Watch" (app OR "Apple TV" OR Roku OR "public domain")')
    xml = get(f"https://news.google.com/rss/search?q={q}&hl=en-US&gl=US&ceid=US:en")
    kept = 0
    for it in ET.fromstring(xml).iter("item"):
        kept += _mention(state, "News", it.findtext("title", ""), it.findtext("description", ""),
                         it.findtext("link", ""), it.findtext("source", ""), it.findtext("pubDate", ""))
    return f"{kept} kept"


def mentions_bluesky(state):
    """Our own credential, used to search the whole network — not just our posts."""
    handle, pw = os.environ.get("BLUESKY_HANDLE"), os.environ.get("BLUESKY_APP_PASSWORD")
    if not (handle and pw):
        raise RuntimeError("no Bluesky credential in this environment")
    sess = json.loads(urllib.request.urlopen(urllib.request.Request(
        "https://bsky.social/xrpc/com.atproto.server.createSession",
        data=json.dumps({"identifier": handle, "password": pw}).encode(),
        headers={"Content-Type": "application/json", "User-Agent": UA}), timeout=25).read())
    hdr = {"Authorization": "Bearer " + sess["accessJwt"]}
    kept = 0
    for q in ("archivewatch.org", "archive watch app", "archivewatch"):
        try:
            d = get_json("https://bsky.social/xrpc/app.bsky.feed.searchPosts?limit=25&q=" +
                         urllib.parse.quote(q), hdr)
        except Exception:
            continue
        for p in d.get("posts", []):
            a = p.get("author", {})
            if a.get("handle") == handle:            # our own programme, counted elsewhere
                continue
            uri = p.get("uri", "").split("/")[-1]
            kept += _mention(state, "Bluesky", "", (p.get("record") or {}).get("text", ""),
                             f"https://bsky.app/profile/{a.get('handle')}/post/{uri}",
                             a.get("handle"), (p.get("record") or {}).get("createdAt"),
                             {"likes": p.get("likeCount"), "reposts": p.get("repostCount")})
    return f"{kept} kept"


def mentions_mastodon(state):
    inst = (os.environ.get("MASTODON_INSTANCE") or os.environ.get("MASTODON_BASE_URL") or "").rstrip("/")
    tok = os.environ.get("MASTODON_ACCESS_TOKEN")
    if not (inst and tok):
        raise RuntimeError("no Mastodon credential in this environment")
    try:                                             # who are WE on this instance
        me = get_json(f"{inst}/api/v1/accounts/verify_credentials",
                      {"Authorization": "Bearer " + tok}).get("acct", "")
    except Exception:                                # noqa: BLE001
        me = ""
    kept = 0
    for q in ("archivewatch.org", "archivewatch"):
        d = get_json(f"{inst}/api/v2/search?type=statuses&limit=20&q=" + urllib.parse.quote(q),
                     {"Authorization": "Bearer " + tok})
        for s in d.get("statuses", []):
            acct = (s.get("account") or {}).get("acct", "")
            if me and acct == me:                    # our own programme, not a mention
                continue
            kept += _mention(state, "Mastodon", "", re.sub(r"<[^>]+>", " ", s.get("content", "")),
                             s.get("url", ""), acct, s.get("created_at"),
                             {"likes": s.get("favourites_count"), "reposts": s.get("reblogs_count")})
    return f"{kept} kept"


# ─────────────────────────────────────────────────────── The social programme

def social_program(state):
    """What we posted, and what it did — joined from the two files the
    programme already keeps. `social_metrics.py` is the reader; this only
    presents what it has already measured."""
    led = json.loads((REPO / "social" / "posted.json").read_text()).get("posts", [])
    met = json.loads((REPO / "social" / "metrics.json").read_text()).get("samples", [])
    best = {}
    for s in met:                                    # the LATEST window per post wins
        k = s.get("url")
        if k and (k not in best or (s.get("sampled") or "") > (best[k].get("sampled") or "")):
            best[k] = s
    posts, per = [], {}
    for row in sorted(led, key=lambda r: r.get("at") or "", reverse=True):
        m = (best.get(row.get("url")) or {}).get("metrics") or {}
        posts.append({
            "at": row.get("at"), "platform": row.get("platform"), "title": row.get("title"),
            "id": row.get("id"), "slot": row.get("slot"), "format": row.get("format"),
            "url": row.get("url"),
            "likes": m.get("likes"), "reposts": m.get("reposts"),
            "replies": m.get("replies"), "views": m.get("views"),
            "window": (best.get(row.get("url")) or {}).get("window"),
        })
        p = per.setdefault(row.get("platform"), {"posts": 0, "likes": 0, "replies": 0,
                                                 "reposts": 0, "views": 0, "measured": 0})
        p["posts"] += 1
        if m:
            p["measured"] += 1
            for k in ("likes", "replies", "reposts", "views"):
                p[k] += int(m.get(k) or 0)
    state["social"] = {"posts": posts[:120], "byPlatform": per,
                       "totalPosts": len(led), "measured": len(best)}
    return f"{len(led)} post(s) across {len(per)} platform(s), {len(best)} measured"


def social_reach(state):
    """Follower counts — the one number that says whether the programme is
    building anything, as opposed to shouting into a new room every day."""
    got = {}
    handle, pw = os.environ.get("BLUESKY_HANDLE"), os.environ.get("BLUESKY_APP_PASSWORD")
    if handle:
        try:
            d = get_json("https://public.api.bsky.app/xrpc/app.bsky.actor.getProfile?actor=" +
                         urllib.parse.quote(handle))
            got["bluesky"] = {"followers": d.get("followersCount"), "posts": d.get("postsCount")}
        except Exception as e:                       # noqa: BLE001
            got["bluesky"] = {"error": str(e)[:80]}
    inst = (os.environ.get("MASTODON_INSTANCE") or os.environ.get("MASTODON_BASE_URL") or "").rstrip("/")
    tok = os.environ.get("MASTODON_ACCESS_TOKEN")
    if inst and tok:
        try:
            d = get_json(f"{inst}/api/v1/accounts/verify_credentials",
                         {"Authorization": "Bearer " + tok})
            got["mastodon"] = {"followers": d.get("followers_count"), "posts": d.get("statuses_count")}
        except Exception as e:                       # noqa: BLE001
            got["mastodon"] = {"error": str(e)[:80]}
    uid, itok = os.environ.get("IG_USER_ID"), os.environ.get("IG_ACCESS_TOKEN")
    if uid and itok:
        try:
            d = get_json(f"https://graph.instagram.com/v21.0/{uid}"
                         f"?fields=followers_count,media_count&access_token={itok}")
            got["instagram"] = {"followers": d.get("followers_count"), "posts": d.get("media_count")}
        except Exception as e:                       # noqa: BLE001
            got["instagram"] = {"error": str(e)[:80]}
    if not got:
        raise RuntimeError("no social credential in this environment")
    state["social"]["reach"] = got
    return ", ".join(f"{k}={v.get('followers')}" for k, v in got.items())


def social_replies(state):
    """A reply to one of our posts is the cheapest user research there is —
    surfaced as a mention so it lands in the same reading list."""
    handle, pw = os.environ.get("BLUESKY_HANDLE"), os.environ.get("BLUESKY_APP_PASSWORD")
    if not (handle and pw):
        raise RuntimeError("no Bluesky credential in this environment")
    sess = json.loads(urllib.request.urlopen(urllib.request.Request(
        "https://bsky.social/xrpc/com.atproto.server.createSession",
        data=json.dumps({"identifier": handle, "password": pw}).encode(),
        headers={"Content-Type": "application/json", "User-Agent": UA}), timeout=25).read())
    hdr = {"Authorization": "Bearer " + sess["accessJwt"]}
    d = get_json("https://bsky.social/xrpc/app.bsky.notification.listNotifications?limit=60", hdr)
    kept = 0
    for n in d.get("notifications", []):
        if n.get("reason") not in ("reply", "mention", "quote"):
            continue
        a = n.get("author", {})
        if a.get("handle") == handle:
            continue
        uri = n.get("uri", "").split("/")[-1]
        state["mentions"].append({
            "source": "Bluesky reply", "title": n.get("reason", "").title(),
            "excerpt": clamp((n.get("record") or {}).get("text", ""), 400),
            "url": f"https://bsky.app/profile/{a.get('handle')}/post/{uri}",
            "author": a.get("handle"), "date": n.get("indexedAt"),
        })
        kept += 1
    return f"{kept} reply/mention notification(s)"


def social_liveness(state):
    """Ask each platform whether the post is STILL THERE.

    The ledger records what we published, not what survived: the owner deleted
    several early videos by hand, and the dashboard went on counting them. A
    post that no longer exists is not reach, and reporting it as reach is the
    same confident-absence this tool exists to avoid — pointed at ourselves.

    Every check is a positive test: a post is `live` only when a platform
    CONFIRMS it. A reader that cannot answer leaves `live: null`, which the page
    renders as unknown rather than as gone — deleting a row on a network blip
    would be its own kind of lie."""
    posts = state.get("social", {}).get("posts") or []
    if not posts:
        raise RuntimeError("no posts in the ledger yet")

    bsky_hdr = None
    handle, pw = os.environ.get("BLUESKY_HANDLE"), os.environ.get("BLUESKY_APP_PASSWORD")
    if handle and pw:
        try:
            sess = json.loads(urllib.request.urlopen(urllib.request.Request(
                "https://bsky.social/xrpc/com.atproto.server.createSession",
                data=json.dumps({"identifier": handle, "password": pw}).encode(),
                headers={"Content-Type": "application/json", "User-Agent": UA}), timeout=25).read())
            bsky_hdr = {"Authorization": "Bearer " + sess["accessJwt"]}
        except Exception:                            # noqa: BLE001
            bsky_hdr = None

    yt_hdr = None
    cid, csec = os.environ.get("YOUTUBE_CLIENT_ID"), os.environ.get("YOUTUBE_CLIENT_SECRET")
    rtok = os.environ.get("YOUTUBE_REFRESH_TOKEN")
    if cid and csec and rtok:
        try:
            body = urllib.parse.urlencode({"client_id": cid, "client_secret": csec,
                                           "refresh_token": rtok,
                                           "grant_type": "refresh_token"}).encode()
            tok = json.loads(urllib.request.urlopen(urllib.request.Request(
                "https://oauth2.googleapis.com/token", data=body,
                headers={"Content-Type": "application/x-www-form-urlencoded"}),
                timeout=25).read())["access_token"]
            yt_hdr = {"Authorization": "Bearer " + tok}
        except Exception:                            # noqa: BLE001
            yt_hdr = None

    # The author feed is PUBLIC, so this must not be gated on holding a
    # credential — the handle is in the post URLs the ledger already has.
    who = handle or next((r["url"].split("/profile/")[1].split("/")[0]
                          for r in posts
                          if r.get("platform") == "bluesky" and "/profile/" in (r.get("url") or "")),
                         None)
    bsky_live = None
    if who:
        try:
            live, cursor = set(), None
            for _ in range(4):
                u = ("https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed"
                     f"?actor={urllib.parse.quote(who)}&limit=100")
                if cursor:
                    u += f"&cursor={urllib.parse.quote(cursor)}"
                d = get_json(u)
                for it in d.get("feed", []):
                    live.add((it.get("post", {}).get("uri") or "").rstrip("/").split("/")[-1])
                cursor = d.get("cursor")
                if not cursor:
                    break
            bsky_live = live
        except Exception:                            # noqa: BLE001
            bsky_live = None

    inst = (os.environ.get("MASTODON_INSTANCE") or os.environ.get("MASTODON_BASE_URL") or "").rstrip("/")
    mtok = os.environ.get("MASTODON_ACCESS_TOKEN")
    igtok = os.environ.get("IG_ACCESS_TOKEN")
    thtok = os.environ.get("THREADS_ACCESS_TOKEN")

    def check(row):
        plat, url = row.get("platform"), row.get("url") or ""
        try:
            if plat == "bluesky":
                # The author feed is ONE public call for every post, needs no
                # auth, and compares the record keys the ledger already holds.
                # The first version built at://<handle>/... — an AT-URI takes a
                # DID, not a handle, so getPosts answered nothing for every
                # post and all five came back "unknown" while three were live.
                if bsky_live is None:
                    return None
                return url.rstrip("/").split("/")[-1] in bsky_live
            if plat == "mastodon":
                sid = url.rstrip("/").split("/")[-1]
                if not (inst and mtok and sid.isdigit()):
                    return None
                try:
                    get_json(f"{inst}/api/v1/statuses/{sid}", {"Authorization": "Bearer " + mtok})
                    return True
                except urllib.error.HTTPError as e:
                    return False if e.code in (404, 410) else None
            if plat == "youtube":
                m = re.search(r"(?:shorts/|watch\?v=|youtu\.be/)([\w-]{6,})", url)
                if not (yt_hdr and m):
                    return None
                d = get_json("https://www.googleapis.com/youtube/v3/videos?part=id&id="
                             + m.group(1), yt_hdr)
                return bool(d.get("items"))
            if plat in ("instagram", "threads"):
                mid = row.get("mediaId") or re.search(r"/(\d{10,})/?$", url)
                mid = mid.group(1) if hasattr(mid, "group") else mid
                tok = igtok if plat == "instagram" else thtok
                if not (mid and tok):
                    return None
                host = "graph.instagram.com" if plat == "instagram" else "graph.threads.net"
                try:
                    get_json(f"https://{host}/v21.0/{mid}?fields=id&access_token={tok}")
                    return True
                except urllib.error.HTTPError as e:
                    return False if e.code in (400, 404) else None
        except Exception:                            # noqa: BLE001
            return None
        return None

    live = gone = unknown = 0
    for row in posts:
        v = check(row)
        row["live"] = v
        if v is True:
            live += 1
        elif v is False:
            gone += 1
        else:
            unknown += 1

    # Counts follow what SURVIVED. A deleted post is kept in the list, marked,
    # because "we posted this and it is gone" is itself worth seeing.
    per = {}
    for row in posts:
        if row.get("live") is False:
            continue
        p2 = per.setdefault(row.get("platform"), {"posts": 0, "likes": 0, "replies": 0,
                                                  "reposts": 0, "views": 0, "measured": 0})
        p2["posts"] += 1
        if row.get("likes") is not None:
            p2["measured"] += 1
            for k in ("likes", "replies", "reposts", "views"):
                p2[k] += int(row.get(k) or 0)
    state["social"]["byPlatform"] = per
    state["social"]["totalPosts"] = live + unknown
    state["social"]["deleted"] = gone
    state["social"]["unverified"] = unknown
    return f"{live} live, {gone} deleted, {unknown} could not be checked"


def youtube_channel(state):
    """Views and comments on the teasers — the only platform here that reports
    how many people actually WATCHED."""
    cid, csec = os.environ.get("YOUTUBE_CLIENT_ID"), os.environ.get("YOUTUBE_CLIENT_SECRET")
    rtok = os.environ.get("YOUTUBE_REFRESH_TOKEN")
    if not (cid and csec and rtok):
        raise RuntimeError("no YouTube credential in this environment")
    body = urllib.parse.urlencode({"client_id": cid, "client_secret": csec,
                                   "refresh_token": rtok, "grant_type": "refresh_token"}).encode()
    tok = json.loads(urllib.request.urlopen(urllib.request.Request(
        "https://oauth2.googleapis.com/token", data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"}), timeout=25).read())["access_token"]
    hdr = {"Authorization": "Bearer " + tok}
    # The programme's token holds `youtube.upload` ONLY, and deliberately so —
    # tools/youtube_refresh_token.py says "ask for no more than that", and a
    # token that can post but cannot read the account is the right trade for a
    # secret sitting in CI. Reading stats and comments needs `youtube.readonly`.
    # So a 403 here is a CHOICE, not a fault, and it is reported as one.
    note = []
    try:
        ch = get_json("https://www.googleapis.com/youtube/v3/channels"
                      "?part=statistics&mine=true", hdr)
        items = ch.get("items", [])
        if items:
            st = items[0].get("statistics", {})
            state["social"].setdefault("reach", {})["youtube"] = {
                "followers": int(st.get("subscriberCount") or 0),
                "posts": int(st.get("videoCount") or 0),
                "views": int(st.get("viewCount") or 0),
            }
            note.append("channel read")
    except urllib.error.HTTPError as e:
        if e.code != 403:
            raise
        state["social"].setdefault("reach", {})["youtube"] = {
            "error": "the poster's token is youtube.upload only, by design — "
                     "stats need youtube.readonly",
        }
        note.append("stats need youtube.readonly (the token is upload-only, by design)")
    kept = 0
    for row in state.get("social", {}).get("posts", []):
        if row.get("platform") != "youtube" or not row.get("url"):
            continue
        vid = re.search(r"(?:shorts/|watch\?v=|youtu\.be/)([\w-]{6,})", row["url"])
        if not vid:
            continue
        try:
            d = get_json("https://www.googleapis.com/youtube/v3/commentThreads?part=snippet&maxResults=20"
                         f"&videoId={vid.group(1)}", hdr)
        except Exception:
            continue
        for c in d.get("items", []):
            sn = (((c.get("snippet") or {}).get("topLevelComment") or {}).get("snippet") or {})
            state["mentions"].append({
                "source": "YouTube comment", "title": row.get("title") or "",
                "excerpt": clamp(sn.get("textOriginal"), 400),
                "url": row["url"], "author": sn.get("authorDisplayName"),
                "date": sn.get("publishedAt"), "likes": sn.get("likeCount"),
            })
            kept += 1
    note.append(f"{kept} comment(s)")
    return ", ".join(note)


# ──────────────────────────────────────────── Things that need fixing / GitHub

def gh(args, default=None):
    try:
        return json.loads(subprocess.run(["gh", *args], capture_output=True, text=True,
                                         timeout=90, check=True).stdout or "null")
    except Exception:                                # noqa: BLE001
        return default


def github(state):
    r = gh(["api", f"repos/{GH_REPO}"], {})
    traffic = gh(["api", f"repos/{GH_REPO}/traffic/views"], {}) or {}
    clones = gh(["api", f"repos/{GH_REPO}/traffic/clones"], {}) or {}
    state["github"] = {
        "stars": r.get("stargazers_count"), "forks": r.get("forks_count"),
        "watchers": r.get("subscribers_count"), "openIssues": r.get("open_issues_count"),
        "views14d": traffic.get("count"), "uniques14d": traffic.get("uniques"),
        "clones14d": clones.get("count"),
        "url": f"https://github.com/{GH_REPO}",
    }
    issues = gh(["api", f"repos/{GH_REPO}/issues?state=open&per_page=20&sort=updated"], []) or []
    state["health"]["issues"] = [{
        "number": i.get("number"), "title": clamp(i.get("title"), 140),
        "url": i.get("html_url"),
        "updated": i.get("updated_at"), "labels": [l["name"] for l in i.get("labels", [])],
        "external": (i.get("user") or {}).get("login") not in ("bhwilkoff", "github-actions[bot]"),
    } for i in issues if "pull_request" not in i]
    ext = sum(1 for i in state["health"]["issues"] if i["external"])
    return f"{r.get('stargazers_count')} star(s), {len(state['health']['issues'])} open issue(s), {ext} from outside"


def workflows(state):
    """The fleet's own verdict, from the auditor that already exists. Its
    printed lines ARE the interface — the same regex `report_workflow_health.py`
    reads, so the two can never disagree about what a finding is."""
    p = subprocess.run([sys.executable, str(REPO / "tools" / "audit_workflow_health.py")],
                       capture_output=True, text=True, timeout=900, cwd=str(REPO))
    findings = []
    for line in (p.stdout or "").splitlines():
        m = re.match(r"\s*(BROKEN|KILLED|FAILED|DROPPED|STALE|SILENT|DRAINED)\s+(.+)", line)
        if m:
            findings.append({"severity": m.group(1), "workflow": clamp(m.group(2), 160)})
    state["health"]["workflows"] = findings[:40]
    urgent = [f for f in findings if f["severity"] in ("BROKEN", "KILLED")]
    return f"{len(findings)} finding(s), {len(urgent)} urgent"


def catalog(state):
    """How big and how healthy the thing we are actually shipping is."""
    try:
        d = get_json("https://archivewatch.org/catalog-index.json", timeout=90)
    except Exception as e:                           # noqa: BLE001
        raise RuntimeError(f"catalog-index unreachable: {str(e)[:100]}")
    rows = d.get("items") or d.get("rows") or []
    fields = d.get("fields") or []
    idx = {n: i for i, n in enumerate(fields)}

    def col(name):
        return idx.get(name)

    def count(name, want=1):
        c = col(name)
        return sum(1 for r in rows if c is not None and len(r) > c and r[c] == want)

    state["health"]["catalog"] = {
        "schema": d.get("schema"), "items": len(rows),
        "playable": count("playable"), "professionalArt": count("pro"),
        "withBif": count("bif"), "builtAt": d.get("updatedAt") or None,
    }
    return f"{len(rows)} items, schema {d.get('schema')}"


# ──────────────────────────────────────────────────── What people are ASKING

WANT = re.compile(
    r"\b(wish|would love|would like|please add|hope (?:you|they)|any chance|"
    r"feature request|it needs|needs? to|should (?:be able|have|add|support)|"
    r"can you (?:add|make|support)|missing|would be (?:great|nice|amazing)|"
    r"my only (?:complaint|gripe|wish)|the one thing)\b", re.I)
LOVE = re.compile(
    r"\b(love|loving|amazing|excellent|perfect|fantastic|brilliant|"
    r"beautiful|so good|well done|thank you|thanks for|best app|"
    r"exactly what|intuitive|works (?:really |very )?well|works great|"
    r"easy to use|great app|impressive|delightful|a joy)\b", re.I)


def sentences(text):
    return [s.strip() for s in re.split(r"(?<=[.!?])\s+|\n+", text or "") if len(s.strip()) > 12]


# The counter's origin. A workers.dev subdomain needs no DNS at all, which is
# why it is the default shape; set AW_PULSE_COUNTER once the Worker is deployed.
WEB_COUNTER = (os.environ.get("AW_PULSE_COUNTER", "") or "").rstrip("/")


def web_usage(state):
    """Page views on archivewatch.org, from the counter we own.

    The site produced NO usage data at all before this: GitHub Pages keeps no
    logs we can read, so there was nothing to recover after the fact. Every
    route to measuring it changes what privacy.html promises, and the one
    chosen changes it least — a first-party counter whose entire storage is
    `day | path-shape | count`, with no third party in the path.

    What that costs is real and worth stating: there are no referrers, no
    countries, no returning-visitor rate and no funnel here, because none of
    those can be collected without keeping something about a person. What it
    buys is that the sentence in privacy.html is true."""
    if not WEB_COUNTER:
        raise RuntimeError("set AW_PULSE_COUNTER to the counter's origin "
                           "(the workers.dev URL that `wrangler deploy` prints)")
    d = get_json(f"{WEB_COUNTER}/views?days=90", timeout=30)
    rows = d.get("rows") or []
    if not rows:
        raise RuntimeError("the counter is reachable but has no rows yet — "
                           "either it was just deployed, or the beacon is not live")
    # A VISIT and a ROUTE VIEW are different measurements and summing them
    # reports navigation as audience: one page load that walks six surfaces is
    # one visit and seven beacons. `(visit)` is the counter's own key for the
    # former; everything else is a surface.
    by_day, by_path, visits_by_day = {}, {}, {}
    for r in rows:
        day, path, n = r.get("day"), r.get("path"), int(r.get("count") or 0)
        if not day:
            continue
        if path == "(visit)":
            visits_by_day[day] = visits_by_day.get(day, 0) + n
            continue
        by_day[day] = by_day.get(day, 0) + n
        by_path[path or "?"] = by_path.get(path or "?", 0) + n
    daily = [{"date": k,
              "views": by_day.get(k, 0),
              "visits": visits_by_day.get(k, 0)}
             for k in sorted(set(by_day) | set(visits_by_day))]
    state["health"]["webUsage"] = {
        "daily": daily,
        "views28d": sum(r["views"] for r in daily[-28:]),
        "views7d": sum(r["views"] for r in daily[-7:]),
        "visits28d": sum(r["visits"] for r in daily[-28:]),
        "visits7d": sum(r["visits"] for r in daily[-7:]),
        "byPath": dict(sorted(by_path.items(), key=lambda kv: -kv[1])[:12]),
        "since": d.get("since"),
        # Before 2026-09-10 the beacon sent location.pathname, which on a hash
        # router is "/" on EVERY surface — so older rows are route views with
        # the breakdown collapsed, and carry no visit count at all. The two
        # eras are not comparable and the page says so rather than drawing one
        # line through them.
        "splitFrom": "2026-09-10",
    }
    return (f"{sum(by_day.values())} route view(s) and {sum(visits_by_day.values())} "
            f"visit(s) over {len(daily)} day(s), {len(by_path)} surface(s)")


def apple_downloads(state):
    """Daily first-time installs, split by DEVICE, country and version.

    Two things this report does that are easy to get wrong:

    * It covers the whole VENDOR ACCOUNT, not one app. Ours arrived mixed with
      another title's, and the first version of this reader counted both — 15
      of 201 units over eight days belonged to a different product. Filter on
      `Apple Identifier`.
    * `Device` is the platform split Apple otherwise makes hard to get: iPhone,
      iPad, Apple TV, Desktop. It is the only per-platform install number on
      the Apple side, and it is right here in a column.

    Needs the account's VENDOR NUMBER and a key whose role is Sales and
    Reports; see docs/PULSE.md."""
    vendor = os.environ.get("ASC_VENDOR_NUMBER", "").strip()
    if not vendor:
        raise RuntimeError("set ASC_VENDOR_NUMBER (App Store Connect -> "
                           "Payments and Financial Reports) to read downloads")
    import gzip
    # Apple's Product Type Identifiers for a FIRST download. The Mac codes are
    # a different family and were missing, which is why macOS read ZERO while
    # App Store Connect showed installs (owner, 2026-09-14). iOS/tvOS codes are
    # digit-led (1, 1T, 1E…); MAC apps are F-led (F1 free, FI1 in-app), and
    # nothing about the iOS codes hints that a second family exists.
    FIRST = {"1", "1T", "1E", "1EP", "1EU", "IA1",     # iPhone / iPad / Apple TV
             "F1", "FI1"}                              # Mac
    # Anything we skipped, counted. A code we do not recognise is the ONLY way
    # this reader can under-report, and it does so silently — the number simply
    # comes out smaller and looks like a quiet week. Recording the skipped
    # codes turns the next missing family into a line on the dashboard instead
    # of a platform that reads zero for a month.
    skipped: dict = {}
    days, by_dev, by_country, by_version = [], {}, {}, {}
    per_day_dev: dict = {}
    # Per-DEVICE breakdowns as well as the account-wide ones. Each row carries
    # both Device and Country, so a tvOS section can show tvOS's own countries
    # rather than Apple's total — which is what it showed at first, labelled
    # "tvOS · Where they are · US 254" when 254 was every Apple device.
    dev_country: dict = {}
    dev_version: dict = {}
    for back in range(1, 32):
        day = (dt.date.today() - dt.timedelta(days=back)).isoformat()
        ep = ("v1/salesReports?filter[frequency]=DAILY&filter[reportType]=SALES"
              f"&filter[reportSubType]=SUMMARY&filter[vendorNumber]={vendor}"
              f"&filter[reportDate]={day}")
        try:
            raw = gzip.decompress(_asc_raw(ep, "application/a-gzip", reports=True))
        except urllib.error.HTTPError as e:
            if e.code == 404:                        # no report for that day
                continue
            if e.code == 403:
                raise RuntimeError(
                    "the API key in use has no Sales and Reports access, and a key "
                    "cannot be widened after it is created — generate one with the "
                    "Sales and Reports role and set ASC_REPORTS_KEY_ID / "
                    "ASC_REPORTS_KEY_P8 (see docs/PULSE.md)") from None
            raise
        except OSError:
            continue
        lines = raw.decode("utf-8", "replace").splitlines()
        if len(lines) < 2:
            continue
        head = lines[0].split("\t")
        idx = {n: i for i, n in enumerate(head)}
        need = ("Units", "Product Type Identifier", "Apple Identifier")
        if any(n not in idx for n in need):
            continue
        total = 0
        for ln in lines[1:]:
            f = ln.split("\t")
            if len(f) <= max(idx.values()):
                continue
            if APPLE_APP_ID and f[idx["Apple Identifier"]].strip() != APPLE_APP_ID:
                continue                             # another app in the same report
            _pt = f[idx["Product Type Identifier"]].strip()
            if _pt not in FIRST:
                try:
                    skipped[_pt] = skipped.get(_pt, 0) + int(f[idx["Units"]])
                except (ValueError, KeyError):
                    skipped[_pt] = skipped.get(_pt, 0)
                continue                             # an update is not a new person
            try:
                u = int(f[idx["Units"]])
            except ValueError:
                continue
            total += u
            d = (f[idx["Device"]].strip() if "Device" in idx else "") or "Unknown"
            by_dev[d] = by_dev.get(d, 0) + u
            per_day_dev.setdefault(day, {})[d] = per_day_dev.setdefault(day, {}).get(d, 0) + u
            if "Country Code" in idx:
                c = f[idx["Country Code"]].strip() or "??"
                by_country[c] = by_country.get(c, 0) + u
                dc = dev_country.setdefault(d, {})
                dc[c] = dc.get(c, 0) + u
            if "Version" in idx:
                v = f[idx["Version"]].strip() or "?"
                by_version[v] = by_version.get(v, 0) + u
                dv = dev_version.setdefault(d, {})
                dv[v] = dv.get(v, 0) + u
        days.append({"date": day, "units": total, "byDevice": per_day_dev.get(day, {})})
    if not days:
        raise RuntimeError("no sales report available yet for this vendor number")
    days.sort(key=lambda r: r["date"])
    top = lambda d: dict(sorted(d.items(), key=lambda kv: -kv[1])[:14])  # noqa: E731
    state["health"]["appleDownloads"] = {
        "daily": days,
        "total14d": sum(r["units"] for r in days[-14:]),
        "total28d": sum(r["units"] for r in days[-28:]),
        "byDevice": top(by_dev), "byCountry": top(by_country), "byVersion": top(by_version),
        "perDevice": {k: {"byCountry": top(v), "byVersion": top(dev_version.get(k, {})),
                          "units": by_dev.get(k, 0)}
                      for k, v in dev_country.items()},
        # Every Product Type Identifier this reader did NOT count, with its
        # units. Updates and re-downloads live here legitimately; a code that
        # is actually a FIRST download for a platform we have forgotten shows
        # up here too, which is the point — macOS read zero for weeks because
        # the Mac family (F1, FI1) was absent from FIRST and nothing said so.
        "skippedProductTypes": dict(sorted(skipped.items(), key=lambda kv: -kv[1])[:12]),
    }
    return (f"{sum(r['units'] for r in days)} first-time download(s) over {len(days)} day(s), "
            f"{len(by_dev)} device type(s), {len(by_country)} country/countries"
            + (f"; skipped {sum(skipped.values())} unit(s) across "
               f"{len(skipped)} other product type(s)" if skipped else ""))



def distribution(state):
    """How the written reviews divide across the five stars, per store."""
    by = {}
    for r in state["reviews"]:
        if not r.get("rating"):
            continue
        by.setdefault(r["store"], {i: 0 for i in range(1, 6)})[int(r["rating"])] += 1
    state["distribution"] = by
    return ", ".join(f"{k}: {sum(v.values())} rated" for k, v in by.items()) or "none yet"


def _reports_token():
    """A SEPARATE key for reports, when one exists.

    App Store Connect states it plainly on the key page: a key "can't be
    modified to access more services once created". The release key is App
    Manager and can never gain Sales and Reports, and widening the key that
    ships builds so a dashboard can read a download count is the wrong trade.
    So: `ASC_REPORTS_KEY_ID` + `ASC_REPORTS_KEY_P8` (base64, same issuer) if
    they are set, and the ordinary key otherwise — which fails honestly with
    "the API key in use does not allow this request"."""
    kid = os.environ.get("ASC_REPORTS_KEY_ID", "").strip()
    p8 = os.environ.get("ASC_REPORTS_KEY_P8", "").strip()
    if not (kid and p8):
        return _asc().token()
    import base64
    import time
    import jwt                                       # already a dependency of asc_release
    key = base64.b64decode(p8).decode()
    iss = os.environ["ASC_ISSUER_ID"]
    return jwt.encode({"iss": iss, "iat": int(time.time()),
                       "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})


def _asc_raw(ep, accept, reports=False):
    """ASC endpoints that do not speak JSON. `asc_release.call` sets
    Accept: application/json and gets a 406 from both of these, which reads
    exactly like a permission problem and is not one."""
    tok = _reports_token() if reports else _asc().token()
    req = urllib.request.Request("https://api.appstoreconnect.apple.com/" + ep,
                                 headers={"Authorization": "Bearer " + tok,
                                          "Accept": accept})
    with urllib.request.urlopen(req, timeout=45) as r:
        return r.read()


def apple_performance(state):
    """Launch time, hang rate, memory, disk — Apple's own aggregated field
    metrics, and the one Apple-side signal that says something needs fixing
    before a user writes a review about it."""
    body = _asc_raw(f"v1/apps/{_asc().app_id()}/perfPowerMetrics",
                    "application/vnd.apple.xcode-metrics+json")
    d = json.loads(body)
    prods = d.get("productData") or []
    ins = d.get("insights") or {}
    rows = []
    for p in prods:
        for m in p.get("metricCategories", []):
            for metric in m.get("metrics", []):
                pts = metric.get("datasets", [{}])[0].get("points", [])
                if not pts:
                    continue
                rows.append({"platform": p.get("platform"),
                             "category": m.get("identifier"),
                             "metric": metric.get("identifier"),
                             "value": pts[-1].get("value"),
                             "unit": metric.get("unit")})
    state["health"]["applePerf"] = {
        "metrics": rows[:20],
        "regressions": [clamp(i.get("summaryString") or i.get("metric"), 160)
                        for i in (ins.get("regressions") or [])][:8],
        "improving": [clamp(i.get("summaryString") or i.get("metric"), 160)
                      for i in (ins.get("trendingUp") or [])][:8],
    }
    if not rows and not ins.get("regressions"):
        return "Apple has not aggregated enough device data yet"
    return f"{len(rows)} metric(s), {len(ins.get('regressions') or [])} regression(s)"


def asks(state):
    """Pull the sentence a person actually WROTE. No summary, no score — the
    owner reads their words and follows the link to the rest."""
    wants, loves = [], []
    src = ([{"kind": "review", "who": r.get("author"), "where": r.get("store"),
             "text": f"{r.get('title','')} {r.get('body','')}", "url": r.get("url"),
             "date": r.get("date"), "rating": r.get("rating")} for r in state["reviews"]]
           + [{"kind": "mention", "who": m.get("author"), "where": m.get("source"),
               "text": m.get("excerpt"), "url": m.get("url"), "date": m.get("date")}
              for m in state["mentions"]])
    for s in src:
        for sent in sentences(s["text"]):
            row = {**{k: s[k] for k in ("kind", "who", "where", "url", "date")},
                   "text": clamp(sent, 260)}
            if WANT.search(sent):
                wants.append(row)
            elif LOVE.search(sent):
                loves.append(row)
    state["asks"] = wants[:60]
    state["loves"] = loves[:60]
    return f"{len(wants)} request(s), {len(loves)} bit(s) of praise"


# ───────────────────────────────────────────── Amazon Appstore — the Vitals API

# There IS an Amazon reporting API, and for five weeks this project recorded that
# there wasn't. Every scope answered `invalid_scope`, which reads exactly like a
# denied account and is not: the API Access page (My Settings > API Access, at
# /apps-and-games/console/api-access/home.html) said "No Security Profile
# Attached". One mapping, not a permission. Both APIs were attached 2026-09-09.
#
# ROUTE DISCRIMINATOR, worth keeping: an unknown path answers 400 "Unable to
# fetch the request scope for uri = ...", while a REAL path with no data answers
# 404 NOT_FOUND. That is how we know `/vitals/apps/{pkg}/crashMetricSet` exists
# and simply holds nothing for this app yet — and it is why a 404 here is
# reported as "Amazon publishes no vitals for this app yet", never as a failure.
#
# Probed 2026-09-09 with a working token: every non-vitals path (/sales,
# /reports, /apps, /reporting/*) answers 400, i.e. does NOT exist. Vitals is the
# whole reporting surface. Units live in the console only — ops/stores-manual.json.
AMAZON_CREDS = Path.home() / ".config" / "amazon" / "appstore.json"
AMAZON_TOKEN_URL = "https://api.amazon.com/auth/o2/token"
AMAZON_API = "https://developer.amazon.com/api/appstore"
AMAZON_SCOPE = "adx_reporting::appstore:marketer"
AMAZON_METRIC_SETS = ("crashMetricSet", "anrMetricSet", "lmkMetricSet")


def _amazon_app_id():
    v = os.environ.get("AMAZON_APP_ID", "").strip()
    if v:
        return v
    if AMAZON_CREDS.exists():
        try:
            return (json.loads(AMAZON_CREDS.read_text()).get("app_id") or "").strip()
        except Exception:                                # noqa: BLE001
            return ""
    return ""


def _amazon_token(scope=None):
    """Client-credentials token, or (None, why-not) so the caller can say so.

    TWO SCOPES, two different APIs: `adx_reporting::appstore:marketer` reads
    vitals and the sales report, `appstore::apps:readwrite` reads and writes
    the app's edits. A token minted for one is refused by the other, which
    reads as a permissions failure rather than as the wrong scope."""
    raw = os.environ.get("AMAZON_CLIENT_ID"), os.environ.get("AMAZON_CLIENT_SECRET")
    if all(raw):
        cid, secret = raw
    elif AMAZON_CREDS.exists():
        d = json.loads(AMAZON_CREDS.read_text())
        cid, secret = d.get("client_id"), d.get("client_secret")
    else:
        return None, "no Amazon credentials in this environment"
    if not (cid and secret):
        return None, "Amazon credentials are present but incomplete"
    body = urllib.parse.urlencode({
        "grant_type": "client_credentials", "client_id": cid,
        "client_secret": secret, "scope": scope or AMAZON_SCOPE}).encode()
    req = urllib.request.Request(AMAZON_TOKEN_URL, data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"})
    try:
        return json.load(urllib.request.urlopen(req, timeout=30))["access_token"], None
    except urllib.error.HTTPError as e:
        try:
            err = json.loads(e.read().decode()).get("error", "?")
        except Exception:
            err = f"HTTP {e.code}"
        if err == "invalid_scope":
            return None, ("the security profile is not mapped to the Reporting API "
                          "— My Settings > API Access, attach it, then this reads")
        return None, f"Amazon token refused: {err}"


def amazon_vitals(state):
    tok, why = _amazon_token()
    if not tok:
        raise RuntimeError(why)
    out, empty = {}, []
    for ms in AMAZON_METRIC_SETS:
        req = urllib.request.Request(f"{AMAZON_API}/vitals/apps/{PLAY_PACKAGE}/{ms}",
            headers={"Authorization": f"Bearer {tok}", "Accept": "application/json"})
        try:
            out[ms] = json.load(urllib.request.urlopen(req, timeout=45))
        except urllib.error.HTTPError as e:
            if e.code == 404:          # real route, no data for this app
                empty.append(ms)
                continue
            raise RuntimeError(f"{ms}: HTTP {e.code}")
    state["health"]["amazonVitals"] = {
        "freshness": out,
        "empty": empty,
        "package": PLAY_PACKAGE,
        "console": "https://developer.amazon.com/reporting/console/apphealth/performance/applatency",
    }
    if out:
        return f"{len(out)} metric set(s) with data, {len(empty)} empty"
    return ("authenticated; Amazon holds no vitals for this app yet "
            f"({len(empty)}/{len(AMAZON_METRIC_SETS)} metric sets empty)")


def amazon_installs(state):
    """Fire TV installs, from the SALES report — see docs/PULSE-ANALYTICS.md §3a.

    Decision 111 recorded that Amazon's unit sales are console-only. They are
    not. The route that does not exist is the obvious one:

        /download/report/acquisition/<y>/<m>
            400 "Unable to fetch the request scope for uri"   NO SUCH ROUTE
        /download/report/sales/<y>/<m>
            200 + a 5-minute presigned S3 url to a CSV zip    THE DATA

    For a FREE app every install is a $0.00 `Charge` row carrying a
    Transaction Time and a Country/Region Code, which is a daily acquisition
    series by country — exactly what the acquisition endpoint would have given.

    The two 400s are DIFFERENT and the difference is load-bearing: "Report not
    found" is a real route with no data for that month (a month before the app
    shipped, or one with no installs), and must read as empty rather than as a
    fault.
    """
    tok, why = _amazon_token()
    if not tok:
        raise RuntimeError(why)

    today = dt.date.today()
    months, missing = [], []
    for back in (0, 1):                      # this month and last; older is history
        d = (today.replace(day=1) - dt.timedelta(days=1)) if back else today
        months.append((d.year, d.month))

    rows, periods = [], []
    for year, month in months:
        url = f"{AMAZON_API}/download/report/sales/{year}/{month:02d}"
        req = urllib.request.Request(url, headers={"Authorization": f"Bearer {tok}"})
        try:
            link = urllib.request.urlopen(req, timeout=45).read().decode().strip()
        except urllib.error.HTTPError as e:
            body = e.read().decode()[:160]
            if e.code == 400 and "Report not found" in body:
                missing.append(f"{year}-{month:02d}")
                continue
            if e.code == 400 and "request scope" in body:
                raise RuntimeError("the sales report route is gone — Amazon moved it")
            raise RuntimeError(f"sales {year}-{month:02d}: HTTP {e.code}")
        blob = urllib.request.urlopen(link, timeout=90).read()
        with zipfile.ZipFile(io.BytesIO(blob)) as z:
            for name in z.namelist():
                text = z.read(name).decode("utf-8-sig", "replace")
                rows.extend(csv.DictReader(io.StringIO(text)))
        periods.append(f"{year}-{month:02d}")

    daily, country, kind = {}, {}, {}
    for r in rows:
        # A refund or adjustment is not an install; count only the charge.
        t = (r.get("Transaction Type") or "").strip()
        kind[t] = kind.get(t, 0) + 1
        if t != "Charge":
            continue
        day = (r.get("Transaction Time") or "")[:10]
        if day:
            daily[day] = daily.get(day, 0) + 1
        c = (r.get("Country/Region Code") or "??").strip()
        country[c] = country.get(c, 0) + 1

    installs = sum(daily.values())
    state["health"]["amazonInstalls"] = {
        "daily": [{"date": d, "installs": n} for d, n in sorted(daily.items())],
        "byCountry": sorted(({"key": k, "value": v} for k, v in country.items()),
                            key=lambda x: -x["value"]),
        "total": installs,
        "periods": periods,
        "noReport": missing,
        "transactionTypes": kind,
        "readVia": "Appstore Sales Reporting API (free installs are $0.00 Charge rows)",
        "console": "https://developer.amazon.com/apps-and-games/console/reports/download-center.html",
    }
    if not periods:
        return "no sales report exists yet for either month"
    return (f"{installs} install(s) across {len(periods)} month(s), "
            f"{len(country)} countries")


PULSE_WORKER = "https://archivewatch-pulse.benwilkoff.workers.dev"


def _roku_rows(csv_text):
    """Looker writes a leading unnamed index column on multi-row tables."""
    rows = list(csv.DictReader(io.StringIO(csv_text)))
    for r in rows:
        r.pop("", None)
    return rows


def _first_num(row, *names):
    for n in names:
        v = row.get(n)
        if v not in (None, ""):
            try:
                return float(str(v).replace("%", "").replace(",", ""))
            except ValueError:
                return None
    return None


def roku_parse_zip(zf):
    """Every tile in one delivered Roku dashboard -> (daily, headline, tables,
    tiles, empty). Pure and testable: the reader around it does the network.

    THREE KINDS OF TILE, and they are not alternatives:
      * a DATED series   — a date column (any case) plus numeric columns
      * a TABLE          — more than one row; kept whether or not it is dated,
                           because App Health's crash logs carry a date AND an
                           Error Text, a Backtrace and an App Version, and as a
                           series alone they yield nothing at all
      * a HEADLINE       — a single undated row of numbers
    An EMPTY tile is recorded, not dropped: App Stability ships forty
    device tiles and all forty were empty, which means nothing crashed on any
    model — a real answer, and one that must stay distinguishable from a
    report that never arrived.
    """
    daily, headline, tables, tiles, empty = {}, {}, {}, [], []
    for name in zf.namelist():
        tile = name.rsplit("/", 1)[-1].replace(".csv", "")
        tiles.append(tile)
        rows = _roku_rows(zf.read(name).decode("utf-8-sig", "replace"))
        if not rows:
            empty.append(tile)
            continue
        for r in rows:
            date = next((v for k, v in r.items()
                         if k and "date" in k.lower()
                         and re.match(r"^\d{4}-\d{2}-\d{2}$", str(v))), None)
            if not date:
                continue
            slot = daily.setdefault(date, {"date": date})
            for k, v in r.items():
                if not k or "date" in k.lower():
                    continue
                n = _first_num(r, k)
                if n is not None:
                    slot[k.split(" Time Grain ")[-1].strip()] = n
        if len(rows) > 1:
            tables[tile] = [{k: v for k, v in r.items() if k and v not in (None, "")}
                            for r in rows[:40]]
        if len(rows) == 1 and not any("date" in (k or "").lower() for k in rows[0]):
            for k, v in rows[0].items():
                n = _first_num(rows[0], k)
                if n is not None:
                    headline[k.split(" Time Grain ")[-1].strip()] = n
    return daily, headline, tables, tiles, empty


def roku_versions_in(tables):
    """Which package versions Roku has actually SEEN IN THE FIELD.

    Roku publishes no API, so nothing can ask it what is live — the store
    version has to be declared by hand and goes stale (it said 1.0.51 for days
    while 1.0.65 was scheduled). But the analytics answer it sideways: App
    Health's crash logs carry an `App Version` column, and a version cannot
    appear there unless it is on real devices.

    It is EVIDENCE, not a roster: only versions that crashed at least once show
    up, so a flawless release is invisible here and absence proves nothing. A
    version APPEARING, though, is proof it shipped — which is the direction
    that matters for noticing a release went out.
    """
    seen: dict = {}
    for rows in (tables or {}).values():
        for r in rows:
            v = str(r.get("App Version") or "").strip()
            if not v:
                continue
            day = str(r.get("Date") or r.get("Error Key Date") or "")[:10]
            slot = seen.setdefault(v, {"version": v, "firstSeen": day, "lastSeen": day})
            if day:
                slot["firstSeen"] = min(slot["firstSeen"] or day, day)
                slot["lastSeen"] = max(slot["lastSeen"] or day, day)
    return sorted(seen.values(), key=lambda x: _vkey(x["version"]))


def roku_engagement(state):
    """Roku's App Engagement dashboard, delivered to our own drop box.

    Roku has NO analytics API — its dashboards are Looker — and the only
    automated way out is a scheduled delivery. It posts to the Worker's
    /ingest/roku (docs/PULSE-ANALYTICS.md §3b) and this reads what landed.

    THE PAYLOAD SHAPE, learned from the first real delivery rather than
    guessed (2026-09-14):

        {"type": "dashboard",
         "scheduled_plan": {"title": "App Engagement", ...},
         "attachment": {"mimetype": "application/zip;base64",
                        "extension": "zip",
                        "data": "<base64 of a zip of CSVs>"}}

    One CSV per dashboard TILE, named after it, so the tile names are the
    schema. Daily tiles carry a Date column; headline tiles are one value.

    Rows ACCUMULATE (merged in main): Looker sends a rolling 7-day window, so
    replacing the series each day would throw away every day that fell out of
    it — the opposite of what a daily sync is for.
    """
    # The newest row we ALREADY hold, captured before this reader overwrites
    # state["health"]["rokuEngagement"] with its own fresh (possibly empty)
    # reading. Reading it afterwards measures what we just wrote — which is how
    # the first version of the quiet-feed alarm below silently never fired, on a
    # feed planted 44 days stale.
    held = ""
    for _r in ((state["health"].get("rokuEngagement") or {}).get("daily") or []):
        held = max(held, _r.get("date") or "")

    tok = os.environ.get("PULSE_INGEST_TOKEN") or _kc.env_file("PULSE_INGEST_ENV").get("PULSE_INGEST_TOKEN")
    if not tok:
        raise RuntimeError("no PULSE_INGEST_TOKEN in this environment — "
                           "the drop box cannot be read without it")
    # Cloudflare refuses a bare Python-urllib request with 403 — which is NOT
    # the Worker's own 404-for-a-bad-token, and reads like an auth failure if
    # you do not know the difference. Send the collector's UA like every other
    # reader here.
    req = urllib.request.Request(
        f"{PULSE_WORKER}/drops?vendor=roku&t={urllib.parse.quote(tok)}",
        headers={"User-Agent": UA})
    try:
        drops = json.load(urllib.request.urlopen(req, timeout=45)).get("rows", [])
    except urllib.error.HTTPError as e:
        if e.code == 404:
            raise RuntimeError("the drop box refused the token — rotate or re-check it")
        raise RuntimeError(f"drop box: HTTP {e.code}")

    daily, headline, tiles, consumed, bad = {}, {}, [], [], []
    # Roku publishes FOUR dashboards — App Engagement, App Health, Viewership
    # Summary, App Stability — and each can have its own schedule pointing at
    # this same endpoint. The delivery names itself in
    # scheduled_plan.title, so reports are kept APART by that name: merging
    # them would put a crash rate and an install count in one bucket and make
    # both meaningless. A report we have never seen before still lands, under
    # its own name, with no code change.
    reports: dict = {}
    for d in drops:
        try:
            body = json.loads(d.get("body") or "")
            blob = base64.b64decode(body["attachment"]["data"])
            zf = zipfile.ZipFile(io.BytesIO(blob))
        except Exception as exc:                                    # noqa: BLE001
            # Keep the drop. A payload we cannot read is evidence, and acking
            # it would destroy the only copy of the shape that broke us.
            bad.append({"id": d.get("id"), "why": str(exc)[:120]})
            continue
        plan = ((body.get("scheduled_plan") or {}).get("title") or "").strip()
        bucket = reports.setdefault(plan or "unnamed", {"daily": {}, "headline": {}, "tiles": []})
        rdaily, rhead, rtables, rtiles, rempty = roku_parse_zip(zf)
        bucket["daily"].update({k: {**bucket["daily"].get(k, {}), **v}
                                for k, v in rdaily.items()})
        bucket["headline"].update(rhead)
        bucket.setdefault("tables", {}).update(rtables)
        bucket["tiles"].extend(rtiles)
        bucket.setdefault("empty", []).extend(rempty)
        tiles.extend(rtiles)
        headline.update(rhead)
        for k, v in rdaily.items():
            daily.setdefault(k, {"date": k}).update(v)
        consumed.append(d.get("id"))

    # ACK ONLY ON A REAL RUN. The drop box DELETES what it acks, so a dry run
    # that acked would throw away the delivery it was only supposed to look at
    # — which is exactly what happened the first time this ran (2026-09-14),
    # and the payload survived only because it had been saved by hand minutes
    # earlier. A re-read is harmless; the merge is keyed by date.
    for did in (consumed if state.get("_apply") else []):           # ack = delete
        try:
            urllib.request.urlopen(urllib.request.Request(
                f"{PULSE_WORKER}/drops?id={did}&t={urllib.parse.quote(tok)}",
                method="POST", headers={"User-Agent": UA}), timeout=30).read()
        except Exception:                                           # noqa: BLE001
            pass                    # a re-read is harmless; the merge is keyed by date

    state["health"]["rokuEngagement"] = {
        "daily": sorted(daily.values(), key=lambda r: r["date"]),
        "headline": headline,
        "tiles": sorted(set(tiles)),
        "dropsRead": len(consumed),
        "unreadable": bad,
        "byReport": {k: {"daily": sorted(v["daily"].values(), key=lambda r: r["date"]),
                         "headline": v["headline"], "tiles": sorted(set(v["tiles"])),
                         "tables": v.get("tables", {}),
                         # A tile that delivered with NO rows is a real answer
                         # (App Stability ships 40 device tiles and every one
                         # was empty, which means nothing crashed on any model)
                         # and is counted rather than dropped, so "quiet" and
                         # "not delivered" stay distinguishable.
                         "emptyTiles": sorted(set(v.get("empty", [])))}
                     for k, v in reports.items()},
        "versionsSeen": roku_versions_in(
            {k: v for rep in reports.values() for k, v in (rep.get("tables") or {}).items()}),
        "reportsSeen": sorted(reports),   # this run; the merge below widens it
        "readVia": "Looker scheduled delivery -> Worker /ingest/roku (no Roku API exists)",
        "console": "https://developer.roku.com/apps/analytics/engagement/881015",
    }
    if bad:
        return f"{len(consumed)} drop(s) read, {len(bad)} UNREADABLE and kept for inspection"
    if not consumed:
        # "No delivery waiting" is NORMAL between runs and INDISTINGUISHABLE
        # from a schedule somebody deleted, a token that was rotated, or Looker
        # quietly failing — and a dashboard whose whole purpose is that the
        # owner never opens the console cannot have a silent channel. So the
        # age of the newest row we hold is the alarm: past a few days, the
        # feed is not merely between runs.
        newest = held
        if newest:
            try:
                behind = (dt.date.today() - dt.date.fromisoformat(newest)).days
            except ValueError:
                behind = None
            if behind is not None and behind > 4:
                raise RuntimeError(
                    f"no Roku delivery for {behind} days (newest row {newest}). "
                    "The report's own window ends ~2 days back, so past four days "
                    "the SCHEDULE is the suspect: check it still exists and still "
                    "points at /ingest/roku with the current token")
        return ("no delivery waiting — the schedule fires daily at 06:00, "
                "so this is normal between runs")
    kept = "" if state.get("_apply") else " (dry run — left in the box)"
    return (f"{len(consumed)} drop(s), {len(daily)} day(s), "
            f"{len(set(tiles))} tile(s) from {len(reports)} report(s) "
            f"[{', '.join(sorted(reports)) or 'unnamed'}]{kept}")


def counter_titles(days=90):
    """Every /titles row, following the Worker's pages to the end.

    A page that cannot be read raises, and so does a response with no `next`
    key: a partial read would rank the OLDEST days as if they were the window.
    """
    rows, since, after, pages = [], None, None, 0
    while True:
        q = f"days={days}" + (f"&after={urllib.parse.quote(after, safe='')}" if after else "")
        for attempt in range(3):     # ~60 pages: one dropped connection is not the section
            try:
                d = get_json(f"{WEB_COUNTER}/titles?{q}", timeout=30)
                break
            except OSError:
                if attempt == 2:
                    raise
                time.sleep(2 * (attempt + 1))
        if d.get("error") or "next" not in d:
            raise RuntimeError(f"/titles page {pages + 1}: {d.get('error') or 'no next key'}")
        since = since or d.get("since")
        rows += d.get("rows") or []
        pages += 1
        if d["next"] is None:
            return since, rows
        if d["next"] == after or pages >= 500:
            raise RuntimeError(f"/titles did not end after {pages} pages")
        after = d["next"]


def title_names() -> dict:
    """{catalog id: title}, from the catalog this repository publishes. Empty when it cannot be read:
    a row then keeps its id and no name."""
    try:
        cat = json.loads((REPO / "catalog-index.json").read_text())
        i, t = cat["fields"].index("id"), cat["fields"].index("title")
        names = {r[i]: r[t] for r in cat["items"]}
    except (OSError, ValueError, KeyError, IndexError):
        names = {}
    try:                                               # episodes have ids of their own
        eps = json.loads((REPO / "episodes-index.json").read_text())
        f = {k: n for n, k in enumerate(eps["fields"])}
        names.update({r[f["archiveID"]]: f"{r[f['series']]}: {r[f['title']]}" for r in eps["episodes"]})
    except (OSError, ValueError, KeyError, IndexError):
        pass
    return names


def title_name(names: dict, tid: str) -> str | None:
    """An episode is counted as `series@s1e02`: the series' title and the episode."""
    if tid in names:
        return names[tid]
    base, _, episode = tid.partition("@")
    name = names.get(base)
    m = re.fullmatch(r"s(\d+)e(\d+)", episode)
    return f"{name}, season {int(m[1])} episode {int(m[2])}" if name and m else name


def web_titles(state):
    """WHICH FILMS the website's visitors opened and played.

    Owner, 2026-09-14: "is there any way to determine which videos/titles are
    being watched? I'd love to use it to better leverage what is popular."

    The counter already received the archive id — `/item/<id>` is the route a
    browser sends — and THREW IT AWAY at the edge, because `shape()` collapses
    every item to `/item`. Keeping it changes nothing about the privacy model:
    the row is `day | id | kind | count`, the same grain as `day | /browse |
    412`, about a FILM rather than a surface. There is still no IP, no cookie,
    no session or visitor id, no user agent, no referrer, no country and no
    time of day, so nothing here can be joined to a person, to another row, or
    to a second visit — including by us. privacy.html now describes it.

    THREE KINDS, never summed. `open` is a detail page — interest. `play` is a
    film somebody chose — audience. `ambient` is a muted Party Play lineup —
    present, but nobody picked it. A single "views" number would answer none of
    the three, and would flatter the ambient lineups most.

    THE HONEST CEILING, and it belongs on the page rather than in a footnote:
    this is the WEBSITE only. The apps collect nothing at all, by design and by
    promise, and they are most of the audience — so this ranks what is popular
    ON THE WEB, which is a sample, not the platform.
    """
    if not WEB_COUNTER:
        raise RuntimeError("set AW_PULSE_COUNTER to the counter's origin")
    since, rows = counter_titles(90)

    per_kind: dict = {}
    daily: dict = {}
    for r in rows:
        kind, tid = r.get("kind") or "open", r.get("id") or ""
        n = int(r.get("count") or 0)
        if not tid:
            continue
        per_kind.setdefault(kind, {})[tid] = per_kind.setdefault(kind, {}).get(tid, 0) + n
        daily.setdefault(r.get("day") or "", {})
        daily[r["day"]][kind] = daily[r["day"]].get(kind, 0) + n

    names = title_names()

    def rank(kind, n=25):
        return [{"id": k, "count": v, **({"name": title_name(names, k)} if title_name(names, k) else {})} for k, v in
                sorted(per_kind.get(kind, {}).items(), key=lambda kv: -kv[1])[:n]]

    state["health"]["webTitles"] = {
        "since": since,
        "topPlayed": rank("play"),
        "topOpened": rank("open"),
        "topAmbient": rank("ambient"),
        "daily": [{"date": k, **v} for k, v in sorted(daily.items()) if k],
        "distinctPlayed": len(per_kind.get("play", {})),
        "distinctOpened": len(per_kind.get("open", {})),
        "totals": {k: sum(v.values()) for k, v in per_kind.items()},
        "scope": ("the WEBSITE only — the apps collect nothing, and they are "
                  "most of the audience, so this is a sample rather than the platform"),
    }
    if not rows:
        return ("no title rows yet — the counter began keeping them on "
                "2026-09-14, so this fills from the next visit onward")
    return (f"{len(per_kind.get('play', {}))} film(s) played, "
            f"{len(per_kind.get('open', {}))} opened, over {len(daily)} day(s)")


def amazon_live(state):
    """WHICH BUILD IS LIVE on Fire TV, read rather than declared by hand.

    Amazon exposes no "live version" route — /versions, /live, /apks and
    /status all answer 400 "Unable to fetch the request scope", which is this
    API's no-such-route signal (Decision 111). The ONLY way to see the live
    APK set is an EDIT, because Amazon seeds a new edit from whatever is live.

    THE DANGEROUS PART, and the reason for the guard below: if an edit already
    exists it is somebody's IN-FLIGHT SUBMISSION. Creating-and-deleting
    unconditionally would destroy it. So this reader only ever creates an edit
    when there is none, deletes only the edit it created itself, and when it
    finds an existing one it reads it and leaves it completely alone.

    Why it matters: ops/stores-manual.json declared Fire TV as
    "LIVE (1.3.485, minSdk 29 - most devices cannot install) - vc57 PENDING"
    while vc57 had in fact been live for days. A hand-declared value that lies
    is worse than no value (Decision 115), and this is the one store where a
    stale version claim previously hid an install-blocking regression.
    """
    tok, why = _amazon_token("appstore::apps:readwrite")
    if not tok:
        raise RuntimeError(why)
    app = _amazon_app_id()
    if not app:
        raise RuntimeError("no AMAZON_APP_ID — the app's devportal id is needed "
                           "to ask which build is live")
    base = f"https://developer.amazon.com/api/appstore/v1/applications/{app}"

    def call(method, path, body=None, etag=None):
        headers = {"Authorization": f"Bearer {tok}", "Accept": "application/json",
                   "Content-Type": "application/json", "User-Agent": UA}
        if etag:
            headers["If-Match"] = etag
        req = urllib.request.Request(base + path, data=body, method=method, headers=headers)
        try:
            r = urllib.request.urlopen(req, timeout=45)
            raw = r.read().decode()
            return r.status, (json.loads(raw) if raw.strip() else {}), r.headers.get("ETag")
        except urllib.error.HTTPError as e:
            return e.code, {}, e.headers.get("ETag")

    st, existing, _ = call("GET", "/edits")
    mine = False
    eid = (existing or {}).get("id")
    if not eid:
        st, made, _ = call("POST", "/edits", b"")
        eid, mine = (made or {}).get("id"), True
        if not eid:
            raise RuntimeError(f"could not open an edit to read the live build (HTTP {st})")

    st, apks, _ = call("GET", f"/edits/{eid}/apks")
    builds = [{"versionCode": k.get("versionCode"), "name": k.get("name")}
              for k in (apks if isinstance(apks, list) else [])]

    if mine:                       # delete ONLY what this reader created
        _, _, tag = call("GET", f"/edits/{eid}")
        call("DELETE", f"/edits/{eid}", etag=tag)

    live = max((b["versionCode"] for b in builds if b.get("versionCode") is not None),
               default=None)
    state["health"]["amazonLive"] = {
        "liveVersionCode": live,
        "builds": builds,
        "submissionInFlight": bool(eid and not mine),
        "readVia": ("an existing edit, left untouched" if not mine
                    else "a temporary edit, created and deleted"),
        "console": "https://developer.amazon.com/apps-and-games/console/apps/list.html",
    }
    if eid and not mine:
        return (f"versionCode {live} in the OPEN edit — a submission is in flight, "
                "so this is what is staged rather than what is live")
    return f"versionCode {live} is live on Fire TV"


# ─────────────────────────── Stores with no API at all — declared, not guessed

# Amazon DOES have an API (Decision 111) and its vitals are read live by
# amazon_vitals above — but its unit sales are console-only, so they are declared
# here. Roku has no developer API at all, and LG/Samsung publish through a console
# only. Each row carries an `api` key stating what IS machine-readable, and the
# dashboard believes that claim rather than assuming a hand-kept row means no API
# exists — assuming it is precisely how Fire TV was mislabelled for five weeks.
MANUAL = REPO / "ops" / "stores-manual.json"

MANUAL_SEED = {
    "_": ("Stores with no API. Edit this file when a state changes — the dashboard "
          "shows it beside the machine-read ones so the estate is never half-reported."),
    "stores": [
        {"store": "Amazon Appstore", "platform": "Fire TV", "state": "LIVE",
         "version": "1.42.x", "since": "2026-09-01", "api": "vitals",
         "note": "Reporting + Submission APIs mapped 2026-09-09; vitals read live. "
                 "Units are console-only — declared here.",
         "url": "https://developer.amazon.com/apps-and-games/console/apps/list.html"},
        {"store": "Roku Channel Store", "platform": "Roku", "state": "SUBMITTED",
         "version": "1.0.51", "since": "2026-09-08",
         "note": "Channel 881015. No developer API — check the Dashboard.",
         "url": "https://developer.roku.com/developer-channels/channels"},
        {"store": "LG Content Store", "platform": "webOS", "state": "NOT SUBMITTED",
         "version": None, "since": None,
         "note": "Package builds; Seller Lounge account is the owner step.",
         "url": "https://seller.lgappstv.com/"},
        {"store": "Samsung Apps TV", "platform": "Tizen", "state": "NOT SUBMITTED",
         "version": None, "since": None,
         "note": "Public Seller is US-only; needs the signing certificate.",
         "url": "https://seller.samsungapps.com/"},
        {"store": "Web (PWA)", "platform": "archivewatch.org", "state": "LIVE",
         "version": "rolling", "since": "2026-06-10",
         "note": "Ships on every Pages deploy.", "url": "https://archivewatch.org"},
    ],
}


def manual_stores(state):
    if not MANUAL.exists():
        MANUAL.parent.mkdir(parents=True, exist_ok=True)
        MANUAL.write_text(json.dumps(MANUAL_SEED, indent=1) + "\n", encoding="utf-8")
    rows = json.loads(MANUAL.read_text()).get("stores", [])
    for r in rows:
        r.setdefault("manual", True)
    # A DECLARED FACT LOSES TO A READ ONE. Amazon's live versionCode comes from
    # its submission API (amazon_live) and Roku's newest build from its own
    # daily delivery (versionsSeen); the hand-typed rows were a week behind
    # both, and the Amazon row's note claimed to be read when it was typed.
    h = state.get("health") or {}
    read = 0
    for r in rows:
        al = h.get("amazonLive") or {}
        if r.get("store") == "Amazon Appstore" and al.get("liveVersionCode"):
            vc = al["liveVersionCode"]
            if al.get("submissionInFlight"):
                # The open edit holds what is STAGED, not what is live: live
                # stays as declared until the review clears.
                r["state"] = "IN REVIEW"
                r["inFlight"] = {"version": f"vc{vc}", "state": "IN REVIEW"}
                r["live"] = r.get("version")
            else:
                r["version"] = r["live"] = f"vc{vc}"
                r["versionCode"] = vc
            r["read"] = "Amazon submission API"
            read += 1
    # The website ships on every Pages deploy; its row says WHEN the newest
    # one went out, read from the deploy workflow, not "rolling".
    web = next((r for r in rows if r.get("store") == "Web (PWA)"), None)
    tok = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if web and tok:
        try:
            runs = get_json("https://api.github.com/repos/bhwilkoff/Archive-Watch/actions/workflows/"
                            "deploy-pages.yml/runs?status=success&per_page=1",
                            headers={"Authorization": f"Bearer {tok}",
                                     "Accept": "application/vnd.github+json"}).get("workflow_runs") or []
            if runs:
                web["version"] = runs[0]["head_sha"][:7]
                web["since"] = runs[0]["updated_at"]
                web["read"] = "the newest successful Pages deploy"
                read += 1
        except Exception:                            # noqa: BLE001 — the row keeps what it declared
            pass
    state["stores"] += rows
    # Roku's version is applied in main(), AFTER versionsSeen is merged with
    # earlier readings: on a run with no Roku delivery this reader sees no
    # versions at all and the row fell back to the hand-typed one.
    return f"{len(rows)} declared store(s), {read} version(s) read rather than declared"


def roku_store_version(state) -> bool:
    """The Roku row's version = the newest build Roku's own delivery has ever
    reported (versionsSeen, merged across readings)."""
    seen = ((state.get("health") or {}).get("rokuEngagement") or {}).get("versionsSeen") or []
    row = next((r for r in state.get("stores", []) if r.get("store") == "Roku Channel Store"), None)
    if not seen or not row:
        return False
    newest = max(seen, key=lambda v: _vkey(v.get("version")))
    row["version"] = row["live"] = newest["version"]
    row["since"] = newest.get("firstSeen") or row.get("since")
    row["read"] = "seen in Roku's own delivery"
    return True


def _vkey(v):
    """1.0.75 sorts after 1.0.9: compare versions as numbers, never as strings."""
    try:
        return tuple(int(x) for x in str(v or "").split("."))
    except ValueError:
        return (0,)


# ─────────────────────────────────── Google Search Console + Watch Together

SEARCH_SITE = "https://archivewatch.org/"
GCP_OAUTH_PROJECT = "archive-watch"      # the project behind the app's YouTube client id


def _google(scopes):
    """The Pulse robot (the Play service account) for any Google API.

    It is a Restricted user on the Search Console property and holds
    Monitoring Viewer + Service Usage Consumer on `archive-watch` — all
    read-only, all granted by the owner on 2026-09-25."""
    from google.oauth2 import service_account
    from google.auth.transport.requests import Request
    key = _kc.play_key()
    if key.strip().startswith("{"):
        creds = service_account.Credentials.from_service_account_info(json.loads(key), scopes=scopes)
    else:
        if not os.path.exists(key):
            raise RuntimeError("no service-account key (set PLAY_SERVICE_ACCOUNT_JSON)")
        creds = service_account.Credentials.from_service_account_file(key, scopes=scopes)
    creds.refresh(Request())
    return creds.token


def _gpost(url, token, body, extra=None):
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Authorization": f"Bearer {token}",
                                          "Content-Type": "application/json", **(extra or {})})
    with urllib.request.urlopen(req, timeout=45) as r:
        return json.loads(r.read().decode())


def search_console(state):
    """How people FIND the website: Google Search's clicks, impressions, CTR and
    average position for archivewatch.org, from the Search Console API.

    Owner, 2026-09-25: "Another data source that I would like to add is the
    Google Search Console". Search data lags ~2-3 days, so `through` is the
    newest day Google has finished, and every comparison is 28 days against
    the 28 before them."""
    tok = _google(["https://www.googleapis.com/auth/webmasters.readonly"])
    base = ("https://searchconsole.googleapis.com/webmasters/v3/sites/"
            + urllib.parse.quote(SEARCH_SITE, safe=""))
    end = dt.date.today()
    first = end - dt.timedelta(days=95)

    def q(start, stop, dims, limit=100):
        body = {"startDate": str(start), "endDate": str(stop), "dimensions": dims,
                "rowLimit": limit, "dataState": "final"}
        return _gpost(base + "/searchAnalytics/query", tok, body).get("rows") or []

    def row(r):
        return {"clicks": int(r.get("clicks") or 0), "impressions": int(r.get("impressions") or 0),
                "ctr": round(float(r.get("ctr") or 0), 4), "position": round(float(r.get("position") or 0), 2)}

    daily = [{"date": r["keys"][0], **row(r)} for r in q(first, end, ["date"], 400)]
    if not daily:
        raise RuntimeError("Search Console returned no days")
    through = dt.date.fromisoformat(daily[-1]["date"])
    cur0, prev0 = through - dt.timedelta(days=27), through - dt.timedelta(days=55)
    prev1 = cur0 - dt.timedelta(days=1)

    def total(start, stop):
        rs = [d for d in daily if str(start) <= d["date"] <= str(stop)]
        c = sum(d["clicks"] for d in rs); i = sum(d["impressions"] for d in rs)
        pos = (sum(d["position"] * d["impressions"] for d in rs) / i) if i else None
        return {"clicks": c, "impressions": i, "ctr": round(c / i, 4) if i else None,
                "position": round(pos, 2) if pos else None, "days": len(rs)}

    # A prior period Google never measured is not a zero: the property's data
    # began 2026-09-20, so until a whole prior 28 days exists the `prev*`
    # fields are null and the page compares nothing.
    prev_whole = sum(1 for d in daily if str(prev0) <= d["date"] <= str(prev1)) >= 28

    def split(dim, limit=100):
        now_rows = {r["keys"][0]: row(r) for r in q(cur0, through, [dim], limit)}
        before = ({r["keys"][0]: row(r) for r in q(prev0, prev1, [dim], 1000)}
                  if prev_whole else None)
        out = []
        for k, v in now_rows.items():
            b = (before or {}).get(k) or {}
            out.append({"key": k, **v,
                        "prevClicks": b.get("clicks", 0) if before is not None else None,
                        "prevImpressions": b.get("impressions", 0) if before is not None else None,
                        "prevPosition": b.get("position")})
        return sorted(out, key=lambda r: (-r["clicks"], -r["impressions"]))

    sitemaps = []
    try:
        req = urllib.request.Request(base + "/sitemaps", headers={"Authorization": f"Bearer {tok}"})
        with urllib.request.urlopen(req, timeout=30) as r:
            for sm in json.loads(r.read().decode()).get("sitemap") or []:
                contents = sm.get("contents") or []
                sitemaps.append({
                    "path": sm.get("path"), "lastSubmitted": sm.get("lastSubmitted"),
                    "lastDownloaded": sm.get("lastDownloaded"), "isPending": sm.get("isPending"),
                    "errors": int(sm.get("errors") or 0), "warnings": int(sm.get("warnings") or 0),
                    "submitted": sum(int(c.get("submitted") or 0) for c in contents),
                    "indexed": sum(int(c.get("indexed") or 0) for c in contents)})
    except Exception:                                # noqa: BLE001 — a part, not the reading
        pass

    last28, prev28 = total(cur0, through), total(prev0, prev1)
    pages = split("page", 1000)
    film = [r for r in pages if re.search(r"archivewatch\.org/(item|series)/", r["key"])]
    state["health"]["searchConsole"] = {
        "through": str(through), "daily": daily,
        "last28": last28, "prev28": prev28,
        "queries": split("query"), "pages": pages[:50],
        # The film pages (WEB-DESIGN §3.2a): how much of search lands on a
        # film rather than on the home page.
        "filmPages": {"clicks": sum(r["clicks"] for r in film),
                      "impressions": sum(r["impressions"] for r in film),
                      "pages": len(film), "top": film[:25]},
        "countries": split("country", 60), "devices": split("device", 5),
        "sitemaps": sitemaps,
        "url": "https://search.google.com/search-console?resource_id="
               + urllib.parse.quote(SEARCH_SITE, safe=""),
    }
    return (f"{last28['clicks']} clicks / {last28['impressions']} impressions in 28 days "
            f"to {through} (prior 28: {prev28['clicks']} / {prev28['impressions']})")


def search_index(state):
    """How much of the catalog Google has actually INDEXED.

    The film pages (WEB-DESIGN §3.2a) exist so every film can be found in
    search; this is the reading that says whether that is happening. Each run
    inspects a rotating sample of the sitemap's URLs through the URL
    Inspection API (2,000 a day per property; two readings a day spend 300)
    and reports the share in each coverage state, with the technical faults
    that are ours to fix — a redirect, a noindex, Google choosing a different
    canonical — named per URL. A sample, so the share is an ESTIMATE and the
    page says so; the sample rotates by date, so a week covers ~2,000 films."""
    import random
    tok = _google(["https://www.googleapis.com/auth/webmasters.readonly"])
    idx = get("https://archivewatch.org/sitemap.xml", timeout=30).decode()
    urls = []
    for sm in re.findall(r"<loc>([^<]+)</loc>", idx):
        urls += re.findall(r"<loc>([^<]+)</loc>", get(sm, timeout=60).decode())
    films = [u for u in urls if re.search(r"/(item|series)/", u)]
    if not films:
        raise RuntimeError("the sitemap lists no film pages yet")
    rnd = random.Random(f"{today()}-{dt.datetime.now(dt.timezone.utc).hour // 12}")
    sample = rnd.sample(films, min(150, len(films)))
    by_state: dict = {}
    faults, examples = [], []

    def inspect(u):
        try:
            return u, _gpost("https://searchconsole.googleapis.com/v1/urlInspection/index:inspect",
                             tok, {"inspectionUrl": u, "siteUrl": SEARCH_SITE})
        except urllib.error.HTTPError as e:
            if e.code == 429:                        # the day's quota: report what we have
                return u, None
            raise

    # One call takes seconds; 150 in a row outran a reading's whole budget.
    # Eight at a time stays far under the API's 600 a minute.
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(inspect, sample))
    for u, res in results:
        if res is None:
            continue
        ix = (res.get("inspectionResult") or {}).get("indexStatusResult") or {}
        cov = ix.get("coverageState") or "unknown"
        by_state[cov] = by_state.get(cov, 0) + 1
        row = {"url": u, "state": cov, "verdict": ix.get("verdict"),
               "lastCrawl": ix.get("lastCrawlTime"), "fetch": ix.get("pageFetchState"),
               "googleCanonical": ix.get("googleCanonical")}
        bad = (ix.get("pageFetchState") not in (None, "SUCCESSFUL", "PAGE_FETCH_STATE_UNSPECIFIED")
               or ix.get("indexingState") in ("BLOCKED_BY_META_TAG", "BLOCKED_BY_HTTP_HEADER")
               or (ix.get("googleCanonical") and ix.get("userCanonical")
                   and ix["googleCanonical"] != ix["userCanonical"]))
        if bad:
            faults.append(row)
        elif ix.get("verdict") != "PASS" and len(examples) < 40:
            examples.append(row)
    n = sum(by_state.values())
    indexed = sum(v for k, v in by_state.items() if "indexed" in k.lower() and "not indexed" not in k.lower())
    state["health"]["searchIndex"] = {
        "published": len(films), "sampled": n,
        "indexedShare": round(indexed / n, 3) if n else None,
        "byState": dict(sorted(by_state.items(), key=lambda kv: -kv[1])),
        "faults": faults, "examples": examples,
        "since": "2026-09-25",                       # the pages became indexable that day
    }
    return (f"{indexed}/{n} sampled film pages indexed of {len(films):,} published; "
            f"{len(faults)} technical fault(s)")


def together_rooms(state):
    """Watch Together rooms opened and guests who joined, per day.

    Owner, 2026-09-25: "track how many rooms are being opened ... if that is
    possible to do anonymously within our privacy framework." The Worker creates
    every room already, so it keeps `together_days` — day | kind | count, and
    by the owner's choice not even the film. No app sends anything new."""
    if not WEB_COUNTER:
        raise RuntimeError("set AW_PULSE_COUNTER to the counter's origin")
    d = get_json(f"{WEB_COUNTER}/rooms-daily?days=120", timeout=30)
    days: dict = {}
    for r in d.get("rows") or []:
        k = {"room": "rooms", "guest": "guests"}.get(r.get("kind"))
        if k:
            days.setdefault(r["day"], {})[k] = int(r.get("count") or 0)
    # The Worker writes a row only on a day a room opened, and it ANSWERED, so a
    # day with no row is a counted zero, not a missing reading (Decision 108).
    # Without the fill a quiet week read as a stale reader (Pulse, 2026-10-07:
    # "newest day is Oct 3").
    since = "2026-09-25"                              # the tally began with this change
    day_ = dt.date.fromisoformat(since)
    while day_ <= dt.datetime.now(dt.timezone.utc).date():
        days.setdefault(str(day_), {})
        day_ += dt.timedelta(days=1)
    t = state["health"].setdefault("together", {})
    t["roomsDaily"] = [{"date": k, "rooms": v.get("rooms", 0), "guests": v.get("guests", 0)}
                       for k, v in sorted(days.items()) if k >= since]
    t["roomsSince"] = since
    n = sum(v.get("rooms", 0) for v in days.values())
    return f"{n} room(s), {sum(v.get('guests', 0) for v in days.values())} guest join(s) since the tally began"


def feeds_usage(state):
    """IPTV players and AI assistants, per day: Xtream sign-ins (a player
    loading the source: sessions, not people), films and episodes played
    through it, channels tuned, and assistant tool calls.

    Owner, 2026-09-27: "are we going to keep track of how many people are
    using the feeds/mcp on the Archive Watch Pulse page?" The Worker answers
    every one of these requests to provide the feature, so it keeps
    `feeds_days` — day | kind | count, nothing else (Decision 142's rule). The
    M3U playlist and the guide are served by GitHub Pages, which keeps no log
    we can read, so a player that only reads the playlist is counted when it
    tunes a channel and not before."""
    if not WEB_COUNTER:
        raise RuntimeError("set AW_PULSE_COUNTER to the counter's origin")
    d = get_json(f"{WEB_COUNTER}/feeds-daily?days=120", timeout=30)
    kinds = ("signin", "play", "channel", "mcp")
    days: dict = {}
    for r in d.get("rows") or []:
        if r.get("kind") in kinds:
            days.setdefault(r["day"], {})[r["kind"]] = int(r.get("count") or 0)
    f = state["health"].setdefault("feeds", {})
    f["daily"] = [{"date": k, **{x: v.get(x, 0) for x in kinds}} for k, v in sorted(days.items())]
    f["since"] = "2026-09-27"                       # the tally began with this change
    today_ = dt.date.today()

    def window(a, b):
        rs = [r for r in f["daily"] if str(today_ - dt.timedelta(days=a)) <= r["date"] <= str(today_ - dt.timedelta(days=b))]
        return {k: sum(r.get(k, 0) for r in rs) for k in kinds}
    f["last28"], f["prev28"] = window(27, 0), window(55, 28)
    l = f["last28"]
    return (f"28 days: {l['signin']} player sign-in(s), {l['play']} play(s), "
            f"{l['channel']} channel tune(s), {l['mcp']} assistant call(s)")


# YouTube Data API quota cost per call, from Google's published quota table.
# Chat reads are 5 in the table's current edition; every write is 50.
_YT_UNITS = {"List": 1, "Insert": 50, "Update": 50, "Delete": 50, "Bind": 50,
             "Transition": 50, "Set": 50}
_YT_UNITS_METHOD = {"youtube.api.v3.V3DataLiveChatMessageService.List": 5}


def youtube_usage(state):
    """Broadcasts the app started, and what the app spent of YouTube's quota.

    NOT telemetry: this is Google's own count of the YouTube API calls made
    under the app's OAuth client (Cloud Monitoring, serviceruntime request_count
    on `archive-watch`). The apps send us nothing (privacy.html). A broadcast is
    a successful liveBroadcasts.insert — the call every signed-in go-live makes
    once — so Twitch and own-stream-key shows are NOT here, and cannot be.

    Quota belongs to the APP (Decision 136): every host draws on the same
    10,000 units a day, so the daily spend against that line is the number that
    says when the extension request is urgent."""
    tok = _google(["https://www.googleapis.com/auth/monitoring.read"])
    end = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
    start = end - dt.timedelta(days=90)
    params = urllib.parse.urlencode([
        ("filter", 'metric.type="serviceruntime.googleapis.com/api/request_count" '
                   'AND resource.type="consumed_api" '
                   'AND resource.labels.service="youtube.googleapis.com"'),
        ("interval.startTime", start.strftime("%Y-%m-%dT%H:%M:%SZ")),
        ("interval.endTime", end.strftime("%Y-%m-%dT%H:%M:%SZ")),
        ("aggregation.alignmentPeriod", "86400s"),
        ("aggregation.perSeriesAligner", "ALIGN_SUM"),
        ("aggregation.crossSeriesReducer", "REDUCE_SUM"),
        ("aggregation.groupByFields", "resource.labels.method"),
        ("aggregation.groupByFields", "metric.labels.response_code_class"),
    ])
    req = urllib.request.Request(
        f"https://monitoring.googleapis.com/v3/projects/{GCP_OAUTH_PROJECT}/timeSeries?{params}",
        headers={"Authorization": f"Bearer {tok}", "x-goog-user-project": GCP_OAUTH_PROJECT})
    with urllib.request.urlopen(req, timeout=45) as r:
        series = json.loads(r.read().decode()).get("timeSeries") or []

    # Google's aligned day ENDS at the point's endTime; the day it describes is
    # the one before, in UTC.
    def day_of(pt):
        t = dt.datetime.strptime(pt["interval"]["endTime"][:19], "%Y-%m-%dT%H:%M:%S")
        return str((t - dt.timedelta(seconds=1)).date())

    days: dict = {}
    by_method: dict = {}
    for ts in series:
        method = ts["resource"]["labels"].get("method", "")
        cls = ts["metric"]["labels"].get("response_code_class", "")
        short = method.rsplit(".", 2)[-2].replace("V3Data", "").replace("Service", "") + "." + method.rsplit(".", 1)[-1]
        unit = _YT_UNITS_METHOD.get(method, _YT_UNITS.get(method.rsplit(".", 1)[-1], 1))
        for pt in ts.get("points") or []:
            n = int(pt["value"].get("int64Value") or 0)
            dd = days.setdefault(day_of(pt), {"calls": 0, "errors": 0, "units": 0, "lives": 0})
            dd["calls"] += n
            dd["units"] += n * unit
            if cls != "2xx":
                dd["errors"] += n
            if method.endswith("LiveBroadcastService.Insert") and cls == "2xx":
                dd["lives"] += n
            m = by_method.setdefault(short, {"calls": 0, "errors": 0, "units": 0})
            m["calls"] += n; m["units"] += n * unit
            if cls != "2xx":
                m["errors"] += n
    t = state["health"].setdefault("together", {})
    t["youtubeDaily"] = [{"date": k, **v} for k, v in sorted(days.items())]
    t["youtubeByMethod"] = dict(sorted(by_method.items(), key=lambda kv: -kv[1]["units"]))
    t["quotaPerDay"] = 10000
    t["livesNote"] = "YouTube sign-in shows only"
    lives = sum(v["lives"] for v in days.values())
    peak = max((v["units"] for v in days.values()), default=0)
    return f"{lives} YouTube broadcast(s) in 90 days; peak quota day {peak:,}/10,000 units"


def together_summary(state):
    """One series for the page: rooms, guests and YouTube broadcasts by day,
    with 28-day totals against the 28 before. Runs after both readers."""
    t = state["health"].get("together")
    if not t:
        raise RuntimeError("neither rooms nor YouTube usage answered")
    merged: dict = {}
    for r in t.get("roomsDaily") or []:
        merged.setdefault(r["date"], {}).update(rooms=r["rooms"], guests=r["guests"])
    for r in t.get("youtubeDaily") or []:
        merged.setdefault(r["date"], {}).update(lives=r["lives"], units=r["units"])
    t["daily"] = [{"date": k, **v} for k, v in sorted(merged.items())]
    today_ = dt.date.today()

    def window(a, b):
        rs = [r for r in t["daily"] if str(today_ - dt.timedelta(days=a)) <= r["date"] <= str(today_ - dt.timedelta(days=b))]
        return {k: sum(r.get(k, 0) for r in rs) for k in ("rooms", "guests", "lives")}
    t["last28"], t["prev28"] = window(27, 0), window(55, 28)
    return f"28 days: {t['last28']}"


# ─────────────────────────────────────────────────────────────────── The run

SOURCES = [
    ("apple_stores", apple_stores),
    ("apple_reviews", apple_reviews),
    ("apple_rating", apple_rating),
    ("apple_performance", apple_performance),
    ("apple_downloads", apple_downloads),
    ("play_stores", play_stores),
    ("play_reviews", play_reviews),
    ("play_vitals", play_vitals),
    ("play_crashes", play_crashes),
    ("play_users", play_users),
    ("play_reports", play_reports),
    ("play_daily_exports", play_daily_exports),
    ("play_rating", play_rating),                        # after the export it falls back to
    ("play_acquisition", play_acquisition),
    ("play_listing_manual", play_listing_manual),
    ("amazon_vitals", amazon_vitals),
    ("amazon_installs", amazon_installs),
    ("amazon_live", amazon_live),
    ("roku_engagement", roku_engagement),
    ("manual_stores", manual_stores),
    ("social_program", social_program),
    ("social_reach", social_reach),
    ("social_replies", social_replies),
    ("social_liveness", social_liveness),
    ("youtube_channel", youtube_channel),
    ("mentions_reddit", mentions_reddit),
    ("mentions_hn", mentions_hn),
    ("mentions_lemmy", mentions_lemmy),
    ("mentions_news", mentions_news),
    ("mentions_bluesky", mentions_bluesky),
    ("mentions_mastodon", mentions_mastodon),
    ("github", github),
    ("workflows", workflows),
    ("catalog", catalog),
    ("web_usage", web_usage),
    ("web_titles", web_titles),
    ("search_console", search_console),
    ("search_index", search_index),
    ("together_rooms", together_rooms),
    ("youtube_usage", youtube_usage),
    ("together_summary", together_summary),              # after both of the above
    ("feeds_usage", feeds_usage),
    ("distribution", distribution),
    ("asks", asks),                                  # must run last: it reads the rest
]


_MENTION_OWNER = {
    "mentions_reddit": ("Reddit",), "mentions_hn": ("Hacker News",),
    "mentions_lemmy": ("Lemmy",), "mentions_news": ("News",),
    "mentions_bluesky": ("Bluesky",), "mentions_mastodon": ("Mastodon",),
    "social_replies": ("Bluesky reply",), "youtube_channel": ("YouTube comment",),
}


def _owned_by(mention, source_name) -> bool:
    return mention.get("source") in _MENTION_OWNER.get(source_name, ())


def blank():
    return {"stores": [], "ratings": [], "reviews": [], "mentions": [],
            "distribution": {},
            "social": {}, "health": {}, "github": {}, "asks": [], "loves": [],
            "sources": {}}


def dedupe(rows, key):
    seen, out = set(), []
    for r in rows:
        k = key(r)
        if k in seen:
            continue
        seen.add(k)
        out.append(r)
    return out


def history_row(state):
    """One compact line per day. Numbers only — this is the series that has to
    survive forever, so nothing in it may grow."""
    ap = next((r for r in state["ratings"] if r["store"] == "App Store"), {})
    pl = next((r for r in state["ratings"] if r["store"] == "Google Play"), {})
    per = state.get("social", {}).get("byPlatform", {})
    reach = state.get("social", {}).get("reach", {})
    cat = state.get("health", {}).get("catalog", {})
    return {
        "date": today(),
        "appleRating": ap.get("average"), "appleRatings": ap.get("count"),
        "playRating": pl.get("average"), "playRatings": pl.get("count"),
        "reviews": len(state["reviews"]),
        "mentions": len(state["mentions"]),
        "posts": state.get("social", {}).get("totalPosts"),
        "likes": sum(int(p.get("likes") or 0) for p in per.values()),
        "followers": sum(int((v or {}).get("followers") or 0) for v in reach.values()),
        "stars": state.get("github", {}).get("stars"),
        "views14d": state.get("github", {}).get("views14d"),
        "catalogItems": cat.get("items"),
        "filmPagesIndexed": (state.get("health", {}).get("searchIndex") or {}).get("indexedShare"),
        "searchClicks28d": ((state.get("health", {}).get("searchConsole") or {}).get("last28") or {}).get("clicks"),
        "urgent": sum(1 for f in state.get("health", {}).get("workflows", [])
                      if f.get("severity") in ("BROKEN", "KILLED")),
    }


# ─────────────────────────────────────────────────────── what may be published

# The reading is committed and served to anyone. It never says who wrote a review, on what
# device, or from where, and never links into a private console (a console link can carry
# the account's own number).
CONSOLE_LINK = re.compile(
    r"https?://(?:appstoreconnect\.apple\.com|play\.google\.com/console|developer\.amazon\.com(?!/docs)"
    r"|developer\.roku\.com|seller\.lgappstv\.com|seller\.samsungapps\.com|search\.google\.com/search-console"
    r"|partner\.microsoft\.com|console\.cloud\.google\.com|console\.firebase\.google\.com|dash\.cloudflare\.com)"
    r"[^\s\"'<>)]*")
# The Play reports bucket is named after the account's number.
REPORTS_BUCKET = re.compile(r"(?:gs://)?pubsite_prod_(?:rev_)?\d+")
EMAIL_ADDRESS = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")


def _without_console_links(node):
    if isinstance(node, dict):
        return {k: _without_console_links(v) for k, v in node.items()
                if not (isinstance(v, str) and CONSOLE_LINK.fullmatch(v))}
    if isinstance(node, list):
        return [_without_console_links(v) for v in node]
    if isinstance(node, str):
        return REPORTS_BUCKET.sub("[reports bucket]", CONSOLE_LINK.sub("[console link]", node))
    return node


def publishable(state: dict) -> dict:
    """The whole reading, including what was carried over from an older one, as it may be published."""
    out = dict(state)
    out["reviews"] = [{k: v for k, v in r.items() if k not in ("author", "territory", "device")}
                      for r in state.get("reviews") or []]
    for key in ("asks", "loves"):
        out[key] = [{k: v for k, v in r.items() if not (k == "who" and r.get("kind") == "review")}
                    for r in state.get(key) or []]
    health = dict(state.get("health") or {})
    if health.get("playCrashes"):
        # The page routes to a cluster by the id in its console address, so keep the id alone.
        rows = []
        for c in health["playCrashes"]:
            m = re.search(r"/(?:crashes|anrs|errors)/([0-9a-f]+)", c.get("url") or "", re.I)
            rows.append({**c, **({"id": m.group(1)} if m else {})})
        health["playCrashes"] = rows
    if health.get("issues"):
        # Who opened an issue stays on the issue. A list carried from an older reading still names them.
        health["issues"] = [{k: v for k, v in i.items() if k != "author"} for i in health["issues"]]
    out["health"] = health
    out["sources"] = {k: {**v, "note": EMAIL_ADDRESS.sub("[address removed]", v["note"])}
                      if isinstance(v.get("note"), str) else v
                      for k, v in (state.get("sources") or {}).items()}
    return _without_console_links(out)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--apply", action="store_true", help="write ops/pulse.json")
    ap.add_argument("--force", action="store_true",
                    help="write even when many readers were dark (CI has every "
                         "credential; a laptop does not)")
    ap.add_argument("--only", help="comma-separated source names")
    ap.add_argument("--out", default=str(OUT))
    a = ap.parse_args()

    want = set(s.strip() for s in a.only.split(",")) if a.only else None

    out = Path(a.out)
    prev = {}
    if out.exists():
        try:
            prev = json.loads(out.read_text())
        except json.JSONDecodeError:
            prev = {}

    # A PARTIAL run must not delete what it did not collect. `--only` starts
    # from the last reading and replaces just the parts its sources produce —
    # otherwise a quick local `--only apple_reviews` silently drops every
    # mention CI gathered, and the page reports a confident zero for readers
    # that were simply not asked. (This is the same rule as `sources`, one
    # level up: absence is not evidence.)
    state = blank()
    # Readers that CONSUME a source (the drop box deletes what it hands over)
    # must know whether this run will be kept. A dry run that destroys the only
    # copy of a delivery is not a dry run.
    state["_apply"] = bool(a.apply)
    state["_force"] = bool(getattr(a, "force", False))
    if want:
        for key in ("stores", "ratings", "reviews", "mentions", "social",
                    "health", "github", "asks", "loves", "distribution"):
            if key in prev:
                state[key] = prev[key]
        state["sources"] = dict(prev.get("sources") or {})
        # ...and the sections these sources DO own are cleared, so a reader that
        # now returns nothing shrinks its section instead of stacking onto it.
        owns = {
            "apple_stores": ["stores"], "play_stores": ["stores"], "manual_stores": ["stores"],
            "apple_reviews": ["reviews"], "play_reviews": ["reviews"],
            "apple_rating": ["ratings"], "play_rating": ["ratings"],
            "asks": ["asks", "loves"], "distribution": ["distribution"],
            "github": ["github"], "social_program": ["social"],
        }
        for src in want:
            for key in owns.get(src, []):
                state[key] = blank()[key]
        # mentions are unioned below, so a re-run adds to them rather than
        # replacing — no per-source clearing here

    print(f"pulse — {now()}\n")
    for name, fn in SOURCES:
        if want and name not in want:
            continue
        try:
            note = fn(state)
            state["sources"][name] = {"ok": True, "note": note, "at": now()}
            print(f"  {'ok':<4} {name:<18} {note}")
        except Exception as e:                       # noqa: BLE001 — one source, never the run
            state["sources"][name] = {"ok": False, "note": str(e)[:200], "at": now()}
            print(f"  {'--':<4} {name:<18} {str(e)[:110]}")

    # A source that FAILED keeps its last good value, marked stale. Dropping it
    # would put a hole where four reviews were, and a hole reads as "there are
    # none" — the same confident-zero this whole tool exists to avoid.
    OWNS = {"apple_stores": "stores", "play_stores": "stores", "manual_stores": "stores",
            "apple_reviews": "reviews", "play_reviews": "reviews",
            "apple_rating": "ratings", "play_rating": "ratings",
            "distribution": "distribution", "github": "github",
            "social_program": "social", "catalog": None}
    stale = {}
    for name, res in state["sources"].items():
        key = OWNS.get(name)
        if res["ok"] or not key or not prev.get(key):
            continue
        if not state.get(key):                       # nothing collected for it
            state[key] = prev[key]
            stale[key] = prev.get("generatedAt")
        elif key in ("stores", "ratings", "reviews"):
            have = {r.get("store") for r in state[key]}
            carried = [r for r in prev[key] if r.get("store") not in have]
            if carried:
                state[key] = state[key] + carried
                stale[key] = prev.get("generatedAt")
    # `health` is one dict shared by many readers, so the generic carry above
    # cannot rescue a single failed one. Carry the sub-keys individually: the
    # Play install reports read fine on the dev Mac and 403 in CI until a
    # Console grant reaches the bucket ACLs, and dropping them meanwhile would
    # replace a real reading with a hole.
    # EVERY health key a source owns must be listed. A key that is missing here
    # is not preserved when its reader fails — it is simply GONE from the next
    # reading, which is the confident-zero of Decision 108 one level up: the
    # page shows nothing and says nothing about why.
    #
    # Measured 2026-09-14: playAcquisition, playDaily and webUsage were absent
    # from this map, so a local run without their credentials silently deleted
    # three sections that CI had collected. appleDownloads and playInstalls
    # survived the same run and were correctly marked stale, which is exactly
    # what made the loss invisible — most of the map worked.
    #
    # `tools/test_pulse_collect.py` asserts this map covers every key any
    # reader writes, so a NEW reader cannot reintroduce the hole.
    HEALTH_OWNS = {"play_reports": "playInstalls", "play_crashes": "playCrashes",
                   "play_users": "playUsers", "play_vitals": "playVitals",
                   "play_acquisition": "playAcquisition",
                   "play_listing_manual": "playListing",
                   "play_daily_exports": "playDaily",
                   "apple_downloads": "appleDownloads", "apple_performance": "applePerf",
                   "amazon_vitals": "amazonVitals", "amazon_installs": "amazonInstalls",
                   "amazon_live": "amazonLive",
                   "roku_engagement": "rokuEngagement",
                   "web_usage": "webUsage", "web_titles": "webTitles",
                   "search_console": "searchConsole", "search_index": "searchIndex",
                   "together_summary": "together",
                   "feeds_usage": "feeds",
                   "catalog": "catalog",
                   # Scalars and notes, preserved for the same reason as the
                   # sections: a stale reading carries a `stale` timestamp and
                   # is therefore honest, where a missing one is silent.
                   "github": "issues", "workflows": "workflows"}
    # playLiveBuild and playVitalsNote ride with their own readers' main keys
    # (play_crashes -> playCrashes, play_vitals -> playVitals), so they are
    # listed as SECONDARY owns rather than overwriting those entries.
    HEALTH_ALSO = {"play_crashes": ["playLiveBuild"], "play_vitals": ["playVitalsNote"]}
    prev_health = prev.get("health") or {}
    for name, key in HEALTH_OWNS.items():
        res = state["sources"].get(name)
        if res and not res["ok"] and not state["health"].get(key) and prev_health.get(key):
            state["health"][key] = prev_health[key]
            stale[key] = prev.get("generatedAt")
    for name, keys in HEALTH_ALSO.items():
        res = state["sources"].get(name)
        for key in keys:
            if res and not res["ok"] and not state["health"].get(key) and prev_health.get(key):
                state["health"][key] = prev_health[key]
                stale[key] = prev.get("generatedAt")
    # A reader that ANSWERED can still be holding old data: Play's install
    # export past its normal lags (see play_reports) is a warning the page must
    # see, not a note in a list nobody opens.
    pi = state["health"].get("playInstalls") or {}
    if (pi.get("staleDays") or 0) > 14:
        stale["playInstalls"] = pi.get("asOf")
    state["stale"] = stale

    # Mentions and reviews ACCUMULATE. Somebody who posted about us yesterday
    # still posted about us today, and these searches are fuzzy — Bluesky's
    # returned a real mention on one run and not the next. Replacing the list
    # each day would make a genuine finding evaporate because a search did not
    # repeat, which is the same lie as a confident zero, told slowly.
    state["reviews"] = dedupe(
        sorted(state["reviews"] + (prev.get("reviews") or []),
               key=lambda r: r.get("date") or "", reverse=True),
        lambda r: (r.get("store"), r.get("id")))[:MAX_REVIEWS]
    state["mentions"] = dedupe(
        sorted(state["mentions"] + (prev.get("mentions") or []),
               key=lambda m: m.get("date") or "", reverse=True),
        lambda m: m.get("url"))[:MAX_MENTIONS]

    # Roku's delivery is a rolling 7-day window, so its days MERGE rather than
    # replace: a day that has fallen out of Looker's window is still a day that
    # happened, and dropping it would make a daily sync lose history instead of
    # building it. New readings win on a date we already hold, because Roku
    # restating a day is a correction.
    rk = state["health"].get("rokuEngagement")
    if rk is not None:
        by_date = {r["date"]: r for r in
                   ((prev.get("health") or {}).get("rokuEngagement") or {}).get("daily", [])}
        for row in rk.get("daily", []):
            by_date[row["date"]] = {**by_date.get(row["date"], {}), **row}
        rk["daily"] = sorted(by_date.values(), key=lambda r: r["date"])[-120:]
        # The HEADLINE merges too. Each Roku report delivers its own headline
        # tiles, and they arrive on separate schedules — so a run that received
        # only App Health replaced App Engagement's "Account Channel Installs"
        # with nothing, and the Reach view lost Roku entirely while the daily
        # series sat right there. A key nobody redelivered keeps its last value.
        prev_head = (((prev.get("health") or {}).get("rokuEngagement") or {})
                     .get("headline") or {})
        rk["headline"] = {**prev_head, **(rk.get("headline") or {})}
        # …and the same for each REPORT's own series, or a day that fell out of
        # Looker's rolling window would vanish from the per-report view while
        # surviving in the combined one — two series disagreeing about the same
        # days is worse than either being short.
        prev_rep = (((prev.get("health") or {}).get("rokuEngagement") or {})
                    .get("byReport") or {})
        for name, cur_rep in (rk.get("byReport") or {}).items():
            merged = {r["date"]: r for r in (prev_rep.get(name) or {}).get("daily", [])}
            for row in cur_rep.get("daily", []):
                merged[row["date"]] = {**merged.get(row["date"], {}), **row}
            cur_rep["daily"] = sorted(merged.values(), key=lambda r: r["date"])[-120:]
        for name, old_rep in prev_rep.items():          # a report that did not deliver today
            rk.setdefault("byReport", {}).setdefault(name, old_rep)
        rk["reportsSeen"] = sorted(rk.get("byReport") or {})
        # Versions accumulate: a build seen last week is still a build that
        # shipped, and Roku's rolling window will stop mentioning it.
        prev_v = {v["version"]: v for v in
                  (((prev.get("health") or {}).get("rokuEngagement") or {})
                   .get("versionsSeen") or [])}
        for v in rk.get("versionsSeen") or []:
            old_v = prev_v.get(v["version"])
            if old_v:
                v["firstSeen"] = min(filter(None, [old_v.get("firstSeen"), v["firstSeen"]]) or [""])
            prev_v[v["version"]] = v
        rk["versionsSeen"] = sorted(prev_v.values(), key=lambda x: _vkey(x["version"]))
    roku_store_version(state)

    hist = [h for h in prev.get("history", []) if h.get("date") != today()]
    hist.append(history_row(state))
    state["history"] = hist[-MAX_HISTORY:]
    state["generatedAt"] = now()
    try:                                             # the ONE version number (Decision 101)
        text = (REPO / "AppVersion.xcconfig").read_text()
        state["repoVersion"] = re.search(r"^MARKETING_VERSION\s*=\s*(\S+)", text, re.M).group(1)
        state["repoBuild"] = re.search(r"^CURRENT_PROJECT_VERSION\s*=\s*(\S+)", text, re.M).group(1)
    except Exception:                                # noqa: BLE001
        pass
    state["_"] = ("Written by tools/pulse_collect.py. `history` is the series and is "
                  "append-only per day; everything else is the latest reading. A source "
                  "that could not answer says so in `sources` — never assume a zero.")

    ok = sum(1 for v in state["sources"].values() if v["ok"])
    print(f"\n{ok}/{len(state['sources'])} source(s) answered · "
          f"{len(state['reviews'])} review(s) · {len(state['mentions'])} mention(s) · "
          f"{len(state['asks'])} request(s)")

    # A DEGRADED RUN MUST NOT OVERWRITE A GOOD READING.
    #
    # CI holds every credential; a laptop holds a few. A local `--apply` that
    # ran with eleven readers dark still WRITES — carrying each dark section
    # forward from the previous file and marking it stale, which is correct in
    # itself — and if that file is then committed it replaces CI's fresh
    # numbers with older ones. That happened on 2026-09-14: CI had just read
    # Apple's Mac downloads for the first time (4 device types) and a local
    # run put the pre-fix 3-device reading back, so the owner looked at Pulse
    # and correctly said macOS was missing.
    #
    # The guard is on the SHAPE of the run, not on the machine: if a third or
    # more of the readers could not read, this is not a reading worth keeping.
    dark = sum(1 for r in state["sources"].values() if not r["ok"])
    degraded = dark * 3 >= len(state["sources"]) and not state.get("_force")
    if a.apply and degraded:
        print(f"\nREFUSING TO WRITE: {dark} of {len(state['sources'])} readers were "
              f"dark, so this reading is mostly carried-forward and would replace "
              f"a fresher one. Pass --force if you mean it.")
        return 0
    if a.apply:
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(publishable(state), indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"wrote {out} ({out.stat().st_size // 1024} KB, {len(state['history'])} history row(s))")
    else:
        print("(dry run — pass --apply to write)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
