#!/usr/bin/env python3
"""Catch the ways a workflow can be broken while reporting success.

Every failure found in this repo's CI has been of that kind, not a red X:

  * `word-index` logged "audio download failed" for months. The download was
    fine; a Python import was missing, AFTER it. Green, 260 minutes, 0 films.
  * `stock-index` scanned real films and indexed 0 shots, four times a day, for
    ~95 minutes a run. Green. The scene detector was never printing its results.
  * `validate-posters` was green while a spoofed User-Agent drew 429s from
    Wikimedia for 53% of what it checked.
  * `omdb-backfill` was green with an EMPTY repo secret.
  * `faststart-derivatives` fixed items, wrote the catalog, then hit GitHub's
    360-minute cap and SKIPPED every publish step. Reported as "cancelled".
  * `auto-captions` rejected every film nightly because a hosted runner has no
    speech models and never can.

A human reading a green tick learns none of that. So this reads what each
workflow's last run actually PRODUCED and flags the patterns:

  BROKEN     ran, took real time, produced nothing
  DROPPED    cancelled before any step ran (displaced in the queue)
  KILLED     died at a timeout with publish steps skipped
  DRAINED    genuinely finished its backlog but still running at full cadence
  SILENT     no yield line at all — cannot be judged, which is its own problem

Exit code is non-zero when anything needs attention, so it can gate a workflow.
"""

from __future__ import annotations

import json
import os
import pathlib
import re
import subprocess
import sys
from datetime import datetime, timedelta, timezone

REPO = os.environ.get("GITHUB_REPOSITORY", "bhwilkoff/Archive-Watch")
_REPO_DIR = pathlib.Path(__file__).resolve().parents[1]
# These do not produce catalog yield and never will: they build, deploy, probe
# or sweep. Flagging them as SILENT is noise that trains a reader to skim.
# Workflows whose runs print no yield line. A GREEN run of one of these says
# nothing about what it did, so the SILENT / BROKEN / DRAINED analysis is
# meaningless for them — but a FAILED one is failed like any other.
#
# This set used to mean "skip entirely", and that is how **Publish catalog DB
# — the workflow that ships the app's catalog — failed every hour for two
# days completely unreported** (2026-09-06 to 09-08). It was on this list
# because it prints no yield summary, and the list was being read as "never
# look at it". A failure is a failure whoever produced it.
NO_YIELD_LINE = {
    "App Store build (cloud)", "Deploy Pages", "pages-build-deployment",
    "Retry infrastructure failures", "Probe speech assets (diagnostic)",
    "Probe candidate sources", "Publish catalog DB", "Faststart remux (generate + host)",
}

# Judged not at all. Judging its own last run makes one failure permanent: it
# fails, then reports that failure as a finding, which fails it again.
SELF = {"Workflow health"}
LOOKBACK_HOURS = int(os.environ.get("LOOKBACK_HOURS", "36"))
# A run that took longer than this and produced nothing is not "no work to do".
REAL_WORK_MINUTES = float(os.environ.get("REAL_WORK_MINUTES", "10"))

# "+0 films", "0 shots total", "passed=0", "candidates=0" — the shapes a tool
# uses to say it did nothing. Kept broad deliberately; a false flag costs a
# glance, a missed one costs months.
ZERO = re.compile(
    r"(\+0\s+\w+|\b0\s+(shots?|films?|items?|cues?|posters?|timings?|covers?)\b"
    r"|passed=0|candidates=0|\bnothing to (do|apply)\b)", re.I)
# Search the RAW line rather than anchoring after stripping a timestamp: the
# `gh run view --log` prefix is "job<TAB>step<TAB>2026-...Z", and stripping it
# by pattern dropped real summaries — stock-tags reported "tagged 2876 shots"
# and this called it silent.
YIELD_LINE = re.compile(r"\[[a-z0-9_-]{2,}\]\s+\S", re.I)


def gh(*args: str) -> str:
    r = subprocess.run(["gh", *args], capture_output=True, text=True)
    return r.stdout


def api(path: str):
    try:
        return json.loads(gh("api", f"repos/{REPO}/{path}"))
    except json.JSONDecodeError:
        return {}


def minutes(run: dict) -> float:
    try:
        a = datetime.fromisoformat(run["run_started_at"].replace("Z", "+00:00"))
        b = datetime.fromisoformat(run["updated_at"].replace("Z", "+00:00"))
        return (b - a).total_seconds() / 60
    except Exception:
        return 0.0



_SELF_CANCELLING: dict[str, bool] = {}


def self_cancelling(name: str) -> bool:
    """Does this workflow ASK to be cancelled when a newer run arrives?

    `concurrency.cancel-in-progress: true` is a deliberate choice — Deploy Pages
    makes it because a static site only needs the newest deploy, and because two
    overlapping deploys collide on the Pages API. A run cancelled by that rule is
    the rule WORKING, and reporting it as KILLED is the auditor alerting on a
    design decision. Read it from the workflow file rather than keeping a list of
    exempt names, so a new workflow gets the right treatment for free.
    """
    if name in _SELF_CANCELLING:
        return _SELF_CANCELLING[name]
    try:
        import yaml                                  # noqa: PLC0415
    except ImportError:
        # This tool had no third-party dependency before, and Pulse shells out
        # to it. Failing to START over a convenience would be a worse fault than
        # the false KILLED it prevents, so degrade: assume NOT self-cancelling,
        # which only re-enables an alert rather than silencing one.
        _SELF_CANCELLING[name] = False
        return False
    hit = False
    for f in pathlib.Path(".github/workflows").glob("*.yml"):
        try:
            doc = yaml.safe_load(f.read_text()) or {}
        except Exception:                            # noqa: BLE001
            continue
        if doc.get("name") != name:
            continue
        conc = doc.get("concurrency")
        if isinstance(conc, dict) and conc.get("cancel-in-progress") is True:
            hit = True
        for job in (doc.get("jobs") or {}).values():
            jc = job.get("concurrency") if isinstance(job, dict) else None
            if isinstance(jc, dict) and jc.get("cancel-in-progress") is True:
                hit = True
        break
    _SELF_CANCELLING[name] = hit
    return hit


URGENT_SEVERITIES = ("BROKEN", "KILLED")


# Appended to a finding's printed line when its fix is already in flight. The
# reporter (tools/report_workflow_health.py) reads the printed lines back and
# keys on this exact text, so it is the contract between the two scripts.
FIX_IN_FLIGHT = "may already be fixed and awaiting its next scheduled run"


def urgent_findings(findings):
    """The findings that should FAIL the job — i.e. send the owner an email.

    Only the failures NOTHING ELSE alerts for. A FAILED run already sent the
    owner its own failure email from GitHub, so failing this job over it is a
    second alert for the same event, repeated daily until the fix lands —
    which is how the owner came to ask for the alerts to stop. BROKEN (green
    but produced nothing) and KILLED (cancelled, which GitHub never emails
    about) have no other voice; those still fail the job. FAILED and STALE
    stay in the report, where a reader of the summary sees them.

    A finding whose fix is already in flight (a later manual run succeeded, so
    the schedule simply has not had its say yet) is REPORTED but not failed.
    GitHub emails on failure, and faststart-derivatives is monthly: without
    this the check would sit red for eleven days over a bug fixed on 08-09,
    which is how a check stops being read.

    This cannot hide a real break. The judged run is by definition the newest
    SCHEDULED one, so a dispatch newer than it means no schedule has fired
    since the fix; the moment one does and still fails there is no newer
    dispatch, fix_in_flight is False, and it goes urgent again.
    """
    return [f for f in findings if f[0] in URGENT_SEVERITIES and not f[3]]


def cron_period_hours(path: str) -> float | None:
    """Roughly how often this workflow is SUPPOSED to run, from its own cron.

    A fixed lookback cannot audit a fleet whose cadences span hourly to monthly:
    with LOOKBACK_HOURS=36, seven weekly/monthly workflows were skipped outright,
    and tv-canonical sat FAILED for four days while the daily report said
    "Nothing needs attention". Judge each workflow against its own period
    instead. Returns None when the workflow has no schedule (dispatch-only).
    """
    try:
        text = (_REPO_DIR / path).read_text(encoding="utf-8")
    except OSError:
        return None
    crons = re.findall(r"cron:\s*['\"]([^'\"]+)['\"]", text)
    best = None
    for c in crons:
        f = c.split()
        if len(f) != 5:
            continue
        minute, hour, dom, _mon, dow = f
        if dom != "*" and not dom.startswith("*/"):
            hrs = 720.0                       # a day-of-month cron is monthly
        elif dow != "*":
            hrs = 168.0                       # a day-of-week cron is weekly
        elif dom.startswith("*/"):
            hrs = 24.0 * int(dom[2:] or 1)
        elif hour.startswith("*/"):
            hrs = float(int(hour[2:] or 1))
        elif hour == "*":
            hrs = float(int(minute[2:] or 1)) / 60 if minute.startswith("*/") else 1.0
        else:
            hrs = 24.0                        # a fixed hour every day
        best = hrs if best is None else min(best, hrs)
    return best


def displaced(run: dict) -> bool:
    """Was this run destroyed in the concurrency queue before anything ran?

    Such a run carries NO information about the workflow's health — it never
    left the queue. Cached because both `judge` and the run-selection ask.

    Displacement happens at JOB granularity too (Decision 095), and testing
    only the whole-run case is why this failed EVERY DAY on a self-healing
    condition. In a Decision-066 split, the `probe` job succeeds and banks its
    deltas as an artifact while the short `apply` job sits pending on
    `catalog-writers`; GitHub keeps one pending job per group, so a newer
    arrival destroys it with ZERO steps. `any(steps)` then sees the probe's
    ten steps, the run is judged KILLED, and KILLED is urgent — a red X and an
    email, daily, for a run `retry_infra_failures` re-runs on its own. This is
    the SAME test that sweeper already makes; the two must not disagree about
    what a displaced job looks like.
    """
    if run.get("conclusion") != "cancelled":
        return False
    if run["id"] not in _DISPLACED:
        jobs = api(f"actions/runs/{run['id']}/jobs").get("jobs", [])
        whole = not any(j.get("steps") for j in jobs)
        bad = [j for j in jobs
               if j.get("conclusion") not in ("success", "skipped", "neutral")]
        # Some jobs finished and every job that did NOT has zero steps: the
        # work exists, only a queued job was displaced.
        partial = bool(jobs) and bool(bad) and not any(j.get("steps") for j in bad)
        _DISPLACED[run["id"]] = whole or partial
    return _DISPLACED[run["id"]]


_DISPLACED: dict = {}


def judge(name: str, run: dict, yield_ok: bool = True) -> tuple[str, str] | None:
    """Return (severity, explanation) when this run deserves a human's attention.

    `yield_ok` is False for a workflow that prints no summary line: its green
    runs are not analysed for yield, but every other verdict still applies.
    """
    concl = run.get("conclusion")
    mins = minutes(run)

    if concl == "cancelled":
        if self_cancelling(name):
            return None                # it asked to be superseded; that is the rule working
        if displaced(run):
            return ("DROPPED", "a job was displaced in the concurrency queue "
                               "before it ran a step; the sweeper re-runs it")
        jobs = api(f"actions/runs/{run['id']}/jobs").get("jobs", [])
        skipped = [s["name"] for j in jobs for s in j.get("steps", [])
                   if s.get("conclusion") == "skipped"]
        publishy = [s for s in skipped if re.search(r"publish|commit|upload|rebuild", s, re.I)]
        if publishy:
            return ("KILLED", f"died at {mins:.0f}m and SKIPPED {len(publishy)} publish "
                              f"step(s): {publishy[0]}")
        return ("KILLED", f"cancelled after {mins:.0f}m")

    if concl != "success":
        return ("FAILED", f"conclusion={concl}")

    if not yield_ok:
        return None                # green, and it was never going to say more

    # Green. Did it do anything?
    log = gh("run", "view", str(run["id"]), "--log")
    yields = []
    for line in log.split("\n"):
        m = YIELD_LINE.search(line)
        if m and "[command]" not in line and "[36;1m" not in line:
            yields.append(line[m.start():].strip())
    if not yields:
        return ("SILENT", f"{mins:.0f}m, no yield line — cannot tell what it did")
    # A SHARDED workflow prints one summary per shard, and the last line in a
    # concatenated log may come from a merge job that says nothing about yield.
    # So judge every summary-shaped line, not the final one: it is only broken
    # if NONE of them produced anything.
    summaries = [y for y in yields
                 if re.search(r"(\+\d+\s+\w+|\btotal\b|passed=|done:|candidates=|"
                              r"\b(tagged|wrote|applied|upgraded|indexed|published|"
                              r"harvested|fixed|classified)\b)", y, re.I)]
    if not summaries:
        # No line announced a total. Fall back to the last line carrying a
        # number rather than calling the run silent — "tagged 2876 shots" is a
        # perfectly good report that simply does not use the word "total", and
        # flagging it trains a reader to skim the ones that matter.
        summaries = [y for y in yields if re.search(r"\d", y)][-1:]
    if not summaries:
        return ("SILENT", f"{mins:.0f}m, nothing reported — cannot tell what it did")
    if all(ZERO.search(s) for s in summaries):
        last = summaries[-1][:110]
        if mins >= REAL_WORK_MINUTES:
            return ("BROKEN", f"ran {mins:.0f}m and produced nothing — {last}")
        return ("DRAINED", f"nothing to do in {mins:.0f}m — {last}")
    return None


def main() -> int:
    workflows = [w for w in api("actions/workflows?per_page=100").get("workflows", [])
                 if w.get("state") == "active" and w.get("path", "").startswith(".github")]
    cutoff = datetime.now(timezone.utc) - timedelta(hours=LOOKBACK_HOURS)

    # (severity, workflow, why, fix_in_flight)
    findings: list[tuple[str, str, str, bool]] = []
    checked = 0
    for w in sorted(workflows, key=lambda x: x["name"]):
        # The most recent COMPLETED run, not simply the most recent. A workflow
        # whose newest run is still in flight was otherwise invisible to this —
        # which is how the first version reported "nothing needs attention"
        # while stock-index sat on a zero-yield run from the night before.
        runs = [r for r in api(f"actions/workflows/{w['id']}/runs?per_page=10")
                .get("workflow_runs", []) if r.get("status") == "completed"]
        if not runs:
            continue
        # Judge the CADENCE, not whatever ran last. A manual workflow_dispatch
        # is an experiment — someone testing a fix with a tiny --limit — and
        # taking it as the verdict cuts both ways: it raised a false BROKEN for
        # a deliberate 3-film word-index probe, and far worse, a SUCCESSFUL
        # dispatch sitting on top of a failed scheduled run would report the
        # workflow healthy while its schedule was broken. word-index had two
        # consecutive scheduled failures (2026-08-18, 08-19) hidden behind
        # exactly that on 08-20.
        sched = [r for r in runs if r.get("event") == "schedule"]
        # A DISPLACED scheduled run never left the queue, so it is evidence of
        # nothing — and standing it up as the verdict silences whatever else
        # has been happening. Prefer the newest scheduled run that actually
        # ran; if every recent one was displaced, say so AND judge the newest
        # completed run of any event, because a failing dispatch on top of a
        # schedule that never gets to start is real evidence that something is
        # broken. (A SUCCESSFUL dispatch still cannot mask a failed schedule:
        # this fires only when no scheduled run ran at all.)
        alive = [r for r in sched if not displaced(r)]
        all_displaced = bool(sched) and not alive
        run = alive[0] if alive else runs[0]
        try:
            started = datetime.fromisoformat(run["run_started_at"].replace("Z", "+00:00"))
        except Exception:
            continue
        if w["name"] in SELF:
            continue
        # Window sized to THIS workflow's cadence, not a fixed 36h. A weekly
        # job's newest run is always older than 36h, so the old fixed cutoff
        # skipped it forever — which is how tv-canonical stayed FAILED for four
        # days under a green "Nothing needs attention".
        period = cron_period_hours(w.get("path", ""))
        window = timedelta(hours=max(LOOKBACK_HOURS, 2.5 * period)) if period else None
        age = datetime.now(timezone.utc) - started
        if window is None:
            if started < cutoff:
                continue                      # dispatch-only: keep the old rule
        elif age > window:
            # It has not run in over two of its own periods. That is itself the
            # finding — a schedule that stopped firing produces no failing run
            # to notice.
            checked += 1
            findings.append(("STALE", w["name"],
                             f"last completed run was {age.total_seconds() / 3600:.0f}h ago; "
                             f"cadence is ~{period:.0f}h", False))
            continue
        checked += 1
        if all_displaced:
            findings.append(("DROPPED", w["name"],
                             "every recent SCHEDULED run was displaced in the "
                             "concurrency queue — the cadence is not running",
                             False))
        verdict = judge(w["name"], run, w["name"] not in NO_YIELD_LINE)
        if verdict:
            why = verdict[1]
            # A monthly workflow cannot confirm a fix for up to a month, so a
            # true finding can outlive the repair by weeks — faststart's budget
            # landed 2026-08-09, eight days after the Aug 1 run this reports.
            # The VERDICT still comes from the schedule (a dispatch must never
            # be able to mask a broken one); a later successful dispatch is
            # appended only as CONTEXT, so nobody re-investigates a fix that
            # already shipped.
            newer_ok = [r for r in runs
                        if r.get("event") != "schedule"
                        and r.get("conclusion") == "success"
                        and (r.get("run_started_at") or "") > (run.get("run_started_at") or "")]
            if newer_ok:
                why += (f" — but a manual run on "
                        f"{newer_ok[0]['run_started_at'][:10]} SUCCEEDED, so this "
                        f"{FIX_IN_FLIGHT}")
            # A later successful DISPATCH means a fix has shipped and the
            # schedule has not had its say yet. Still REPORTED, but it must not
            # fail the job: GitHub emails on failure, and a check that is red
            # for the eleven days until faststart's next monthly run is a check
            # nobody reads. This cannot mask a real break — `run` is by
            # definition the newest SCHEDULED run, so a dispatch newer than it
            # means no schedule has fired since the fix. The moment one does and
            # still fails, there is no newer dispatch and this goes urgent again.
            findings.append((verdict[0], w["name"], why, bool(newer_ok)))

    order = {"BROKEN": 0, "KILLED": 1, "FAILED": 2, "DROPPED": 3, "STALE": 4, "SILENT": 5, "DRAINED": 6}
    findings.sort(key=lambda f: (order.get(f[0], 9), f[1]))

    print(f"Checked {checked} workflows, each against its OWN cadence "
          f"(dispatch-only ones against {LOOKBACK_HOURS}h).\n")
    if not findings:
        print("Nothing needs attention: every recent run produced something.")
        return 0
    for sev, name, why, _ in findings:
        print(f"  {sev:8} {name[:38]:40} {why}")

    urgent = urgent_findings(findings)
    deferred = [f for f in findings if f[3]]
    already_alerted = [f for f in findings if f[0] == "FAILED" and not f[3]]
    print(f"\n{len(findings)} finding(s); {len(urgent)} need action rather than a decision.")
    if deferred:
        print(f"{len(deferred)} already have a fix in flight (a later manual run "
              f"succeeded) and are awaiting their next scheduled run — reported, "
              f"not failed.")
    if already_alerted:
        print(f"{len(already_alerted)} FAILED finding(s) already sent their own "
              f"alert (GitHub emails on a failed run) — reported here, not "
              f"re-failed (Decision 093).")
    return 1 if urgent else 0


if __name__ == "__main__":
    sys.exit(main())
