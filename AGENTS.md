# Archive Watch: Agent Project Context

Read `docs/AGENT-RULES.md` before you change anything: it is the method every app shares, and it is edited only in the template. Claude Code loads it with this file; other agents must open it. This file holds only what is true of Archive Watch.

## Why we build

Every feature in this app is built in service of human learning and
growth — not to replace thinking, but to deepen it. At each decision
point, ask: does this design invite the user to engage more fully,
think more critically, or connect more meaningfully? If a feature
makes a person more passive, reconsider it. If it opens a door to
curiosity or collaboration, prioritize it. The goal is never a slick
product — it is a tool that makes someone more human.

## What this app does

**Archive Watch** turns the Internet Archive's public-domain moving-image
collection — feature films, classic TV, newsreels, silent cinema,
animation, ephemeral industrial films — into a cinematheque-style
browsing and viewing experience. Titles are enriched with posters, cast,
synopses and genres from TMDb (Wikidata, Wikimedia Commons, OMDb, TVDb,
LoC as fallbacks) so archival content gets the same visual dignity as a
modern streaming service. Free, no ads, no accounts required.

It began tvOS-first (Decision 006) and is now **live on tvOS, iOS/iPadOS,
macOS, Android phone + Google TV, Fire TV, Roku, and the web at
archivewatch.org** (Decisions 028/047), with webOS/Tizen packages built
and unsubmitted. One catalog, one data plane (`docs/CATALOG-CONTRACT.md`),
native UI per platform — feature parity, not design consistency
(`PARITY.md`). Ship state lives on the fleet page (`fleet.humanshaped.org/#/app/archive-watch`),
not in any doc.

## Repo map

```
ArchiveWatch/ArchiveWatch.xcodeproj   ← ONE universal Apple project (tvOS + iOS + macOS
ArchiveWatch/ArchiveWatch/               targets + Top Shelf + Widgets); Swift 6, SwiftUI,
  App/ Views/ Components/ Models/        SwiftData, AVFoundation, no third-party packages
  Networking/ Services/ Store/ iOS/ macOS/
android/                              ← Kotlin + Compose M3; flavors `google` (Play, Google TV)
                                         and `amazon` (Fire TV, minSdk 23); Media3 player
roku/                                 ← BrightScript / SceneGraph channel 881015
index.html watch.js sw.js tv.js       ← web PWA viewer (site root); TV layer for webOS/Tizen
curate/                               ← the editorial dashboard (featured.json)
pulse/                                ← forwards to the fleet page, which reads ops/pulse.json
tools/                                ← ~300 Python/JS pipeline, audit, submission + test scripts
.github/workflows/                    ← ~48 workflows: catalog enrichment crons, publish-db,
                                         deploy-pages, store builds/submits, pulse, social
docs/                                 ← binding design docs, playbooks, decisions archive
AppVersion.xcconfig                   ← the ONE Apple version number (bump both, every commit)
Secrets.xcconfig                      ← gitignored; TMDb + OpenSubtitles keys
```

`catalog.json` / `catalog.sqlite` live on a GitHub Release, never in git
(Decisions 017/018). Test on **real devices only, never emulators**
(`docs/DEVICE-TESTING.md`; `tools/devlease.py` shares them between sessions).

**Critical conventions** (the load-bearing ones — the skills carry the rest):
- All Archive / TMDb / etc. calls go through the shared clients
  (`Networking/` on Apple, `js/api.js` on web) — never `fetch`/`URLSession`
  directly from a view.
- Version numbers via `AppVersion.xcconfig` only — never the Xcode identity
  panel (creates per-target overrides). Android `versionCode` in
  `android/app/build.gradle.kts`, bumped before every Play upload.
- Never commit secrets, and never leave one in cleartext on disk: values live in GitHub Actions secrets (CI)
  or the login Keychain (a person's Mac), moved only by `tools/secrets.sh` (Decision 186,
  `docs/SECRETS-PLAN.md`). *Check: `tools/test_no_secrets.py`, the pre-commit hook and `secrets-check.yml`.*
  Never regenerate the Roku signing key.
- Every catalog writer is additive and merge-guarded (Decision 020); a
  run that produced nothing goes red, a run that reported someone else's
  condition does not (Decisions 093/107).
- Web: vanilla JS, no build step, mobile-first (`min-width` queries only),
  CSS custom properties in `:root`, no inline styles, error states
  user-visible. Safari pitfall: `body { height: 100dvh; display: flex; …
  overflow: hidden }` + `main { flex: 1; overflow-y: auto; min-height: 0 }`;
  no `viewport-fit=cover`, no `position: fixed` overlays.

## Before you touch a screen

Quote a rule from the platform's design doc:
`docs/tvOS-DESIGN.md` · `docs/iOS-DESIGN.md` · `docs/IPAD-DESIGN.md` ·
`docs/macOS-DESIGN.md` (Part A Creation Studio, Part B app shell) ·
`docs/ANDROID-DESIGN.md` · `docs/TV-DESIGN.md` (Android TV + web-TV) ·
`docs/ROKU-DESIGN.md` · `docs/WEB-DESIGN.md` · `docs/PULSE.md` +
`docs/PULSE-ANALYTICS.md` · `docs/CAPTIONS.md` · `docs/SHAREPLAY.md` ·
`docs/PLAYLIST-SHARING.md`.

`docs/AGENT-NOTES.md` holds the rest of this app's rules, and they bind as if
written here. Read its section before you touch: tvOS focus or navigation;
any color; a store build; any list, sentence, or label the product shows.

## Current state

Read the Current State in `SCRATCHPAD.md` first, then the index in
`DECISIONS.md` before you change what a decision covers (older entries:
`docs/decisions/`; older log: `docs/SESSION-LOG.md`). Keep both small; roll
history out, never summarize it in place. Before a first change to this
repository, read `docs/ENGINEERING-PROCESS.md`. This file stays under 8,000 bytes and repeats nothing from `docs/AGENT-RULES.md` (`tools/test_agent_rules.py`).
