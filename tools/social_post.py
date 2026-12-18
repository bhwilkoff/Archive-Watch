#!/usr/bin/env python3
"""
social_post.py — publish a post spec to the connected platforms.

Every platform is an INDEPENDENT ADAPTER that no-ops when its credentials are
absent (docs/SOCIAL-PROGRAM.md §8.4). The owner connects one account at a time;
the rest stay dark, and a run never fails because a platform is not set up yet.
Bluesky needs only an app password, so it works the day it is pasted; the Meta
platforms need app review, and TikTok an audit, so they wait.

The ledger (social/posted.json) is written PER PLATFORM and only after the
platform confirms — a retry after a half-failed run must not double-post where
it already landed (§7).

Environment (all optional; a missing set skips that platform):
  BLUESKY_HANDLE, BLUESKY_APP_PASSWORD
  THREADS_USER_ID, THREADS_ACCESS_TOKEN
  IG_USER_ID, IG_ACCESS_TOKEN
  FB_PAGE_ID, FB_PAGE_ACCESS_TOKEN
  YOUTUBE_CLIENT_ID, YOUTUBE_CLIENT_SECRET, YOUTUBE_REFRESH_TOKEN
  SOCIAL_MEDIA_BASE_URL   public https base the Meta platforms can fetch cards from

Run:
  python tools/social_post.py --spec social/out/post.json --card social/out/card.jpg
  python tools/social_post.py --spec ... --card ... --live      # actually post
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import json
import mimetypes
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SOCIAL = REPO / "social"
LEDGER = SOCIAL / "posted.json"

# platform -> the id its API answers to, filled by each poster as it goes.
LAST_MEDIA_ID: dict = {}
UA = "ArchiveWatch-Social/1.0 (+https://archivewatch.org)"
MEDIA_TAG = "social-cards"          # rolling Release; Decision 018 — never git

# Mastodon's 500 is the DEFAULT, not the rule — an instance sets its own and
# many run higher. resolve_mastodon_limit() asks the instance at run time and
# only ever raises this floor, so an unreachable instance still composes a
# post every server will accept.
LIMITS = {"bluesky": 300, "threads": 500, "instagram": 2200,
          "facebook": 5000, "youtube": 4900, "mastodon": 500}


# --------------------------------------------------------------------------
# HTTP
# --------------------------------------------------------------------------

def http(url: str, data=None, headers=None, method=None, timeout=90):
    body = None
    hdrs = {"User-Agent": UA}
    if isinstance(data, (dict, list)):
        body = json.dumps(data).encode()
        hdrs["Content-Type"] = "application/json"
    elif isinstance(data, bytes):
        body = data
    hdrs.update(headers or {})
    req = urllib.request.Request(url, data=body, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode("utf-8", "replace")
            return json.loads(raw) if raw.strip().startswith(("{", "[")) else raw
    except urllib.error.HTTPError as e:
        detail = e.read().decode("utf-8", "replace")[:400]
        raise RuntimeError(f"HTTP {e.code} {url.split('?')[0]} — {detail}") from None


def multipart(url: str, fields: dict, files: dict, headers=None, timeout=300):
    """multipart/form-data, built by hand so this stays dependency-free like
    every other tool here. `files` maps field name -> (filename, bytes)."""
    boundary = "aw-" + dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d%H%M%S%f")
    body = b""
    for k, v in fields.items():
        body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n"
                 f"\r\n{v}\r\n").encode()
    for k, (name, raw) in files.items():
        mime = mimetypes.guess_type(name)[0] or "application/octet-stream"
        body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"; "
                 f"filename=\"{name}\"\r\nContent-Type: {mime}\r\n\r\n").encode()
        body += raw + b"\r\n"
    body += f"--{boundary}--\r\n".encode()
    return http(url, data=body, timeout=timeout,
                headers={**(headers or {}),
                         "Content-Type": f"multipart/form-data; boundary={boundary}"})


def form(url: str, fields: dict, timeout=90):
    return http(url, data=urllib.parse.urlencode(fields).encode(),
                headers={"Content-Type": "application/x-www-form-urlencoded"},
                timeout=timeout)


# --------------------------------------------------------------------------
# The copy. Assembled from the spec's sourced fragments — never generated.
# --------------------------------------------------------------------------

# How many hashtags each platform actually wants. These are not style
# preferences; they are measured platform behaviour (2026):
#
#   instagram  HARD LIMIT OF 5 since December 2025 — more are ignored or hurt.
#              The caption is their home: placement in a first comment is
#              algorithmically identical, but the caption is indexed straight
#              away and Instagram reads caption + alt text + hashtags as one
#              package.
#   mastodon   Hashtags are the ONLY discovery mechanism — no algorithm, no
#              recommendations, nothing else surfaces a post to a stranger. So
#              they matter MORE here than anywhere, and this is where the old
#              code gave us ZERO.
#   bluesky    Chronological and hook-driven; 2-3 is the sweet spot and a tag
#              wall reads as noise in 300 characters.
#   threads    Conversational; tags are decoration, not distribution.
#   youtube    The description is search text, but the TITLE does the work.
TAG_MAX = {"instagram": 5, "mastodon": 5, "bluesky": 2,
           "threads": 2, "youtube": 3, "facebook": 2}

# Most specific first, so a platform with a small budget still spends it on
# the tags that actually describe THIS film rather than the generic pair.
def tags_for(spec: dict, limit: int) -> list:
    if limit <= 0:
        return []
    kind = {"silent-film": "#SilentFilm", "animation": "#ClassicAnimation",
            "newsreel": "#Newsreel", "ephemeral": "#EphemeralFilm",
            "tv-series": "#ClassicTV", "tv-special": "#ClassicTV",
            "documentary": "#Documentary"}.get(spec.get("contentType", ""))
    out = []
    if kind:
        out.append(kind)
    for g in spec.get("genres", [])[:2]:
        g = "".join(ch for ch in g.title() if ch.isalnum())
        if g:
            out.append("#" + g)
    out += ["#PublicDomain", "#ClassicFilm", "#ArchiveWatch"]
    seen, uniq = set(), []
    for t in out:
        k = t.lower()
        if k not in seen:
            seen.add(k)
            uniq.append(t)
    return uniq[:limit]


# Per-platform cadence (docs/SOCIAL-GROWTH.md §2). "Daily" is not one
# decision, it is five: the measured growth band differs per platform, and
# posting the same volume everywhere is the scheduling equivalent of shipping
# one UI to five platforms. Weekday numbers are Python's — Monday is 0.
#
# Instagram 7/wk sits inside the 6-9 band where follower growth compounds
# (~3.7x the 1-2/wk rate). Bluesky is chronological, so a second post costs
# nothing and doubles the chance of being in-feed; the evening run posts it.
# Mastodon is chronological too, but its culture punishes volume, so 7 and no
# more. Threads' measured sweet spot is 2-5, taken as the three strongest
# weekdays plus one at the weekend. Facebook pages want spacing, not volume.
ALL_WEEK = frozenset(range(7))
CADENCE = {
    "instagram": ALL_WEEK,
    "bluesky":   ALL_WEEK,
    "mastodon":  ALL_WEEK,
    "youtube":   ALL_WEEK,
    "threads":   frozenset({1, 2, 3, 5}),      # Tue Wed Thu Sat
    "facebook":  frozenset({0, 2, 4, 6}),      # Mon Wed Fri Sun
}


# Decision 196 (owner, 2026-12-17): "keep Bluesky and Mastodon; stop the
# automated Instagram, Threads, and YouTube posting". The adapters, the
# credentials and the ledger stay exactly as they were; this list is the whole
# switch. Delete a name from it to resume that network. A platform named in
# --only is still posted to, because that is an operator asking by hand.
PAUSED_PLATFORMS = frozenset({"instagram", "threads", "youtube"})


def is_active(platform: str, only) -> bool:
    """Will this run post to `platform`, before the calendar is asked?"""
    if only:
        return platform in only
    return platform not in PAUSED_PLATFORMS


def posts_today(platform: str, day: int) -> bool:
    """Is this platform scheduled today? Unknown platforms always post."""
    return day in CADENCE.get(platform, ALL_WEEK)


def adopt_clip_quote(spec: dict, video) -> str | None:
    """Make the caption quote the line the teaser burns on screen.

    `social_clip` writes a sidecar naming the line it cut to. When there is
    one it REPLACES the caption's own randomly chosen line, so the words the
    viewer hears, the words on the picture and the words in the caption are
    the same words. Two different lines from one film read as a template
    filled twice.
    """
    if not video:
        return None
    side = Path(str(video)).with_suffix(".json")
    if not side.exists():
        return None
    try:
        quote = (json.loads(side.read_text(encoding="utf-8")) or {}).get("quote")
    except (ValueError, OSError):
        return None
    if not quote:
        return None
    frags = spec.setdefault("fragments", [])
    for f in frags:
        if f["kind"] == "line":
            f["text"] = f'"{quote}"'
            f["source"] = "the line the teaser cuts to (published subtitles)"
            break
    else:
        frags.append({"kind": "line", "text": f'"{quote}"',
                      "source": "the line the teaser cuts to (published subtitles)"})
    print(f"caption: quoting the teaser's own line — {quote!r}")
    return quote


# Caption SHAPE, per platform (docs/SOCIAL-GROWTH.md §1). The material is the
# same sourced material everywhere — SOCIAL-PROGRAM's one rule holds, and no
# platform gets a sentence invented for it. What changes is the ORDER, which
# is a real difference: in a feed that shows the first line and hides the
# rest, the first line IS the post.
#
# Bluesky has 300 characters and a chronological feed; Instagram and Threads
# collapse a caption after roughly the first line. On those three a quoted
# line of dialogue leads, and the title follows it as an attribution — which
# is how a pull-quote works on a poster. Mastodon's culture is descriptive
# (and its readers arrive by hashtag, not by scroll), so the title leads.
# YouTube's description is read by search, and its first ~150 characters are
# what a viewer sees before "more", so the link and the facts go first.
LEAD_WITH_QUOTE = frozenset({"bluesky", "instagram", "threads"})

# Instagram does not linkify captions. A 60-character URL nobody can tap is
# 60 characters of noise; the domain is short enough to be typed and is what
# the bio points at anyway.
BARE_DOMAIN = frozenset({"instagram"})

# YouTube's description is read by search, and a viewer sees roughly its first
# 150 characters before "more". The link earns that space: a Short is watched
# in a feed, and the only useful thing it can do is send someone to the film.
LINK_FIRST = frozenset({"youtube"})


def sentence_trim(text: str, budget: int) -> str | None:
    """Shorten a quotation at a SENTENCE end, never mid-thought.

    The old trimmer cut by characters, so a Popeye review reached Bluesky as
    `"That really IS Arabic for spinach. 5 stars to Kneitel and…"` — it threw
    away the funny half of a sentence to make room for "Animation · 6 min".
    A complete short sentence beats a truncated long one every time.
    """
    t = (text or "").strip()
    if len(t) <= budget:
        return t
    quoted = t.startswith('"') and t.endswith('"')
    inner = t[1:-1] if quoted else t
    best = None
    for m in re.finditer(r"[.!?](?=\s|$)", inner):
        cand = inner[:m.end()].strip()
        full = f'"{cand}"' if quoted else cand
        if len(full) <= budget:
            best = full
        else:
            break
    if best:
        return best
    keep = budget - (3 if quoted else 1)
    cut = inner[:max(0, keep)]
    if " " in cut:
        cut = cut.rsplit(" ", 1)[0]
    cut = cut.rstrip(" ,.;:—-")
    if len(cut) < 24:
        return None                      # nothing survives worth reading
    return f'"{cut}…"' if quoted else f"{cut}…"


# What each platform spends its space on, best first. The link is reserved
# before anything else and every other part is added only while it FITS, so a
# short post drops the least valuable thing rather than truncating the most
# valuable one.
#
# The owner, on a Bluesky post that spent its 300 characters on a truncated
# review plus "Animation · 6 min · dir. …": "The post is almost meaningless
# and a lot of it is just meta-data about the movie." So `facts` — kind,
# runtime, director — appears only where space is not scarce, and never ahead
# of a human voice. On YouTube it leads, because there the description is read
# by SEARCH and metadata is the useful part.
ORDER = {
    # Bluesky's hook is a QUOTED REVIEW, and most films have none — which left
    # two of the first three posts reading "Title (Year) / Free to watch: <url>
    # / #tags" and nothing else. A post that names a film without saying one
    # thing about it is a database row. Synopsis and facts are the fallbacks,
    # in that order; when a review exists it still wins the budget first.
    # A quoted review leads when there is one — it is somebody else's words,
    # attributed. Without one the FILM's NAME leads and the synopsis follows
    # it: a synopsis on the first line reads as our own description of the
    # film, which is a claim we have not earned. What must never happen again
    # is the third case — name, url, hashtags, and nothing about the film at
    # all, which is what two of the first three Bluesky posts were.
    "bluesky":   ["hook", "identity", "synopsis", "facts", "link"],
    "threads":   ["hook", "identity", "synopsis", "facts", "link"],
    # Mastodon was the ONE platform left out of the fix described above, and
    # it had the same disease for the same reason: with no `synopsis` in its
    # order it fell through to `rights` — "Published in 1943, in the public
    # domain in the United States" — on every film without a quoted review,
    # which is most of them. Measured on the live post for Day of Wrath: 207
    # of 500 characters used and not one word about the film, while Bluesky
    # carried Dreyer and the Nazi occupation of Denmark from the same spec.
    "mastodon":  ["identity", "hook", "synopsis", "rights", "link"],
    "instagram": ["hook", "identity", "synopsis", "rights", "link"],
    "facebook":  ["identity", "hook", "synopsis", "link"],
    # YouTube shows roughly the first 100 characters of a description before
    # "Show more", and this spent them on a URL — the one thing a reader
    # cannot act on until they have a reason to. Name, then the film in its
    # own words, then the link. Hashtags stay at the END, where the 2026
    # guidance puts them and where they do not eat the preview.
    "youtube":   ["identity", "hook", "synopsis", "link", "facts", "rights"],
}
# Generous, because the real limit is the platform's remaining budget — the
# assembly trims the synopsis to whatever is left rather than to a fixed
# number. A flat 300 cut Roger Corman's Shame at "sent to stir trouble in a
# southern…" on YouTube, which had 4,300 characters going spare.
SYNOPSIS_MAX = 700


def compose(spec: dict, platform: str) -> str:
    frag = {f["kind"]: f["text"] for f in spec.get("fragments", [])}
    limit = LIMITS[platform]
    title = spec["title"]
    year = f" ({spec['year']})" if spec.get("year") else ""

    # The human voice, whichever we have: a line the film is HEARD saying
    # (social_hear gates it) or a real viewer's words. A review's ATTRIBUTION
    # is not optional — SOCIAL-PROGRAM allows a viewer's words only "quoted
    # verbatim and attributed to the handle that wrote it" — so the credit is
    # part of the unit and only the quote inside it is ever shortened. Losing
    # it to a character count is not a smaller post, it is a different rule.
    hook_quote = hook_credit = None
    if frag.get("line"):
        hook_quote = frag["line"]
    elif frag.get("review"):
        hook_quote = frag["review"]
        hook_credit = frag.get("review_credit")

    def hook_unit(quote: str) -> str:
        return quote + (f"\n{hook_credit}" if hook_credit else "")

    meta = (frag.get("meta") or "").replace("  ·  ", " · ")
    if spec.get("year") and meta.startswith(f"{spec['year']} · "):
        meta = meta[len(f"{spec['year']} · "):]

    parts = {
        "identity": f"{title}{year}",
        "facts": meta or None,
        "hook": hook_unit(hook_quote) if hook_quote else None,
        "synopsis": sentence_trim(frag.get("synopsis") or "", SYNOPSIS_MAX)
                    if frag.get("synopsis") else None,
        "rights": frag.get("rights"),
        "link": ("Free to watch at archivewatch.org" if platform in BARE_DOMAIN
                 else f"Free to watch: {spec['link']}"),
    }

    # Hashtags are reserved up front, not appended if they happen to fit.
    # Mastodon has no algorithm and no recommendation feed, so a hashtag is
    # the only way a stranger finds a post there — losing them to a long
    # review is losing the audience to reach the audience.
    tags = tags_for(spec, TAG_MAX.get(platform, 0))
    tag_line = (" ".join(tags)) if tags else ""
    budget = limit - (len(tag_line) + 2 if tag_line else 0)

    order = ORDER.get(platform, ["identity", "hook", "link"])
    # LINK_FIRST was declared and never applied, so YouTube's link sat after
    # the quote and the synopsis — past the ~150 characters a viewer sees
    # before "more". The title names the film; the link is the next thing.
    if platform in LINK_FIRST:
        order = ["identity", "link"] + [k for k in order if k not in ("identity", "link")]
    # Two parts are RESERVED before anything competes for the space: the film's
    # name and the link. A post that quotes a viewer beautifully and never says
    # which film they watched, or where to watch it, has failed at the only two
    # jobs it definitely has — and that is exactly what a naive "add while it
    # fits" pass produced on Bluesky's 300 characters.
    chosen = {"identity": parts["identity"], "link": parts["link"]}
    used = len(parts["identity"]) + len(parts["link"]) + 2
    for key in order:
        if key in chosen or not parts.get(key):
            continue
        cost = len(parts[key]) + 2          # the blank line before it
        if used + cost <= budget:
            chosen[key] = parts[key]
            used += cost
            continue
        # Two parts are worth shortening rather than dropping. For the hook
        # only its QUOTE is shortened, never its attribution.
        if key == "hook" and hook_quote:
            room = budget - used - 2 - (len(hook_credit) + 1 if hook_credit else 0)
            fit = sentence_trim(hook_quote, room)
            if fit:
                chosen[key] = hook_unit(fit)
                used += len(chosen[key]) + 2
        elif key == "synopsis":
            fit = sentence_trim(parts[key], budget - used - 2)
            if fit:
                chosen[key] = fit
                used += len(fit) + 2
        # everything else is simply left out: a post that says less is better
        # than one that says the same thing in pieces.

    text = "\n\n".join(chosen[k] for k in order if k in chosen)
    if tag_line:
        text += "\n\n" + tag_line
    return text

# --------------------------------------------------------------------------
# Media hosting — Meta fetches from a public URL, so a card must be published
# before it can be posted. A rolling GitHub Release keeps it off git.
# --------------------------------------------------------------------------

# A GITHUB RELEASE ASSET CANNOT BE A META MEDIA URI, and this cost Instagram
# and Threads every post from 2026-09-08 until it was found. Measured:
#
#   github.com/.../releases/download/social-cards/<f>.jpg
#     302 -> release-assets.githubusercontent.com, SIGNED and expiring in ~1h
#     content-type: application/octet-stream   (not image/jpeg)
#     content-disposition: attachment
#
# Meta says exactly that back — "Only photo or video can be accepted as media
# type" / "The media could not be fetched from this URI" — and the run stays
# GREEN, because a partial success is a warning (Decision 107). So the
# programme kept posting to Bluesky and Mastodon, which upload BYTES and never
# touch this URL, while the two platforms that fetch by URL silently stopped.
# docs/SOCIAL-SETUP.md prescribed the release URL, so the documented
# configuration was the bug.
#
# archive.org serves image/jpeg on both hops with no expiry and no attachment
# disposition (verified), and this project already uploads there with the same
# IAS3 keys (Decision 023). The release stays as the fallback: it is fine for
# the platforms that take bytes, and it is better than nothing when the keys
# are absent — but it now SAYS what it costs instead of failing silently.

# THE MEDIA MUST BE FETCHABLE BEFORE IT IS OFFERED, and until 2026-09-12 it was
# merely uploaded. Instagram and Threads do not take bytes — they take a URL and
# fetch it themselves, from Meta's datacenters, within a second or two of being
# asked. archive.org accepts a PUT long before that object is servable, so the
# post raced the upload and lost:
#
#   18:13:22  reel container failed; falling back to the card
#   18:13:23  !! HTTP 400 ... "The media could not be fetched from this URI"
#   18:13:25  failed: instagram
#
# Every one of those URLs serves image/jpeg today. Nothing was wrong with the
# file, the host or the credentials — only the timing, which is why it worked on
# the 8th and the 10th and failed on the 11th. A race that usually wins is worse
# than one that always loses: it teaches you the thing is fine.
# Shared across every file in the run, not spent per file. 150 was enough
# while archive.org answered in under 30 seconds; it stopped being enough
# somewhere around 2026-09-11, and six consecutive runs then lost Instagram
# and Threads — silently, because an unfetchable URL was filed as a skip. The
# files were all servable later the same day, so this is latency and nothing
# else, and the number is generous on purpose: a daily job can afford ten
# minutes, and losing the post costs a day.
MEDIA_READY_TIMEOUT = 600          # seconds, for ALL media together
MEDIA_READY_OK = ("image/", "video/")

# The ONLY two reasons a platform may be passed over quietly: it has no
# credential, or it needs a teaser and this film yielded none. Every other
# skip is a refusal and goes red (see the post loop).
SKIP_NOT_CONNECTED = "not connected"
SKIP_NO_TEASER = "no teaser for this film"
BENIGN_SKIPS = {SKIP_NOT_CONNECTED, SKIP_NO_TEASER}

# Why the Meta platforms had no URL to hand over. Set from the media step so
# the skip line names the CAUSE. It used to read "set SOCIAL_MEDIA_BASE_URL",
# which was never the reason on any of the six runs it appeared in — that
# secret was set the whole time — and a message naming the wrong cause is
# worse than none: it sends the next reader to check a variable that is fine.
MEDIA_FAIL_REASON = "no public media URL was published for this run"


def media_probe(url: str) -> tuple[bool, str]:
    """One attempt, the way Meta's fetcher will make it.

    A GET with a tiny Range rather than HEAD: archive.org answers HEAD from a
    different path than GET, so a passing HEAD would not prove the thing
    Instagram is about to do.
    """
    try:
        req = urllib.request.Request(url, headers={"Range": "bytes=0-255"})
        with urllib.request.urlopen(req, timeout=30) as r:
            ctype = (r.headers.get("Content-Type") or "").lower()
            if r.status in (200, 206) and ctype.startswith(MEDIA_READY_OK):
                return True, ctype
            return False, f"HTTP {r.status} content-type={ctype or 'none'}"
    except Exception as e:                       # noqa: BLE001 — a 404 is normal here
        return False, str(e)[:120]


def await_media(urls: list[str], timeout: int = MEDIA_READY_TIMEOUT) -> dict[str, str]:
    """Wait for every URL at once, against ONE deadline. Returns url -> reason
    for the ones that never came good; anything absent from the result is
    fetchable.

    Waiting per file was the whole problem. Each card was uploaded and then
    polled to its own 150s timeout before the next was even uploaded, so the
    run spent 450 seconds waiting and gave the second and third files no head
    start at all — measured on 2026-09-13, three files uploaded 168 seconds
    apart and every one of them judged against a timer that began after its
    own upload. Uploading everything first and then polling together costs the
    same wall clock and hands the later files the earlier ones' wait for free.
    """
    pending = [u for u in urls if u]
    last = {u: "no attempt" for u in pending}
    deadline = time.time() + timeout
    delay = 3
    while pending and time.time() < deadline:
        still = []
        for u in pending:
            ok, detail = media_probe(u)
            if ok:
                print(f"[media] fetchable ({detail}) {u}", flush=True)
            else:
                last[u] = detail
                still.append(u)
        pending = still
        if pending:
            time.sleep(delay)
            delay = min(delay * 2, 20)
    return {u: last[u] for u in pending}


# The branch the cards live on, served by raw.githubusercontent.
MEDIA_BRANCH = os.environ.get("SOCIAL_MEDIA_BRANCH", "social-media")


def _gh_api(path: str, method: str = "GET", body: dict | None = None):
    tok = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if not tok:
        return None
    req = urllib.request.Request(
        f"https://api.github.com{path}", method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": f"Bearer {tok}",
                 "Accept": "application/vnd.github+json",
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.loads(r.read() or b"{}")
    except Exception:                            # noqa: BLE001 — caller decides
        return None


def _gh_publish(card: Path, name: str, live: bool) -> str | None:
    """Put an IMAGE on a branch and return its raw.githubusercontent URL.

    Why not archive.org, which every other artefact here uses: archive.org is
    an ARCHIVE, and a freshly PUT object is not servable until its task queue
    catches up. Measured 2026-09-13 with `social_post.py --probe-media`, which
    exists for exactly this question: 0 of 3 files served after 604 seconds,
    and all three served by the time anyone looked 16 minutes later. It was
    under 30s on the 8th and the 10th. A deadline cannot cover a variable that
    ranges from half a minute to a third of an hour, and Meta FETCHES the URL
    within a second or two of being handed it, so the card has to be servable
    the moment it is offered.

    raw.githubusercontent has no ingest step at all — the file is servable as
    soon as the commit exists — and it sends the right Content-Type for an
    image: measured, a repo .jpg comes back `image/jpeg`.

    IMAGES ONLY, and that is measured too: the same host serves a .mp4 as
    `application/octet-stream`, which Meta refuses. A Release asset is no
    better — GitHub stores `video/mp4` on the asset and still serves
    `application/octet-stream` from the download URL, which is why the note
    about Release assets in this file is right and stays. So the teaser keeps
    archive.org, and a day whose clip is not ready in time posts the CARD
    instead of a Reel, which the Instagram adapter already does.
    """
    repo = os.environ.get("GITHUB_REPOSITORY")
    if not repo or card.suffix.lower() not in (".jpg", ".jpeg", ".png"):
        return None
    url = f"https://raw.githubusercontent.com/{repo}/{MEDIA_BRANCH}/cards/{name}"
    if not live:
        print(f"[media] would publish {card.name} -> {url}")
        return url

    # The branch is created from the default head the first time. It is a ref,
    # not a fork of the work: nothing merges back, and it can be reset whenever
    # the accumulated cards are worth pruning.
    if _gh_api(f"/repos/{repo}/git/ref/heads/{MEDIA_BRANCH}") is None:
        head = _gh_api(f"/repos/{repo}/commits/HEAD")
        if head and head.get("sha"):
            _gh_api(f"/repos/{repo}/git/refs", "POST",
                    {"ref": f"refs/heads/{MEDIA_BRANCH}", "sha": head["sha"]})

    path = f"cards/{name}"
    body = {"message": f"social media: {name}",
            "content": base64.b64encode(card.read_bytes()).decode(),
            "branch": MEDIA_BRANCH}
    # An update needs the blob sha; a create must not carry one.
    cur = _gh_api(f"/repos/{repo}/contents/{path}?ref={MEDIA_BRANCH}")
    if isinstance(cur, dict) and cur.get("sha"):
        body["sha"] = cur["sha"]
    if _gh_api(f"/repos/{repo}/contents/{path}", "PUT", body) is None:
        print(f"[media] branch publish failed for {card.name}; "
              f"falling back to archive.org", file=sys.stderr)
        return None
    print(f"[media] published {url}")
    return url


def _ia_publish(card: Path, name: str, live: bool) -> str | None:
    """Put the card on the archivewatch-covers item; return a fetchable URL."""
    ak = os.environ.get("IAS3_ACCESS_KEY")
    sk = os.environ.get("IAS3_SECRET_KEY")
    if not (ak and sk):
        return None
    item = os.environ.get("SOCIAL_MEDIA_IA_ITEM", "archivewatch-covers")
    url = f"https://archive.org/download/{item}/{name}"
    if not live:
        print(f"[media] would publish {card.name} -> {url}")
        return url
    req = urllib.request.Request(
        f"https://s3.us.archive.org/{item}/{name}",
        data=card.read_bytes(), method="PUT",
        headers={"authorization": f"LOW {ak}:{sk}",
                 "x-archive-auto-make-bucket": "1",
                 "content-type": "image/jpeg" if card.suffix in (".jpg", ".jpeg")
                                 else "video/mp4"})
    try:
        urllib.request.urlopen(req, timeout=180).read()
    except Exception as e:                       # noqa: BLE001 — report, never raise
        print(f"[media] archive.org upload failed: {str(e)[:160]}", file=sys.stderr)
        return None
    print(f"[media] published {url}")
    return url


def publish_media(card: Path, spec: dict, live: bool) -> str | None:
    base = os.environ.get("SOCIAL_MEDIA_BASE_URL")
    name = f"{spec['date']}-{spec['id'][:48]}-{card.stem}{card.suffix}"
    name = "".join(c if c.isalnum() or c in "-._" else "-" for c in name)

    # An image goes to the host with no ingest delay; the teaser cannot (see
    # _gh_publish) and falls through to archive.org.
    gh = _gh_publish(card, name, live)
    if gh:
        return gh

    ia = _ia_publish(card, name, live)
    if ia:
        # Verification is deliberately NOT done here. The caller uploads every
        # file first and then waits for all of them together (await_media), so
        # a file cannot be judged against a timer that started at its own
        # upload while its siblings were still queued behind it.
        return ia
    if base and "releases/download" in base:
        print("[media] !! falling back to a GitHub Release asset, which Meta "
              "CANNOT fetch (octet-stream, signed, expiring). Instagram and "
              "Threads will refuse. Set IAS3_ACCESS_KEY/IAS3_SECRET_KEY.",
              file=sys.stderr)
    if base:
        url = base.rstrip("/") + "/" + name
        if not live:
            print(f"[media] would publish {card.name} -> {url}")
            return url
        staged = card.parent / name
        if staged != card:
            staged.write_bytes(card.read_bytes())
        r = subprocess.run(["gh", "release", "upload", MEDIA_TAG, str(staged), "--clobber"],
                           capture_output=True, text=True)
        if r.returncode != 0:
            subprocess.run(["gh", "release", "create", MEDIA_TAG, "--notes",
                            "Rolling social card media (generated; see docs/SOCIAL-PROGRAM.md)",
                            "--title", "Social cards"], capture_output=True, text=True)
            r = subprocess.run(["gh", "release", "upload", MEDIA_TAG, str(staged), "--clobber"],
                               capture_output=True, text=True)
        if r.returncode != 0:
            print(f"[media] upload failed: {r.stderr.strip()[:200]}", file=sys.stderr)
            return None
        print(f"[media] published {url}")
        return url
    return None


# --------------------------------------------------------------------------
# Platform adapters. Each returns a permalink, or raises. None = not connected.
# --------------------------------------------------------------------------

def bsky_pds_host(session: dict, did: str) -> str:
    """The host of the user's OWN PDS — the audience for the service auth
    token. It is NOT video.bsky.app: the token authorises the PDS to speak
    for you, and the video service checks that. The session usually carries
    a didDoc; plc.directory is the fallback for the accounts that do not."""
    doc = session.get("didDoc") or {}
    for svc in doc.get("service", []) or []:
        if svc.get("type") == "AtprotoPersonalDataServer" and svc.get("serviceEndpoint"):
            return urllib.parse.urlparse(svc["serviceEndpoint"]).netloc
    try:
        doc = http(f"https://plc.directory/{did}")
        for svc in doc.get("service", []) or []:
            if svc.get("serviceEndpoint"):
                return urllib.parse.urlparse(svc["serviceEndpoint"]).netloc
    except Exception:  # noqa: BLE001
        pass
    return "bsky.social"


def bsky_upload_video(jwt: str, did: str, session: dict, video: Path) -> dict:
    """Upload through the video service and wait for the blob.

    Video does not go through uploadBlob: it is a separate service that
    transcodes, so the flow is service-auth -> upload -> poll for a job -> use
    the blob it hands back.
    """
    api = "https://bsky.social/xrpc"
    host = bsky_pds_host(session, did)
    exp = int(time.time()) + 30 * 60
    q = urllib.parse.urlencode({"aud": f"did:web:{host}",
                                "lxm": "com.atproto.repo.uploadBlob", "exp": exp})
    token = http(f"{api}/com.atproto.server.getServiceAuth?{q}",
                 headers={"Authorization": f"Bearer {jwt}"})["token"]

    raw = video.read_bytes()
    if len(raw) > 100_000_000:
        raise RuntimeError(f"clip is {len(raw)/1e6:.0f} MB; Bluesky's ceiling is 100 MB")
    up = urllib.parse.urlencode({"did": did, "name": video.name})
    job = http(f"https://video.bsky.app/xrpc/app.bsky.video.uploadVideo?{up}",
               data=raw, headers={"Authorization": f"Bearer {token}",
                                  "Content-Type": "video/mp4"}, timeout=600)
    status = job.get("jobStatus") or job
    job_id = status.get("jobId")
    blob = status.get("blob")
    for _ in range(90):
        if blob:
            return blob
        time.sleep(4)
        st = http("https://video.bsky.app/xrpc/app.bsky.video.getJobStatus"
                  f"?jobId={urllib.parse.quote(job_id)}",
                  headers={"Authorization": f"Bearer {token}"})
        js = st.get("jobStatus") or st
        blob = js.get("blob")
        if js.get("state") in ("JOB_STATE_FAILED", "failed"):
            raise RuntimeError(f"video job failed: {js.get('error') or js}")
    raise RuntimeError("video job did not finish in six minutes")


def video_size(path: Path) -> tuple[int, int]:
    try:
        r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0",
                            "-show_entries", "stream=width,height", "-of", "csv=p=0:s=x",
                            str(path)], capture_output=True, text=True, timeout=60)
        w, h = r.stdout.strip().split("x")[:2]
        return int(w), int(h)
    except Exception:  # noqa: BLE001
        return 1080, 1920


def meta_permalink(api: str, media_id: str, token: str, guess: str) -> str:
    """The real public URL of a Meta post, asked for rather than constructed.

    A published Instagram media id is NOT its shortcode, so
    instagram.com/p/<id> is not a permalink — it is a URL shaped like one,
    which is worse, because it looks right in the ledger and in the public
    feed and goes nowhere. Threads is the same with @me. Both APIs publish a
    `permalink` field; ask for it, and fall back to the guess only if the
    call fails, so a permalink problem can never cost the post itself.
    """
    try:
        got = http(f"{api}/{media_id}?fields=permalink"
                   f"&access_token={urllib.parse.quote(token)}", timeout=30)
        return got.get("permalink") or guess
    except Exception as e:  # noqa: BLE001
        print(f"   (could not read the permalink: {e})")
        return guess


def post_bluesky(spec, text, card: Path, live: bool, video: Path | None = None):
    handle = os.environ.get("BLUESKY_HANDLE")
    app_pw = os.environ.get("BLUESKY_APP_PASSWORD")
    if not (handle and app_pw):
        return None, "not connected"
    if not live:
        return "DRY-RUN", None

    api = "https://bsky.social/xrpc"
    sess = http(f"{api}/com.atproto.server.createSession",
                data={"identifier": handle, "password": app_pw})
    jwt, did = sess["accessJwt"], sess["did"]
    auth = {"Authorization": f"Bearer {jwt}"}

    # A moving picture beats a still on a feed, and Bluesky is the one
    # platform that takes video with no review at all. The review quote still
    # rides in the text either way.
    vblob = None
    if video and video.exists():
        # A video upload that fails must not cost the whole post. Bluesky
        # refuses video from an account whose email is unconfirmed
        # ("unconfirmed_email", HTTP 401, run 34247668584) — an account-level
        # condition no retry clears, and the SAME post as an image would have
        # gone out fine. The card is the fallback, not silence.
        try:
            vblob = bsky_upload_video(jwt, did, sess, video)
        except Exception as e:  # noqa: BLE001
            print(f"   video upload refused ({e}); posting the card instead")
            vblob = None
    if vblob:
        w, h = video_size(video)
        embed = {"$type": "app.bsky.embed.video", "video": vblob,
                 "aspectRatio": {"width": w, "height": h},
                 "alt": f"A scene from {spec['title']}"
                        + (f" ({spec['year']})" if spec.get("year") else "")}
    else:
        embed = None

    blob = None
    if embed is None and card and card.exists():
        raw = card.read_bytes()
        if len(raw) > 1_000_000:      # the AT Protocol lexicon's hard ceiling
            raise RuntimeError(f"card is {len(raw)} bytes; Bluesky's limit is 1,000,000")
        mime = mimetypes.guess_type(card.name)[0] or "image/jpeg"
        blob = http(f"{api}/com.atproto.repo.uploadBlob", data=raw,
                    headers={**auth, "Content-Type": mime})["blob"]

    # Links are only clickable with a richtext facet, and the facet indexes
    # BYTES, not characters — a title with an accent shifts every offset.
    facets = []
    raw_text = text.encode("utf-8")
    link_b = spec["link"].encode("utf-8")
    at = raw_text.find(link_b)
    if at >= 0:
        facets.append({"index": {"byteStart": at, "byteEnd": at + len(link_b)},
                       "features": [{"$type": "app.bsky.richtext.facet#link",
                                     "uri": spec["link"]}]})

    record = {"$type": "app.bsky.feed.post", "text": text, "langs": ["en"],
              "createdAt": dt.datetime.now(dt.timezone.utc)
                             .isoformat().replace("+00:00", "Z")}
    if facets:
        record["facets"] = facets
    if embed:
        record["embed"] = embed
    elif blob:
        alt = f"Poster for {spec['title']}" + (f" ({spec['year']})" if spec.get("year") else "")
        record["embed"] = {"$type": "app.bsky.embed.images",
                           "images": [{"alt": alt, "image": blob}]}

    res = http(f"{api}/com.atproto.repo.createRecord", headers=auth,
               data={"repo": did, "collection": "app.bsky.feed.post", "record": record})
    rkey = res["uri"].rsplit("/", 1)[-1]
    return (f"https://bsky.app/profile/{handle}/post/{rkey}",
            "video" if vblob else "card")


def post_threads(spec, text, media_url, live: bool, video_url: str | None = None):
    """The teaser when there is one, the card otherwise — same rule as
    Instagram, so the two Meta surfaces carry the same post rather than
    diverging by accident."""
    uid = os.environ.get("THREADS_USER_ID")
    token = os.environ.get("THREADS_ACCESS_TOKEN")
    if not (uid and token):
        return None, "not connected"
    if not (video_url or media_url):
        return None, MEDIA_FAIL_REASON
    if not live:
        return ("DRY-RUN (video)" if video_url else "DRY-RUN (image)"), None

    api = "https://graph.threads.net/v1.0"
    # Only DOCUMENTED fields. Threads' create-container reference lists
    # media_type / image_url / video_url / text / is_carousel_item /
    # link_attachment / topic_tag / gif_attachment / access_token — and NOT
    # alt_text (Instagram's endpoint does document it, since March 2025, and
    # keeps it below). Checked 2026-09-06 because the live-endpoint probe
    # cannot tell a bad field from a bad token: Meta validates the token
    # first, so both answer the same OAuthException.
    fields = ({"media_type": "VIDEO", "video_url": video_url, "text": text,
               "access_token": token} if video_url else
              {"media_type": "IMAGE", "image_url": media_url, "text": text,
               "access_token": token})
    container = form(f"{api}/{uid}/threads", fields)["id"]

    if video_url:
        # A video is transcoded, and 30 seconds is Meta's window for an IMAGE.
        # Publishing an unfinished container fails, so poll instead of guessing
        # — and fall back to the card rather than losing the day.
        for _ in range(50):
            time.sleep(6)
            st = http(f"{api}/{container}?fields=status&access_token="
                      f"{urllib.parse.quote(token)}")
            if st.get("status") == "FINISHED":
                break
            if st.get("status") in ("ERROR", "EXPIRED"):
                if media_url:
                    print("   threads video container failed; falling back to the card",
                          file=sys.stderr)
                    return post_threads(spec, text, media_url, live)
                raise RuntimeError(f"Threads rejected the video container ({st.get('status')})")
        else:
            if media_url:
                print("   threads video still processing; falling back to the card",
                      file=sys.stderr)
                return post_threads(spec, text, media_url, live)
            raise RuntimeError("Threads video container never finished")
    else:
        time.sleep(30)      # Meta's documented window for an image container

    res = form(f"{api}/{uid}/threads_publish",
               {"creation_id": container, "access_token": token})
    return (meta_permalink(api, res.get("id"), token,
                           f"https://www.threads.net/@me/post/{res.get('id')}"),
            "video" if video_url else "card")


def post_instagram(spec, text, media_url, live: bool, video_url: str | None = None):
    """A REEL when the day produced a teaser, otherwise the portrait card.

    Both formats, which is what the owner asked for, without posting twice a
    day: the teaser is already 1080x1920 and about 18 seconds, so it is a Reel
    by shape, and the days with no teaser carry the card instead. `share_to_feed`
    puts the Reel in the profile grid as well, so the grid reads as one body of
    work rather than two separate streams.

    Meta FETCHES the media rather than accepting bytes, so both paths need a
    public URL — that is what SOCIAL_MEDIA_BASE_URL and the rolling
    `social-cards` release are for.
    """
    uid = os.environ.get("IG_USER_ID")
    token = os.environ.get("IG_ACCESS_TOKEN")
    if not (uid and token):
        return None, "not connected"
    if not (video_url or media_url):
        return None, MEDIA_FAIL_REASON
    if not live:
        return ("DRY-RUN (reel)" if video_url else "DRY-RUN (image)"), None

    # graph.INSTAGRAM.com, not graph.facebook.com. Meta has two publishing
    # APIs and they are not interchangeable:
    #   Instagram Login  graph.instagram.com  instagram_business_* scopes,
    #                    authorised as the Instagram account. No Facebook Page,
    #                    no business verification.
    #   Facebook Login   graph.facebook.com   instagram_basic + pages_show_list,
    #                    needs the account linked to a Page you administer and
    #                    a Page-scoped token.
    # This file used to call the Facebook host while SOCIAL-SETUP.md documented
    # the Instagram scopes, so following the docs produced a token the code
    # could not use. The Instagram path is the right one here: the owner runs
    # the account from a personal Facebook login and has no Page for it.
    api = "https://graph.instagram.com/v21.0"
    if video_url:
        # alt_text is an IMAGE field; sending it on a REELS container is
        # rejected. The reach is in the video, so a failed reel falls back to
        # the card rather than losing the day.
        fields = {"media_type": "REELS", "video_url": video_url,
                  "caption": text, "share_to_feed": "true",
                  "access_token": token}
    else:
        fields = {"image_url": media_url, "caption": text,
                  "alt_text": f"Poster for {spec['title']}",
                  "access_token": token}
    container = form(f"{api}/{uid}/media", fields)["id"]

    # Poll rather than sleep blind: a container that is not FINISHED publishes
    # as an error. An image is ready in seconds; a REEL is transcoded, so it
    # gets a much longer budget — 5 minutes against 2.
    tries = 50 if video_url else 20
    for _ in range(tries):
        time.sleep(6)
        st = http(f"{api}/{container}?fields=status_code&access_token="
                  f"{urllib.parse.quote(token)}")
        if st.get("status_code") == "FINISHED":
            break
        if st.get("status_code") == "ERROR":
            if video_url and media_url:
                print("   reel container failed; falling back to the card",
                      file=sys.stderr)
                return post_instagram(spec, text, media_url, live)
            raise RuntimeError("Instagram rejected the media container")
    else:
        if video_url and media_url:
            print("   reel still processing; falling back to the card",
                  file=sys.stderr)
            return post_instagram(spec, text, media_url, live)
        raise RuntimeError("Instagram media container never finished")

    res = form(f"{api}/{uid}/media_publish",
               {"creation_id": container, "access_token": token})
    return (meta_permalink(api, res.get("id"), token,
                           f"https://www.instagram.com/p/{res.get('id')}"),
            "video" if video_url else "card")



def youtube_title(spec: dict) -> str:
    """A Shorts title, built for where it is actually read.

    RESEARCHED, not guessed (2026 guidance, several sources agreeing):
      * the Shorts FEED truncates at roughly 30-40 characters, and search
        results at ~60 — so whatever must be read has to be first;
      * YouTube weights keywords that appear EARLY, and the searchable
        keyword here is the film's name and year, not anything we add;
      * hashtags belong in the description, never the title.

    The old title was `<film> (<year>) — free to watch`, which spends its
    last fifteen characters on a call to action that the feed cuts off
    anyway, and which is not what anybody searches for. The link is already
    in the description and the account name says the rest.

    So: the film leads, and the QUOTED LINE follows it when the teaser has
    one — that line is the reason a viewer stops scrolling, and it is the
    same line burned into the frame. MOVIECLIPS has used the same shape for
    years (`Film (Year) - Scene ...`). No line, no filler: a bare name is a
    better title than a padded one.
    """
    year = f" ({spec['year']})" if spec.get("year") else ""
    base = f"{spec['title']}{year}"
    frag = {f["kind"]: f["text"] for f in spec.get("fragments", [])}
    line = (frag.get("line") or "").strip().strip('"').strip()
    if not line:
        return base[:100]
    room = 60 - len(base) - 5              # ' — "…"'
    if room < 14:                          # a long film name owns the title
        return base[:100]
    if len(line) > room:
        cut = line[:room].rsplit(" ", 1)[0].rstrip(",;:—- ")
        line = (cut or line[:room]).rstrip() + "…"
    return f'{base} — "{line}"'[:100]


def youtube_tags(spec: dict) -> list[str]:
    """Per-film tags. The fixed three said the same thing about every video,
    which tells YouTube nothing it cannot already see from the channel."""
    out = ["public domain", "classic film"]
    for g in (spec.get("genres") or [])[:3]:
        if g and g.lower() not in out:
            out.append(g.lower())
    if spec.get("year"):
        out.append(str(spec["year"]))
        decade = int(spec["year"]) // 10 * 10
        out.append(f"{decade}s")
    d = (spec.get("director") or "").strip()
    if d:
        out.append(d.lower())
    return out[:12]


def post_youtube(spec, text, video: Path | None, live: bool):
    """A Short. The teaser is already 1080x1920 and ~18 s, which is what makes
    it one — YouTube classifies by shape and length, not by a flag.

    Auth is a refresh token the owner mints once in a browser; the workflow
    never sees a password. Uploads bill to their own daily bucket, so one a
    day is nowhere near any ceiling.
    """
    cid = os.environ.get("YOUTUBE_CLIENT_ID")
    secret = os.environ.get("YOUTUBE_CLIENT_SECRET")
    refresh = os.environ.get("YOUTUBE_REFRESH_TOKEN")
    if not (cid and secret and refresh):
        return None, "not connected"
    if not video or not video.exists():
        return None, "no teaser for this film"
    if not live:
        return "DRY-RUN", None

    tok = form("https://oauth2.googleapis.com/token",
               {"client_id": cid, "client_secret": secret,
                "refresh_token": refresh, "grant_type": "refresh_token"})
    access = tok["access_token"]

    title = youtube_title(spec)
    body_lines = [l for l in text.splitlines() if l.strip()]
    description = "\n".join(body_lines) + (
        "\n\nArchive Watch is a free, ad-free way to watch public-domain film "
        "on Apple TV, Android TV, Roku, iPhone, Android and the web.")
    meta = {"snippet": {"title": title, "description": description[:4900],
                        "categoryId": "1",
                        "tags": youtube_tags(spec)},
            "status": {"privacyStatus": "public", "selfDeclaredMadeForKids": False,
                       "license": "creativeCommon"}}

    # Multipart related: the metadata part, then the bytes. Building it by
    # hand keeps this dependency-free, which every other tool here is too.
    boundary = "aw-" + dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d%H%M%S%f")
    parts = (
        f"--{boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n"
        f"{json.dumps(meta)}\r\n--{boundary}\r\nContent-Type: video/mp4\r\n\r\n"
    ).encode() + video.read_bytes() + f"\r\n--{boundary}--\r\n".encode()

    res = http("https://www.googleapis.com/upload/youtube/v3/videos"
               "?uploadType=multipart&part=snippet,status",
               data=parts,
               headers={"Authorization": f"Bearer {access}",
                        "Content-Type": f"multipart/related; boundary={boundary}"},
               timeout=900)
    vid = res.get("id")
    return f"https://youtube.com/watch?v={vid}", "video"


def mastodon_base() -> str | None:
    """Normalise whatever the owner pasted into an API base. People copy the
    instance out of the address bar, so it arrives as "mastodon.social",
    "https://mastodon.social" or with a trailing slash."""
    raw = (os.environ.get("MASTODON_INSTANCE") or "").strip()
    if not raw:
        return None
    if not raw.startswith(("http://", "https://")):
        raw = "https://" + raw
    return raw.rstrip("/")


def resolve_mastodon_limit() -> None:
    """Ask the instance for its own character ceiling. The Fediverse has no
    single limit — 500 is only Mastodon's default — so composing against a
    hardcoded number either wastes room or overflows. Never LOWERS the floor,
    so a server that answers oddly cannot produce an unpostable draft."""
    base = mastodon_base()
    if not base or not os.environ.get("MASTODON_ACCESS_TOKEN"):
        return
    try:
        info = http(f"{base}/api/v1/instance", timeout=20)
        n = int((info.get("configuration", {})
                     .get("statuses", {}) or {}).get("max_characters") or 0)
        if n > LIMITS["mastodon"]:
            LIMITS["mastodon"] = n
            print(f"[mastodon] {base} allows {n} characters")
    except Exception as e:  # noqa: BLE001 — the 500 floor is always safe
        print(f"[mastodon] using the default 500 ({e})")


def post_mastodon(spec, text, card: Path, live: bool, video: Path | None = None):
    """One access token the owner generates in their own account settings.
    There is no app review anywhere in this flow, which is what makes it the
    cheapest platform here to connect.
    """
    base = mastodon_base()
    token = os.environ.get("MASTODON_ACCESS_TOKEN")
    if not (base and token):
        return None, "not connected"
    if not live:
        return "DRY-RUN", None

    auth = {"Authorization": f"Bearer {token}"}
    year = f" ({spec['year']})" if spec.get("year") else ""

    # Alt text is not optional here as a matter of manners: the Fediverse
    # treats an undescribed image as a discourtesy, and this is a community
    # we want to arrive in well.
    media_id = None
    if video and video.exists() and len(video.read_bytes()) <= 40_000_000:
        alt = f"A scene from {spec['title']}{year}."
        up = multipart(f"{base}/api/v2/media", {"description": alt},
                       {"file": (video.name, video.read_bytes())},
                       headers=auth, timeout=600)
        media_id = up.get("id")
        LAST_MEDIA_ID["instagram"] = media_id
    elif card and card.exists():
        alt = (f"Poster for {spec['title']}{year}, on a card reading "
               f"\u201cFree to watch on Archive Watch\u201d.")
        up = multipart(f"{base}/api/v2/media", {"description": alt},
                       {"file": (card.name, card.read_bytes())}, headers=auth)
        media_id = up.get("id")
        LAST_MEDIA_ID["instagram"] = media_id

    # v2/media answers 202 while it transcodes, and attaching an unprocessed
    # id posts a status with a broken attachment. The GET returns 206 until
    # the file is ready, so poll for a url rather than trusting the first
    # response.
    if media_id:
        for _ in range(30):
            got = http(f"{base}/api/v1/media/{media_id}", headers=auth, timeout=30)
            if isinstance(got, dict) and got.get("url"):
                break
            time.sleep(4)

    fields = {"status": text, "visibility": "public", "language": "en"}
    if media_id:
        fields["media_ids[]"] = media_id
    # An Idempotency-Key makes a retried workflow safe: the server returns the
    # SAME status instead of posting the film twice. No other platform here
    # offers this, and a duplicate post is the most visible failure a feed can
    # have.
    key = f"aw-{spec['date']}-{spec['id']}"[:255]
    res = http(f"{base}/api/v1/statuses",
               data=urllib.parse.urlencode(fields).encode(),
               headers={**auth, "Idempotency-Key": key,
                        "Content-Type": "application/x-www-form-urlencoded"})
    return (res.get("url") or res.get("uri") or f"{base}/",
            "video" if video and video.exists() else "card")


def post_facebook(spec, text, media_url, card: Path, live: bool):
    page = os.environ.get("FB_PAGE_ID")
    token = os.environ.get("FB_PAGE_ACCESS_TOKEN")
    if not (page and token):
        return None, "not connected"
    if not live:
        return "DRY-RUN", None

    api = "https://graph.facebook.com/v21.0"
    if media_url:
        res = form(f"{api}/{page}/photos",
                   {"url": media_url, "caption": text, "access_token": token})
    else:
        res = form(f"{api}/{page}/feed",
                   {"message": text, "link": spec["link"], "access_token": token})
    pid = res.get("post_id") or res.get("id")
    return f"https://www.facebook.com/{pid}", "card"


# --------------------------------------------------------------------------

def append_ledger(entries: list) -> None:
    SOCIAL.mkdir(parents=True, exist_ok=True)
    data = {"posts": []}
    if LEDGER.exists():
        try:
            data = json.loads(LEDGER.read_text(encoding="utf-8"))
        except Exception:  # noqa: BLE001
            data = {"posts": []}
    data.setdefault("posts", []).extend(entries)
    LEDGER.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n",
                      encoding="utf-8")
    print(f"[ledger] {len(entries)} entr{'y' if len(entries)==1 else 'ies'} "
          f"-> {LEDGER} ({len(data['posts'])} total)")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--spec", required=True)
    ap.add_argument("--card", default=None, help="square card (Bluesky/Threads/FB)")
    ap.add_argument("--card-portrait", default=None, help="portrait card (Instagram)")
    ap.add_argument("--video", default=None,
                    help="vertical teaser; Bluesky posts it instead of the card")
    ap.add_argument("--live", action="store_true",
                    help="actually post. Without it, everything is a dry run.")
    ap.add_argument("--only", default=None, help="comma-separated platform allow-list")
    # A rehearsal that skips the step which has broken twice is not a
    # rehearsal. --probe-media does the REAL upload and the REAL wait, prints
    # how long the host actually took, and posts nothing — so the deadline can
    # be set from a measurement instead of a hope. It is the only way to get
    # that number: the IAS3 keys live in CI, not on anyone's machine.
    ap.add_argument("--probe-media", action="store_true",
                    help="upload the media and time how long until it serves; do not post")
    ap.add_argument("--ignore-cadence", action="store_true",
                    help="post everywhere connected, whatever day it is")
    args = ap.parse_args()

    spec = json.loads(Path(args.spec).read_text(encoding="utf-8"))
    card = Path(args.card) if args.card else None
    card_pt = Path(args.card_portrait) if args.card_portrait else card
    video = Path(args.video) if args.video and Path(args.video).exists() else None
    only = {p.strip() for p in args.only.split(",")} if args.only else None

    print(f"film : {spec['title']} ({spec.get('year')})   slot: {spec['slot']}")
    print(f"link : {spec['link']}")
    print(f"media: {'teaser ' + video.name if video else 'card'}")
    print(f"mode : {'LIVE' if args.live else 'dry run (no --live)'}")
    adopt_clip_quote(spec, video)
    print()

    # The upload is real for a media probe even though nothing will be posted:
    # measuring the host means actually giving it a file.
    upload = args.live or args.probe_media
    # Only Threads, Instagram and Facebook are handed a media URL, so a run in
    # which none of them is active has nothing to host and nothing to wait for.
    hosted = any(is_active(n, only) for n in ("threads", "instagram", "facebook"))
    hosted_video = any(is_active(n, only) for n in ("threads", "instagram"))
    media_url = publish_media(card, spec, upload) if card and hosted else None
    media_pt = (publish_media(card_pt, spec, upload)
                if card_pt and card_pt != card and hosted else media_url)
    # Meta FETCHES media by URL rather than accepting bytes, so a Reel needs the
    # teaser published too — the same rolling release the cards use.
    video_url = (publish_media(video, spec, upload)
                 if video and hosted_video else None)

    if args.probe_media:
        started = time.time()
        stale = await_media([media_url, media_pt, video_url])
        took = time.time() - started
        for url, why in stale.items():
            print(f"[probe] NEVER SERVED after {took:.0f}s: {why} — {url}", file=sys.stderr)
        n = len([u for u in (media_url, media_pt, video_url) if u])
        print(f"[probe] {n - len(stale)}/{n} media served after {took:.0f}s "
              f"(deadline {MEDIA_READY_TIMEOUT}s)")
        # A PROBE THAT MEASURED IS A PROBE THAT WORKED. Returning 1 when the
        # host was slow made the first probe run go RED and email the owner —
        # for successfully answering the question it was built to ask. That is
        # the exact thing Decision 107 forbids: a red X means THIS run could
        # not do its job, and this run's job is to produce the number, not to
        # like it. Only a probe that could not upload at all has failed, and
        # that surfaces as an empty media set.
        if not n:
            print("::error::probe uploaded nothing — it could not measure", file=sys.stderr)
            return 1
        if stale:
            print(f"::warning::{len(stale)} of {n} media not served within "
                  f"{MEDIA_READY_TIMEOUT}s — that is the measurement, not a failure")
        return 0

    # EVERYTHING IS UPLOADED BY NOW; wait for the host to start serving it.
    # Do NOT hand an unfetchable URL to a platform: Meta's refusal comes back
    # as a vague 400 about media types, which sent this hunt looking at
    # formats and credentials rather than at timing.
    if args.live:
        stale = await_media([media_url, media_pt, video_url])
        for url, why in stale.items():
            print(f"[media] !! NOT fetchable after {MEDIA_READY_TIMEOUT}s: {why} — {url}",
                  file=sys.stderr)
        if stale:
            global MEDIA_FAIL_REASON
            MEDIA_FAIL_REASON = (f"the media host did not serve it within "
                                 f"{MEDIA_READY_TIMEOUT}s ({next(iter(stale.values()))})")
        if media_url in stale:  media_url = None
        if media_pt in stale:   media_pt = None
        if video_url in stale:  video_url = None

    resolve_mastodon_limit()
    now = dt.datetime.now(dt.timezone.utc).isoformat()
    entries, failures = [], []

    plan = [
        ("bluesky", lambda t: post_bluesky(spec, t, card, args.live, video)),
        ("mastodon", lambda t: post_mastodon(spec, t, card, args.live, video)),
        ("threads", lambda t: post_threads(spec, t, media_url, args.live, video_url)),
        ("instagram", lambda t: post_instagram(spec, t, media_pt, args.live, video_url)),
        ("facebook", lambda t: post_facebook(spec, t, media_url, card, args.live)),
        ("youtube", lambda t: post_youtube(spec, t, video, args.live)),
    ]

    # An explicit --only is the operator saying which platforms they mean, so
    # it wins over the calendar; the gate exists to shape the UNATTENDED run.
    day = dt.datetime.now(dt.timezone.utc).weekday()
    for name, fn in plan:
        if only and name not in only:
            continue
        if not is_active(name, only):
            print(f"── {name}\n   (paused — Decision 196, PAUSED_PLATFORMS)\n")
            continue
        if not only and not args.ignore_cadence and not posts_today(name, day):
            print(f"── {name}\n   (not scheduled today — "
                  f"{len(CADENCE[name])}/week, §2)\n")
            continue
        text = compose(spec, name)
        print(f"── {name}  ({len(text)}/{LIMITS[name]} chars)")
        for line in text.splitlines():
            print(f"   {line}")
        try:
            url, skip = fn(text)
        except Exception as e:  # noqa: BLE001 — one platform must not stop the rest
            print(f"   !! {e}\n", file=sys.stderr)
            failures.append(name)
            continue
        if url is None:
            # A skip is only quiet when there was nothing to do: no credential,
            # or no teaser for a platform that needs one. Anything else is this
            # run failing at its job, and it must say so — the comment on
            # `failures` below already stated that rule ("scheduled AND
            # connected AND then refused") while this branch quietly swallowed
            # the case that satisfies it. Instagram and Threads were skipped
            # for SIX consecutive green runs on "no public media URL", and the
            # owner found it, not the tooling.
            if skip in BENIGN_SKIPS:
                print(f"   (skipped — {skip})\n")
            else:
                print(f"   !! could not post: {skip}\n", file=sys.stderr)
                failures.append(name)
            continue
        # A dry run must never reach the ledger. The check was an EXACT match
        # on "DRY-RUN", and the moment Instagram and Threads started returning
        # "DRY-RUN (reel)" / "DRY-RUN (video)" to say which format they chose,
        # both fell through to the posted branch — a dry run wrote two fake
        # entries and the workflow PUSHED them (run 34241396212). The ledger is
        # what stops a film being posted twice and what drives the public feed,
        # so a false entry there silently retires a film and publishes a link
        # that goes nowhere. Match the PREFIX, and let an adapter say more.
        if str(url).startswith("DRY-RUN"):
            detail = str(url)[len("DRY-RUN"):].strip()
            print(f"   (dry run — would post{' ' + detail if detail else ''})\n")
            continue
        print(f"   posted: {url}\n")
        # `format` is what the METRICS reader groups by, so it must record
        # what the platform ACTUALLY took, not what we handed it. Derived from
        # `bool(video)` it lied the first time it mattered: Bluesky refused the
        # video and posted the card, and the ledger said "video" — which would
        # have made the card look like a well-performing reel forever.
        entries.append({"at": now, "id": spec["id"], "title": spec["title"],
                        "slot": spec["slot"], "platform": name, "url": url,
                        "format": skip if skip in ("video", "card") else "card",
                        "kind": spec.get("contentType"),
                        # Instagram and Threads can only be asked "is this
                        # still up?" BY ID; their permalinks carry a shortcode
                        # that the Graph API will not take. Without this the
                        # liveness check has to answer "unknown", which on a
                        # dashboard built not to guess is the worst answer
                        # available.
                        "mediaId": LAST_MEDIA_ID.get(name),
                        "reviewer": spec.get("reviewer")})

    if entries:
        append_ledger(entries)
    if failures:
        # A red X means "this run could not do its job" (Decision 107) — and
        # the job is posting to every platform SCHEDULED TODAY, not posting
        # somewhere. Reading it as the looser thing is what let Instagram fail
        # on 2026-09-11 under a green tick; the owner found it, not the
        # tooling, which is the definition of an alert that did not work.
        #
        # A platform only reaches `failures` if it was scheduled AND connected
        # AND then refused, so there is no cadence skip or missing-token noise
        # in here. Every name on this list is something that should have gone
        # out and did not.
        print(f"failed: {', '.join(failures)}", file=sys.stderr)
        if entries:
            print(f"::error::{len(failures)} platform(s) refused "
                  f"({', '.join(failures)}) though scheduled; {len(entries)} posted")
        else:
            print("::error::no platform accepted the post")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
