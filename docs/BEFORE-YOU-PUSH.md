# Before you push

In the eight days to December 24, 2026, the ten repositories behind this template had 237 failed
runs on GitHub, about 30 a day, and most of them were things a computer on the desk could have
seen first: code that did not compile, a test that failed, or a rule that was broken. Every one
cost time.

I want a failed run to be rare enough that it gets read. So the rule here is simple.

**Run it here before GitHub runs it.**

## What to run

```bash
python3 tools/preflight.py
```

It looks at what your branch changed, runs the same checks GitHub would run for those files, and
remembers what passed, so that the next run only repeats a check whose files changed. Commit
first, because GitHub tests the commit and not your folder. The first run can take a long time
(on a busy 8 GB Mac, a cold Android app build took 8 to 12 minutes; with Gradle's cache warm, a
real app's Android compile took 19 seconds, its tests took 2 minutes, and three Apple builds
took under 7 minutes), and a run that is cut off keeps what had already passed, so running it
again continues from there.

GitHub tests your commit merged with main, not your commit alone. If main has moved, bring it in
first (`git fetch`, then `git merge origin/main`); the command warns you when it has.

On a Mac that lends itself to GitHub with `mac-runner`, app builds wait for that switch (the
next section). Then push. Open the pull request when the work is finished, since nothing on GitHub runs for a
branch without one.

Two things enforce this, so nobody has to remember it. A Git hook (`.githooks/pre-push`, a small
script Git runs before a push) stops any person or tool, and it is on in your copy once
`git config core.hooksPath .githooks` has run. `tools/new_app.py` runs that for you. The fleet
plugin's push guard does the same for Claude sessions, even in a copy where the hook is off. Run
the command yourself before pushing rather than leaving it to the hook, because a connection to
GitHub can time out while a long build runs inside a push.

## App builds and the Mac runner

If you have set up `mac-runner` (the fleet plugin's way of lending your Mac to your own GitHub
jobs), its switch also decides whether an app build runs on your Mac before a push. I turn it off
when I want the computer to myself, and a fifteen-minute Xcode build is not leaving me alone.

| Your computer | App builds before a push (checks marked `heavy`) | Everything else |
|---|---|---|
| `mac-runner on` | Run here | Runs here |
| `mac-runner off` | Skipped by name, and GitHub finds any build error | Runs here |
| Never set up `mac-runner` | Run here | Runs here |

A skipped build is never written down as passed. It runs if you run the command again with the
switch on while your branch still differs from main in those files; once merged, only GitHub has
built it. The
switch is what you asked for, not whether a job happens to be running. `mac-runner status` says
which way it is set.

Because a skipped build can fail on GitHub, read that run after you push.

Only one build runs on a Mac at a time, and only when the Mac has room, so an app build here may
wait its turn. To build by hand, use `python3 tools/devlease.py build -- <command>`
(`docs/CI-FLEET.md`, "Stay within what this computer and GitHub have").

## What it says, and what to do

| It says | What it means | What to do |
|---|---|---|
| `ok (12 s)` | The check passed. | Nothing. |
| `already passed` | These files passed before. | Nothing. |
| `running` | A check has started. | Wait. |
| `FAIL`, with the last 40 lines | The check failed. | Fix it, commit, and run it again. The fix goes in the same push. |
| `skipped (heavy build, and mac-runner is off)` | You switched the runner off, so no app is built here. | Push; read that run. `mac-runner on` builds here again. |
| `not here (no Java)` | This computer lacks something. | Push; GitHub will run it. Install the tool if it happens often. |
| `GitHub only (...)` | It cannot run on your computer, and why. | Push; read that run. |
| `not run (fix the light checks first)` | A quick check failed, so no build was started. | Fix the quick one. |
| `not run (busy: ...)` | The computer stayed busy, or the check said so (exit code 75). | Run it again later. Nothing was skipped silently. |
| `Commit first` | Files are changed and not committed. | Commit them, or put them away with `git stash`. |
| `warning: not in this commit` | New files GitHub will not see. | Add them, or add them to `.gitignore`. |
| `it changed tracked files` | A check rewrote a file, such as a generator. | Commit the new version if it is right. |
| `The workflows break these rules` | A workflow has no check, or its trigger will waste runs. | Each line says the fix. |

To see what would run without running it, use `--list`. To run every check whatever changed, use
`--all`.

## Unfinished work

Sometimes the work is not done and you still want it off your computer. Park it:

```bash
python3 tools/preflight.py --park
git push
```

Parking asks GitHub (through `gh`, its command-line tool) whether your branch has an open pull
request. If it has none, the commit is marked and may be pushed unchecked. If it has one, or
GitHub cannot be asked, it says no, because a push there runs everything. The main branch is
never parked.

## When you add a workflow

Add its check in the same change, in `tools/preflight.json`:

```json
{"name": "my check", "workflow": "my.yml", "run": "bash tools/my_check.sh", "needs": ["node"]}
```

The files that start the check are read from the workflow itself, so there is nothing to keep in
step. Add `paths` only to narrow it, `heavy` for an app build (and only that, because `mac-runner off`
skips it), `minutes` to change the time limit
(10, or 25 for a heavy one), and `needs` for what a computer must have: `node`, `java`,
`android-sdk`, `mac`, `dotnet` or any other command, `python:<module>`, `chrome-for-testing`, or
`fleet-checkout`. Name a helper script in `run` by its path, so that changing it runs the check,
even when `paths` does not list it.
Python packages the checks need go in a top-level `"pip"` list, and they are installed into one
private environment inside `.git`, so that your own Python stays as it is.

A script that reads `PREFLIGHT_BASE` must have that name in the check's `run`, so that a moved base
runs the check again.

If it truly cannot run on your computer, say why in at least four words:

```json
"github_only": {"apple-tests.yml": "The Apple tests need a simulator."}
```

`python3 tools/preflight.py --verify` checks five rules, and `tools/test_preflight.py` holds them
in CI. Every workflow that a push or pull request starts has a check or a reason. Nothing names a
workflow that is gone. No workflow runs on a push to every branch. A workflow that runs on pull requests and on main
starts for no file on main that it would not start for on the pull request. Every pull request workflow
cancels the run that a newer commit replaced.

A guard that can fail main has to run before the merge. A check that only the deploy runs lets a
change pass its pull request and then break main; a cache-name check in one app did exactly that.
Move such a check into a workflow a pull request starts, and into `tools/preflight.json`.

## Seeing a test fail

Seeing a new test fail happens on your own computer: break the code here, run the test here, and
put the code back. `tools/testproof.py` does that for you from the test's `SEEN RED` line. Never
push a branch that is meant to be red so that GitHub will show it. If only GitHub could run the
proof, report the test as not seen red, and do not push the break.

## What never runs here

No simulator and no emulator, ever, because your computer is where you work. Anything that signs,
uploads, or submits to a store stays on GitHub too.

## When main is red

A failing main branch is everyone's problem, since every new branch starts from it. So while a
workflow's last push run on main failed, the fleet's merge tool (`merge.py`) merges nothing onto
it, except a pull request that passes that same workflow. A newer run that passed clears it,
however it was started. Deleted workflows, and runs more than 30 days old, do not count. When the
pull request fixes a workflow that cannot run on a pull request, such as one that runs only after
a merge, on a schedule, or by hand, name it: `merge.py 12 --fixes "Nightly build"`.

## Starting in an app you already have

The sync brings `tools/preflight.py` and this page. The rest is yours to add, once:

1. Copy `.githooks/pre-push` from the template, keep it executable, and run
   `git config core.hooksPath .githooks`.
2. Ask your agent to write `tools/preflight.json` from your workflows, starting from the
   template's.
3. Run `python3 tools/preflight.py --verify` and fix each line it prints.
4. Run `python3 tools/preflight.py --all` once, to see what this computer can do.

The cost of this is waiting at your desk for something GitHub used to do while you were away, and
I think it is worth it. Be ready to show a push that was stopped, and what you fixed.
