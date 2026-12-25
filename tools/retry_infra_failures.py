#!/usr/bin/env python3
# (Workflow/incident names in comments refer to Archive Watch, the origin repo.)
"""Re-run workflow runs that GitHub's hosted-runner fleet never actually started.

Runner-allocation failures — "The job was not acquired by Runner of type hosted even
after multiple attempts", or a bare "Set up job" failure — are GitHub-side infrastructure
faults, not faults in our code: not one step of ours ever executed. During an Actions
incident these silently drop scheduled work until the next cron tick, which for a daily
cron means a whole missed day.

This sweeper finds those runs and re-runs just their failed jobs. It is deliberately
conservative; a run is only re-run when all of these hold:

  * its conclusion is `failure` — or `cancelled` with ZERO jobs, see below, and then only
    when a person did not start it by hand (a run a
    workflow started is not a person's),
  * every bad job got no further than "Set up job", so none of our own steps ran,
  * it has been tried fewer than MAX_ATTEMPTS times,
  * it has rested since it last ended: SPACING_MINUTES, doubled for each later try,
  * no newer push or pull_request run of the same workflow and branch replaced it,
  * it is not a pull_request run whose pull request is closed or merged, and
  * no later run of the same workflow has since succeeded — an hourly cron heals
    itself, and re-running a stale one is pure waste.

Because "no step of ours ran" is the gate, a re-run can never repeat a side effect:
there was no side effect. A genuine code failure always shows a completed "Set up job"
plus a failing step of ours, so it is never touched here.

When a run is still never-started after MAX_ATTEMPTS, the sweep warns, once, and stays green:
a red sweep would be a second failure for one that is not ours (docs/CI-FLEET.md 5). The run's id
is recorded, later sweeps list it without warning again, even after someone runs it again, and
tools/report_failures.py keeps it in the one open issue. A push or pull request run whose branch
moved on, or whose pull request is closed, is never reported. An error in the sweep itself still
fails.

SUPERSEDED RUNS (the second pass). 27 workflows share the `catalog-writers`
concurrency group, several with 5.5-hour budgets, and GitHub keeps only ONE pending
run per group: a newer arrival CANCELS the older pending one. So while a long job
holds the lock, every scheduled catalog writer behind it is destroyed rather than
queued, and nothing ever retries it — the original docstring's blanket refusal to
touch `cancelled` is what left that work lost. Measured 2026-08-09: two separate
dispatches of the liveness remediation were cancelled this way within an hour, and
the workflows' own comments record 25-75% cancellation rates.

A superseded run is distinguishable with certainty, and it is not the same thing as
a human cancelling a running job: it has **zero jobs**. It never left the pending
queue, so GitHub never created one. A human (or a timeout) cancels a run that is
RUNNING, which always has jobs with steps. Zero jobs therefore means nothing was
interrupted and nothing partially applied — the same "no side effect" property the
first pass relies on.

The same displacement also happens at JOB granularity to the compute/apply split
workflows: a run's compute succeeds, and only its short pending `apply` job is
destroyed in the queue. Every non-successful job having ZERO steps carries the
identical no-side-effect guarantee, and such a run gets `rerun-failed-jobs` —
only the displaced jobs re-run, fed by the artifact the compute banked.

Such a run is re-run only when its concurrency group is IDLE. Re-running into a busy
group would simply be superseded again and burn an attempt, so the group is read from
the workflow files on disk and checked against what is currently active. If the group
is busy the run is left alone; the sweeper ticks every 30 minutes and will get it once
the lock frees.

ONE RUN, AS SOON AS IT ENDS. GitHub runs a */30 cron hours apart, so the caller also
starts this on `workflow_run: completed`, with ONLY_RUN_ID set to the run that failed or was
cancelled (GitHub can end a job it never started either way).
A real failure exits at once. A run GitHub never started is waited on here (10, 20, then
40 minutes) and re-run; if that attempt fails too, its end starts this again. The cron
stays as the backstop for anything the event misses.

Env:
  GH_TOKEN          auth for the gh CLI (the workflow passes the default token)
  GITHUB_REPOSITORY owner/name; falls back to the repo of the current directory
  LOOKBACK_HOURS    how far back to sweep (default 12) — wide enough to still heal a
                    backlog after a multi-hour incident, since the sweeper's own cron
                    ticks are dropped during one too
  MAX_ATTEMPTS      give up after this many attempts of a run (default 4)
  SPACING_MINUTES   rest before try 2; it doubles for each try after (default 10)
  ONLY_RUN_ID       look at this one run only, waiting out its rest first
  MAX_RERUNS        cap on re-runs per sweep, so a bad day cannot become a storm (default 10)
  DRY_RUN           set to 1 to report what would be re-run without doing it
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timedelta, timezone
from urllib.parse import quote

LOOKBACK_HOURS = int(os.environ.get("LOOKBACK_HOURS", "12"))
MAX_ATTEMPTS = int(os.environ.get("MAX_ATTEMPTS", "4"))
SPACING_MINUTES = int(os.environ.get("SPACING_MINUTES", "10"))
# This sweeper's caller file, read to learn whether a give-up was already reported.
SWEEP_FILE = "retry-infra-failures.yml"
MAX_RERUNS = int(os.environ.get("MAX_RERUNS", "10"))
ONLY_RUN_ID = os.environ.get("ONLY_RUN_ID", "")
DRY_RUN = os.environ.get("DRY_RUN", "") not in ("", "0", "false")

# A give-up is a warning: a red sweep would be a second failure for one that is not ours.
GIVEN_UP_IS_GREEN = 0

# Steps the runner harness contributes itself. Anything else is ours.
HARNESS_STEPS = {"Set up job", "Complete job"}

STATUS_URL = "https://www.githubstatus.com/api/v2/components.json"
# Retrying INTO an ongoing outage is how the retry budget gets burned before Actions
# is well again: at a 30-minute cadence, three attempts are spent in 90 minutes and
# the run is then abandoned for good. Sit out an outage instead and heal afterwards —
# which is what the 12-hour lookback is for. Degraded performance still gets retried;
# only a declared outage is worth waiting out.
OUTAGE_STATUSES = {"major_outage", "partial_outage"}


def gh(*args: str) -> str:
    proc = subprocess.run(
        ["gh", *args], capture_output=True, text=True, check=False
    )
    if proc.returncode != 0:
        raise RuntimeError(f"gh {' '.join(args)} failed: {proc.stderr.strip()}")
    return proc.stdout


def gh_json(*args: str):
    return json.loads(gh(*args) or "null")


def actions_outage() -> str | None:
    """Return the Actions component status when GitHub is declaring an outage.

    Best-effort: if the status API cannot be reached, say nothing is wrong and let
    the sweep proceed — a status page we cannot read must not block healing.
    """
    try:
        with urllib.request.urlopen(STATUS_URL, timeout=15) as resp:
            components = json.load(resp)["components"]
    except Exception:
        return None
    for component in components:
        if component.get("name") == "Actions":
            status = component.get("status")
            return status if status in OUTAGE_STATUSES else None
    return None


def repo_slug() -> str:
    slug = os.environ.get("GITHUB_REPOSITORY")
    if slug:
        return slug
    return gh_json("repo", "view", "--json", "nameWithOwner")["nameWithOwner"]


def parse_ts(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def never_ran_our_code(repo: str, run_id: int) -> bool:
    """True when every bad job in the run died before any step of ours executed."""
    jobs = gh_json("api", f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100")["jobs"]
    bad = [j for j in jobs if j.get("conclusion") not in (None, "success", "skipped", "neutral")]
    if not bad:
        return False
    for job in bad:
        for step in job.get("steps") or []:
            if step.get("name") in HARNESS_STEPS:
                continue
            if step.get("conclusion") not in (None, "skipped"):
                return False  # a step of ours ran — this is a real failure
    return True


def workflow_groups() -> dict[str, str]:
    """Map workflow FILE NAME -> concurrency group, read from the checkout.

    Parsed with a line scan rather than a YAML dependency: the sweeper runs on a
    bare runner, and `group:` under `concurrency:` is a one-line literal in every
    workflow here. A workflow whose group we cannot read is treated as ungrouped,
    which only makes the idle check more conservative.
    """
    groups: dict[str, str] = {}
    wf_dir = os.path.join(os.getcwd(), ".github", "workflows")
    if not os.path.isdir(wf_dir):
        return groups
    for name in os.listdir(wf_dir):
        if not name.endswith((".yml", ".yaml")):
            continue
        try:
            with open(os.path.join(wf_dir, name), encoding="utf-8") as fh:
                lines = fh.read().splitlines()
        except OSError:
            continue
        in_concurrency = False
        for line in lines:
            stripped = line.strip()
            if stripped.startswith("concurrency:"):
                in_concurrency = True
                continue
            if in_concurrency:
                if stripped.startswith("group:"):
                    groups[name] = stripped.split("group:", 1)[1].strip().strip("'\"")
                    break
                # Any line back at column 0 ends the concurrency block.
                if line and not line[0].isspace():
                    in_concurrency = False
    return groups


def busy_groups(repo: str, groups: dict[str, str], ignore_run_id: int | None = None) -> set[str]:
    """Concurrency groups with an active run right now (in_progress or pending)."""
    busy: set[str] = set()
    for status in ("in_progress", "queued", "pending"):
        try:
            runs = gh_json(
                "api", f"repos/{repo}/actions/runs?status={status}&per_page=50"
            )["workflow_runs"]
        except (RuntimeError, KeyError):
            # Unknown means "assume busy" is wrong (it would freeze the sweeper
            # forever); but so is "assume idle". Skip the status and let the
            # remaining ones decide — a missed sweep costs 30 minutes.
            continue
        for run in runs:
            if ignore_run_id is not None and run["id"] == ignore_run_id:
                continue
            wf_file = os.path.basename(run.get("path") or "")
            group = groups.get(wf_file)
            if group:
                busy.add(group)
    return busy


def supersession_shape(repo: str, run_id: int) -> str | None:
    """How a cancelled run was displaced in the pending queue, if it was.

    Returns "whole" when NO job ever executed a step — the run was displaced
    before anything started, so a full re-run repeats nothing. Zero JOBS is the
    cleanest form; GitHub also records this as one job with ZERO STEPS
    (`rebuild-catalog` sat cancelled at 0 minutes that way for a day and a half
    before the check learned it).

    Returns "jobs" when SOME jobs succeeded and every non-successful job has
    zero steps. This is the compute/apply split's failure mode, measured
    2026-08-24 on codec-audit: the probe job succeeded in 4 minutes and banked
    its deltas as an artifact, its 2-minute apply job then sat 70 minutes
    pending on `catalog-writers` behind a whole-run holder, and the moment the
    lock freed a newer arrival displaced it — GitHub keeps ONE pending job per
    group (the one-pending-run-per-group rule, at job granularity). The old all-jobs test read the
    probe's steps as "a running job was stopped" and left the work stranded.
    Re-running ONLY the displaced jobs repeats nothing: they never ran a step,
    the succeeded jobs are not re-run, and the artifact they banked persists.

    Returns None otherwise — a human or a timeout cancelling a RUNNING job
    always leaves steps behind, and that is never retried here.
    """
    try:
        jobs = gh_json("api", f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100")["jobs"]
    except (RuntimeError, KeyError):
        return None
    if not any(job.get("steps") for job in jobs):
        return "whole"
    bad = [j for j in jobs if j.get("conclusion") not in ("success", "skipped", "neutral")]
    if bad and not any(j.get("steps") for j in bad):
        return "jobs"
    return None


def healed_since(repo: str, run: dict) -> bool:
    """True when a later run of the same workflow already succeeded.

    For a push or pull request, only a success on the same branch counts: another
    branch passing says nothing about this one.
    """
    created_at = parse_ts(run["created_at"])
    branch = (f"&branch={quote(run.get('head_branch') or '')}"
              if run.get("event") in ("push", "pull_request") else "")
    runs = gh_json(
        "api",
        f"repos/{repo}/actions/workflows/{run['workflow_id']}/runs"
        f"?status=success&per_page=20{branch}",
    )["workflow_runs"]
    return any(parse_ts(r["created_at"]) > created_at for r in runs)


def rest_left(run: dict) -> timedelta:
    """How much longer a run must wait for its next try (zero or less: none)."""
    ended = run.get("updated_at")
    if not ended:
        return timedelta(0)
    wait = timedelta(minutes=SPACING_MINUTES * 2 ** (run.get("run_attempt", 1) - 1))
    return parse_ts(ended) + wait - datetime.now(timezone.utc)


def resting(run: dict) -> bool:
    """True while a run has not yet waited long enough for its next try."""
    return rest_left(run) > timedelta(0)


def wait_for(repo: str, run_id: str) -> dict | None:
    """The one run an event named, once it is ready for its next try.

    None when there is nothing to do: our own code failed, a job of ours was stopped midway,
    a newer push replaced it, or someone else already started it again. A run that is out of
    tries is returned at once, to be reported.
    """
    path = f"repos/{repo}/actions/runs/{run_id}"
    run = gh_json("api", path)
    nothing = f"{run['name']} #{run['run_number']} is not a run GitHub failed to start. Nothing to do."
    if run.get("conclusion") == "cancelled":        # GitHub can end a job it never started this way
        if by_hand(run) or supersession_shape(repo, run["id"]) is None:
            print(nothing)
            return None
        unwanted = replaced(repo, run) or closed(repo, run)     # most are: say so before any wait
        if unwanted:
            print(f"{run['name']} #{run['run_number']} was cancelled and is no longer wanted. Nothing to do.")
            return None
    elif run.get("conclusion") != "failure" or not never_ran_our_code(repo, run["id"]):
        print(nothing)
        return None
    if run.get("run_attempt", 1) < MAX_ATTEMPTS and resting(run):
        seconds = rest_left(run).total_seconds()
        print(f"{run['name']} #{run['run_number']} never started (try {run['run_attempt']} of "
              f"{MAX_ATTEMPTS}). Waiting {seconds / 60:.0f} minutes.", flush=True)
        time.sleep(seconds)
        later = gh_json("api", path)
        if later.get("run_attempt") != run.get("run_attempt") or later.get("conclusion") not in ("failure", "cancelled"):
            print("It was started again while this waited. Nothing to do.")
            return None
    return run


def by_hand(run: dict) -> bool:
    """A person's own start. A workflow's `gh workflow run` is workflow_dispatch too, by a Bot."""
    return run.get("event") == "workflow_dispatch" and (run.get("triggering_actor") or {}).get("type") != "Bot"


def replaced(repo: str, run: dict) -> bool:
    """True when a newer run for the same branch took this push or pull request's place.

    Re-running the old one would check old code, and in a cancel-in-progress group it
    would cancel the newer run. Scheduled and dispatched work is never "replaced".
    """
    if run.get("event") not in ("push", "pull_request"):
        return False
    newer = gh_json(
        "api",
        f"repos/{repo}/actions/workflows/{run['workflow_id']}/runs"
        f"?branch={quote(run.get('head_branch') or '')}&event={run['event']}&per_page=20",
    )["workflow_runs"]
    return any(r["id"] != run["id"] and parse_ts(r["created_at"]) > parse_ts(run["created_at"])
               for r in newer)


def closed(repo: str, run: dict) -> bool:
    """True when every pull request for this run's branch is closed or merged.

    The branch is usually deleted by then, so a re-run fails at checkout and adds a false red.
    The push to the default branch builds the merged code.
    """
    if run.get("event") != "pull_request":
        return False
    owner = ((run.get("head_repository") or {}).get("owner") or {}).get("login") or repo.split("/")[0]
    try:
        pulls = gh_json("api", f"repos/{repo}/pulls?state=all&per_page=20"
                               f"&head={quote(owner)}:{quote(run.get('head_branch') or '')}")
    except RuntimeError:
        return False  # unknown: re-run rather than drop it
    return bool(pulls) and all(p.get("state") == "closed" for p in pulls)


def moved_on(repo: str, run: dict) -> bool:
    """True when a push or pull request run's branch has a newer commit, or is gone.

    Nobody is waiting on that commit any more. A scheduled or dispatched run is work of
    its own, so it never "moves on".
    """
    if run.get("event") not in ("push", "pull_request"):
        return False
    head = (run.get("head_repository") or {}).get("full_name") or repo
    name = quote(run.get("head_branch") or "", safe="")
    try:
        branch = gh_json("api", f"repos/{head}/branches/{name}")
    except RuntimeError as exc:
        if "404" not in str(exc):
            return False  # unknown: report rather than drop it
        try:
            gh_json("api", f"repos/{head}/git/ref/tags/{name}")
        except RuntimeError:
            return True
        return False  # a tag's run
    return branch["commit"]["sha"] != run.get("head_sha")


def recorded(repo: str, run: dict) -> bool:
    """True when this run's give-up was already reported.

    The record is an artifact named for the run, which the workflow uploads after the
    one sweep that warns. Running the run again does not change its id.
    """
    try:
        found = gh_json("api", f"repos/{repo}/actions/artifacts?name=gave-up-{run['id']}&per_page=1")
    except RuntimeError:
        return False  # unknown: say it again rather than never
    return bool((found or {}).get("total_count"))


def main() -> int:
    repo = repo_slug()
    only = None
    if ONLY_RUN_ID:
        only = wait_for(repo, ONLY_RUN_ID)
        if only is None:
            return 0
    outage = actions_outage()
    if outage and not DRY_RUN:
        report = (
            f"GitHub Actions is reporting {outage}. Sitting this sweep out so the "
            f"retry budget survives the incident; the {LOOKBACK_HOURS}h lookback "
            "heals the backlog once Actions recovers."
        )
        print(report)
        summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary:
            with open(summary, "a") as fh:
                fh.write(f"## Runner-allocation sweep\n\n{report}\n")
        return 0

    cutoff = datetime.now(timezone.utc) - timedelta(hours=LOOKBACK_HOURS)
    self_name = os.environ.get("GITHUB_WORKFLOW", "")

    stopped = bool(only) and only.get("conclusion") == "cancelled"   # one for the second pass
    runs = ([] if stopped else [only]) if only else gh_json(
        "api", f"repos/{repo}/actions/runs?status=failure&per_page=100"
    )["workflow_runs"]

    reran, skipped, gave_up = [], [], []
    for run in runs:
        created = parse_ts(run["created_at"])
        if created < cutoff:
            continue
        if run["name"] == self_name:
            continue  # never chase our own tail
        if not never_ran_our_code(repo, run["id"]):
            continue  # a real failure — leave it alone and let it be seen
        if healed_since(repo, run):
            skipped.append((run, "a later run of this workflow already succeeded"))
            continue
        if replaced(repo, run):
            skipped.append((run, "a newer run for this branch replaced it"))
            continue
        if closed(repo, run):
            skipped.append((run, "its pull request is closed"))
            continue
        if run.get("run_attempt", 1) >= MAX_ATTEMPTS:
            if moved_on(repo, run) or closed(repo, run):
                skipped.append((run, "its branch has moved on"))
            else:
                gave_up.append(run)
            continue
        if not only and resting(run):   # the one run has already had its wait
            skipped.append((run, "waiting before the next try"))
            continue
        if len(reran) >= MAX_RERUNS:
            skipped.append((run, f"hit the {MAX_RERUNS}-re-run cap for this sweep"))
            continue

        if not DRY_RUN:
            try:
                gh("api", "-X", "POST",
                   f"repos/{repo}/actions/runs/{run['id']}/rerun-failed-jobs")
            except RuntimeError as exc:
                skipped.append((run, f"re-run rejected: {exc}"))
                continue
        reran.append(run)

    # ---- second pass: runs destroyed in the pending queue by a newer arrival ----
    groups = workflow_groups()
    busy = busy_groups(repo, groups)
    try:
        cancelled = ([only] if stopped else []) if only else gh_json(
            "api", f"repos/{repo}/actions/runs?status=cancelled&per_page=100"
        )["workflow_runs"]
    except (RuntimeError, KeyError):
        cancelled = []

    for run in cancelled:
        created = parse_ts(run["created_at"])
        if created < cutoff or run["name"] == self_name:
            continue
        if by_hand(run):
            continue  # a person started it and a person, or their next one, cancelled it
        shape = supersession_shape(repo, run["id"])
        if shape is None:
            continue  # a real cancel — a running job was stopped. Leave it.
        if replaced(repo, run):
            continue  # cancelled on purpose by a newer push
        if closed(repo, run):
            continue
        if run.get("run_attempt", 1) >= MAX_ATTEMPTS:
            if not healed_since(repo, run) and not moved_on(repo, run):
                gave_up.append(run)
            continue
        if not only and resting(run):   # the one run has already had its wait
            skipped.append((run, "waiting before the next try"))
            continue
        group = groups.get(os.path.basename(run.get("path") or ""))
        if group and group in busy:
            skipped.append((run, f"group '{group}' is busy — will retry next sweep"))
            continue
        if healed_since(repo, run):
            skipped.append((run, "a later run of this workflow already succeeded"))
            continue
        if len(reran) >= MAX_RERUNS:
            skipped.append((run, f"hit the {MAX_RERUNS}-re-run cap for this sweep"))
            continue
        if not DRY_RUN:
            try:
                # A wholly-displaced run has no failed jobs to target, so it
                # takes a full `rerun`; a run whose APPLY job alone was
                # displaced re-runs only that job, keeping the succeeded
                # compute and its artifact.
                endpoint = "rerun" if shape == "whole" else "rerun-failed-jobs"
                gh("api", "-X", "POST", f"repos/{repo}/actions/runs/{run['id']}/{endpoint}")
            except RuntimeError as exc:
                skipped.append((run, f"re-run rejected: {exc}"))
                continue
            if group:
                busy.add(group)   # one re-run per group per sweep; it holds the lock now
        reran.append(run)

    prefix = "would re-run" if DRY_RUN else "re-ran"
    lines = [f"Looked at one failed run in {repo}." if only else
             f"Swept {repo} for dropped runs in the last {LOOKBACK_HOURS}h "
             "(never-started + superseded-in-queue)."]
    for run in reran:
        lines.append(f"  {prefix}: {run['name']} #{run['run_number']} — {run['html_url']}")
    for run, why in skipped:
        lines.append(f"  skipped: {run['name']} #{run['run_number']} — {why}")
    fresh = [run for run in gave_up if not recorded(repo, run)]
    for run in gave_up:
        lines.append(f"  GAVE UP after {run['run_attempt']} attempts, never started: "
                     f"{run['name']} #{run['run_number']} — {run['html_url']}")
    for run in fresh:
        print(f"::warning::Gave up on {run['name']} #{run['run_number']}: GitHub never started it "
              f"in {run['run_attempt']} attempts. {run['html_url']}")
    if not reran and not skipped and not gave_up:
        lines.append("  nothing to do — no infrastructure failures found.")
    report = "\n".join(lines)
    print(report)

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as fh:
            fh.write(f"## Runner-allocation sweep\n\n```\n{report}\n```\n")
    output = os.environ.get("GITHUB_OUTPUT")
    if output and fresh and not DRY_RUN:
        with open(output, "a") as handed:   # the workflow records these
            handed.write(f"gave_up={json.dumps([run['id'] for run in fresh])}\n")
    return GIVEN_UP_IS_GREEN


if __name__ == "__main__":
    sys.exit(main())
