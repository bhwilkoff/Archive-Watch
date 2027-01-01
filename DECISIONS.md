# Archive Watch — Architecture & Technology Decisions

Entries are ordered by date. This file is **append-only** — never
edit or remove past decisions. Platform noted where specific;
unlabeled = both.

## Format

- **Entries 001–015** use the older "Decision / Rationale /
  Alternatives / Trade-offs" format. They stay as-is.
- **Entries 016 onward** use the lead-with-WHY format — see the
  `architectural-decision-log` skill. The new entry template:

  ```
  ## NNN — Short imperative title
  *Date: YYYY-MM-DD*

  One paragraph stating the concrete decision. Lead with WHAT in
  specific terms — the first sentence is the choice.

  **Why**: the constraint, past incident, or alternative-rejected
  that makes this choice make sense.

  **How to apply**: when the next developer encounters this
  decision, what should they do or not do?

  (Optional) **Consequences**: forward-looking implications.
  ```

Each new entry must answer: *"what would the next developer get
wrong if they didn't know this?"* — if the answer is "nothing," the
entry isn't earning its keep.

Invoke `/decision` to log a new entry.

---

## Where entries live

This file is loaded into every session's context, so it holds the
format rules, the complete INDEX of every decision, and only the most
recent entries in full. Older entries are archived VERBATIM — moved,
never edited; append-only binds in the archives too (Decision 092):

- 001–030 → `docs/decisions/DECISIONS-001-030.md`
- 031–060 → `docs/decisions/DECISIONS-031-060.md`
- 061–080 → `docs/decisions/DECISIONS-061-080.md`
- 081–115 → `docs/decisions/DECISIONS-081-115.md`
- 116–122 → `docs/decisions/DECISIONS-116-122.md`
- 123–126 → `docs/decisions/DECISIONS-123-126.md`
- 127–145 → `docs/decisions/DECISIONS-127-145.md`
- 146–160 → `docs/decisions/DECISIONS-146-160.md`
- 161–170 → `docs/decisions/DECISIONS-161-170.md`
- 171–178 → `docs/decisions/DECISIONS-171-178.md`
- 179–185 → `docs/decisions/DECISIONS-179-185.md`
- 186+ → below, in full

Keep this file under ~50 KB: when it grows past that, roll the oldest
full entries into a new archive file and extend the index — never trim,
edit, or summarize an entry in place. (The ceiling was ~120 KB from
2026-08-23 to 2026-09-14; it was lowered because this file is loaded
into every session and the index alone carries every title.)

---

## Index

### 001–030 — `docs/decisions/DECISIONS-001-030.md`

- 001 — Vanilla HTML/CSS/JS for Web
- 002 — Xcode Project at Repository Root
- 003 — Shared Version Config (xcconfig)
- 004 — SwiftUI + @Observable + SwiftData (iOS)
- 005 — Dual-Platform Feature Parity Model
- 006 — tvOS as the primary (only consumer) platform
- 007 — TMDb as primary metadata provider (non-commercial tier)
- 008 — Identifier-chaining enrichment cascade
- 009 — No user accounts; all state local
- 010 — Free App Store release (resolves TMDb commercial question)
- 011 — Hybrid curation: editor's picks + popularity-driven shelves
- 012 — Adult content filter on by default
- 013 — Per-category accent colors
- 014 — Random actions are M1 features
- 015 — tvOS home screen integration: Top Shelf + NSUserActivity + App Intents; skip Apple TV App partner program for v1
- 016 — Canonical TV spine from TVmaze; Archive items map onto it
- 017 — Deliver the catalog as a prebuilt SQLite DB on GitHub Pages
- 018 — Full catalog.json lives in a GitHub Release, not git
- 019 — On-device catalog DB decompression via Apple's Compression framework
- 020 — Catalog-mutating builds must be additive (merge-guarded), never replace
- 021 — Stream Archive video through a custom AVAssetResourceLoaderDelegate
- 022 — Sign in with Apple + CloudKit private DB for cross-Apple-TV sync
- 023 — Frame-extracted covers are hosted on an archive.org item, wired as generated art
- 024 — Cover frames are selected on-device with Apple Vision, not a paid API
- 025 — Color vs B&W is classified from video frames (ffmpeg saturation), stored as `colorMode`
- 026 — External matches are verified against the Archive item's OWN signals
- 027 — Copyright rights audit: hide modern non-PD titles behind a reversible `excluded` flag, confirmed by the Archive's OWN licenseurl
- 028 — Expand to iOS / Web / Android as fully-native apps over the SAME data plane; per-ecosystem sync on the user's own cloud
- 029 — Web viewer data plane: catalog-index + metadata API now; chunked SQLite via Actions-deployed Pages later
- 030 — archivewatch.org is the site root: viewer at /, editorial tool at /curate/

### 031–060 — `docs/decisions/DECISIONS-031-060.md`

- 031 — Stream loader delivers bytes as they arrive and pins the storage node
- 032 — Title-first PD discovery: a metadata-sourced wants list hunted on archive.org
- 033 — Clip Studio: native on-device clip/GIF/fan-edit creation differentiates the phone apps
- 034 — Stream loader fails over across Archive storage nodes
- 035 — Hide orphaned TV-episode duplicates; clear unanchored episode posters
- 036 — TV never appears in Movies; orphan episodes fold into series spines
- 037 — Player title+description overlay that fades with the transport controls
- 038 — "Open in Callsheet" via the callsheet:// URL scheme (iOS only)
- 039 — Subtitles: layered sources, side-loaded as tracks; archive.org ASR first
- 039a — Whisper auto-captioning runs in CI (sharded macOS), not on the owner's Mac
- 040 — Collapse same-film re-uploads into one best card (title + single-imdb anchor + runtime), grafting metadata
- 040a — Extend the dup-merge to multi-imdb attach + no-imdb runtime-corroborated sets
- 041 — archive.org community signals: harvested, used for sort/best-copy, surfaced as vote-floored shelves + pipeline-filtered reviews
- 039b — Whisper auto-captioning ABANDONED; subtitles come from archive.org ASR + OpenSubtitles only
- 042 — macOS "Creation Studio": a Mac-exclusive multi-clip editor, not the iOS app resized
- 043 — Drop archive.org auto-ASR captions; broaden title artifact cleaning
- 044 — Enforce the QC gates EVERY build: auto-apply rights, footprint-gate bogus CC, validate poster liveness, clear orphan auto-subtitle HLS
- 045 — Playable TV episodes are first-class catalog items (materialized in the DB)
- 046 — Backfill rich API metadata into the DB, tiered by use (blob / FTS / join table)
- 047 — Expand to smart TVs via TWO builds, not six; Cast/AirPlay for the closed platforms; Roku deferred
- 048 — A run that never started is not a failure to read; it is a failure to retry
- 049 — The Top Shelf rotates over published pools; personal and editorial rows MERGE
- 050 — Shelf membership that depends on an internal score is COMPUTED in the pipeline, never restated in a client
- 051 — AirPlay hands the RECEIVER a published URL; the resilient loader is a local-only path
- 052 — Trailers are removed as DATA, judged on runtime evidence the catalog already holds
- 053 — First paint comes from the CACHED catalog; the bundled seed is for first launch only
- 054 — On-device subtitles are served by a resource loader; a `file://` HLS master never plays
- 055 — "Already attempted" markers are per-source, or a second source can never run
- 056 — Verification freshness is tiered by visibility; a stale "verified" is invisible
- 057 — A run destroyed in the concurrency queue is retried; a long job may not hold the lock for hours
- 058 — Live captions are transcribed AHEAD of playback by a muted scout, never tapped from playback
- 059 — A caption is never replaced before its words are spoken, or before it can be read
- 060 — The Speech API shipping on a platform is not the model shipping; ask `AssetInventory.status`

### 061–080 — `docs/decisions/DECISIONS-061-080.md`

- 061 — From 27 the SYSTEM captions our films; the app's job is to get out of the way
- 062 — A published subtitle track is checked against what is being said, not trusted
- 063 — Hand captioning to the system only when it actually captions THIS film
- 064 — Mistimed subtitle files are corrected at the SOURCE, which is the only way most platforms get them right
- 065 — Generated subtitles need a track SELECTED and an asset without our resource loader
- 066 — Catalog writers compute without the lock and take it only to merge a delta
- 067 — A film with no subtitles plays on the PLAIN url, because the resilient loader is never offered a generated track
- 068 — On tvOS our caption engine LEADS; the system's generated track is opportunistic
- 069 — The scout's two clocks are platform traps: pin the pitch algorithm, map by rate, guard replays, follow the current player
- 070 — The captioned-HLS wrapper is retired on tvOS; the overlay renders the subtitle file
- 071 — The caption scout is MUTED on tvOS; a volume-0 second player races the main audio render
- 072 — One tvOS pipeline: every title plays through the resilient loader; the engine is the captioner
- 073 — The judge may not condemn a human subtitle file on a sparse transcript, nor nudge one inside its own noise
- 074 — Captions are an ECONOMY: every layer yields to playback on measured evidence, and the glass is the test
- 075 — Controlled experiments over correlation: the LAN remux control, and the instrument that manufactured its own disease
- 076 — Ship gates run under ADVERSE conditions: Release builds, throttled bandwidth, and playback owes the caption engine nothing
- 077 — A film starts within 30 seconds, or falls back to a copy that can (amends 021's no-downgrade rule)
- 078 — Watch history is a durable, union-merged record; progress is merely its most recent line
- 079 — The Quality Program: research-first rebuild of playback, captions, sync, and choice
- 080 — A subtitle file that ends after its film is provably mistimed; that one fact carries the whole detector

### 081–115 — `docs/decisions/DECISIONS-081-115.md`

- 081 — A drift correction may not rewind the captions past the viewer
- 082 — The LocalMediaServer passes every Mac gate and FAILS on the device; Phase 1 does not cut over
- 083 — `excluded` is shared state: a tool that hides items must register its marker, and the reconcile must say when one hasn't
- 084 — Record the EVIDENCE, not just the verdict; a colour reading vetoes a merge only when it is confident
- 085 — A merged-away id forwards to its survivor; a favorite must not vanish because a duplicate was collapsed
- 086 — A shelf that declares itself television may contain television
- 087 — A TV match whose era contradicts the item's OWN collection is cleared
- 088 — A liveness check expires; `posterChecked` gets a visibility-tiered TTL
- 089 — A shared index publishes only what it can prove it did not shrink; a missing asset is an emergency, not a first run
- 090 — An auditor judges each workflow against its OWN cadence, never a fixed window
- 091 — A time budget measures the whole tool, not the phase that happens to carry it
- 092 — DECISIONS.md holds the index + recent entries; older entries archive verbatim
- 093 — A red X is reserved for broken: backstops that published warn, and the auditor never re-alerts a failure that already emailed
- 094 — Fleet hardening: stock index guarded and .zz-only, no unguarded restores, budgets everywhere, the big lock holder split
- 095 — Queue displacement happens at JOB granularity too; the sweeper re-runs only zero-step jobs
- 096 — tvOS stays ENGINE-led: the system's generated captions are proven only on clean audio, and the plain path they require re-imports a measured disease
- 097 — A hero never reshapes its art: fit at the image's OWN aspect over an ambient wash, and Home shows professional posters only
- 098 — SharePlay coordinates by archiveID, listens from launch, and never lets "Watch Together" play alone
- 099 — Downloads are a background URLSession into Application Support; a downloaded film plays as a plain local file, and tvOS gets none
- 100 — A film's other release title is SHOWN, not reconciled; and a store's minSdk is a per-flavor decision
- 101 — The App Store submission is fully API-driven, and AppVersion.xcconfig is the ONE version number
- 102 — Google is Android's sync island and the WEB holds both; a deletion without a tombstone is a resurrection
- 103 — The player is not a tab: full-screen video renders outside the navigation scaffold, and PiP gets no chrome at all
- 104 — A `private` archive.org file is never a playable copy; the guard belongs in the picker, not the sweep
- 105 — The mature-content rule is ONE predicate: the apps' default-off setting and the web index's drop are the same function
- 106 — tvOS 27 loses the audio of a NON-FRAGMENTED mp4; remux to fMP4 and serve as HLS from the existing LocalMediaServer
- 107 — A red X means THIS run could not do its job; an auditor never fails, and a partial success is a warning
- 108 — One dashboard reads every channel; a reader that cannot read says so, and never a zero
- 109 — Store metrics come from the route each store actually offers, and each one's gotcha is written down
- 110 — A release builds in CI and is promoted, never rebuilt; the owner's machine is not a build server
- 111 — Amazon's APIs were one MAPPING away, and "no API" was our claim, not Amazon's
- 112 — Samsung ships US-only on Public Seller; the signing certificate is backed up beside the project
- 113 — The Roku Search feed advertises only what the rights audit KEEPS, never television, and its ids never change
- 114 — A bare CC claim rescues nothing, a 5,000-vote footprint in 1964-77 is a studio film, and a modern id wearing an old year is a wrong match
- 115 — A store's device count is the only place a minSdk regression is visible; the Fire TV build is gated on reaching Fire OS 7

### 116–122 — `docs/decisions/DECISIONS-116-122.md`

- 116 — A data contract is a test, not a docstring; and a client may not crash on a shape
- 117 — Roku's ingestion scores the CHANNEL INDEX, not the file; a withheld asset freezes its last verdict, so fit the poster instead
- 118 — A captioned film streams like any other and draws its cues in the overlay; a whole-film HLS segment ignores every buffer ceiling
- 119 — A television hands over a link as a CODE; the encoder is proven against an independent reference at every version, never against itself
- 120 — Social media is hosted where there is no ingest delay; a platform that could not post FAILS, and archive.org keeps only the video
- 121 — Correction to 119: Roku DOES share playlists, and a decision's closing paragraph outlives the hour it was true for
- 122 — Roku never RECEIVES a shared playlist, and the legacy tier never sends one; both are closed, not deferred

### 123–126 — `docs/decisions/DECISIONS-123-126.md`

- 123 — Pulse replaces the vendor consoles: every store is read by the route it actually offers, and a reading that cannot be trusted is refused rather than written
- 124 — A checked source's synopsis always beats the uploader's, every synopsis carries its provenance, and the client SAYS it
- 125 — Credits with no surviving id are residue unless the cast proves the film; and the same cast dates an upload-dated film
- 126 — A request that must be answered rides its own field; a shared query record served once per bump merges whatever lands on it together

### 127–145 — `docs/decisions/DECISIONS-127-145.md`

- 127 — Watch Together goes public through an ON-DEVICE studio that speaks RTMPS itself: native frameworks, our own publisher, no encoder dependency
- 128 — A public client gets the flow each platform actually offers, not the one we prefer; and a missing credential is a STATE
- 129 — Android runs the SAME Studio with GLES in Core Image's place, and the host sees the PROGRAM because `setVideoSurface` is exclusive
- 130 — A runtime rule is proved on the PRODUCT path or it is not proved; a skip is not a pass, and the instrument is the first suspect
- 131 — Watch Together is THREE named things, each gated by hardware rather than by effort; a device says which it can do and why not the others
- 132 — A broadcast with no camera and no microphone is not Watch Together; the gate is that the HOST can be in the show
- 133 — A control is proved where its value LANDS, not where it is written; a shared type is not a shared code path
- 134 — A production surface owns its show end to end; and a macOS button says what it does at every width
- 135 — A picture is manipulated directly, not through sliders; and an uploader's attribution must not fork a film in two
- 136 — YouTube's quota belongs to the APP, so every read is spent on behalf of every host: slim sign-in, a quota extension, and a stream key that needs no API at all
- 137 — "Public domain by age" follows the calendar, never a literal year
- 138 — You are the show: going live needs the host, and the Studio captures only what a call runs in
- 139 — More Like This is ranked once, in the pipeline, by the people and series films share, and it says why
- 140 — An uploader's word is not enough: a modern or undated title kept only on its archive licence needs independent evidence
- 141 — Android runs from Android 6 (API 23) on every store; the floor is held by lint NewApi and by the bundled Let's Encrypt roots
- 142 — Watch Together is counted from what our servers and Google already see, never from the apps
- 143 — A room carries the host's copy, and every guest plays exactly that file
- 144 — Channels run on one clock: the pipeline publishes the timeline, every client plays it and shows it in local time
- 145 — The IPTV feeds carry everything the apps show, television as series, and a channel never joins a film's last scrap

### 146–160 — `docs/decisions/DECISIONS-146-160.md`

- 146 — The Creation Studio clips any title the apps show; fair use is its rule, not the broadcast tier
- 147 — A film the system can caption plays through the loopback proxy, paced to twice its bitrate
- 148 — Older Apple TVs are served by the tvOS 26 floor, not a second app; the floor is held below 27
- 149 — Propaganda is never recommended and always findable; "true propaganda" is the Nazi state's, on evidence a reader can open
- 150 — A cleared match leaves nothing it filled unless something independent vouches for it
- 151 — A title leaves the catalog on a copyright claim a reader can open; not knowing is not a claim
- 152 — Sourced evidence of a free licence outranks the popularity check
- 153 — A work made with Archive Watch claims Creative Commons or fair use, never public domain
- 154 — The Android floor is a floor, not a ceiling: modern devices get modern features, gated by OS version
- 155 — The iPhone/iPad floor is iOS 18: the XS and XR come back, iOS 26 features are gated, and iOS 12 is the website's job
- 156 — A foreign film URAA restored is never recommended and always findable
- 157 — Pre-1950 renewals are read from the printed Catalog of Copyright Entries
- 158 — A colorized copy is a version of its black-and-white film, never the default
- 159 — An undated upload a reviewer judged modern is hidden until it is identified
- 160 — Every sound is held to the age of its own picture, and the audio clock is the wall clock

### 161–170 — `docs/decisions/DECISIONS-161-170.md`

- 161 — A narrow link is answered with the bitrate before a dropped frame, and a drop ends at the next keyframe it can ask for
- 162 — The Samsung TV floor is 2022 (Tizen 6.5, Chromium 85), held by a polyfill file and a build gate
- 163 — archive.org's own trailer collection outweighs the silent-era guard
- 164 — Roblox is shelved: the films are what it cannot carry well
- 165 — The Play build's floor is Android 7, because Play's automatic protection requires it; Fire TV keeps Android 6
- 166 — A series held in one archive.org item is a series: its files become episodes, `<item>@<token>`, on evidence the item itself gives
- 167 — A whole series filed in one item and matched onto a TVmaze show becomes that show's episodes, placed by title
- 168 — Correction to 167: each file of a whole-series item is judged by its own year; its item answers only for the licence
- 169 — A single-episode upload is placed by its own file name and id, and a person's "never serve this" binds every series
- 170 — A sort is remembered per kind of grid and television starts A–Z; a playlist's place among playlists is synced, and every sync writer carries it

### 171–178 — `docs/decisions/DECISIONS-171-178.md`

- 171 — Top Rated ranks each title by the largest crowd that rated it, against that crowd's own average; every rating names its crowd
- 172 — An identity must fit the file it is on, a fragment is never recommended, and a copyright claim belongs to the film, not the copy
- 173 — The pipeline fails loudly: pipefail everywhere, nothing publishes from a cancelled or failed build, and a publish carries its deletions
- 174 — A cartoon of racist caricature is never recommended and always findable, on a record a reader can open or the title's own tags
- 175 — A complete notice removes a title unless the file contradicts it; the file is read automatically, and a requester's name never reaches the repository
- 176 — The catalog is swapped into place under another name; the release is never without it, and a missing asset is never a first run
- 177 — A checker that can no longer find a known claim refuses to clear anyone, and a hidden series takes its episodes and its uploads with it
- 178 — A series' year comes from evidence about the series, is searched for continually, and is never borrowed from a same-named film

### 179–185 — `docs/decisions/DECISIONS-179-185.md`

- 179 — A printed renewal is read to its chapter and its damaged date, a compilation is judged file by file, and a stored year yields to a later date of the item's own
- 180 — On a TV box the catalog refresh waits, runs at background priority, and is applied off screen
- 181 — A film page carries archive.org's own words about the item from a file the viewer never loads, and its lastmod is the day it changed
- 182 — On the iPhone Duo a push lands in the stack on screen, and sidebar places exist only while there is a sidebar
- 183 — A layout that changes with width keeps its controls: one AnyLayout, never ViewThatFits around a menu
- 184 — Every renewal the law allows is read: a 1964-77 work's renewal counts whenever it was registered
- 185 — The viewer arranges channels and makes one from a playlist; every sync writer carries both, and an audio nudge never moves the player's clock

### 186+ — in full below

- 186 — No stored key for the owner's routes, and no secret in cleartext on disk
- 187 — A catalog writer waits in line, and a scheduled Mac job runs on Intel
- 188 — Workers deploy with one Keychain Cloudflare token (tools/cf.sh), never wrangler login
- 189 — A copyright claim reaches an unmatched copy by name, year and length
- 190 — iPhone and iPad share through one sheet outside the navigation stack, never ShareLink
- 191 — On a Samsung TV the set's Caption switch and Voice Guide drive our subtitles and labels, and both are declared to Seller Office
- 192 — A title is cleaned by rule at every publish, television's files included, and the built catalog is read for what the rules missed
- 193 — A Mac job on Intel installs nothing from Homebrew; unclear playback verdicts are settled on Linux
- 194 — A copy that fails is answered with another copy of the same film, and a copy is the same film only if it is as long
- 195 — An uploader's date is not evidence of age; an early date on an open upload is looked at by a person
- 196 — The automated social program posts to Bluesky and Mastodon only; Instagram, Threads, and YouTube are paused by one list
- 197 — One contact address and one set of site URLs, everywhere a person or a store is told how to reach the app
- 198 — A workflow's run script reads every expression through env, never inline

- 198 — The tvOS sidebar stays Apple's; only launch focus is handed to Home, by a UIKit focus request from a hosting controller around it
- 212 — A television keeps the film ahead on its storage, because its memory cannot

---

## 186 — No stored key for the owner's routes, and no secret in cleartext on disk (owner 2026-11-22)

**Rule**: the take-down Worker routes accept only a GitHub Actions OIDC token for `takedown-check.yml` on `main`
(`worker/src/github-oidc.js`), so `TAKEDOWN_TOKEN` is gone from GitHub, the Worker and the owner's disk. A secret
that has to exist lives in exactly one of two places: a GitHub Actions secret (CI), or the login Keychain as
`archivewatch:NAME` (a person's Mac, read at use time by `tools/keychain.py` and `tools/with_asc.sh`). The only
tool that moves a value is `tools/secrets.sh`, with fixed recipes and names. Nothing tracked may look like a secret
(`tools/test_no_secrets.py`, the `.githooks/pre-commit` hook, `secrets-check.yml`).

**Why**: the owner, 2026-11-22: *"I do not want to set or keep track of keys and passwords for this repo."* and *"You
should do all 4 if possible."* The plaintext copies (`~/.config/archivewatch/*.env`, the Play service account, the
keystores, `tools/asc-credentials.env`) were the ones an agent or a stray backup could read. Ear Drama proved the pattern
first (its Decision 085).

**How to apply**:
- A new owner route names its workflow in `OWNER_WORKFLOWS` and gets a refused-claims control in
  `tools/test_takedown_worker.mjs`; never a new shared token. `INGEST_TOKEN` stays only because Roku's report delivery
  puts it in a URL we do not control.
- A Keychain value goes in through `tools/secrets.sh keychain-import-file NAME FILE`; a tool reads it with
  `tools/keychain.py` and keeps its CI path (an environment variable) first. A `security -i` line holds about 2.6 KB, so
  items are chunked.
- The Play service account is still one file shared with Ear Drama; replacing it with workload identity federation is
  phase 2 and moves both apps together (`docs/SECRETS-PLAN.md`).
- `appstore-build.yml` and `appstore-submit.yml` are untouched on purpose (GitHub has held edits to them); the shell
  scripts they call keep sourcing the runner's own `tools/asc-credentials.env` first.

## 187 — A catalog writer waits in line, and a scheduled Mac job runs on Intel
*Date: 2026-11-25*

Every job in the `catalog-writers` group carries `queue: max`, so GitHub holds up to
100 of them in order instead of keeping one and cancelling the rest
(`check_workflow_gates.py` refuses a writer without it). The scheduled macOS jobs
(Verify playback, Cover generation, Faststart re-verify) run on `macos-15-intel`.
Ubuntu's ffmpeg is installed by `tools/ci_apt.sh`, which retries.

**Why**: the owner, 2026-11-25: *"Why do I still keep getting alerts for failed runs
on GitHub? The verify playback runs sometimes work and sometimes don't."* Ten of 25
Verify playback runs failed on their first attempt and not one ran our code: seven
were Apple-silicon jobs GitHub never placed ("not acquired by Runner of type hosted",
all since 2026-11-02, the same in other projects), three were the publish job
displaced in the queue (Decision 057). `retry_infra_failures.py` healed them, but the
owner is mailed when the first attempt fails. Measured before switching, 217 films on
both chips: 215 identical verdicts, and the two that differed were timeouts against
"all nodes unavailable", a network reading that needs three separate days before it
hides a film. Intel was faster (353 s against 435 s) and started in seconds while the
Apple-silicon job waited five minutes. Cover scores agree within 1 point on 7 of 8.

**How to apply**: `queue` is GitHub's since 2026-05-07 and cannot be combined with
`cancel-in-progress: true`; publish-db keeps that one, because a newer DB build
replaces an older one on purpose. Anything needing the Speech model or the Neural
Engine stays on Apple silicon (`auto-captions`), and so do the store builds. A job
that dispatches itself grows a queue now instead of collapsing into one pending run.
The retry sweeper stays as the backstop.

## 188 — Workers deploy with one Keychain Cloudflare token (tools/cf.sh), never wrangler login (owner 2026-11-30)
*Date: 2026-11-30*

**Rule**: Deploy this repository's Worker with `tools/cf.sh wrangler deploy`, never `wrangler login`. The script hands wrangler the owner's one Cloudflare API token ("Claude Code deploys (humanshaped workers)": the Edit Cloudflare Workers template, the owner's account, All zones, no expiration), kept in the login Keychain as `cloudflare:CLOUDFLARE_API_TOKEN` and shared by every repository on the account. The token moves only through pipes: never echoed, on a command line, or in a file.

**Why**: wrangler's OAuth login expired on 2026-11-30, though its key was in the Keychain, and every deploy stopped at "You are not authenticated." The owner: "The whole reason why we were using the keychain version of the Wrangler login was so that this wouldn't happen again ... I don't wanna have to keep doing this"; then "Can all of my repositories use that token easily?" and "Yes, please do that." Also: "I definitely don't mess around in the creation of workers ... you need to be responsible for creating and deploying workers."

**How to apply**:
- `tools/cf.sh check` says whether the token is active, never showing it; `tools/cf.sh wrangler <command>` runs any wrangler command with it, in the Worker folder (`--dir` for another).
- Agents create and deploy Workers themselves; the owner is never asked to log in or to create a Worker.
- The token covers Workers, not D1: the owner's takedown commands still read D1 through their own wrangler login.
- A new computer: create the token as above, copy it with Cloudflare's own Copy button, then `pbpaste | tools/cf.sh store && pbcopy < /dev/null`.
- Revoking the token stops deploys in every repository at once. A brand-new token can be refused (code 10500) for about a minute.
- Source: UniversalAppTemplate's `tools/cf.sh` and its `secrets-without-bookkeeping` skill (one-time steps).

## 189 — A copyright claim reaches an unmatched copy by name, year and length
*Date: 2026-12-09*

`audit_rights.copyright_siblings` also indexes every copy hidden on a claim a
reader can open under `film_key` (its title without the upload's own words:
"English", "Full Movie", "HD", a trailing number). A copy with the same key, a
year within one and a running time within two minutes carries that claim, unless
the two have different imdbIDs. Decision 172's controls still apply (overrides,
government collections, corroborated free licenses).

**Why**: the owner, 2026-12-09: *"If the uploads for items are not cleared for
the public domain, then they should [not] be available in the app."* Decision 172
passes a claim along by imdbID, and the renewal check asks by title, so an upload
with no match and a messy title escaped both: "Frankenstein English" (1931) was
served beside ten hidden copies. Measured on the live catalog: 13 more uploads
hidden, every one a copy of a claimed film (The Invisible Man, Deadline - U.S.A.,
The Bad Sister). Two of them were Tod Browning's Dracula, cleared by hand as the
Spanish-language Drácula: they run 74 minutes and that film runs about 104.

**How to apply**: before clearing a claim in `copyright_evidence_overrides.json`,
check the file's running time against the film you say it is. The claim lifts by
itself once the film passes the age line: 80 hidden uploads of 1931 films do on
January 1, 2027. A new word uploaders add to titles goes in `_COPY_WORDS`. Test:
`test_copyright_sibling.py`.

## 190 — iPhone and iPad share through one sheet outside the navigation stack, never ShareLink
*Date: 2026-12-10*

Every iOS share button calls the `share` environment action
(`ShareSheet_iOS.swift`). `presentsShareSheet()` sits on each navigation stack,
on a film's own window, and on the two modals with a share button (Clip Studio,
the download sheet), and presents a `UIActivityViewController` in one `.sheet`.

**Why**: the owner, 2026-12-09: *"The share sheet keeps opening and closing very
quickly."* On the iPhone Duo (iOS 27.1) a `ShareLink` sheet closed within a
second anywhere in the Library tab: a playlist's menu, swipe and page, a clip's
menu, a poster, and a film page that held when opened from Home or Browse. The
first explanation, a List row rebuilt under its sheet (Decision 183), was wrong:
logging showed no Library or playlist view evaluated when it closed. Removing
Library's Join a Room button, the one toolbar sheet, changed nothing. Why
`ShareLink` closes there is not known; the replacement held 8 s on all five
playlist routes that had failed.

**How to apply**: never add `ShareLink` to an iOS view. A new modal with a share
button takes `presentsShareSheet()` and `ShareButton`. Test a sheet by asking
whether it is still open seconds later, in the tab a person uses: it passed on
Home. macOS keeps `ShareLink`, which was not seen to fail. Tests:
`AuditUITests.test_45` to `test_48`.

## 191 — On a Samsung TV the set's Caption switch and Voice Guide drive our subtitles and labels, and both are declared to Seller Office
*Date: 2026-12-10*

In the Tizen package, `tv.js` reads `webapis.tvinfo`: the TV's Caption switch
turns our drawn subtitles on (English first) or off until the viewer picks in
Player Options for that film, the Caption Settings (size, colors, opacity, edge,
font) style the cues, a change listener follows the menu mid-film, and
`registerInAppCaptionControl` tells the set the app draws its own captions.
Focusable names that read badly to Voice Guide get an `aria-label`: symbols
around a label ("▶ Play" reads "Play", "♥ Favorited" reads "Favorited,
selected"), the marquee's "Details" (now the film, year, Details), and the
search box. The package adds `autofocus` to Home in the nav rail. Seller Office
App Feature Info declares Caption ("Application UI") and TTS.

**Why**: the owner, 2026-12-10: *"There is NO WAY that we are going to get
approved if we just wait,"* then *"do everything you need to in order to ensure
that we can actually have a build that passes."* Two submissions stalled for
weeks with no defect. Seller Office says an app without Caption and TTS "cannot
be submitted to model groups subject to FCC regulations", and ours declared
neither (only Player). Samsung's TTS guide says the guide reads the focused
element's name and requires an `autofocus` element at launch. The 2022 and
unlicensed 2023 groups never left Submitted on either attempt and were dropped
the same day; the newer groups go first.

**How to apply**: a new TV control whose text starts or ends with a symbol needs
no work, and one with no text needs its own `aria-label` (the labeler never
overwrites one). On webOS and in the browser `tvinfo` is absent and subtitles
keep the page default. Test: `tools/test_tv_accessibility.mjs` (23 cases, the
TV switch on, off and changed mid-film, a viewer's pick, the no-webapis control,
and each label rule). Measured on the S90C (Tizen 9.0): `tvinfo` present, the
caption keys read, the listener registers, Home takes focus at launch.

## 192 — A title is cleaned by rule at every publish, television's files included, and the built catalog is read for what the rules missed
*Date: 2026-12-16*

`tools/uploader_titles.py` removes what an uploader left in a title, on evidence
the item carries: Periscope Film's reel number (its collection), a NASA asset
number (its own id repeats it), the item's own director at the end, shouted
capitals, acronyms cased as words, half a bracket or a pair of quotes. It is the
last step of `sanitize_title`, so every film and every materialized episode meets
it at each publish, whichever of the 31 catalog jobs brought the title in.
`clean_series_titles.py` runs it over `series/*.json` in tv-canonical, after the
builders and before the commit. `audit_served_titles.py` reads the BUILT database
in publish-db and counts ten kinds of leftover, with an example of each. An
unnamed Prelinger reel reads "Prelinger Archives 000714" and is never recommended.

**Why**: the owner, 2026-12-16, on the Public Domain Day page: *"a lot of the
titles ... have uploader artifacts and other data that shouldn't show like that
in the app,"* then: *"make sure we are not just fixing the current database entry
but also solving for them in the future via our pipelines."* Measured: about
2,500 served titles. Films already passed one cleaner; a show's page reads files
no cleaner read; and nothing looked at the result, so a new habit was found by a
viewer.

**How to apply**: never correct a title by hand when a rule can see it
(`title_corrections.json` is for one-offs). A new habit gets a rule with the real
title in `test_uploader_titles.py` and a control beside it that must not change:
"Let Us Be Gay" is why "Us" needs the Navy after it, and Prelinger's "Home Movie:
004389" keeps its number because nothing else tells it apart. The publish summary
is where to look for the next one; it warns and never fails.

## 193 — A Mac job on Intel installs nothing from Homebrew; unclear playback verdicts are settled on Linux
*Date: 2026-12-16*

Verify playback and the faststart re-verify run on `macos-15-intel` without
ffmpeg. They hand on AVFoundation's raw verdict, and the Linux job that applies
it settles the unclear ones with ffprobe, as it already did. Cover generation
needs ffmpeg on the Mac, so it runs on `macos-15` (Apple silicon), with ten
minutes to install it. This amends Decision 187 for that one job.

**Why**: the owner, 2026-12-16: *"What is going on with all of the Verify
Playback failures that take multiple hours to run on GitHub?"* Seven scheduled
runs in a row failed from 2026-12-11 (and cover generation beside them) without
checking a film. GitHub's new Intel image needed ffmpeg installed, Homebrew no
longer offers it ready-made for Intel, and each shard compiled 19 packages for
about 80 minutes before a clash with the image's own Python ended it.

**How to apply**: `check_workflow_gates.py` refuses `brew install` in an Intel
job. Before adding a tool to a Mac job, ask whether the Linux job beside it can
do that part.

## 194 — A copy that fails is answered with another copy of the same film, and a copy is the same film only if it is as long
*Date: 2026-12-16*

When a title will not start, or its picture cannot be decoded, every player plays
another copy at the same place: a lighter file of the same original, then another
upload about as heavy, then the rest, four at most. One that stopped in the middle
gets its own copy back first. What worked is remembered on the device for two weeks.
The rule is `CopyPlan` in Swift and Kotlin, on the same cases. A candidate from
another upload must run within 3% (20 seconds at least) of the copy that failed; on
the title's own item only the same original's files qualify. `bake_fallbacks` asks the
same, and remediate clears what fails it at every publish.

**Why**: the owner, 2026-12-16: *"add to this audit the resiliency of the player ...
choosing a working version of a title if the default version fails to play."* One other
copy was tried, none for an undecodable picture, never another upload. And the copy the
catalog named was often not the film: 765 of 2,509 were the wrong length, because they
were chosen by imdbID alone. La Bohème fell back to a 30-second clip; His Girl Friday
to The Saint's Girl Friday, under its own captions (seen on the Apple TV).

**How to apply**: never offer a copy on an id. Never offer another original on the same
item: it may be the other reel. In a Watch Together room the host's copy stands
(Decision 143) and nothing switches. `AW_FAIL_COPIES=n` (Android `aw_fail_copy`) makes
the first copies fail.

## 195 — An uploader's date is not evidence of age; an early date on an open upload is looked at by a person
*Date: 2026-12-16*

An upload a person has found modern is hidden whatever year it carries
(`shared/editorial/false_dates.json`, one reason each; bucket `false_date_modern`).
`early_date_watch.py` lists, in every publish's summary, the open uploads dated
before 1965 with no IMDb, TMDb or Wikidata identity that nobody has looked at;
`early_dates_seen.json` holds those that were.

**Why**: age is what makes a film public domain in the audit, and the age of an
open upload is whatever its uploader typed. 1,483 such titles were looked at, by
the picture and then the item's own record. 51 were modern: six Disney television
pilots dated 1900, the 2019 film *1917* as "One British Tommy", Nickelback "1900",
*The World at War*, a Scooby-Doo set "1928". The first one was found by
seeing a man in a hooded sweatshirt among the films of the 1920s.

**How to apply**: look at the picture before the words; a frame showed most of
these at once, and a black-and-white frame hid two. A modern work that is truly
free (a 2010 government film dated 1918) gets its year in `year_corrections.json`
instead. Public Domain Day is when a false date does the most harm.

## 196 — The automated social program posts to Bluesky and Mastodon only; Instagram, Threads, and YouTube are paused by one list
*Date: 2026-12-17*

`PAUSED_PLATFORMS` in `tools/social_post.py` names `instagram`, `threads`, and
`youtube`, and an unattended run skips them. Their adapters, credentials,
ledger entries, and metrics reader are untouched, so resuming one is deleting
its name from the list. `--only` still posts to a named platform, so the
switch never blocks a person at the keyboard. With none of Threads, Instagram,
or Facebook active, a run no longer uploads the cards and teaser to a public
host and waits up to ten minutes for them to serve. Facebook was not part of
the decision and is unchanged.

**Why**: the owner, 2026-12-17: "keep Bluesky and Mastodon; stop the automated
Instagram, Threads, and YouTube posting." The record behind it: 187 automated
Bluesky posts in a week drew 13 likes and no replies, while one owner-written
community post (r/classicfilms, September 10) lifted Play listing clicks to 158
against 25 to 50 on an ordinary day, and search through the `/item/` share
pages brought 10,677 clicks in 28 days. The automated posts reached almost no
one, and the owner's attention is better spent on the kinds of post that
worked. Bluesky and Mastodon stay because they are free, can be deleted from
(`social_delete.py`).

**How to apply**: do not add a network to the program, or restore a paused
one, without the owner saying so; the edit is the list, plus the
`docs/SOCIAL-PROGRAM.md` section 0 sentence. Pulse and `social_metrics.py` keep
reading the old posts, so the Instagram, Threads, and YouTube rows go quiet
rather than disappearing. The token refresh step in `social-post.yml` still
keeps the Meta tokens alive on purpose, so a resumed network works the day it
is resumed.

## 197 — One contact address and one set of site URLs, everywhere a person or a store is told how to reach the app
*Date: 2026-12-18*

The contact address is `support@archivewatch.org`, the support URL is
`https://archivewatch.org/support.html`, the privacy policy URL is
`https://archivewatch.org/privacy.html`, and the website is
`https://archivewatch.org`. Store listing sources, the guides that say what to
type into a store console, the web suggestion form's mailto, the Tizen
`config.xml` author, and the contact part of every tool's User-Agent now carry
these and no personal address.

**Why**: the owner, 2026-12-18: "We are trying to get everything synced up
across all of our apps. Why wouldn't we change the app submissions and the
other documentation to match our unified approach?" The public website already
used the support address; the listings and the documentation still named a
personal one.

**How to apply**: a new listing, form, config file, or User-Agent takes the four
values above. Records stay as they were written: session logs, dated replies to
App Review and to Google, user-feedback records, and evidence already
submitted. A line that names which Google or Apple account owns a console, a
Cloud project, or a test device keeps that account's address, because it is a
fact about the account and not a way to reach the app.

## 198 — A workflow's run script reads every expression through env, never inline
*Date: 2026-12-21*

In `social-post.yml`, every `${{ … }}` a `run:` script needs (the chosen
film's title, the slot, `dry_run`, `only`, `probe_media`, the event name and
schedule) is set in the step's `env:` and read in the script as a quoted shell
variable. No expression is written into the script text itself.

**Why**: Actions pastes an expression into the script before bash parses it,
so a value is read as code. On 2026-12-18 (run 50205508587) the title
`"The Edge of Night" - 15 August` turned `git commit -m "Social: posted …"` into
pathspecs; the Bluesky post went out and its ledger entry was never pushed, so
the film could have been chosen again. A title with `$()` or backticks would
have run them. Titles come from archive.org uploaders, so they are not ours to
trust. The lost entry was restored from the run log and the live post.

**How to apply**: in any workflow, pass event inputs, step outputs, and catalog
values to a script through `env:`; `actionlint` does not catch a step output
written inline. The same day, `delete-account.html` was added (sign-in data lives only in the
person's own iCloud or Google Drive; the page says how to delete it on each
platform) and `.wrangler/` was ignored at every depth.

---

## 199 — The tvOS sidebar stays Apple's; only launch focus is handed to Home
*Date: 2026-12-21*

The `.sidebarAdaptable` TabView is hosted in a `UIHostingController`; when its sidebar takes focus at launch without a
press, the controller requests focus for an invisible anchor behind Home for one update, and Home then focuses the hero
(tvOS-DESIGN 2.1a, `RootView.swift`).

**Why**: the sidebar held launch focus about 8 s and we had recorded that as unchangeable. It was unchangeable only for
SwiftUI focus calls: while the sidebar is open the content is not in the focus tree, so there is nothing to name. UIKit
honors a request from an environment that contains the focused item. Found on the sister app Ear Drama first; here the
hero is focused at 3.3 s from process start against 11.1 s.

**How to apply**: do not replace the sidebar or add focus retries for this. Home's default focus target must observe
`launchClaim`. A new tvOS release gets the 5-launch measurement again with `AW_LAUNCH_DIAG=1`, and
`AW_LAUNCH_FOCUS=system` as the control.

*Amended 2026-12-21*: never push onto a tab's path before the host is on screen. Ear Drama's port of this host drew a
launch push over Home; here a cold `archivewatch://item/` left Home's anchor focusable behind Detail and Play waited
12.3 s. Every launch route (`IntentInbox`, `AW_START_ITEM`/`TAB`/`MODE`, `AW_OPEN_COLLECTION`) now waits for
`shellReady`, set by the host's `viewDidAppear`, and Detail has its own anchor (Play at 3.6 to 3.8 s). The host still
forwards the whole environment: the push was the cause, and the app's SwiftData container and objects ride in it.

---

## 200 — Films arriving on January 1 are listed from copyright records, and open on US time
*Date: 2026-12-24*

`archivewatch.org/1931/` lists the films that enter the US public domain on January 1, 2027 (WEB-DESIGN 3.2b). A film is
on it only when TMDb releases it in 1931 **and** its US copyright renewal gives 1931, or Duke Law's or Copyright Lately's
published list names it. The age line in every pipeline tool now turns over at midnight Pacific (`tools/us_date.py`),
not on the runner's UTC clock.

**Why**: TMDb alone dates 1,936 films to 1931, most of them foreign or undocumented, and its year is sometimes the wrong
one (Cimarron is © 1930, The Right of Way opened in 1932). The renewal is a US government record of the year, so a reader
who doubts a film can look it up. And in UTC the new year starts at 5 p.m. Pacific on December 31: a publish that evening
would have released the whole class while it was still under copyright.

**How to apply**:
- Next year, in December: write `shared/editorial/arriving_lists.json` for the new class, run
  `tools/build_arriving.py --year <class> --catalog <fresh catalog>`, and read what it leaves out. Nothing in CI builds it.
- Never put an upload's id in `arriving.json`; it is public. `ready` says only that a copy exists.
- `date.today().year - 95` is wrong in any rights rule. Use `us_today()`.
- On January 1 nothing needs a hand: `publish-db` runs at 12:10 AM Pacific, the rights audit lifts the claims
  (Decision 151), the deploy after it adds Watch now, and `discover-content` asks archive.org for the films without a
  copy, once each and again every 30 days. Rehearsed on 2026-12-24 with the clock moved: all 50 films with a copy opened.
- A hidden film leaves the site, so build the list after a rights pass, not before one: the first list left out the films
  still playing that day. It reads `cce_renewals_by_hand.json` too. Two exceptions are written by hand: a renewal row
  names its `tmdb` film when TMDb dates the release the year after the copyright, and `not_on_tmdb` lists a film TMDb has
  no record of when a copy is in hand. Rehearsed again the same day: all 66 films with a copy opened.

---

## 201 — A 1950 renewal is asked of print and online, and a claim lapses by its entry's own year
*Date: 2026-12-24*

A film of 1950 or 1951 is looked up in the printed Catalog of Copyright Entries as well as the Copyright Office's online
records. A printed claim carries the year its entry gives, and `audit_rights` lifts it by that year, not the upload's.
The 195 candidates left by the 1931 pass were read: 187 are recorded in `cce_renewals_by_hand.json`, 8 are not and stay
in `tools/renewal_candidates.csv` with the reason.

**Why**: the online records begin with renewals filed in 1978, and many 1950 films were renewed in 1977, so they read
as free. An upload's year is often one off the entry's: Ride Him, Bosko is dated 1932 and was published in 1933, so the
upload's year would have released it a year early. A claim stored before this carries no year field; the one printed in
its `via` can only extend it.

**How to apply**:
- A candidate is confirmed only when the entry's title, year, and claimant are that film. Read the page image where the
  text damaged a date or number.
- `term` on a hand-read row is the year the term runs from when it is earlier than the entry's date (a notice year, or a
  foreign first release).
- A wrong match goes in `copyright_evidence_overrides.json`.
- UTC New Year is 4 p.m. Pacific. `tools/us_date.py` holds the line.


---

## 202 — A named list does not outrank the printed entry, and a read entry holds its film
*Date: 2026-12-24*

Arrowsmith, Dr. Jekyll and Mr. Hyde, and Mata Hari left `/1931/`. Their printed entries are 16, 5, and 14 January 1932,
renewed in 1959, so they are held through 2027. `build_arriving.py` drops a list-only film whose renewal entry is the
year after the class, and `audit_rights` holds any film a person's row names (`"tmdb"` in `cce_renewals_by_hand.json`)
for that entry's term, with or without stored claim evidence.

**Why**: the lists date a film by its premiere, and all three opened in December 1931. The claim evidence alone would not
hold a new upload: `corroborate_copyright` asks only about titles past the age line, so a 1931 upload added after January 1
is never asked.

**How to apply**: when a film's own entry gives a later year than its release, read it on the page and add a row with
`tmdb`. Do not delete the film from the named lists; they record what those pages say.

---

## 203 — A title one year below the age line is asked too, and a title card's earlier year wins
*Date: 2026-12-24*

`corroborate_copyright` also asks titles dated one year below the age line (`renewal_below_line`), of print alone. One is
held only when its whole title matches an entry on or after the line, the running time fits, and no same-titled entry
reads earlier. A title-only copy match no longer reaches an upload two
years under the line, so that upload's claim cannot take the 1930 film of the same name. The Royal Family of Broadway and Laughing Gravy (dated 1930, title cards MCMXXXI) are held through 2026.
Nine more dated 1930 stay: registered in 1931, but released in 1930 with MCMXXX cards (Flying Fists' print crops the
line; it has Fiddlesticks' card). Murder! is Hitchcock's, registered in 1930; its match was Murder by the Clock.

**Why**: an upload's year is often one early, so after January 1 a 1931 upload of a 1932 registration was never asked.
A registration date alone would have hidden public-domain films: a notice that gives an earlier year starts the term.

**How to apply**: when an entry holds a film whose title card reads earlier, add its row to
`cce_renewals_by_hand.json` with `term`. Read the card on the upload itself.

---

## 204 — On a TV, what focus changes is read only where it is drawn, and an ANR is judged from the main thread
*Date: 2026-12-24*

Android's ANRs are on televisions: phones recorded none in 28 days, and the sampled devices are mostly 2 GB boxes.
Home held the focused card in its own composition scope, so every step of the remote recomposed all of it; the
ambient backdrop now reads it alone. A cluster's "our line" comes from the main thread's stack only, and Pulse
publishes Play's 28-day user-weighted rate, per build.

**Why**: the first app frame anywhere in a report named a network interceptor on a background thread as the cause of
ANRs whose main thread was idle. The biggest cluster's main thread is idle, so its cause is not in Play's trace.

**How to apply**:
- Read a whole report before naming a cause. `MessageQueue.nativePollOnce` on `main` names none.
- Measure a TV focus change on the box: hold the D-pad (`/system/bin/hid`) on a compiled release build and compare
  `dumpsys gfxinfo` before and after.
- A fix is judged by `userPerceivedAnrRateByBuild` for the build that carries it, against 0.47%.

---

## 205 — A film can be added before its January 1, hidden until then, and a name inside a series title is asked too
*Date: 2026-12-25*

A discovery candidate with `heldForYear` is a film identified on the upload itself: its title card, its length, and its
year. `ingest_candidates` takes its name, year, and `file` from the candidate, not the uploader, and writes the item
`excluded`. `audit_rights --apply` keeps it hidden while that year is under copyright and shows it on the January 1 after.
`check_liveness` probes a held film but never opens it, so it is known to play before its day.
`corroborate_copyright` also reads a film's name inside a cartoon series title ("Betty Boop: Bimbo's Express") or beside a
second name after a dash ("City Streets - Las calles de la ciudad"), when the file is as long as the whole film.

**Why**: "no claim found" shows a title (Decision 151), and a foreign film's restored copyright leaves no renewal to find
(Decision 156), so a 1931 film added in December would have played at once. Waiting for January 1 to add it leaves no
time to check the copy. The second rule: eleven renewed 1931 films were playing because their uploads' titles carry more
than the film's name. Across the catalog it finds 57, all read and right.

**How to apply**: for the next class, queue checked copies with `heldForYear` set to that year. A colorized copy, a copy
with a new score, a trailer, or a film whose own entry gives a later year is never queued.

---

## 206 — A wrong picture is named once for the film, and a poster that does not say the title is looked at
*Date: 2026-12-25*

`image_rejects.json` takes `tmdb:<id>` as well as an upload: it covers every upload of the film and its page under
archivewatch.org/<year>/, and `use` may name the right image. `image:<file>` takes a box set's cover off every film. `tools/image_rejects.py` applies it in `remediate_catalog`
(every publish), `fill_backdrops_tmdb`, and `build_arriving`. TMDb's own record is left alone.

**Why**: a viewer saw Netflix's Daredevil on The Kick-Off! (1931). TMDb's match was right and its only image was wrong,
and that film had no upload here to name. All 398 posters and 304 backdrops on the page, and the art of every 1931
upload, were looked at: 11 were wrong. Three were covers of DVD sets, one was a still from a remake.

**How to apply**: after `build_arriving.py`, run `tools/check_poster_titles.py`. It lists the posters where no word of
the title can be read and TMDb has no votes or language: 21 of 398, with all three wrong ones among them. It removes
nothing, because 18 were right. With `--catalog` it
lists pictures that different films share, which finds box sets. A backdrop has no words, so look at those by eye.

---

## 207 — The Android app names its own stall in the ANR report Google already makes
*Date: 2026-12-25*

While the app is on screen, and for a process's first 30 seconds, `StallWitness` asks the main thread for an answer once a second. After 2 seconds without
one it writes how long the main thread was gone, its processor time, its time queued for one, its page faults, and its
code location into its own thread's NAME, for 30 seconds. Play's ANR report lists every thread, so the next report of
an idle main thread can say what it was doing before. The app stores and sends nothing, and `privacy.html` says so.
`play-release.yml` keeps the Play and Fire TV R8 mappings for 90 days; `tools/stall_name.py` reads a name with it, and Pulse
shows the name on the cluster.

**Why**: the largest cluster (a6de15e9: 30 users in 60 days, builds 69 to 75) shows a main thread that is idle again.
Seen on the Google TV: a real ANR report with an idle main thread carried `AW m31c5q1f42 l0 .../HardwareRenderer/
nSetStopped`, 3.1 s gone waiting for the RenderThread. A crash library would mean an account, a network call, and
telemetry the privacy page rules out. `setProcessStateSummary` is read only by the app itself.

**How to apply**:
- Keep dots and at signs out of the name: the kernel keeps its LAST 15 characters when it has either.
- Large `q`: the box was starved. Large `f`: it was reading storage. Large `l`: the whole process was held.
- Two changes were measured on the Google TV and left out, for no gain: a one-screen `LazyLayoutCacheWindow` on TV Home
  (99th percentile frame 129 to 150 ms with it, 117 to 150 without) and building Home off the main thread (627 ms of
  main-thread time per launch with it, 621 without). Do not add them again without a new measurement.
- Measure with nothing else running on the box. A `dumpsys` loop and uncompiled code gave ANRs that compiled code,
  held the same way, did not give.

---

## 208 — An upload with no year of its own is not given a film's by its title, and a channel program has a length
*Date: 2026-12-25*

`resolve_title` refuses a candidate that states no year, in its `year` field or its title, when a year is asked. A
program of unknown length is not put on a channel, and the file's own length fills a missing runtime however short.
121 visible uploads found modern or another film were added to `false_dates.json`, 4 re-dated.

**Why**: viewer reports. Issue 8's "Man from Snowy River (1920)" was the 1982 film, uploaded with no year. Looking at
the pictures of the 130 visible uploads matched that way showed most were something else, one of them Islamic State
propaganda shown as a 1913 film. Issue 7's 56-second commercial stood on a channel for 50 minutes, and a Roku joining
it late finished at once.

**How to apply**:
- An exact title is not an identity. A silent film uploaded with no year now waits for a source that names the file.
- `early_date_watch.py` cannot see a match that explains the upload's name. Judge those by the picture.

## 209 — A title that is a racial slur is hidden everywhere, whatever kind of film it is
*Date: 2026-12-28*

`remediate_catalog.exclude_slur_titles` hides an item (`excludedReason: slur_title`) when its title, its matched or
original title, or its archive id holds a word from a short list that has no other reading. It runs on every build, so a
new upload is hidden before it is ever published. `shared/editorial/slur_titles.json` `keep` names a title a person
looked at and kept. A title the owner takes down goes in `takedowns.json` as `"case": "owner <date>"`.

**Why**: the owner, 2026-12-28, after a viewer on Android reported a 1904 comedy with a slur in its title: *"do a
thorough search for how this made it through and make sure it doesn't show anywhere."* It had been in the catalog since at
least 2026-06-05, when the index was first committed. Each filter passed it for its own reason: its age made it public
domain; its TMDb match was right; the adult and hate-propaganda rules read for other words; and Decision 174 reads
only cartoons, only for a tag, and this film is live action with none. No rule read a title for a slur.

**How to apply**:
- The list stays short. Words with an innocent reading in the visible catalog are left out and named beside the pattern:
  a raccoon hunt, the word of the time on films by and about Black Americans.
- Alternate titles are not read: a film can have been published abroad under a slur and not be that film's title.
- Episode titles are read too, in `takedown_lib.hidden_by_title`. None matched on 2026-12-28.
- Racist films without a slur in the title are Decision 210's.

## 210 — A film whose whole premise is racist is hidden everywhere; The Birth of a Nation is found by its title and by nothing else
*Date: 2026-12-28*

`remediate_catalog.exclude_racist_films` hides an item (`excludedReason: racist_film`, with its evidence) named in
`shared/editorial/racist_caricature.json`: a sourced list by title and year, on any kind of film; a character's series;
or a cartoon's own clear tag. It runs on every build, so the next upload of the same film is hidden before it is
published, and a line taken out brings its title back. A title under `search_only` gets `searchOnly` and `noRecommend`.

**Why**: the owner, 2026-12-28: *"You should hide all racist movies from the app. Birth of a Nation can continue to be
searchable (but never recommended or surfaced via anything other than direct search), but none of these others seem to
be providing even 'historical' value so they should be eliminated from Archive Watch."* This replaces Decision 174's
"always findable". `noRecommend` was not enough for the second half: Browse, person pages, collections, the A to Z
pages, the sitemap and the playlists never read it.

**How to apply**:
- A search-only film is written that way in the DATA (`build_sqlite.search_only_row`): no director, genre, theme,
  studio, list or name in the search text, and the type `tv-episode`, which no grid shows and a plain search does. The
  apps already on people's devices obey it with no release. The cost: an Android phone files it under Episodes in
  the results. `searchOnly` in the web index holds its real type.
- A new surface that lists films must read `searchOnly`. `tools/test_search_only.py` asks each one that exists.
- An episode is not a catalog item. In a cartoon collection's spine it is judged by the same rule and leaves the spine
  (`takedown_lib.hidden_by_title`): six Bosko shorts were live as episodes of "Early WB Cartoons".
- A cartoon is also judged by the name of the file it plays. Four uploads with harmless titles played a hidden short.
- The Mac Creation Studio reads `clips.sqlite` and `subtitle.sqlite`, not the catalog, and both only grow. A hidden
  film leaves them through `withhold_index_rows.py`, before the publish guard takes its baseline.
- A weak tag (racism, blackface, ethnic stereotype) still only stops a cartoon being recommended: it also sits on
  cartoons with one bad scene. Live action is never judged by a tag, because the same tags sit on films about racism.
- Add a title with a source that describes the film, never on its title alone. "All This and Rabbit Stew" is also an
  unrelated 1950 cartoon.
- Films with one blackface or stereotyped scene, yellow-peril serials, wartime newsreels, Nazi antisemitic films, and
  the Bosko shorts are Decision 211's.

## 211 — The borderline films are hidden too, by name: the owner's list, not a wider rule
*Date: 2026-12-28*

The owner was shown every visible film that Decision 210 left open and hid all of them. They are the
`owner-2026-12-28` list in `racist_caricature.json`: films with a blackface or stereotyped scene (The Jazz Singer, Seven
Chances, The Play House), the Fu Manchu films and series, Shadow of Chinatown and its chapters, six Nazi propaganda
films, and cartoons. Wartime reels with a slur in the title are caught by the title rule (Decision 209), which now reads
two more words. The Bosko series stays hidden.

**Why**: the owner, 2026-12-28: *"You can go ahead and hide all of the borderline films and bosko cartoons. We have plenty
of great content and we don't need to provide further traction for these racist films."* For the films it names, this
replaces Decision 149's "always findable".

**How to apply**:
- The list is names and years. It does not say that every film with such a scene goes: a tag or a scene is not enough,
  and a borderline film he has not been shown goes to him first.
- A common title ("Behind the Scenes", "The Late Lamented") is listed by its archive id, so no other film goes with it.
- "<listed title>: ..." in the same year is a chapter of it. An episode titled with a film's name and year is that film
  in any show; Our Gang lost two of 84 this way, and Superman one.
- A series hidden for this reason takes its episodes with it (`takedown_lib.hidden_series_slugs`), out of the Mac's two
  indexes too. Those hold every upload, so an item hidden first for another reason is judged again there.
- "Jap" is read in titles only, and never as "JAP", which uploaders write for the country.
- **Three he kept.** Shown Broken Blossoms (1919), The Kid from Borneo (1933), and Our Gang's 1934 laundry short
  (`our-gang-collection@e46`), the owner answered, 2026-12-28: *"You can keep these three."* They stay visible, with no
  limit on recommending them. Do not add them to a list or widen a rule to reach them. *Check:
  `tools/test_racist_caricature.py`.*

## 212 — A television keeps the film ahead on its storage, because its memory cannot
*Date: 2026-12-28*

On Fire TV and Google TV, `FilmBank` saves the film ahead of the viewer to the cache folder over its own connection, up to
1 GB, and the player reads it from there. It keeps 48 MB ahead at the start and 4 bytes more for each one watched, so a
film that is opened and left costs archive.org little. With under about 850 MB free it is off, and memory holds all it is
allowed. The file is deleted while it is open, so the space comes back even when the app is killed.

**Why**: a viewer on a 4K Fire Stick, 2026-12-28: *"after a while ... the film/programme starts buffering every 15 seconds
or so ... even if I go for 360p."* The app held at most two minutes. When archive.org sends less than the film needs for
longer than that, the picture stops, and after a stop it went on with 5 s in hand, so it stopped again: in a model of the
shipped settings, a 0.8 Mbps film on a connection that fell to 0.5 stopped 55 times in 25 minutes, 14 s apart. Two smaller
faults were in the same code. Thirty seconds of watched film counted against the memory cap, so with a 48 MB cap a 10 Mbps
film had 8 s ahead. And the player stopped reading for 70 s at a time, archive.org drops an idle connection, and the 60 s
timeout was longer than the 50 s left. On a virtual television with a stick's memory, and a line that fell to 0.6 of the
film's rate for ten minutes, the live app stopped 24 to 29 times, about 20 s apart, and this one never did
(`docs/TV-LAB.md`). **It has not been seen on the viewer's stick, or on any real one.**

**How to apply**:
- Never raise the memory cap to buy time: that is the crash of Play cluster c4b5f96e. Time comes from the storage.
- Memory settings live in `PlaybackBuffer`, and its test runs Media3's own load control. *Check: `PlaybackBufferTest`.*
- The bank hangs up when it has enough, and never holds an unread connection. A drop resumes from the exact byte, and the
  player hears of it only with nothing left to play. *Check: `FilmBankTest`, which plays the report against a fake archive.org.*
- The saved film is a head start, not a cure: one that is slow from the first minute still stops in the end (after 13
  minutes in the lab).
- Saving the viewer's place never closes the app: with no space left the place is lost and the film goes on.
- No lower quality on its own, and no giving up on a slow connection: a slow one is better finished.
- Phones keep their buffer in memory, because they may be on mobile data. They get the 12 s timeout, the shorter tail and
  the 15 s after a stop.
- Not here: finding another storage node when one fails (Apple has it), and films saved to watch later, which is the
  owner's call.
- In logcat, `AWPLAY waiting at` says what was in memory and on storage at each stop.

## 213 — GitHub sends the Fire TV build to Amazon, from the same release Play got
*Date: 2026-12-29*

`amazon-release.yml` uploads the APK that a Play release run built, and submits it for review. It builds nothing, runs
only when it is dispatched, and with no inputs only asks Amazon whether the key still works.

**Why**: the owner, 2026-12-29, asked whether GitHub or he should send it: *"GitHub sends it."* Decision 110 took building
off the Mac, and the Amazon upload was the one release step still there, so a Fire TV fix waited for a person at that
machine. GitHub already held the same key for Pulse.

**How to apply**:
- `gh workflow run amazon-release.yml -f step=submit -f run=<Play release run> -f notes="..."`. `step=upload` leaves the
  edit open in the console instead. The APK is kept for 30 days.
- It takes only a finished `play-release.yml` run from `main`, and `tools/submit-amazon.py` still refuses a build that
  would lose Fire TV devices (Decision 115). *Check: both stop the run.*
- Never on a schedule or a push: sending to a store stays something a person asked for.
- `tools/submit-amazon.py` still works from the Mac, with the key in its Keychain.

---

## 214 — A Prelinger reel does not wear a modern release's identity
*Date: 2026-12-31*

`remediate_catalog.prelinger_modern_match` clears a TMDb or OMDb match dated 1990 or later on a Prelinger item, and the
year it supplied. A year a person set, or one the title or id states, stays. *Check:
`tools/test_prelinger_modern_match.py`.*

**Why**: a viewer, 2026-12-28: a soap-commercial reel was billed as Radiohead's 1998 video and ranked first for the
1990s. Run on the published catalog, 22 reels carried a release from 1998 to 2025.

**How to apply**: ten uploads found dated decades before what they show are in `false_dates.json`. A compilation
filed under its first year is judged by its last.

---

## 215 — A commercial from 1978 or later is hidden, like anything else that new
*Date: 2026-12-31*

`audit_rights.COMMERCIAL_MODERN` is `MODERN` (1978), not 1995. A government collection's reel stays. *Check:
`tools/test_audit_rights.py`.*

**Why**: the owner, 2026-12-31, shown 251 visible commercials dated 1978 or later, chose "Hide 1978 on", after a viewer
reported commercials filed as a 1990s film.

**How to apply**: an advertisement has no cutoff of its own. This replaces the 1995 line set with Decision 027.

---

## 216 — A 1964-77 copy is hidden only on a record of protection; being foreign-made is not one
*Date: 2026-12-31*

31 copied or ripped features and 19 whole-series uploads are in `takedowns.json`, each with its ground: a copyright
notice read on the film's own titles; a Copyright Office notice of intent to enforce a restored copyright
(record type `gatt_notices_of_intent_to_enforce_a_copyright`); a renewal; or a registration that names the work's own
year. A first draft also hid about 80 uploads for being British or otherwise foreign. None of those is hidden without
a record. *No check yet.*

**Why**: the owner, 2026-12-31: *"We are working off of evidence. Without evidence of their protected status, they can
stay... if we need more in order to prove the foreign films, let's do that rather than filtering them out without
evidence."*

**How to apply**:
- A title that shares a name with a record is not that work. Check the year and the owner named on it.
- British series renewals are filed per episode, under the producer. Search them that way.
- To restore a title, delete its line.

---

## 217 — A foreign film with an enforcement notice that names its director is hidden
*Date: 2026-12-31*

`corroborate_copyright` reads the Copyright Office's notices of intent to enforce a restored copyright, for titles
already marked as restored abroad. A notice counts when its title is the film's (shown, original, or canonical) and it
names the film's director. 236 films matched, Rashomon, The Third Man, and Breathless among them. Check:
`tools/test_copyright_evidence.py`.

**Why**: Decision 156 kept these findable because protection was never verified. The owner, 2026-12-31, chose to hide
the 236 whose notice names the director.

**How to apply**:
- A notice prints no year and no medium, so a title match alone is not evidence. 809 title-only matches stay.
- A title with no notice stays, never recommended, as before.
- A wrong match goes in `copyright_evidence_overrides.json`.
