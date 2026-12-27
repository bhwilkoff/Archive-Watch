# How every app here is built

The shared method. `AGENTS.md` holds what is true of this app alone, and its more specific rule wins. This file is the template's (`bhwilkoff/UniversalAppTemplate`): change it there by pull request, never in an app. A doc or tool named here that this repository lacks is in the template.

## The order of a change

1. **Ask what it does for the person.** Run `learning-orientation-design` before any feature. The owner decides what the app does; propose, don't decide.
2. **Read first:** the design doc, the platform's page in `docs/platforms/` (also `design-system.md` for the look, `shared-data.md` for data two clients read or multiplayer), and every skill the work needs. In Claude Code the fleet plugin names them; load each before the first change. Any other agent finds them in `.claude/skills/README.md` or its skill list. Don't re-derive what a skill holds.
3. **Quote the rule, then build.** If no rule fits or one conflicts, fix the doc first, then the feature.
4. **See it work,** in the environment that ships. Show the command and its output, or a picture.
5. **Finish in the same change:** `PARITY.md`, the docs, one version bump from `AppVersion.xcconfig`, and a commit that quotes the request. End the commit message with `Skills: ` and the ones used; the merge step reads it.
6. **Check before you push:** `python3 tools/preflight.py`, then push. Open the pull request when the work is finished; nothing runs on a branch without one. Do not use GitHub as the compiler, except that with `mac-runner off` app builds are skipped here and GitHub builds them: read that run (`docs/BEFORE-YOU-PUSH.md`).

`feature-shipping-discipline` has the detail. Every round is write, play, publish: values and feedback are written here, the owner plays with it on real devices, and it goes out to others.

## Hard rules in the code

- All network calls go through one shared client, never a view.
- Refresh the JWT before every Worker, Storage, or Edge Function call.
- Links and intents land in one inbox the root reads. Every `appname://item/x` has an `https` twin (`DEEP_LINKS.md`).
- One identity, set with `tools/set_app_identity.py`. No `com.example.appname` ships.
- Native components first. No third-party Swift packages.
- No secret in git, or in cleartext on disk (`tools/test_no_secrets.py`).
- Only what was asked: scoped diffs, no side refactors, no emoji. Comment only a reason the code cannot show.

## When something is broken

Do not iterate on what you cannot observe. Diagnose before a second attempt.

1. Write what you expect to see and what would show the bug, then add the `print`, `console.log`, or `Log.d` (not `os.Logger`).
2. Check each layer alone. The bug is where output first differs from what you expected.
3. If nobody can read the console (a TV, a phone), draw the numbers on the screen.
4. For a picture you cannot see, render a PNG offline and open it (`3d-feature-sim-validation`).
5. Open any screen with the debug launch doors (`APP_START_TAB`, `APP_START_ITEM`), which do nothing in production.
6. Remove one-off diagnostics. Keep recurring ones behind a flag (`APP_PLAYBACK_DIAG=1`).

After three rounds of "still broken," stop fixing and use `3d-feature-debug-loop`.

Files, entitlements, and sync need a real device. Simulators and emulators run only in cloud CI, never on the owner's computer.

## Tests

A test counts once it has been seen to fail for the right reason. Say what a person would notice, and what we would do if it failed; if the answer is nothing, delete it. Existing, compiling, or not crashing is not a result. Hold design and copy to the written rule, never to a saved picture. A failing check blocks merging. How: `docs/TESTING.md`.

## Design

- Work that needs design needs a design skill: `mobile-first-density-design` for any screen, `frontend-design` for a new look, `ten-foot-detail-design` on a TV. Name the one you used. Someone other than the builder opens a picture of each changed screen before the merge; the fleet plugin checks both (`DECISIONS.md` 072 in the template).
- Before you build or restyle anything on a screen, write its row in `docs/SCREENS.md`: who uses it, what they came to do, and how often. What is rarely used goes below the main thing, in the bar, or off the screen. Newcomers shown the picture must see what the screen is mainly for, and tap the right thing for everything else. A plain name or a standard symbol in its usual place is enough: never add explaining text, or enlarge a lesser control, to pass (`DECISIONS.md` 073 and 074 in the template).
- Same features on every platform, each in its own idiom. Rebuild every platform that uses a shared file you touched.
- `PARITY.md` has a row per feature and an honest cell per platform: ⏳ with a note for later, 🚫 with a reason for never, `n/a` when the device cannot. Audit it (`cross-platform-parity-discipline`).
- Past about five views, a platform gets a binding design doc from `docs/templates/`. Where one doc inverts another on purpose, it says so; don't harmonize them. A rule the owner approves for all goes into every platform's doc the same day.
- Colors and type come from the design tokens, never hardcoded. Never edit a generated file. Brand color is for controls; semantic color is for meaning.
- Three weights by two sizes make six levels. Refuse a seventh. Density comes from removing chrome. Test at 375px first; on a TV, focus does the work.
- Icons come from the platform's set. An error haptic comes with a visible error.
- On screen, words are a refusal, a warning, or a fact the person cannot find by looking. *No check yet.*
- No AI-written lists or copy in the product: use data or a human editor. *No check yet.*
- Feeds and MCP are found on the website, never featured in the apps. *No check yet.*
- One spelling locale (`tools/test_us_english.py`).

## Data and unattended work

- Build shared data once and publish it; clients read it. Write `docs/DATA-CONTRACT.md` at the second client. Publish a computed value rather than repeat its algorithm (`docs/platforms/shared-data.md`).
- Workflows: `docs/CI-FLEET.md`. Green did something, red is broken, and nothing destroys work.
- Loops: `docs/AUTONOMOUS-LOOPS.md`. Say "verified" only for what you saw.
- Incidents behind these rules: `docs/ENGINEERING-PROCESS.md`. Harnesses: `docs/DEVICE-HARNESSES.md`.

## What to write down

- `SCRATCHPAD.md`: current state first, corrected before you work if it has drifted; then the two newest entries (state found, work done, state left). Older ones move whole to `docs/SESSION-LOG.md`. Rejected ideas go under "Out of scope."
- `DECISIONS.md`: the rule, then why, then how to apply it. A failure that recurs lands here or in memory, not only in code.
- Memory: a correction or a confirmed choice, with a "Why" line; project state, with a date.
- A value climbs from a reason, to a dated rule, to a check. Each value rule names its check or says "no check yet."
- A lesson other apps need goes to the template in the same session (`docs/PROVENANCE.md`).
- A subagent's summary says what it meant to do. Read its diff.
- When how to build is clear, keep going. Ask only what the owner alone can decide.
