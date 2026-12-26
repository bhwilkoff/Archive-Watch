#!/usr/bin/env python3
"""The check before a push: it runs what GitHub would run, and every workflow has a local check.

    python3 tools/test_preflight.py

Each case plants a small repository and runs tools/preflight.py on it. The last ones read this
repository itself, so a workflow added without a check turns CI red, here and in every copy.
"""
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import preflight as P  # noqa: E402

TOOL = ROOT / "tools" / "preflight.py"
CANCEL = "concurrency:\n  group: ${{ github.ref }}\n  cancel-in-progress: true\n"
JOBS = "jobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: 'true'\n"
ON = "on:\n  pull_request:\n    paths: ['app/**']\n  push:\n    branches: [main]\n    paths: ['app/**']\n"
GOOD = ON + CANCEL + JOBS


class Planted(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name).resolve()
        self.app = self.tmp / "app"
        self.app.mkdir()
        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith(("GIT_", "PREFLIGHT", "FLEET_", "DEVICE_", "PIP_", "VIRTUAL_ENV", "MAC_RUNNER"))}
        self.env.update(HOME=str(self.tmp), FLEET_STATE_DIR=str(self.tmp / "state"), CI="1",
                        DEVICE_LEASE_DIR=str(self.tmp / "leases"), GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                        GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.com",
                        GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.com")
        self.git("init", "-q", "-b", "main")

    def git(self, *args, check=True):
        return subprocess.run(["git", *args], cwd=self.app, env=self.env, capture_output=True, text=True,
                              check=check, timeout=60)

    def write(self, path, text):
        (self.app / path).parent.mkdir(parents=True, exist_ok=True)
        (self.app / path).write_text(text)

    def commit(self, files=None):
        for path, text in (files or {}).items():
            self.write(path, text)
        self.git("add", "-A")
        self.git("commit", "-qm", "c", "--allow-empty")
        return self.git("rev-parse", "HEAD").stdout.strip()

    def change(self, text="two\n", path="app/a.txt"):
        return self.commit({path: text})

    def project(self, checks=(), only=None, workflows=None, **extra):
        """A main branch with these workflows and checks, then a branch to work on."""
        for name, text in (workflows or {"t.yml": GOOD}).items():
            self.write(f".github/workflows/{name}", text)
        self.write("tools/preflight.json", json.dumps({"checks": list(checks), "github_only": only or {}, **extra}))
        self.write("app/a.txt", "one\n")
        self.commit()
        self.git("checkout", "-q", "-b", "work")

    def check(self, name="unit", run="echo ran >> ../runs", workflow="t.yml", **extra):
        return {"name": name, "workflow": workflow, "run": run, **extra}

    def tool(self, *args, stdin="", **env):
        r = subprocess.run([sys.executable, str(TOOL), "--root", str(self.app), *args], cwd=self.app, input=stdin,
                           env={**self.env, **env}, capture_output=True, text=True, timeout=120)
        return r.returncode, r.stdout + r.stderr

    def runs(self):
        path = self.tmp / "runs"
        return path.read_text().split() if path.is_file() else []

    def gone(self, pid):
        for _ in range(50):
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return True
            time.sleep(0.1)
        os.kill(pid, 9)
        return False


class Shape(Planted):
    def said(self, **project):
        self.project(**project)
        return self.tool("--verify")

    # MEASURES (function): a workflow added with no local check is named before it can fail on GitHub
    # IF RED (2): hold the merge; new workflows would fail only after a push, with an email each time
    # SEEN RED: tools/preflight.py: `if w.starts_on_changes() and name not in checked` -> `if False and name not in checked`
    # RUN: python3 tools/test_preflight.py Shape.test_a_workflow_with_no_check_is_refused
    def test_a_workflow_with_no_check_is_refused(self):
        code, out = self.said(checks=[self.check()], workflows={"t.yml": GOOD, "new.yml": GOOD})
        self.assertEqual(code, 1, out)
        self.assertIn("new.yml runs on a push or pull request with no local check", out)
        self.assertNotIn("t.yml runs", out)

    # MEASURES (function): workflows only other workflows call, or only tags start, need no entry
    # IF RED (2): fix the rule; every release workflow would demand a check that cannot exist
    # SEEN RED: tools/preflight.py: `("push" in self.on and not self.tags_only())` -> `("push" in self.on)`
    # RUN: python3 tools/test_preflight.py Shape.test_tag_and_called_workflows_need_no_entry
    def test_tag_and_called_workflows_need_no_entry(self):
        code, out = self.said(workflows={"tag.yml": "on:\n  push:\n    tags: ['v*']\n" + JOBS,
                                         "called.yml": "on:\n  workflow_call:\n" + JOBS,
                                         "nightly.yml": "on:\n  schedule: [{ cron: '1 2 * * *' }]\n" + JOBS})
        self.assertEqual(code, 0, out)

    # MEASURES (function): a check that only GitHub can run says why in words
    # IF RED (1): fix the rule; a one-word excuse would hide a check that could run here
    # SEEN RED: tools/preflight.py: `if len(reason.split()) < 4:` -> `if False:`
    # RUN: python3 tools/test_preflight.py Shape.test_github_only_needs_a_reason
    def test_github_only_needs_a_reason(self):
        code, out = self.said(only={"t.yml": "needs mac"})
        self.assertEqual(code, 1, out)
        self.assertIn("without a real reason", out)
        self.change(json.dumps({"github_only": {"t.yml": "it needs a simulator"}}), "tools/preflight.json")
        self.assertEqual(self.tool("--verify")[0], 0)

    # MEASURES (function): a renamed or deleted workflow does not leave a check that stands for nothing
    # IF RED (2): fix the rule; a renamed workflow would look covered
    # SEEN RED: tools/preflight.py: `            if name not in self.workflows:` -> `            if False:`
    # RUN: python3 tools/test_preflight.py Shape.test_a_name_that_is_not_there_is_refused
    def test_a_name_that_is_not_there_is_refused(self):
        code, out = self.said(checks=[self.check()], only={"gone.yml": "it needs a simulator"})
        self.assertEqual(code, 1, out)
        self.assertIn("names gone.yml, which is not in", out)

    # MEASURES (function): no workflow runs on every push of unfinished work
    # IF RED (2): hold the merge; each push would send failure email for work nobody finished
    # SEEN RED: tools/preflight.py: `not {"branches", "tags"} & push.keys() or` -> `False or`
    # RUN: python3 tools/test_preflight.py Shape.test_a_push_to_every_branch_is_refused
    def test_a_push_to_every_branch_is_refused(self):
        for push in ("on: push\n", "on: [push, pull_request]\n" + CANCEL, "on:\n  push:\n    paths: ['app/**']\n",
                     "on:\n  push:\n    branches: ['**']\n", '"on":\n  push:\n    branches-ignore: [main]\n'):
            with self.subTest(push=push):
                self.setUp()
                code, out = self.said(checks=[self.check()], workflows={"t.yml": push + JOBS})
                self.assertEqual(code, 1, out)
                self.assertIn("push to every branch", out)

    # MEASURES (function): a newer push stops the pull request run it replaced
    # IF RED (2): fix the rule; replaced runs would finish, fail, and send email
    # SEEN RED: tools/preflight.py: `if str(cancel).lower() in ("none", "false"):` -> `if False:`
    # RUN: python3 tools/test_preflight.py Shape.test_a_replaced_pull_request_run_is_cancelled
    def test_a_replaced_pull_request_run_is_cancelled(self):
        for concurrency in ("", "concurrency: group\n", "concurrency:\n  group: g\n",
                            "concurrency:\n  group: g\n  cancel-in-progress: false\n"):
            with self.subTest(concurrency=concurrency):
                self.setUp()
                code, out = self.said(checks=[self.check()], workflows={"t.yml": ON + concurrency + JOBS})
                self.assertEqual(code, 1, out)
                self.assertIn("cancel-in-progress: true", out)

    # MEASURES (function): a trigger written any usual way is read, so its files are matched
    # IF RED (2): fix the reader; a branch's checks would be skipped or every push refused
    # SEEN RED: tools/preflight.py: `out.append(value)` -> `pass`
    # RUN: python3 tools/test_preflight.py Shape.test_the_usual_ways_of_writing_a_trigger_are_read
    def test_the_usual_ways_of_writing_a_trigger_are_read(self):
        text = ('name: x\n"on":   # when\n  push:\n    branches: [main]\n    paths: &p   # shared\n'
                "    - 'app/**'\n    - \"!app/**/*.md\"   # not words\n  pull_request:\n    paths: *p\n"
                "  workflow_dispatch:\n    inputs:\n      note:\n        description: |\n          a: [ # not yaml\n"
                "  schedule: [{ cron: '1 2 * * *' }]\n" + CANCEL + JOBS)
        w = P.Workflow("x.yml", text)
        self.assertEqual(w.filter(), {"paths": ["app/**", "!app/**/*.md"]})
        self.assertEqual(w.on["push"]["branches"], ["main"])
        many = P.Workflow("y.yml", "on:\n  pull_request:\n    paths: [\n      'a/**',  # one\n      b.txt\n    ]\n" + JOBS)
        self.assertEqual(many.filter(), {"paths": ["a/**", "b.txt"]})

    # MEASURES (function): a workflow that cannot be read stops the push and is named, and is never taken to have no checks
    # IF RED (3): stop; unreadable workflows would pass as covered
    # SEEN RED: tools/preflight.py: `raise Error(f"unknown alias {text}")` -> `return []`
    # RUN: python3 tools/test_preflight.py Shape.test_what_cannot_be_read_is_an_error_naming_the_file
    def test_what_cannot_be_read_is_an_error_naming_the_file(self):
        code, out = self.said(checks=[self.check()], workflows={"t.yml": "on:\n  pull_request:\n    paths: *nowhere\n" + JOBS})
        self.assertEqual(code, 1, out)
        self.assertIn(".github/workflows/t.yml: unknown alias", out)
        self.change(JOBS, ".github/workflows/t.yml")
        self.assertIn("t.yml: it has no on:", self.tool()[1])

    # MEASURES (function): file filters mean here what they mean on GitHub
    # IF RED (2): fix the match; checks would be skipped that GitHub then fails
    # SEEN RED: tools/preflight.py: `out += "[^/]*"` -> `out += ".*"`
    # RUN: python3 tools/test_preflight.py Shape.test_paths_match_as_github_matches_them
    def test_paths_match_as_github_matches_them(self):
        for pattern, yes, no in (("*.js", "a.js", "js/a.js"), ("**.js", "js/a.js", "a.jsx"),
                                 ("docs/**", "docs/a/b.md", "doc/a"), ("**/README.md", "README.md", "xREADME.md"),
                                 ("windows/*.App/App.axaml", "windows/X.App/App.axaml", "windows/a/X.App/App.axaml"),
                                 ("*.jsx?", "a.js", "a.jsxx"), ("v[12].txt", "v2.txt", "v3.txt")):
            self.assertTrue(P.reads({"paths": [pattern]})(yes), (pattern, yes))
            self.assertFalse(P.reads({"paths": [pattern]})(no), (pattern, no))
        ordered = P.reads({"paths": ["src/**", "!src/**/*.md", "src/keep.md"]})
        self.assertEqual([ordered(p) for p in ("src/a.c", "src/a.md", "src/keep.md")], [True, False, True])
        ignoring = P.reads({"paths-ignore": ["docs/**"]})
        self.assertEqual([ignoring("docs/a"), ignoring("a")], [False, True])

    # MEASURES (function): a path pattern nobody can read is named with its file, not a crash
    # IF RED (1): fix the error; a push would end in a traceback
    # SEEN RED: tools/preflight.py: `compiled((filters or {}).get(kind))` -> `pass`
    # RUN: python3 tools/test_preflight.py Shape.test_a_bad_path_pattern_names_the_file
    def test_a_bad_path_pattern_names_the_file(self):
        code, out = self.said(checks=[self.check()], workflows={"t.yml": GOOD.replace("app/**", "app/[z-a]")})
        self.assertEqual(code, 1, out)
        self.assertIn("preflight: .github/workflows/t.yml", out)
        self.assertNotIn("Traceback", out)

    # MEASURES (function): a trigger written `~` or `null` means no filter, as GitHub reads it
    # IF RED (2): fix the reading; a working workflow would be called broken
    # SEEN RED: tools/preflight.py: `if value in ("~", "null", "Null", "NULL"):` -> `if False:`
    # RUN: python3 tools/test_preflight.py Shape.test_an_empty_filter_may_be_written_as_nothing
    def test_an_empty_filter_may_be_written_as_nothing(self):
        code, out = self.said(checks=[self.check()], workflows={"t.yml": "on:\n  pull_request: ~\n" + CANCEL + JOBS,
                                                               "p.yml": "on:\n  push: null\n" + CANCEL + JOBS},
                              only={"p.yml": "it needs a simulator"})
        self.assertNotIn("cannot", out)
        self.assertNotIn("Traceback", out)
        self.assertIn("p.yml", out)         # read as a push to every branch, which is refused by name

    # MEASURES (function): a workflow cannot start on main for files it was never tried on in the pull request
    # IF RED (3): stop; two apps broke main this way
    # SEEN RED: tools/preflight.py: `if unseen:` -> `if False:`
    # RUN: python3 tools/test_preflight.py Shape.test_main_starts_for_nothing_the_pull_request_skipped
    def test_main_starts_for_nothing_the_pull_request_skipped(self):
        wide = ON.replace("[main]\n    paths: ['app/**']", "[main]\n    paths: ['app/**', 'web/**']") + CANCEL + JOBS
        bare = ON.replace("[main]\n    paths: ['app/**']", "[main]") + CANCEL + JOBS
        code, out = self.said(checks=[self.check()], workflows={"t.yml": wide})
        self.assertIn("t.yml starts on main for web/** and not on the pull request", out)
        self.commit({".github/workflows/t.yml": bare})
        self.assertIn("t.yml starts on main for every file", self.tool("--verify")[1])
        self.commit({"tools/preflight.json": json.dumps({"checks": [self.check()], "github_only": {"t.yml": "it deploys from main only"}})})
        self.assertEqual(self.tool("--verify")[0], 0)
        tags = "on:\n  pull_request:\n    paths: ['app/**']\n  push:\n    tags: ['v*']\n" + CANCEL + JOBS
        self.commit({".github/workflows/t.yml": tags, "tools/preflight.json": json.dumps({"checks": [self.check()]})})
        self.assertEqual(self.tool("--verify")[0], 0)


class Running(Planted):
    # MEASURES (feature): a branch's checks run once, and again only when the files they read change
    # IF RED (2): fix the record; every push would wait for builds that already passed, or skip one that must run
    # SEEN RED: tools/preflight.py: `if key in passed:` -> `if False:`
    # RUN: python3 tools/test_preflight.py Running.test_a_pass_is_remembered_until_its_files_change
    def test_a_pass_is_remembered_until_its_files_change(self):
        self.project(checks=[self.check()])
        self.change()
        self.assertIn("ok (", self.tool()[1])
        self.change("unrelated\n", "notes.txt")
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, ["ran"]), out)
        self.assertIn("already passed", out)
        self.change("three\n")
        self.tool()
        self.assertEqual(self.runs(), ["ran", "ran"])

    # MEASURES (function): only what this branch changed is checked
    # IF RED (2): fix the comparison; every push would build everything
    # SEEN RED: tools/preflight.py: `return any(match(f) for f in files)` -> `return True`
    # RUN: python3 tools/test_preflight.py Running.test_a_check_for_files_the_branch_did_not_change_is_left_alone
    def test_a_check_for_files_the_branch_did_not_change_is_left_alone(self):
        self.project(checks=[self.check()])
        self.change("x\n", "notes.txt")
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, []), out)
        self.tool("--all")
        self.assertEqual(self.runs(), ["ran"])

    # MEASURES (feature): a failing check stops the push, shows its end, and runs again next time
    # IF RED (3): stop; broken work would be remembered as passed
    # SEEN RED: tools/preflight.py: `        elif ok:` -> `        elif True:`
    # RUN: python3 tools/test_preflight.py Running.test_a_failure_is_shown_and_never_remembered
    def test_a_failure_is_shown_and_never_remembered(self):
        self.project(checks=[self.check(run="echo ran >> ../runs; seq 100; exit 3")])
        self.change()
        code, out = self.tool()
        self.assertEqual(code, 1, out)
        self.assertIn("FAIL (exit 3)", out)
        self.assertIn("      100", out)
        self.assertNotIn("      40\n", out)
        self.assertEqual(self.tool()[0], 1)
        self.assertEqual(self.runs(), ["ran", "ran"])

    # MEASURES (function): what is checked is what will be pushed
    # IF RED (3): stop; an uncommitted fix would pass a commit that fails on GitHub
    # SEEN RED: tools/preflight.py: `if changed and not listing:` -> `if False:`
    # RUN: python3 tools/test_preflight.py Running.test_uncommitted_changes_are_refused_and_untracked_files_named
    def test_uncommitted_changes_are_refused_and_untracked_files_named(self):
        self.project(checks=[self.check()])
        self.change()
        self.write("app/a.txt", "not committed\n")
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (1, []), out)
        self.assertIn("Commit first", out)
        self.git("checkout", "-q", "app/a.txt")
        self.write("app/new.txt", "x\n")
        self.assertIn("GitHub will not see them: app/new.txt", self.tool()[1])

    # MEASURES (function): a check that rewrites a file does not count as passed
    # IF RED (2): fix the second look; a generator run would hide that the commit is stale
    # SEEN RED: tools/preflight.py: `ok, what = False, f"it changed tracked files: {some(spoiled)}"` -> `pass`
    # RUN: python3 tools/test_preflight.py Running.test_a_check_that_changes_tracked_files_fails
    def test_a_check_that_changes_tracked_files_fails(self):
        self.project(checks=[self.check(run="echo changed > app/a.txt")])
        self.change()
        code, out = self.tool()
        self.assertEqual(code, 1, out)
        self.assertIn("it changed tracked files: app/a.txt", out)

    # MEASURES (function): a long build is not started while a quick check is failing
    # IF RED (1): fix the order; the computer would be busy for nothing
    # SEEN RED: tools/preflight.py: `        if heavy and failed:` -> `        if False:`
    # RUN: python3 tools/test_preflight.py Running.test_heavy_checks_wait_for_the_light_ones
    def test_heavy_checks_wait_for_the_light_ones(self):
        self.project(checks=[self.check("build", heavy=True), self.check("lint", run="exit 1")])
        self.change()
        out = self.tool()[1]
        self.assertIn("not run (fix the light checks first)", out)
        self.assertEqual(self.runs(), [])

    # MEASURES (feature): a computer without a tool says what is missing and can still push
    # IF RED (2): fix the probe; a person with no Android kit could never push
    # SEEN RED: tools/preflight.py: `        why = not_here(check, venv)` -> `        why = ""`
    # RUN: python3 tools/test_preflight.py Running.test_what_this_computer_cannot_run_is_named
    def test_what_this_computer_cannot_run_is_named(self):
        self.project(checks=[self.check(needs=["no-such-tool", "python:no_such_module"])],
                     only={"t.yml": "it needs a simulator"})
        self.change()
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, []), out)
        self.assertIn("not here (no no-such-tool, no Python module no_such_module)", out)
        self.assertIn("GitHub only (it needs a simulator)", out)

    def wheel(self):
        """A package index of one tiny package, so that nothing is asked of the network."""
        (self.tmp / "wheels").mkdir()
        info = "planted_dep-1.0.dist-info"
        with zipfile.ZipFile(self.tmp / "wheels" / "planted_dep-1.0-py3-none-any.whl", "w") as z:
            z.writestr("planted_dep.py", "")
            z.writestr(f"{info}/METADATA", "Metadata-Version: 2.1\nName: planted-dep\nVersion: 1.0\n")
            z.writestr(f"{info}/WHEEL", "Wheel-Version: 1.0\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
            z.writestr(f"{info}/RECORD", "")
        return {"PIP_NO_INDEX": "1", "PIP_FIND_LINKS": str(self.tmp / "wheels")}

    # MEASURES (feature): the Python packages a check needs are installed for it, so it runs here as it does in CI
    # IF RED (2): fix the environment; tests that pass on GitHub could not run on a person's computer
    # SEEN RED: tools/preflight.py: `**venv.env(), ` -> ``
    # RUN: python3 tools/test_preflight.py Running.test_the_listed_packages_are_there_for_a_check
    def test_the_listed_packages_are_there_for_a_check(self):
        where = self.wheel()
        self.project(checks=[self.check(needs=["python:planted_dep"], run="python3 -c 'import planted_dep' && echo ran >> ../runs")],
                     pip=["planted-dep"])
        self.change()
        code, out = self.tool(**where)
        self.assertEqual((code, self.runs()), (0, ["ran"]), out)
        self.assertIn("installing planted-dep", out)
        self.change("three\n")
        self.assertNotIn("installing", self.tool(**where)[1], "it installed again with the same list")

    # MEASURES (function): with no way to install, only the checks that need the packages are left out, and it is said
    # IF RED (2): fix the failure path; an offline computer could not push at all, or would pass what it never ran
    # SEEN RED: tools/preflight.py: `        if self.wanted and not self.failed.exists():` -> `        if self.wanted:`
    # RUN: python3 tools/test_preflight.py Running.test_a_failed_install_leaves_out_only_what_needs_it
    def test_a_failed_install_leaves_out_only_what_needs_it(self):
        self.project(checks=[self.check("needs it", needs=["python:planted_dep"], run="echo wrong >> ../runs"),
                             self.check()], pip=["planted-dep"])
        self.change()
        code, out = self.tool(PIP_NO_INDEX="1")
        self.assertEqual((code, self.runs()), (0, ["ran"]), out)
        self.assertIn("did not install", out)
        self.assertIn("not here (no Python module planted_dep)", out)

    # MEASURES (feature): a change to the fleet page is tried against the fleet repository where there is one
    # IF RED (2): fix the lookup; the fleet would go red after the merge
    # SEEN RED: tools/preflight.py: `env["FLEET_REPO"] = fleet_checkout()` -> `env["FLEET_REPO"] = ""`
    # RUN: python3 tools/test_preflight.py Running.test_the_fleet_checkout_is_found_or_said_to_be_missing
    def test_the_fleet_checkout_is_found_or_said_to_be_missing(self):
        self.project(checks=[self.check(needs=["fleet-checkout"], run='R="$PWD/.."; cd "$FLEET_REPO" && test -d tests && echo ran >> "$R/runs"')])
        self.change()
        self.assertIn("set FLEET_REPO", self.tool()[1])
        (self.tmp / "fleet" / "tests").mkdir(parents=True)
        (self.tmp / "state").mkdir()
        (self.tmp / "state" / "config.json").write_text(json.dumps({"fleet_checkout": str(self.tmp / "fleet")}))
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, ["ran"]), out)

    # MEASURES (feature): a first push, with nothing on the remote to compare with, checks everything
    # IF RED (3): stop; a new app's first push would run nothing
    # SEEN RED: tools/preflight.py: `if not base and not remote and since == resolve(project.root, project.commit):` -> `if False:`
    # RUN: python3 tools/test_preflight.py Running.test_a_first_push_checks_everything
    def test_a_first_push_checks_everything(self):
        self.project(checks=[self.check()])
        self.git("checkout", "-q", "main")
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, ["ran"]), out)

    # MEASURES (function): a remote that is not called origin is still the one compared with
    # IF RED (2): fix the lookup; commits already made on main would go unchecked
    # SEEN RED: tools/preflight.py: `dict.fromkeys([remote_of(project.root), "origin"]))` -> `["origin"])`
    # RUN: python3 tools/test_preflight.py Running.test_the_branchs_own_remote_is_compared_with
    def test_the_branchs_own_remote_is_compared_with(self):
        self.project(checks=[self.check()])
        base = self.git("rev-parse", "main").stdout.strip()
        self.change()
        self.git("init", "-q", "--bare", str(self.tmp / "up.git"))
        self.git("remote", "add", "upstream", str(self.tmp / "up.git"))
        self.git("update-ref", "refs/remotes/upstream/main", base)
        self.git("branch", "-f", "main", "HEAD")        # the local main has moved; the remote's has not
        self.change("x\n", "notes.txt")                 # so only the remote's main still lacks the app change
        self.tool()
        self.assertEqual(self.runs(), ["ran"])

    # MEASURES (function): a branch behind its base is told that GitHub will test the two together
    # IF RED (1): fix the warning; a push would pass here and fail on GitHub unexplained
    # SEEN RED: tools/preflight.py: `if behind and behind.strip() != "0":` -> `if False:`
    # RUN: python3 tools/test_preflight.py Running.test_a_base_that_moved_is_said
    def test_a_base_that_moved_is_said(self):
        self.project(checks=[self.check()])
        self.git("checkout", "-q", "main")
        moved = self.change("x\n", "notes.txt")
        self.git("update-ref", "refs/remotes/origin/main", moved)
        self.git("checkout", "-q", "work")
        self.change()
        code, out = self.tool()
        self.assertEqual(code, 0, out)
        self.assertIn("origin/main has 1 commits this branch lacks", out)

    # MEASURES (function): a pass is not recorded for a commit other than the one tested
    # IF RED (3): stop; a commit nobody tested would be pushed as checked
    # SEEN RED: tools/preflight.py: `if resolve(root, "HEAD") != head:` -> `if False:`
    # RUN: python3 tools/test_preflight.py Running.test_a_head_that_moves_records_nothing
    def test_a_head_that_moves_records_nothing(self):
        self.project(checks=[self.check(run="git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m x"),
                             self.check("second")])
        self.change()
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (1, []), out)
        self.assertIn("HEAD moved", out)
        self.assertEqual(P.State(self.app).read()["passed"], {})

    # MEASURES (function): a run compared with another base does not count for a push
    # IF RED (3): stop; a narrow comparison would stand for the real one
    # SEEN RED: tools/preflight.py: `remember = not base` -> `remember = True`
    # RUN: python3 tools/test_preflight.py Running.test_a_run_with_another_base_is_not_remembered
    def test_a_run_with_another_base_is_not_remembered(self):
        self.project(checks=[self.check()])
        self.change()
        self.assertIn("not recorded with --base", self.tool("--base", "main")[1])
        self.assertEqual(P.State(self.app).read()["passed"], {})

    # MEASURES (function): a check that compares with the base runs again when the base moves
    # IF RED (2): fix the key; an old comparison would stand for a new one
    # SEEN RED: tools/preflight.py: `compared = since if "PREFLIGHT_BASE" in run else None` -> `compared = None`
    # RUN: python3 tools/test_preflight.py Running.test_a_comparing_check_remembers_which_base
    def test_a_comparing_check_remembers_which_base(self):
        self.project(checks=[self.check(run=': "$PREFLIGHT_BASE"; echo ran >> ../runs')])
        base = self.git("rev-parse", "main").stdout.strip()
        first = self.change("x\n", "notes.txt")
        self.change()
        self.tool()
        self.git("update-ref", "refs/remotes/origin/main", base)
        self.tool()
        self.git("update-ref", "refs/remotes/origin/main", first)
        self.tool()
        self.assertEqual(self.runs(), ["ran", "ran"])

    # MEASURES (function): a changed helper script runs its check again
    # IF RED (2): fix the key; a broken script would keep its old pass
    # SEEN RED: tools/preflight.py: `if named_in(run, path)]` -> `if False]`
    # RUN: python3 tools/test_preflight.py Running.test_a_script_the_command_names_is_part_of_the_key
    def test_a_script_the_command_names_is_part_of_the_key(self):
        self.project(checks=[self.check(run="sh tools/x.sh")])
        self.change()
        self.commit({"tools/x.sh": "echo ran >> ../runs\n"})
        self.tool()
        self.commit({"tools/x.sh": "echo ran >> ../runs\n# changed\n"})
        self.tool()
        self.assertEqual(self.runs(), ["ran", "ran"])

    # MEASURES (function): changing the script a check runs starts that check, whatever its paths say
    # IF RED (2): fix the choice; a broken test file would pass here and first fail on GitHub
    # SEEN RED: tools/preflight.py: `if touched(project.filters(c)) or any(` -> `if touched(project.filters(c)) or False and any(`
    # RUN: python3 tools/test_preflight.py Running.test_a_changed_script_starts_its_check
    def test_a_changed_script_starts_its_check(self):
        self.project(checks=[self.check(run="sh tools/x.sh", paths=["web/**"])])
        self.commit({"tools/other.sh": "true\n"})
        self.tool()
        self.assertEqual(self.runs(), [])
        self.commit({"tools/x.sh": "echo ran >> ../runs\n"})
        self.tool()
        self.assertEqual(self.runs(), ["ran"])

    # MEASURES (function): a browser check runs where the browser is, and is named where it is not
    # IF RED (2): fix the probe; a stranger's first check would fail for a browser they never installed
    # SEEN RED: tools/preflight.py: `return chosen if "/Google Chrome.app/" not in chosen and Path(chosen).exists() else ""` -> `return ""`
    # RUN: python3 tools/test_preflight.py Running.test_a_browser_check_needs_the_browser
    def test_a_browser_check_needs_the_browser(self):
        self.project(checks=[self.check(needs=["chrome-for-testing"])])
        self.change()
        code, out = self.tool(AGENT_CHROME="", AGENT_CHROME_DIR=str(self.tmp / "none"))
        self.assertEqual((code, self.runs()), (0, []), out)
        self.assertIn("not here (no Chrome for Testing", out)
        self.tool(AGENT_CHROME=sys.executable)
        self.assertEqual(self.runs(), ["ran"])

    # MEASURES (function): worktrees with different package lists do not rebuild each other's environment
    # IF RED (1): fix the folder name; two sessions would reinstall in turn
    # SEEN RED: tools/preflight.py: `State(project.root).path.parent / f"venv-{named}"` -> `State(project.root).path.parent / "venv"`
    # RUN: python3 tools/test_preflight.py Running.test_each_package_list_has_its_own_environment
    def test_each_package_list_has_its_own_environment(self):
        where = self.wheel()
        self.project(checks=[self.check()], pip=["planted-dep"])
        self.change()
        self.tool(**where)
        self.commit({"tools/preflight.json": json.dumps({"checks": [self.check()], "pip": ["planted-dep==1.0"]})})
        self.change("three\n")
        self.tool(**where)
        self.assertEqual(len([p for p in (self.app / ".git/preflight").glob("venv-*") if p.is_dir()]), 2)

    OLD_LEASE = "def lease(dev):\n    pass\n"
    LEASE = ("import contextlib, os\ndef mac_busy():\n    return ''\n"
             "@contextlib.contextmanager\ndef hold(devs, task='', wait=0):\n    yield devs\n"
             "def child_env():\n    return {**os.environ, 'PLANTED_HOLDER': '1'}\n")

    # MEASURES (function): an app with an older devlease.py still runs its heavy checks
    # IF RED (3): stop; every heavy check in such an app would end in a crash, and no push could be checked
    # SEEN RED: tools/preflight.py: `if all(hasattr(module, name) for name in ("mac_busy", "hold", "child_env")):` -> `if True:`
    # RUN: python3 tools/test_preflight.py Running.test_an_old_lease_file_is_passed_over
    def test_an_old_lease_file_is_passed_over(self):
        self.project(checks=[self.check(heavy=True)])
        self.write("tools/devlease.py", self.OLD_LEASE)
        self.assertIsNone(P.load_devlease(self.app))
        self.commit()
        self.change()
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, ["ran"]), out)

    # MEASURES (function): a heavy check that asks for the same lease finds it held, and does not wait on itself
    # IF RED (2): pass the lease on; a check that takes its own lease would wait until it timed out
    # SEEN RED: tools/preflight.py: `os.environ.update(lease.child_env())` -> `pass`
    # RUN: python3 tools/test_preflight.py Running.test_a_heavy_check_inherits_the_lease
    def test_a_heavy_check_inherits_the_lease(self):
        self.write("tools/devlease.py", self.LEASE)
        with mock.patch.object(P.sys, "platform", "darwin"):
            with P.heavy_turn(self.app) as why:
                self.assertEqual((why, os.environ.get("PLANTED_HOLDER")), ("", "1"))
        self.assertNotIn("PLANTED_HOLDER", os.environ)

    # MEASURES (function): an app build started by a push check is kept to the Mac's size, like any other
    # IF RED (2): fix it; the checks before a push would start full-size builds on the owner's Mac
    # SEEN RED: tools/preflight.py: `os.environ.update(lease.build_env())` -> `pass`
    # RUN: python3 tools/test_preflight.py Running.test_a_heavy_check_is_sized_to_the_mac
    def test_a_heavy_check_is_sized_to_the_mac(self):
        self.write("tools/devlease.py", self.LEASE + "def build_env():\n    return {**os.environ, 'PLANTED_SIZE': '2'}\n")
        with mock.patch.object(P.sys, "platform", "darwin"):
            with P.heavy_turn(self.app):
                self.assertEqual((P.clean_env().get("PLANTED_SIZE"), os.environ.get("PLANTED_HOLDER")), ("2", "1"))
        self.assertNotIn("PLANTED_SIZE", os.environ)

    # MEASURES (function): a check that says the computer is busy is neither passed nor failed
    # IF RED (2): fix the reading of exit 75; a loaded computer would be told its code is broken
    # SEEN RED: tools/preflight.py: `if not ok and what == f"exit {BUSY}":` -> `if False:`
    # RUN: python3 tools/test_preflight.py Running.test_a_busy_check_is_not_a_failure
    def test_a_busy_check_is_not_a_failure(self):
        self.project(checks=[self.check(run="echo SKIPPED: load 9 is over 8; exit 75"), self.check("build", heavy=True)])
        self.change()
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (75, ["ran"]), out)
        self.assertIn("not run (busy: SKIPPED: load 9 is over 8)", out)
        self.assertEqual(len(P.State(self.app).read()["passed"]), 1)

    # MEASURES (function): a suite that did not run because the computer is busy is not recorded as passed
    # IF RED (3): stop; a test that never ran would count as checked
    # SEEN RED: tools/test_tools.sh: `[ $rc -eq 75 ] && busy=1` -> `true`
    # RUN: python3 tools/test_preflight.py Running.test_a_busy_suite_is_not_a_pass
    def test_a_busy_suite_is_not_a_pass(self):
        script = ROOT / "tools" / "test_tools.sh"
        if not script.is_file():
            print("ok: this repository has no tools/test_tools.sh.")
            return
        self.write("tools/test_tools.sh", script.read_text())
        self.write("tools/test_a.py", "print('SKIPPED: load 9 is over 8')\nraise SystemExit(75)\n")

        def ran(**env):
            r = subprocess.run(["bash", "tools/test_tools.sh"], cwd=self.app, capture_output=True, text=True,
                               env={**self.env, "CI": "", "TOOLS_TESTS_LEAVE_OUT": "", **env}, timeout=60)
            return r.returncode, r.stdout

        self.assertEqual(ran()[0], 75, ran()[1])
        self.assertEqual(ran(CI="1")[0], 1)
        self.write("tools/test_b.py", "raise SystemExit(1)\n")
        self.assertEqual(ran()[0], 1)

    # MEASURES (function): what a passing check skipped is said beside its ok
    # IF RED (2): show the lines; a skipped suite would pass unseen
    # SEEN RED: tools/preflight.py: `if t.strip().startswith("SKIP")):` -> `if False):`
    # RUN: python3 tools/test_preflight.py Running.test_skips_are_shown_beside_ok
    def test_skips_are_shown_beside_ok(self):
        self.project(checks=[self.check(run="echo '  SKIP  test_x.py  no browser'; true")])
        self.change()
        code, out = self.tool()
        self.assertEqual(code, 0, out)
        self.assertIn("      SKIP  test_x.py  no browser", out)

    HANGS = "sleep 60 & echo $! > ../child; wait"

    # MEASURES (function): a check that hangs is stopped with everything it started
    # IF RED (2): fix the stop; processes would be left running on the person's computer
    # SEEN RED: tools/preflight.py: `start_new_session=True)` -> `start_new_session=False)`
    # RUN: python3 tools/test_preflight.py Running.test_a_check_that_hangs_is_stopped_whole
    def test_a_check_that_hangs_is_stopped_whole(self):
        self.project(checks=[self.check(run=self.HANGS, minutes=0.02)])
        self.change()
        code, out = self.tool()
        self.assertEqual(code, 1, out)
        self.assertIn("stopped after", out)
        self.assertTrue(self.gone(int((self.tmp / "child").read_text())), "the check's own process was left running")

    # MEASURES (function): a run cut off from outside leaves nothing running and keeps what had passed
    # IF RED (2): fix the signal handling; a timed-out session would leave builds behind and start over
    # SEEN RED: tools/preflight.py: `        signal.signal(signal.SIGTERM, interrupt)` -> `        pass`
    # RUN: python3 tools/test_preflight.py Running.test_a_stopped_run_stops_its_check_and_keeps_its_passes
    def test_a_stopped_run_stops_its_check_and_keeps_its_passes(self):
        self.project(checks=[self.check("first"), self.check("second", run=self.HANGS)])
        self.change()
        proc = subprocess.Popen([sys.executable, str(TOOL), "--root", str(self.app)], env=self.env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.addCleanup(proc.stdout.close)
        self.addCleanup(proc.kill)
        child = self.tmp / "child"
        for _ in range(200):
            if child.is_file() and child.read_text().strip():
                break
            time.sleep(0.1)
        proc.send_signal(signal.SIGTERM)
        out = proc.communicate(timeout=30)[0]
        self.assertTrue(self.gone(int(child.read_text())), "the check's own process was left running")
        self.assertIn("second", out)
        self.assertIn("stopped", out)
        self.assertEqual(len(P.State(self.app).read()["passed"]), 1)


class MacRunnerSwitch(Planted):
    """A Mac that set up mac-runner builds apps before a push only while it is on."""

    def app_and_unit(self, unit="echo unit >> ../runs"):
        self.project(checks=[self.check(run=unit), self.check("app build", "echo build >> ../runs", heavy=True)])
        return self.change()

    def runner(self, on):
        """What `mac-runner on` and `mac-runner off` leave behind."""
        root = self.tmp / ".mac-runner"
        root.mkdir(exist_ok=True)
        (root / "config.json").write_text("{}")
        (root / "on").touch() if on else (root / "on").unlink(missing_ok=True)

    def recorded(self):
        return len(P.State(self.app).read()["passed"])

    # MEASURES (feature): with the runner off, an app build is left to GitHub by name, and never counts as passed
    # IF RED (3): stop; the owner's Mac builds while switched off, or an unbuilt app reads as checked
    # SEEN RED: tools/preflight.py: `        if left_to_github(check):` -> `        if False:`
    # RUN: python3 tools/test_preflight.py MacRunnerSwitch.test_off_skips_the_build_and_records_no_pass
    def test_off_skips_the_build_and_records_no_pass(self):
        self.app_and_unit()
        self.runner(on=False)
        code, out = self.tool()
        self.assertEqual((code, self.runs(), self.recorded()), (0, ["unit"], 1), out)
        self.assertRegex(out, r"app build +skipped \(heavy build, and mac-runner is off\)")
        self.assertIn("Not built here, because mac-runner is off: app build.", out)
        self.assertIn("GitHub will find any build error", out)
        self.runner(on=True)
        code, out = self.tool()
        self.assertEqual((code, self.runs(), self.recorded()), (0, ["unit", "build"], 2), out)

    # MEASURES (function): a computer that never set up mac-runner builds as before
    # IF RED (3): stop; everyone who copies the template would lose the build before a push
    # SEEN RED: tools/preflight.py: `return (root / "config.json").is_file() and not` -> `return not`
    # RUN: python3 tools/test_preflight.py MacRunnerSwitch.test_a_computer_without_mac_runner_still_builds
    def test_a_computer_without_mac_runner_still_builds(self):
        self.app_and_unit()
        code, out = self.tool()
        self.assertEqual((code, self.runs()), (0, ["unit", "build"]), out)
        self.assertNotIn("mac-runner", out)

    # MEASURES (feature): a push with only the build left goes through and says so, to the hook and the push guard
    # IF RED (3): stop; every push of app code would be held while the runner is off, or go out in silence
    # SEEN RED: tools/preflight.py: `if not left_to_github(c)]` -> `]`
    # RUN: python3 tools/test_preflight.py MacRunnerSwitch.test_off_lets_the_push_go_on_the_light_checks
    def test_off_lets_the_push_go_on_the_light_checks(self):
        head = self.app_and_unit()
        self.runner(on=False)
        with mock.patch.dict(os.environ, {"MAC_RUNNER_ROOT": str(self.tmp / ".mac-runner")}):
            self.assertEqual(P.unproved(self.app, head), ["unit"])
            self.assertEqual(self.tool()[0], 0)
            self.assertEqual(P.unproved(self.app, head), [])
        push = f"refs/heads/work {head} refs/heads/work {'0' * 40}\n"
        code, out = self.tool("--hook", stdin=push)
        self.assertEqual((code, self.runs()), (0, ["unit"]), out)
        self.assertIn("Not built here, because mac-runner is off: app build.", out)

    # MEASURES (function): the runner being off lets no light check off
    # IF RED (3): stop; failing tests would reach GitHub
    # SEEN RED: tools/preflight.py: `return bool(check.get("heavy")) and runner_off()` -> `return runner_off()`
    # RUN: python3 tools/test_preflight.py MacRunnerSwitch.test_off_still_holds_a_push_on_a_failing_light_check
    def test_off_still_holds_a_push_on_a_failing_light_check(self):
        head = self.app_and_unit("echo unit >> ../runs; exit 1")
        self.runner(on=False)
        code, out = self.tool("--hook", stdin=f"refs/heads/work {head} refs/heads/work {'0' * 40}\n")
        self.assertEqual((code, self.runs()), (1, ["unit"]), out)


class Pushing(Planted):
    def pre_push(self, sha, ref="refs/heads/work", local="refs/heads/work"):
        return self.tool("--hook", stdin=f"{local} {sha} {ref} {'0' * 40}\n")

    def ready(self, run="echo ran >> ../runs"):
        self.project(checks=[self.check(run=run)])
        return self.change()

    # MEASURES (feature): a push runs the checks first, and a failing one stops it
    # IF RED (3): stop; unchecked commits would reach GitHub
    # SEEN RED: tools/preflight.py: `            code = run(root)` -> `            code = 0`
    # RUN: python3 tools/test_preflight.py Pushing.test_the_hook_checks_the_commit_being_pushed
    def test_the_hook_checks_the_commit_being_pushed(self):
        head = self.ready("echo ran >> ../runs; exit 1")
        self.assertEqual(self.pre_push(head)[0], 1)
        self.assertEqual(self.runs(), ["ran"])

    # MEASURES (function): a commit other than the one checked out cannot slip through
    # IF RED (3): stop; pushing another branch would skip its checks
    # SEEN RED: tools/preflight.py: `        if commit == resolve(root, "HEAD"):` -> `        if True:`
    # RUN: python3 tools/test_preflight.py Pushing.test_the_hook_refuses_another_unchecked_commit
    def test_the_hook_refuses_another_unchecked_commit(self):
        head = self.ready()
        self.git("checkout", "-q", "main")
        code, out = self.pre_push(head)
        self.assertEqual((code, self.runs()), (1, []), out)
        self.assertIn("has not been checked", out)

    # MEASURES (function): deleting a branch and pushing a tag run nothing
    # IF RED (2): fix the reading of Git's lines; releases and tidying would be refused
    # SEEN RED: tools/preflight.py: `or parts[2].startswith("refs/tags/"):` -> `or False:`
    # RUN: python3 tools/test_preflight.py Pushing.test_the_hook_ignores_deletes_and_tags
    def test_the_hook_ignores_deletes_and_tags(self):
        head = self.ready("exit 1")
        self.git("checkout", "-q", "main")
        self.assertEqual(self.pre_push("0" * 40)[0], 0)
        self.assertEqual(self.pre_push(head, "refs/tags/v1", "refs/tags/v1")[0], 0)

    # MEASURES (feature): a real git push is stopped by the hook, and goes through once the checks pass
    # IF RED (3): stop; the hook would guard nothing
    # SEEN RED: .githooks/pre-push: `exec python3 tools/preflight.py --hook` -> `exit 0`
    # RUN: python3 tools/test_preflight.py Pushing.test_a_real_push_waits_for_the_checks
    def test_a_real_push_waits_for_the_checks(self):
        hook = ROOT / ".githooks" / "pre-push"
        if not hook.is_file():
            print("ok: this repository has no .githooks/pre-push yet (docs/BEFORE-YOU-PUSH.md).")
            return
        self.ready("test \"$(cat app/a.txt)\" = good")
        self.write("tools/preflight.py", TOOL.read_text())
        self.write(".githooks/pre-push", hook.read_text())
        (self.app / ".githooks/pre-push").chmod(0o755)
        self.write(".gitignore", "__pycache__/\n")
        self.commit()
        self.git("init", "-q", "--bare", str(self.tmp / "remote.git"))
        self.git("remote", "add", "origin", str(self.tmp / "remote.git"))
        self.git("config", "core.hooksPath", ".githooks")
        refused = self.git("push", "origin", "work", check=False)
        self.assertNotEqual(refused.returncode, 0, refused.stdout + refused.stderr)
        self.change("good")
        went = self.git("push", "origin", "work", check=False)
        self.assertEqual(went.returncode, 0, went.stdout + went.stderr)

    # MEASURES (feature): unfinished work can be saved to a branch nobody is waiting on, and to no other
    # IF RED (2): fix --park; unfinished work would be refused, or a red run would reach a pull request
    # SEEN RED: tools/preflight.py: `    if found:` -> `    if False:`
    # RUN: python3 tools/test_preflight.py Pushing.test_parking
    def test_parking(self):
        head = self.ready("exit 1")
        (self.tmp / "bin").mkdir()
        gh = self.tmp / "bin" / "gh"
        path = f"{gh.parent}{os.pathsep}{self.env['PATH']}"
        for script, said in (("echo u/1", "has an open pull request (u/1)"),
                             ("echo no login >&2; exit 4", "gh could not say")):
            # `gh pr` is blocked in the cloud, and only this branch's pull requests count.
            gh.write_text(f"""#!/bin/sh\ncase "$*" in api*'.head.ref == "work"'*) ;; *) exit 9 ;; esac\n{script}\n""")
            gh.chmod(0o755)
            code, out = self.tool("--park", PATH=path)
            self.assertEqual(code, 1, out)
            self.assertIn(said, out)
            self.assertNotEqual(self.pre_push(head)[0], 0)
        gh.write_text("#!/bin/sh\n")
        code, out = self.tool("--park", PATH=path)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.pre_push(head)[0], 0)
        self.assertEqual(self.pre_push(head, "refs/heads/main")[0], 1, "parked work reached main")
        self.git("checkout", "-q", "main")
        self.assertIn("Not parked", self.tool("--park", PATH=path)[1])

    # MEASURES (function): main and master are never parked, whatever the manifest calls the base
    # IF RED (3): stop; unfinished work would reach the branch everyone builds from
    # SEEN RED: tools/preflight.py: `if branch in {"main", "master", base_name(project),` -> `if branch in {base_name(project),`
    # RUN: python3 tools/test_preflight.py Pushing.test_main_is_never_parked
    def test_main_is_never_parked(self):
        self.project(checks=[self.check()], base="develop")
        for branch in ("main", "master"):
            self.git("checkout", "-q", "-B", branch)
            self.assertIn(f"{branch} is the branch everyone builds from", self.tool("--park")[1])

    # MEASURES (function): a computer with no python3 can still push, and is told what is missing
    # IF RED (2): fix the hook; a person could not push at all
    # SEEN RED: .githooks/pre-push: `if ! command -v python3 >/dev/null 2>&1; then` -> `if false; then`
    # RUN: python3 tools/test_preflight.py Pushing.test_a_hook_with_no_python_lets_the_push_go
    def test_a_hook_with_no_python_lets_the_push_go(self):
        hook = ROOT / ".githooks" / "pre-push"
        if not hook.is_file():
            print("ok: this repository has no .githooks/pre-push yet (docs/BEFORE-YOU-PUSH.md).")
            return
        self.write("tools/preflight.py", "")
        (self.tmp / "bin").mkdir()
        (self.tmp / "bin" / "git").symlink_to(shutil.which("git"))
        r = subprocess.run(["/bin/sh", str(hook)], cwd=self.app, env={**self.env, "PATH": str(self.tmp / "bin")},
                           capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("python3 is missing", r.stderr)

    # MEASURES (function): a commit the remote's main already has is pushed with nothing run and no rule in the way
    # IF RED (3): stop; after every merge and pull, pushes and new branches would be held
    # SEEN RED: tools/preflight.py: `if not project.manifest or published(project):` -> `if not project.manifest:`
    # RUN: python3 tools/test_preflight.py Pushing.test_the_hook_lets_what_github_already_has_go
    def test_the_hook_lets_what_github_already_has_go(self):
        head = self.ready("echo ran >> ../runs; exit 1")
        self.commit({".github/workflows/new.yml": GOOD})
        merged = self.git("rev-parse", "HEAD").stdout.strip()
        self.git("update-ref", "refs/remotes/origin/main", merged)
        for commit in (merged, head):
            code, out = self.pre_push(commit, "refs/heads/f", "refs/heads/f")
            self.assertEqual((code, self.runs()), (0, []), out)

    # MEASURES (function): output read by `head` ends without a traceback
    # IF RED (1): catch the closed pipe; a session would read a crash where there was none
    # SEEN RED: tools/preflight.py: `except BrokenPipeError:` -> `except ZeroDivisionError:`
    # RUN: python3 tools/test_preflight.py Pushing.test_a_closed_pipe_ends_quietly
    def test_a_closed_pipe_ends_quietly(self):
        self.ready()
        proc = subprocess.Popen([sys.executable, str(TOOL), "--root", str(self.app), "--list"], env=self.env,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        proc.stdout.close()
        errors = proc.communicate(timeout=60)[1]
        self.assertNotIn("BrokenPipeError", errors)


class ThisRepository(unittest.TestCase):
    # MEASURES (function): a suite left out of the local run is run by a check of its own
    # IF RED (2): add the check back; the suite would run nowhere but on GitHub
    # SEEN RED: tools/preflight.json: `"run": "python3 tools/test_web_screen.py"` -> `"run": "true"`
    # RUN: python3 tools/test_preflight.py ThisRepository.test_what_is_left_out_has_its_own_check
    def test_what_is_left_out_has_its_own_check(self):
        if not (ROOT / "tools/preflight.json").is_file():
            print("ok: this app has not set up tools/preflight.json yet (docs/BEFORE-YOU-PUSH.md).")
            return
        runs = [c["run"] for c in json.loads((ROOT / "tools/preflight.json").read_text())["checks"]]
        found = [m[1] or m[2] for run in runs for m in re.finditer(r'TOOLS_TESTS_LEAVE_OUT=(?:"([^"]+)"|(\S+))', run)]
        for left in " ".join(found).split():
            self.assertIn(f"python3 tools/{left}", runs)

    # MEASURES (function): every workflow here has a local check or a reason, and keeps the rules
    # IF RED (2): hold the merge; add the check to tools/preflight.json or fix the workflow's trigger
    # SEEN RED: tools/preflight.py: `checked = {c["workflow"] for c in self.manifest["checks"]}` -> `checked = set()`
    # RUN: python3 tools/test_preflight.py ThisRepository.test_the_workflows_here_keep_the_rules
    def test_the_workflows_here_keep_the_rules(self):
        if not (ROOT / "tools/preflight.json").is_file():
            print("ok: this app has not set up tools/preflight.json yet (docs/BEFORE-YOU-PUSH.md).")
            return
        r = subprocess.run([sys.executable, str(TOOL), "--root", str(ROOT), "--verify"], capture_output=True,
                           text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stdout)

    # MEASURES (function): the push guard judges a push with the same rules the repository runs
    # IF RED (2): copy tools/preflight.py over fleet-plugin/scripts/preflight.py
    # SEEN RED: tools/preflight.py: `BUSY = 75` -> `BUSY = 76`
    # RUN: python3 tools/test_preflight.py ThisRepository.test_the_plugins_copy_is_the_same
    def test_the_plugins_copy_is_the_same(self):
        copy = ROOT / "fleet-plugin/scripts/preflight.py"
        if copy.parent.is_dir():
            self.assertEqual(copy.read_text(), TOOL.read_text())


if __name__ == "__main__":
    unittest.main()
