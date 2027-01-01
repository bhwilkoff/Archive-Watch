# Archive Watch — Session Log (archive)

### 2026-12-28 — The borderline films are hidden too
**Found**: films with one racist scene, yellow-peril serials, wartime reels and Nazi antisemitic films were left for the
owner, who hid them all. **Done**: Decision 211, 132 uploads, the 1956 Fu Manchu series, and 4 episodes inside three
other shows. **Left**: the starter list inside the apps (`seed.sqlite`) was cut 2026-12-17 and still holds some of them;
recut it with `tools/seed_from_live.py` at the next release. Three more films he was shown afterward stay
visible at his word (Decision 211).

### 2026-12-28 — Racist films hidden; The Birth of a Nation by title search only
**Found**: 66 racist caricature cartoons were still findable (Decision 174), about 50 copies had escaped the rule, and six live-action
shorts had no rule at all. The Mac clip index still held films the catalog hides. **Done**: Decision 210
(`exclude_racist_films`, `searchOnly`, `withhold_index_rows.py`), with `test_racist_caricature.py` and
`test_search_only.py` seen to fail first. **Left**: nothing; the
borderline films are the entry above.

### 2026-12-28 — A film with a slur in its title, reported by a viewer
**Found**: a 1904 comedy visible on every platform since at least June 5, never featured, scheduled, or posted. **Done**: taken
down by `takedowns.json`; `exclude_slur_titles` hides that kind of title on every build (Decision 209,
`tools/test_slur_titles.py`). Of 50,644 visible titles it was the only one with that word. **Left**: nothing; see Decision 210.

### 2026-12-25 — Viewer reports 7 and 8

- Asked: find what is wrong with Roku reports 7 (Coke_Commercial) and 8 (TheManFromSnowyRiver_201708) and fix
  the cause for every title.
- 8: the upload is the 1982 film, matched by title to the lost 1920 one. Hidden, with 120 other modern or wrong
  uploads; 4 re-dated; title matches now need a stated year (Decision 208). The 30-minute stop was not reproduced.
- 7: the file plays to its end on Roku 1.0.77 (Kitchen 2 XD). It had no runtime, so its channel slot was 50
  minutes and a late join finished at once. Fixed in the pool builder. Which of these the viewer met is unknown.
- Open: neither issue has a reply. Silent-era uploads matched by other routes were judged by one frame each.

### 2026-12-25 — 1931 films for Public Domain Day

Asked to get as many 1931 films as possible for January 1, 2027. Decision 205.
- A reference list of 4,143 films (IMDb, TMDb, Wikidata, Wikipedia, US renewals) was searched on archive.org by title,
  other-language title, year, and director. Frames of about 1,040 uploads were read for the title card, cast, length,
  color, and later cards. 137 films are queued with `heldForYear: 1931`: hidden now, open on January 1.
- Eleven renewed 1931 films were playing because their titles carry a series name or a second language;
  `corroborate_copyright` now reads the film's name inside them (57 across the catalog).
- Wrong files and matches cleared: a serial chapter filed as The Front Page, a Frankenstein digest, a disc of shorts
  filed as The Stolen Jools, and matches on Svengali, Air Tight, and The Threepenny Opera.
- A viewer saw a Daredevil poster on The Kick-Off!. Every 1931 picture was looked at and 11 fixed (Decision 206). Thirteen
  queued copies came out: channel marks, or a modern logo or restoration notice at the start or end that the first reading missed.
- The page lists 456 films, 139 with a copy that opens on January 1 (it had 446 and 68). `build_arriving` had asked TMDb for
  films by popularity, which loses some between pages; it now asks by date and stops if any are missing.
- Tables: `~/.humanshaped/research/1931-films/` (reference list, every decision with its reason, still missing).
**Next**: after January 1 at 1 AM Mountain, check that the held films play. Uncertain copies are in `uncertain.csv`.

### 2026-12-25 — Android ANRs again: no fix proven, and a witness for the next release

- Asked: *"research the crashes and anr rate on Android"*. Play, 28 days to Dec 23: ANR 1.25% (limit 0.47%), crashes
  0.13% (limit 1.09%). 39 issues, 53 reports read; one ANR was on a phone (Lenovo K13 Note, build 74), the rest on TVs.
- Ships with the next Android version (above 75): `StallWitness` (Decision 207). Decision 204's Home change waits there too.
- Tried on the Google TV and left out, no gain: rows built ahead, and Home built off the main thread.
- Open: why the main thread is gone in cluster a6de15e9. Read the thread named `AW m...` in the first reports of that
  build with `tools/stall_name.py` and the run's `r8-mapping` artifact.

### 2026-12-24 — Android TV ANRs

- Asked: find the real causes of the 1.3% user-perceived ANR rate and fix them. Data: Play's 35 ANR clusters,
  48 sampled reports. TV only; most of the window is builds 69 to 73.
- Play's 28-day rate fell from 1.58% (Dec 17) to 1.25% (Dec 23); build 74 reads 0.63%, build 75 too little data.
- Fixed, ships with the next Android version: TV Home no longer recomposes whole on each remote step
  (Decision 204). Fixed now: Pulse names a cluster from the main thread and publishes the rate per build.
- Open: the largest cluster's main thread is idle. Catalog download and inflate can still run under a viewer
  (in 4 sampled reports, all build 73). `pairip` license check (1 report) is Play's automatic protection.

### 2026-12-24 — A page for the films arriving January 1

- Owner: *"make an archive Watch Page on the site that highlights all of the incoming movies and lets you click through
  them to see their details with messaging that the movies will come available on the first"*.
- `archivewatch.org/1931/`: 432 films, each with a page, searchable there and in the viewer's Search. 50 have a copy
  both playback checks have passed; nothing links to a copy before January 1 (WEB-DESIGN §3.2b, Decision 200).
- The age line in the pipeline turned over on UTC, which would have opened 1931 on the evening of December 31. It
  follows US time now, and `publish-db` and `discover-content` each run once just after midnight Pacific on January 1.
- **On January 1**: check that `/1931/frankenstein/` has Watch now and that it plays.

Older entries: `docs/SESSION-LOG.md` (verbatim, back to 2026-04-17).

### 2026-12-21 — Social ledger commit, account deletion page, and the wrangler cache

Asked to fix four documented defects (the fleet's list). Found: the social ledger commit put the film title into
the shell script, the fleet listed no deletion page, and `.wrangler/cache` was tracked. Decision 198.
- `social-post.yml` reads every expression through `env:`. Reproduced locally: a title with `$()` and backticks
  ran both under the old form; one with an unbalanced quote exited 2. The only lost entry in the last 100 runs,
  "The Edge of Night" - 15 August on Bluesky (2026-12-18), is back in `social/posted.json`.
- `delete-account.html`, linked from Support and Privacy. Sign-in stores the Library only in the person's
  iCloud or Google Drive; Delete Account on Apple devices purges it, Drive's Manage apps deletes the Android file.
- `docs/app-store-rights-evidence.html` keeps its address: it is the evidence submitted to App Review
  (Decision 197 keeps those as written).
**Next**: the fleet's manifest needs a `delete_account` page and `deletion.page` once this is live.

### 2026-12-17 — The Roku and web audits (E1, E2 of the design audit)

Owner: "let's make sure all of these design, interface, and database updates are making an impact on the Roku
app as well ... After the Roku audit should come a full web app audit." Log: `docs/DESIGN-AUDIT-2026-12.md`.
- Roku 1.0.83 is uploaded and passes both analyses; the Schedule dialog (release notes in) waits for the owner's
  three certifications and Submit. Roku's holiday blackout: the earliest publish is January 5, 2027, 5 PM PT.
- The web is live with the audit: filters with counts, A to Z, collections, a show's Play, Public Domain Day by
  year, Cartoon Mode's children's rule, another copy when one fails, and `web-tests.yml`.
- Data, all apps: 139 modern uploads under an old film's date hidden (two Nazi clips, one pornographic), 62 wrong
  matches cleared, thirty hateful archive.org reviews refused by `comment_fit._HATE`, casts in TMDb's billing.
- Apple approved 1.52.23 on iPhone, iPad and Apple TV; the Mac was still waiting.
**Next**: the owner's Submit on Roku; January 1 below. support.html covers every platform since 2026-12-17.

### 2026-12-17 — The design audit of Apple TV, iPhone, iPad, Mac and Android, submitted as 1.52.23

Owner: "a full design audit of the surfaces on the Apple TV, iPhone/iPad, and Android app versions", then
"Yes, submit all apps that are ready and delete the test playlist." Plan and tick log: `docs/DESIGN-AUDIT-2026-12.md`.
- Submitted 2026-12-17: App Store 1.52.23 (2250) on iPhone/iPad, Apple TV and Mac (waiting for review); Play
  versionCode 75 promoted to production; Amazon versionCode 75 committed to review. Read live state from Pulse.
- Release builds tried first: Fire TV (CI's own APK) and Pixel (same code, upload key) opened and played a film.
- "Phone Glass Test" was a 2026-09-14 test import; it is off the account (iPad and Apple TV list the owner's five).
**Next**: E1, the Roku audit; then E2, the web audit. January 1 work is the entry below.

### 2026-12-09 — John Howard's eighth email, and early uploads of 1931 films

Owner: *"Build the fixes for John's requests that align with our work on the app,
draft the email response, and work on the notification language"*, then *"push the
new releases to every platform that needs them."* Version 1.49.0.
- iPhone: Animation lists open Cartoon Mode; a finished download has Save or Share
  File (Mac: Save a Copy…); the channel menu says "Commercial Breaks".
- Web: a one-season show no longer wears the last show's season chips; Public Domain
  Day (web Home, Top Shelf) is year - 96, as the apps have it (it showed 1931 early).
- Decision 189: 13 uploads of claimed films hidden, two of them Dracula (1931).
- 1.49.1 (2204) replaces 1.49.0 in Apple's queue: every iPhone share sheet stays open
  (Decision 190). Owner, 2026-12-10: stop using the iPhone Duo to test.
- 2026-12-10: Fire TV vc74 smoke-tested on the Fire TV (Home, Detail, play) and
  committed to Amazon review. Roku 1.0.82 uploaded: static analysis warnings only,
  App Behavior Analysis 4/4 pass; Schedule dialog left open with notes for the owner.
**Next, for January 1** (Duke's list: cspd.law.duke.edu/publicdomainday/2027):
ingest the missing 1931 films hidden; a release run at 1 a.m. Mountain (the nightly
audit runs on UTC and could release on December 31); the Public Domain Day page;
on-device reminders. The owner edits docs/PUBLIC-DOMAIN-DAY-COPY.md first; App Store
event by 2026-12-14, app updates by 2026-12-16. John's mixed-playlist channel: after
January. The reply to John is a Gmail draft.

### 2026-11-30 — Workers deploy with the Keychain's Cloudflare token

Found wrangler's login expired. Added `tools/cf.sh`, which hands wrangler the owner's shared Cloudflare API token from the Keychain (`cloudflare:CLOUDFLARE_API_TOKEN`); checked with `tools/cf.sh wrangler whoami` (signed in, read-only, nothing deployed). Deploy with `tools/cf.sh wrangler deploy`. Why and how: DECISIONS 188. Left: nothing for the owner to do.

### 2026-11-21 — John Howard's seventh email: Cartoon Mode, reports, channels, Audio Sync

Owner: *"Please go through and improve the things that are reasonable (or that
need fixing)"*, then approved arranging channels, playlist channels and (native
only) an audio nudge. Apple 1.48.2 is IN REVIEW (iOS, tvOS, macOS); 1.48.3
(tvOS Audio Sync) is committed and waits for 1.48.2's approval before submit.
- Cartoon Mode: whole-word shelf matching ("race" in "contraception") and no
  sex-education subjects; that film is in mature.json. "Something wrong" opens
  report.html (email or GitHub) on every platform.
- Channels: Arrange (all platforms but Roku), Create > Plays a playlist, iOS
  Commercial Breaks in words (Decision 185). Device-tested on the iPhone 12,
  Pixel 8a, Google TV.
- Audio Sync on tvOS and Android, measured both ways with a control at 0.
- Also: publish-db was red 2026-11-18/19 on a listed synopsis (fixed 11-19);
  test_web.sh had reported crashed tests as ok.
**Open**: the reply to John is a Gmail draft. iOS/macOS Audio Sync is an owner
call (it would cost that film the system's generated captions). The Pixel's
phone Audio Sync row is not yet seen on screen.

### 2026-11-13 — John Howard's third round: playlists, the channel strip, three removals

Owner: *"There are a couple more emails from John Howard ... We also owe him a
response."* v1.47.42.
- **Playlist counts** read the stored ids, so a removed title still counted
  ("Pink Panther Show: 2 titles", one visible). Every Apple count is now the
  titles the catalog serves (`CatalogDB.storedCount`), and a playlist page
  says "N titles in this playlist are no longer in the catalog", as shared
  lists and the web already did. Seen on Ben Bedroom.
- **Channel strip** (iOS) had its own clock and re-showed on the tap that hid
  AVKit's controls; it is on `PlayerChromeTimer` now (iOS-DESIGN §2.5d).
- **Removed on renewals**: the Spanish *El Show de la Pantera Rosa* (the same
  cartoons as RE0000643837) and *Monty Python's Flying Circus* (RE0000929073-76,
  filed 2006 by Python (Monty) Pictures: outside Decision 177's 28-year window,
  which is why the checker missed it). Leave It to Beaver: 700 Office records,
  no renewal; it stays. His missing Hubley title is Robin Hoodlum (R620075).
- **Bundle titles**: picture tags ("576p-sd") were episode titles (Andromeda
  Breakthrough); `_strip_quality` + test.
**Open**: the reply to him is a Gmail draft. The sweep door removed one real
watch-history entry (Moonbird or The Hole) on Ben Bedroom.

### 2026-11-12 — Detail's More menu stays open on the Duo (Decision 183)

Owner: *"very often when I press the more button within the individual item
detail page, the interface element closes before I can select anything."*
v1.47.41.
- **Cause**: on the open Duo the vertical strip collapses and expands as the
  page scrolls (867 vs 951pt). Detail's header was a `ViewThatFits` needing
  948pt for two columns, so it flipped with the strip and rebuilt the More
  button, which closes its menu. Now one `AnyLayout`; iOS-DESIGN §2.8.
- **Debug launch crash**: with the Duo upright the Debug app overflowed the
  main thread's stack resolving `withItemDestination`'s opaque type for the
  sidebar places; it is a concrete `ViewModifier` now. Release never crashed.
- `DuoAuditUITests` test_07/08/09 hold the menu open 4 s; `AW_SYNC_CHURN`
  (DEBUG) writes the store like a no-change sync.
**Open**: the strip only exists in landscape; test_07/09 passed upright, so
re-run them with the Duo open in landscape.

### 2026-11-10 — iPhone Duo: Collections opens, the strip, Bsky Dreams' lessons (Decision 182)

Owner: *"take all of the things that we have learned from that implementation ...
audit all of the surfaces on the iPhone Duo ... the collections do not open
correctly."* v1.47.40. Tested by tapping on the owner's Duo, open, landscape.
- **Collections**: the landscape strip shows every tab, so Collections sat in "…",
  which shows a tab without selecting it, and the push went to Home's hidden stack.
  Pushes now go to the stack on screen; places exist only with a sidebar (iOS 27
  `isTabViewSidebarAvailable`); Surprise is back in the strip; closing the Duo keeps
  a place's stack. Detail's hero fits the 669pt height; Clip timeline survives a
  width change. iOS-DESIGN §2.8.
- **Tools**: `DuoAuditUITests` (needs UI Automation on the Duo, now on);
  ios_scenario.py captures the active display; CI logs the iOS SDK.
**Open**: an upright inner display and the outer (closed) display were not
reached: both need the Duo moved by hand. The History row's progress bar runs past
the 700pt row measure at regular width (iPad too).

### 2026-11-09 — Search Console: richer film pages, a dated sitemap (Decision 181)

Owner: *"The search console should have no errors and no issues"*, then *"fix the
site map and database to the extent that we can without making it worse for our
users."* v1.47.38.
- **Not fixable, by design**: 404s are hidden titles, redirects are merged ids,
  `/index.html` points to `/` (Google: "nothing you need to do"). Told the owner.
- **Live**: film pages carry archive.org's subjects (keyword spam dropped), named
  collections, language and the full description, from `page-extras/` (the
  viewer never loads it). Sitemap `<lastmod>` is each page's last change, carried
  in `/page-state.json`; seeded 2026-11-09 for all 41,091 URLs.
- humanshaped.org's noindex/redirect rows are intentional too.
**Open**: watch Indexed vs "Discovered, not indexed" over the next weeks; validate
only the Duplicate row once Google recrawls it.

### 2026-11-04 (later) — John Howard's second round, failed builds, the data behind them (Decisions 176-179)

Owner: *"The goal is the best possible data and the best possible database."*
v1.47.10-1.47.30. Apple 1.47.28 in review on all three (withdrew 1.47.13).
- **Failures**: three were one race (`release upload --clobber`); fixed (D176).
- **Renewal check was blind from ~10-28** (the Office changed its response); fixed
  with a canary (D177). Printed-renewal table 11,910 -> 21,056 rows (D179). The
  audit found 835 more renewals; catalog 41,737 -> 41,035.
- **Series years** are evidence-based and searched every TV rebuild (D178).
- **Play and Shuffle** on every playlist and shared list, all platforms (iOS-DESIGN
  §4.3b). Roku: crash on OS 9.1, dead-title skip, search 10 s -> 1-2 s.
**Done 11-05**: Play production and Amazon both at versionCode 73 (Decision 180).
**Roku 1.0.81** uploaded 11-05, no static errors, App Behavior Analysis 4/4; the Schedule
dialog is open with notes filled, for the owner to certify and Submit (a Chrome that
cannot click is not a blocker: ROKU-SUBMISSION). Fire TV adb needs its prompt accepted at the TV. LG needs a Seller Lounge
account. Mac device pass not run.

**11-06**: third Google notice, Thunderbirds (ITV), case TD-A9ASQAV1: series and its four
uploads removed. The other Gerry Anderson titles stay until someone asks (owner, 11-06).

### 2026-11-04 — the first copyright notices; a removal process (Decision 175)

Owner: *"There are two takedown emails from the Google Search Console and I'd
like to figure out how to approach them,"* then the five requirements now in
`docs/TAKEDOWNS.md`. v1.47.8-1.47.9.

- **Two notices from one agency**: `BillSpragueCollectionMadameDubarry` was an
  ARTE broadcast (logo, soundtrack) and is removed; `HMUnidentified97390` is a
  Prelinger home movie claimed as "UNIDENTIFIED" and stays.
- **Live on main**: removal of items, single files and whole series; public list
  holds a date and case number; share pages no longer say "public domain" on
  every title.
- **Also live**: the form, the private D1 record, `takedown-check.yml`. Measured
  on 14 films.
**Open**: the withdrawal email to the agency is a Gmail draft, the owner's to send.

### 2026-10-28 — best ratings everywhere; a full audit of every platform; Play Console errors (Decisions 171-173)

Owner: *"Please make use of the best ratings available per content. Can you please
do a full audit of all platforms, all surfaces, for parity, coding inefficiencies,
and other bugs to fix and then push new versions to every platform for review,"*
then *"look at the errors and issues identified on the Google play console."*
v1.47.1-1.47.3 (2152-2154).

- **Ratings (D171)**: Top Rated sorts on `ratingRank` (largest crowd: IMDb, then
  archive.org reviewers, TVmaze when nothing counted; measured against its own
  crowd, discounted for a small one). 240 series now carry IMDb's rating via
  TVmaze `externals.imdb` (`enrich_tv_ratings`). Seen on the iPhone 12: Detail reads
  "IMDb 7.8".
- **Audit**: seven read-only audits, seven fix passes (PARITY "2026-10-28 full
  audit"). Worst: resume points saved under the next title; CloudKit synced signed
  out (Delete Account undone); an Android launch extra could go live with no
  confirmation; a web HTML sink; Roku crash paths. Data (D172/173): yearless
  matches cleared (116 visible), ~1,107 fragments noRecommend, copyright claims
  reach every copy (40), pipefail in all 50 workflows.
- **On the glass**: the iPhone 12 found a Library crash the audit introduced (lazy
  stateful filter) before any upload went to review; 13/13 UI tests then pass.
  The iPad Pro refused UI automation ("Timed out while enabling automation mode").
- **Play**: Cast chooser crash (non-AppCompat theme, Android 12) fixed and tested
  on the Pixel; duplicate-key Compose crash (scene seconds, playlist grid) fixed;
  ANR 0.9% on Chromecast with Google TV is render-bound, main-thread work cut.
**Open**: Roku not run on a device (the Stick was suspended — ask before waking);
iPad UI automation needs the owner; Samsung/LG/Roku uploads need the owner's
browser; B4 bundle re-scan may add questionable spines (1srh99 Arabic lectures,
MickeyMouse20s compilations) — review after the next tv-canonical.

### 2026-10-27 — the Antigravity stash recovered; wrong data found by following one warning (Decision 169)

Owner: *"I did some work with Antigravity in this repository, but I don't know
that it fully saved correctly"*, then *"Fix anything that doesn't look right.
There is no reason to leave bad data rather than investigating and fixing
it"*, then *"Yes, solve for all open issues like this one."* v1.46.17 (2142-2145).

- **The stash** ("gsc fixes", 10-26, never committed) was Gemini's Search
  Console work: series aliases forward to `/series/<slug>/`, episodes without a
  page forward to their series, `404.html` noindex, 38 year-compilation cards
  titled after the file each plays (all 38 checked). One defect fixed (an
  episode redirect overwrote a merge's). The stale `catalog-index.json` was not
  restored.
- **A Sherlock Holmes pilot wore Abbott and Costello Meet the Invisible Man**
  (title, poster, subtitles, merged into its card): `match_rejects`. A new
  remediate rule drops a subtitle fetched for an IMDb id the item no longer
  carries (17).
- **109 "not in the catalog" ids were series episodes**, and their spines held
  three defects (Decision 169): placement confirmed itself from the slot's
  title (306 placements change, reviewed file by file); `not_films` bound only
  the catalog (LTT101, a Looney Tunes rip, was ~260 episodes); other programs
  sat in shows (2002 Twilight Zone, 2020-21 Family Feud, 1999 Emmerdale) —
  `episode_rejects.json`. tv-canonical run 40583885569 applies it.
- **The two archive.org defects** (scratchpad, 10-22) are fixed: a search
  archive.org does not answer raises `ArchiveUnavailable` instead of reading as
  "nothing found"; ingest keeps it queued, discovery reports the feed unread.
  The 7,991 June "unresolved" were checked (0 of 40 resolve today), so none
  were re-queued. The CORS contradiction was re-measured: MP4 206s still send
  none, MP3s do; recorded in CATALOG-CONTRACT.
**Open**: confirm run 40583885569 committed the spines and that remediate's
`not_films` warning is gone.

### 2026-10-20 — whole series filed in one item become their shows' episodes (Decision 167)

A viewer (echosoft.llc@gmail.com) asked for Fireball XL5's 39 colorized
episodes, noting the last "More episodes" entry ended in a period. Owner:
*"Please fix all items that you have discovered with this issue and push any new
builds that might need to be made to take advantage of all of the new episodes."*
v1.46.15 -> 1.46.16 (2140).

- **Cause**: `FireballXL5.complete` (39 files) sat on the TVmaze spine as ONE
  episode, "Fireball XL5.", because Decision 166's scan read only catalog cards.
  150 such items on 85 shows. The item is black and white (saturation 1.7 vs 6.4
  for a colorized upload); archive.org holds 3 colorized episodes, not 39.
- **Fix**: the scan reads TVmaze-spine items; `build_canonical_tv` expands each
  into `<item>@<token>` files placed by their own title (show name, markers and
  shared tags stripped; a unique long prefix), number only when untitled; an
  upload that names mostly another show's episodes stays as it was (The Invisible
  Man 1958 under 1975). Ten tools now read the item from `sourceID`. Local trial
  over the shows: 552 -> ~3,900 episodes, one entry lost (a colorized duplicate).
  `tools/test_bundle_in_tvmaze.py` gates tv-canonical and publish-db.
- **CI run 39499978399**: Fireball XL5 39/39; 78 shows, 3,659 files. Its rights
  step removed 111 files by ITEM year (George and Mildred's 1976-77 too; Logan's
  Run and Tony Randall deleted) -- fixed to judge per file (Decision 168),
  manifest rows dropped, the five spines restored and rebuilt: 47 files, all 1978+.
- **Builds**: Android vc69 (1.46.16) built in CI, its R8 release APK smoke-run on
  the Pixel, promoted to Play production. Roku 1.0.79 (versions picker splits `@`
  ids) sideloaded and compiles on the Roku 2 XD floor. Apple builds need nothing.
Fire TV vc69 committed by the owner the same evening (edit ddbb4b85..., in
Amazon review).
Roku 1.0.79 packaged on the Stick 4K and uploaded 2026-10-21 (min firmware
v15.1.0 b1); static analysis 0 errors, 11 warnings (InitClientCertificates
deprecated x10, AppDialog beacons). App Behavior Analysis failed 3/4 on its first
run (the lab's player never started; ROKU-SUBMISSION.md), then passed 4/4 on a re-run.
**Open**: Roku 1.0.79 Schedule publishing (owner).

### 2026-10-08 — iPhone Duo, the new App Store assets, and screenshots for every Apple platform

Owner: *"There are new fields, screenshots, and a whole new device class that
need to be figured out for our Apple App Store submissions"*; then *"You should
always build for the current version of Xcode that is publicly available (never
the betas)"* / *"a release candidate is the final version"*; *"we may want to
make new screenshots for all of the apple platforms"*; *"the movies grid and
even the home screen need better screenshots."* v1.45.20 -> 1.46.0 (2124).

- **Research**: `docs/research/IPHONE-DUO.md` (specs, Asset Library API, HIG,
  what works in Device Hub). **Xcode**: only 27.1 RC on this Mac; CI on the
  `xcode-27` image picks the newest non-beta (27.0 today; 1.46.0 built with it).
- **Duo**: iOS-DESIGN §2.8; titled toolbar items, Detail backdrop under the bar
  strip, iPhone scenes for a second window. Seen on the CLOSED Duo simulator
  only: Device Hub's pose buttons ignored even real clicks. Clip Studio's
  ArrangementView withdrawn until the owner's Duo.
- **Assets**: header = the 1902 moon (`tools/make_store_header.py`), search =
  the iPad app's Home; `AW_SHOWCASE=1` (DEBUG) gives Home and Movies the
  rule-ranked hero-tier, pro-art, no-horror set. 44 screenshots + header +
  search uploaded through the Asset Library API (`tools/asc_asset_library.py`,
  `tools/asc_stage_assets.py`) and placed on 1.46.0.
- **Catalog**: a Castle Films reel wore Disney's 1952 Alice (match_rejects);
  50 Turner promos wore The Kid, The Gold Rush, Nosferatu... (Decision 163) —
  the real 68-minute Kid (`Brzdac1921`) surfaced once the trailer stopped
  winning the merge. Both republished.
- **1.46.0 is WAITING_FOR_REVIEW on iOS, macOS and tvOS.**
**Open**: the closed-Duo set is in the Asset Library, NOT placed — it shows the
27.1 SDK's side strip, so it goes on the first store build made with Xcode 27.1
(when GitHub adds it to `xcode-27`, actions/runner-images#14850); the open and
partly-folded poses, and Clip Studio's arrangement, need the owner's Duo
(after 2026-10-23).

### 2026-10-03 — the Samsung TV brought to the other platforms, tested on the S90C, packaged

Owner: *"we need to update the Tizen app and get it ready to submit to the
Samsung App Store. Please update all features and design to the current state
on other platforms, complete full testing on my Samsung tv, and then get a
build ready for shipping to the App Store"*, and *"build better tooling"* for
testing on the set. v1.45.0 -> 1.45.7.

**Tooling**: the TV is driven in-app over a Chii inspector (a debug-only
package with its own CSP; `tools/tv_chii.mjs`, `tv_inspect.mjs`,
`tv_press.mjs`, `docs/tizen-signing.md` 2026-10-03); woken by HDMI-CEC from
the bedroom Apple TV. Samsung's remote WebSocket never answers (memory
samsung_tv_harness). **Brought to parity**: Player Options (subtitles, copy,
episodes, autoplay), channel keys and lineups, subtitles drawn at ten-foot
size, Continue Watching progress, history removal by held OK, QR sharing,
Collections and Settings in the nav, room joining from a keypad, Top rated,
Search doors, Detail as a scene (TV-DESIGN §7.8), a guide that reads at ten
feet and makes channels with the remote (§4.6d). **Samsung's checklist**:
Return asks before exiting, no screensaver in playback, playback resumes,
offline notice, cold launch 6.9 s (10 s limit, 5 s ideal); Tizen's player
breaks on a rate change so there is no Speed, and its end-of-file error is the
film's end. Owner answers: keep the marquee's Left/Right; About -> Settings;
guide steps one program. **Ready**: `~/Desktop/ArchiveWatch-Samsung-1.45.7/`
(signed `.wgt` + five 1920x1080 screenshots), listing copy in
`docs/tizen-submission.md` §4. **Open**: the Seller Office account (owner).

### 2026-10-02 — the first full show's seven notes, fixed and tested on the Mac

Owner, after streaming a whole film: dropped 451 and a stutter; resizing and
cropping "very hard"; the mic off the lips; the call "like a chipmunk"; chat on
only some scenes; no way to order the feeds; no window without "add a call".
v1.44.12 -> 1.44.13 (2095). Each is a design-doc section, measured or seen on the glass:

- **Drops** (WATCH-TOGETHER §6.4b, Decision 161): the engine steps the bitrate to
  80% of what the link carried before dropping, asks for a keyframe once a drop
  drains, steps back up. Throttled 6 Mbps -> 1.8 Mbps: 263 dropped -> 0. §8.79.
- **Canvas** (macOS-DESIGN §D14b): corners resize, edge bars crop with the
  picture held still, ⌥-drag slides, scroll zooms, any tile grabbed where drawn,
  right-click Arrange/Reset. The old drag read a moving view's local space.
  Driven with real pointer drags on the running Studio. §8.78 (geometry).
- **Lip sync** (§D42, Decision 160): capture timestamps on every source; the
  voice held to the camera frame's age (+40..65 ms late -> +2..13). The mixer no
  longer loses packets its timer missed. No physical flash/beep check: the
  camera faces a bright window.
- **Chipmunk call** (§D42): the tap followed its device's rate only at start
  and chained a headset mic's buffers in. §8.76 (tone, rate switched mid-run).
- **Chat** (§D22b): never drawn on a card scene; gave up instead of moving
  sides; scene switches blanked it. §8.77. **The owner's own "Film" scene has
  chat OFF** — that, plus four card scenes, is why only Discussion showed it.
- **Layers**: canvas right-click + Broadcast ▸ Arrange (⇧⌘F ⌥⇧⌘F ⌥⇧⌘B ⇧⌘B).
- **Windows** (§D40a): Add Window… — any app's window, picture only, at its
  own shape (was pillarboxed into 16:9); media players refused.
- **Every show now leaves `AWSHOW`** (unified log, every 10 s, every build).

Also: the suite's 8.2/8.7/8.9/8.16 had stopped compiling (missing sources);
DECISIONS.md rolled 127-145 to an archive. Bench runs left Debug copies open
(owner: "6 different copies") — the bench now closes each after its show.
**Open**: the saved Sources list holds only the camera (no call slot) — not
traced to these runs; the owner should re-add their call. A physical lip-sync
check needs a camera that can see a flash. A Mac release carrying this.

### 2026-09-29 — the Android audit loop: phone and Google TV, fix what is found

Owner: *"a full audit of the android surfaces and app ... both a full rundown of
all features that show on Android Phone as well as all features and interface
elements on the Android/Google TV implementation"*, then *"The goal of the audit
is to fix every incorrect thing you are finding."* v1.42.932 -> .969, one commit
a finding; the log is `docs/research/ANDROID-DESIGN-LOOP.md` (findings A-AQ).

**Features Android lacked, built and seen on the glass**: channel up/down (phone
capsule, TV Up/Down and CH+/-), Commercial breaks, Autoplay next that plays (the
switch had been read by nothing), Continue Watching progress everywhere, the own
stream key (YouTube or Twitch; Android's only route to YouTube), Favorite/Share
on the phone Series page. **Real defects**: Back lost the viewer's place (per-tab
state + a Home payload cache + TV focus return); decade/collection grids stopped
at 240 and counted 240; the Clip Studio filmstrip never drew and its result page
hid Save/Share; exported clips claimed 1970 with no source link; a channel-surf
entered the history (also on tvOS); deletes with no question (playlists, clips,
channels); four menus opened far from their buttons; the TV Watch Together
keypad ran off the screen; TV Search broke titles mid-word and opened scrolled.
**Catalog (next publish)**: `match_rejects.json` (new, wrong matches named with
a reason), the @handle rule, inverted sort titles, and cleared-match animation
typing (5 live-action films left Cartoon Mode).

**Owner answers, built the same day**: Remove from history on every platform
(`wp:` tombstones, v1.42.975); mature titles marked by archive.org's "Adult"
subject and adult-genre synopses (v1.42.974, next publish); clips claim Creative
Commons or fair use only (Decision 153). Then release lint to zero errors and the
dependency pass (Android 6 floor held: material3 and play-services-auth pinned).
**Still open**: YouTube sign-in on Android (`docs/ANDROID-YOUTUBE-SIGNIN.md`,
after the quota review); no Play upload until the version in review is approved.

### 2026-09-28 — the tvOS design loop: truncation, the 2nd-gen box, and older Apple TVs

Owner: *"complete a similar design audit and feature evaluation on the tvOS
app ... Pay particular attention to button presses that pull up additional
information or windows, as I notice frequent truncation ... pay attention to
speed on the slower 2nd generation Apple TV 4k ... investigate if it is
possible for making a version of the app functional on older apple tv
hardware"*. v1.42.840 -> .859; log `docs/research/TVOS-DESIGN-LOOP.md`.
Fireplace is usable for testing since today ("whenever you want").

**Truncation**: a 36-finding code audit, then the glass. More opens the whole
text on its own page (proven on Fireplace with a 6,654-character synopsis);
Choose Version (owner's last sighting) said "more than one transfer…" over a
single copy, cut to a line; Continue Watching clipped "2h 30m left" or lost it
under a tall poster; the Channels guide broke titles into "Episod / es in…" and
labeled now+30 min; Join a Room showed no focus at all. All fixed and seen.
Text Size (tvOS 27 Dynamic Type) on reading and browsing surfaces (`TVType`).

**2nd gen**: Home rebuilt three times at launch (~4.2 s on the main thread: the
hero decoded 3,000 items to keep 7, tvOS's sidebar builds Home twice); now one
~0.9 s rebuild. Search, the Movies grid and playback start measured fine.
Search ranking (all Apple) leads with the typed title or director: "metro" ->
Metropolis. **Launch focus**: the system sidebar holds it ~20 s; three fixes
failed, owner: keep the native sidebar (tvOS-DESIGN §2.1a).

**Older Apple TVs** (Decision 148): the HD and 4K 1st gen already install the
app (tvOS 26 floor, which tvOS 27 dropped them from); `test_tvos_floor.py`
in appstore-build refuses a floor of 27. Unverified on an A8.

**Also**: TV rights audit judged each episode by its show's first year (166
late SNL etc. episodes never checked) — fixed; wrong TMDb matches by runtime
cleared (Bomber wore Dive Bomber); Deploy Pages was red (MCP data build) —
fixed. Fireplace's microphone: owner chose Allow (the prompt outlived the app).

### 2026-09-27 (evening) — the macOS audit loop: menus, the Creation Studio, and two real defects

Owner: *"conduct a similar audit and design iteration loop on the MacOS
version ... pay close attention to every single feature within the Creation
Studio ... make sure that all features that should have menu items ... are
well represented in the menu structure."* v1.42.784 -> .822, one commit a
tick; the log is `docs/research/MAC-DESIGN-LOOP.md`.

**Two defects that lost work or hung**, both found because archive.org
refused this network for most of the afternoon: (1) an outage DELETED every
clip on a timeline — the give-up meant for a dead source cannot tell an
outage from one; a give-up now removes only while another clip has loaded,
and a removal is announced and undoable; (2) Export sat at "Caching clips…"
forever — `withTimeout` raced in a task group, which waits for a child that
ignores cancellation; it is a once-only continuation now, and Export ends in
~3 min saying none of the clips could be downloaded.

**Menus**: Go follows the sidebar; Film, Controls, Clip (with Look and
Transition Style), Mark, a customizable editor toolbar with View's Show /
Customize Toolbar, Title Case throughout, Esc closes every sheet. **Undo**:
every inspector edit is undoable (none were), coalesced per burst.
**VoiceOver**: the timeline, poster cards, clip rows, hero dots and section
headings all reachable. **Verified on real footage** while archive.org was
up: J/L/K shuttle, the player and its Controls menu.

**The archive.org refusals were the app's own doing** (measured with
nettop, v1.42.829–.834): every cached clip kept streaming its whole film
(542 MB on one connection), and the editor fetched all 191 saved clips'
stills at every open — `.dragContainer` defeats LazyVStack. Fixed with a
loader `invalidate()`, a disk cache for stills, main-host pacing and
visible-rows-only loading; an editor open now makes 0 main-host requests
and archive.org stays open. iOS Clip Studio had the same leak (.837).
**Verified after**: a real Export (19 MB, 1080p H.264 + AAC), the mark-in/
out sheet, the removal notice + undo, slider undo.

**Owner, new**: which films the Creation Studio may PUBLISH as CC0 (item
0-NEW-2026-09-27-B); playback fetching ~45 min ahead in its first 15 s
(item 0-NEW-2026-09-27-C, measured, not changed).

### 2026-09-27 — Channels on one clock, collections in archive.org's words, and the owner's five answers

Owner, answering five questions: one clock ("you can choose UTC, but all times
should show as their local times"); collections "written from archive.org
language originally" with readable titles; page wording fine; "use the Apple TVs
whenever you want right now"; the sync prompt "seems like a bug". v1.42.752 -> .757.

**Channels** (Decision 144): the pipeline publishes `channel-schedule.json`, one
UTC timeline per channel, and every platform plays and draws it in local time;
XMLTV at /feeds/guide.xml. Seen agreeing at 12:06-12:11 UTC on the web (LA and
Kiritimati), Ben Bedroom, the Pixel, the Google TV, the Stick 4K and the Roku 2
XD. Built by three forks in worktrees (Apple, Android, Roku) against one contract.

**Collections**: archive.org's own descriptions and titles for the 26
collections, the series' years for the 19 series, 13 member-list names touched
up in `collection_touchups.json` (the weekly harvest applies it), one dropped.

**The "Continue as Ben" sheet is the YOUTUBE app's**, not ours: its window
belongs to com.google.android.youtube (task 637), floating over our task.
Archive Watch asks Google only from Settings > Sign in. Nothing changed.

**iPhone design loop** (owner: "a design iteration on every surface of the
iPhone app", on the iPhone 12; `docs/research/IPHONE-DESIGN-LOOP.md`),
v1.42.769 -> .779: Channels opens on an On Now list with the Guide grid a tap
away and channel surfing in the player; Library is a list of places; Browse's
filters are visible chips; Detail is Play + four labeled actions + More, a
four-line synopsis and a Details disclosure; Search leads with films; titles
from data wrap in the page; large text sizes hold; in-app picture-in-picture
leaves the app browsable (restore not yet tapped). Shelf subtitles on EVERY
platform now name their source instead of model-written taglines.

**Seen on the Apple TV**: Tonight ("TONIGHT · The Cocoanuts") and Scenes.
**Not seen**: iPhone 12 is behind a Screen Time "Time Limit" for the app; the
iPad Pro was locked. **Roku**: the one-clock guide is sideloaded, not packaged;
the Kitchen Roku 2 XD was running another session's dev build, now replaced.

### 2026-09-26 — OAuth approved, the quota screencast, and a day of loose ends closed

Owner: *"the OAuth has been approved ... a new video needs to be created for
the API increase ... fully run the screencast, recording it and replying"*,
then *"fix all documented items now and if you find more, please fix those
too"* and *"make sure you are documenting full parity."* v1.42.717 -> .722.

**Quota**: a live broadcast on Archive Watch (`ah780Fm7ky8`) recorded window by
window and cut with English title cards: <https://youtu.be/6QiRJhHyw3E>, sent on
Google's thread (docs/oauth/QUOTA-SCREENCAST.md). No OAuth code change needed.

**Studio**: chat link is the film's Archive Watch page; "shared N ago" is per
show; chat reading switches mid-show (Mac, iPhone); a show ends once; End asks
on the iPhone and on Android as it already did on Mac and TV; a show over a
paused film shows its frame, not black; refusal sentences for safe_gov
(Prelinger is not a government) and Decision 140's bucket.

**Found**: `test_studio_all.sh` read `| tail`'s exit code, so two failing
rights tests reported PASS since v1.42.195; `asc_release.py status` went red on
a normal "not uploaded yet". **Versions**: the Scarecrow merge had left the
SOUND copy unreachable; every picker (Apple, Android, Roku, and a new web one)
now lists merged uploads' files — verified on the Roku.

**Shipped**: Apple 1.42.720 (1732) WAITING_FOR_REVIEW on tvOS, iOS and macOS
(auto-release on approval) — the first store build since 1.42.543. The first
ship went red for a real reason: the Ship step pasted What's New into bash and a
double quote cut it off (fixed, inputs now arrive as env). **Roku**: the next
package — after 1.0.76 goes live Mon Sep 28 — carries the three 1.0.75 crash
fixes AND the merged-upload versions list (sideload-verified today). **Android**
changes (versions, End asks) are in source, not yet on Play.

### 2026-09-25 (afternoon) — Pulse rebuilt around action, and every film made searchable

Owner: *"make The Pulse a much more action-oriented ... portal"*, then /loop
*"I'd love the full set of movies to be searchable with all of the info on
each page being a part of the search index ... without creating overhead or
slowdown ... or making it so we have to modify our privacy stance."*
v1.42.700 -> v1.42.709.

**Pulse**: Needs attention / Going well from one RULES table, one drill-down
drawer for every dataset, dated charts, Mountain time. New readers: Search
Console, `search_index` (sampled film-page indexing), Watch Together rooms
(Worker tally: day | kind | count, no film) and YouTube broadcasts + quota from
Google's own API metrics (Decision 142 — the apps send nothing). Store rows
are read, not typed; twice-daily readings plus a store re-read after every
release. Found: YouTube quota hit 9,765/10,000 on 09-23 (chat reads).

**Search**: every `/item/` and `/series/` page is now the full Detail as HTML
(cast photos, reviews, More Like This, episodes) with JSON-LD and NO forward —
the forward is why none of ~27,000 pages was ever indexed. `sitemap.xml`,
`/films/` A-Z, footer links. App source no longer published, so the site got
smaller. Baseline 0/150 indexed; Pulse's Search view tracks it. **Owner,
optional**: submit `sitemap.xml` in Search Console to speed the first crawl.

**Also**: Android black player after End fixed (v1.42.700); iOS Chromecast
sender built (CASTV2, in "Share and more"), not yet submitted.

### 2026-09-24/25 — the catalog loop: sourcing that actually runs, one hero rule, connected films

Owner /loop (5-minute cron): *"further enhancements for the title/movie
database ... better sourcing of missing movies ... ways to connect movies
together ... audits of home screens and hero rows ... better workers/action on
GitHub."* v1.42.641 -> v1.42.663. `tools/verify_catalog_changes_2026_09_24.py`
reads the live plane; it went 0/7 -> 7/7.

**Sourcing**: the nightly sweep re-read the top 600 of each collection forever
(6,521 feature_films never queued); two collection ids were wrong-cased and one
did not exist. Ingest spent 881 of 900 slots on stale entries, newest-first. All
fixed; the first run ingested 885 (was 18), 625 visible, oldest first; 331
matched with art within hours. Guards added because the volume made them
necessary: a queue ceiling, holds for modern licence-only uploads and for age
claims the title contradicts, and "a year before 1874 is not evidence".
PD-by-age backfill (1880-1927, 300 a night) is ON.

**Connections**: More Like This ranked once in the pipeline (Decision 139) by
series, director, cast, writer, keywords and archive subject tags — 17,243
films, verified on the web and on the Roku. 19 film-series Collections.
Franchise search.

**Home/hero**: web and Roku had no hero rights bar (46% / 67% of their pools);
Home shelves admitted modern titles on an uploader's licence; the web's
curated shelves were starved (Silent Era 7 vs 3,467). All fixed and live. Owner
calls recorded above: items 0-NEWEST-3/4/5 and the TV-rights addendum.

**Mistake**: a Roku `mediaType=movie` deep link PLAYS; Metropolis ran ~80 s
in the bedroom (memory `roku_deeplink_movie_autoplays`).

### 2026-09-24 (evening) — the Studio run across every test device, after the Mac restart

Owner: *"Can you resume testing the Watch Together Studio across all of my
testing devices? In particular, you were struggling to install on the Apple
TVs ... I've fully restarted and updated the mac."* v1.42.636 -> v1.42.640.

**The restart was the fix** for the TVs' `unavailable / transport None`; the
documented lease + wake + UDID install then worked first time. The macOS 27.2
update removed the Metal toolchain (one download). Movie Room was registered
into the tvOS profile (`-allowProvisioningDeviceRegistration`); it installs,
but it cannot be LAUNCHED asleep — pyatv has no Companion pairing for it (a
PIN on that TV, the owner's step).

**Broadcasts, judged from the server's recording**: Apple TV (Morocco, 1080p30,
"encoder: hardware"), iPhone 12, iPad Pro, Pixel 8a (720p, 21 fps, camera
tile), Mac (1080p, 31 fps). **Room guests**: Apple TV, Pixel, Google TV, Fire
TV and the web (§8.66) all pause on the host's frame and follow a seek.

**Found and fixed**: (1) `MP4Fragmenter.plan` let each fragment's audio
overshoot by up to a frame and the overshoot ACCUMULATED — 42 s by the end of
an 85-min film — so every tvOS 27 seek landed seconds late (§8.71). (2) A slow
Apple seek read as the guest's own move. (3) The Android room door was never
collected on a television. (4) The Mac's Microphone row said "live" with no
microphone attached. (5) The iPhone door's mute did not hold once (the film
played aloud from the test phone); now re-asserted and logged — not reproduced.
**Open**: on tvOS's HLS path a 1.03 nudge is accepted and not honored, so a
late-landing guest stays ~0.5-1 s behind (LAUNCH-AUDIT).

### 2026-09-24 — the OAuth video submitted, and the iPhone's broadcast audio made deterministic

Owner: *"Please create a perfect video that answers every single question
from the email from google"*, then a 5-minute /loop *"finish all documented
work and fix all issues you find."* v1.42.624 -> v1.42.631.

**OAuth**: <https://youtu.be/N0zP6D6hOm8> (unlisted) — the consent screen
printing "Manage your YouTube account" (the brand grant revoked first by the
Studio's own Sign out), every API call in title cards, "Live now" and
"Streamed" in YouTube Studio. The Console justification (which said "exactly
four calls") was rewritten to match, and the reply went on Google's thread from
benwilkoff@gmail.com (a send-as of ben@learningischange.com). Reviewer build:
the Mac App Store's 1.42.543.

**Fixed and measured on devices**: a guest's false "host controls the film"
notice (Apple); the first Android room join (new door, Pixel); the iPad
inspector laid over the film; a Roku guest that re-seeked every poll (a Float
epoch); the Mac's film sound 200-700 ms late on some shows (backlog trim, five
runs within 32 ms); and the iPhone's broadcast losing the film's sound or
freezing when the film was already playing — THREE owners of one audio session
(§9.eeeeee), now one; four runs within 10 ms, microphone verified.

**The owner stopped me retrying a flaky harness**: *"You shouldn't have
intermittent failures for the same harness."* The proof script now reports
stages with the app's own console; that found the Debug door drawing an empty
cover. Memory `harness_must_be_deterministic`.

### 2026-09-23/24 — the launch audit, worked down: rooms that actually work, and five measurements that corrected me

Owner /loop (5-minute cron), the standing Studio prompt; mid-loop the quota
extension form was driven and refilled in Chrome, and the Pixel was unlocked
once. v1.42.573 → v1.42.609, ~37 commits, all against
`docs/WATCH-TOGETHER-LAUNCH-AUDIT.md`, which records each item's evidence.

**ROOMS, MEASURED LIVE FOR THE FIRST TIME, AND THEY WERE BROKEN IN THREE WAYS.**
(1) A browser could NEVER join: `TogetherView` called an `API.summary` that
never existed (since v1.42.469) — fixed, guarded by §8.65. (2) A paused guest
sat on a DIFFERENT FRAME from the host (every copy of the sync rule returned
none while paused) — now seeks to the host's frame on Swift, Kotlin and web.
(3) A host's BUFFERING was published as a pause to every guest, and a host
who fell behind after a stall never said so — the host now publishes intent
(`rate`) and measures drift on the room's clock. Guests on every platform are
now told the three things they need (host controls the film / room ended /
join failed), and the Mac Studio hands out an invite link a browser can open.
§8.66 proves a browser guest PLAYS in step on the live site (0.03 s, pause on
the exact frame) with its own headless Chrome.

**THE STUDIO WENT LIVE ON ITS CLOSING CARD.** The selected scene persists, so
a Studio last left on "Thanks" broadcast "Thanks for watching" over the whole
next show. Found only because a 20-minute recording was 88 kbps. Fixed.

**MY INSTRUMENTS, FIVE TIMES.** A tools-driven Chrome tab is HIDDEN and defers
media, and a room's seeks move `currentTime` anyway — two "in step" readings
were the room writing numbers (memory `chrome_hidden_tab_defers_media`). The
first drift run measured a still card; the second measured the owner's ROOM
MICROPHONE, because on macOS the door's mute silences the film in the
broadcast and the bench attached the real FaceTime camera and mic — the bench
now attaches neither (v1.42.602, memory `mac_bench_captures_owner`).
Conclusion that survives: no A/V drift over 20 min on macOS for a hardware
audio clock; the film-tap path and LIP SYNC remain unmeasured. (UPDATE 2026-09-24: measured and fixed on the Mac, WATCH-TOGETHER §9.dddddd — a start-up backlog made the sound 200-700 ms late on some runs; now trimmed, five runs within -32..+7 ms.)

**Also**: Twitch hourly /validate, revoke on sign-out (Android too), revoked
grants cleared; the chat reader's split-emoji bug; public-domain-by-age now
follows the calendar (1929-30 films, Decision 137); stream-key route on iOS;
recent bitrate on every readout; key redaction from server text; iPad
controls as an inspector (IPAD-DESIGN §5b); Watch Together one tap from a film
on iOS (§3.5a); Android sign-in is a button not a QR on a phone; tokens
excluded from Android transfer; selfDeclaredMadeForKids no longer sent;
keyboard framing on the Mac (§8.69).

**OWNER, BLOCKING DEVICE CHECKS**: the iPhone 12 is behind a Screen Time
limit; the iPad Pro and the Pixel were locked; an AUDIBLE lip-sync run on the
Mac waits for a yes; the window/app capture rights question and the inert
`StudioVoiceProbe` are the owner's calls.

### 2026-09-23 (later) — scenes, a status bar, and the settings a new engine forgot

Owner /loop (5-minute cron), same standing prompt, plus two mid-loop asks:
*"Let's also make sure that we are getting the most out of the livestreaming
API from both Youtube and Twitch"* and *"Can you also look at all of the Github
errors that fired overnight"*. v1.42.499 → v1.42.516, eighteen commits.

**SCENES (§D31), from the owner's own answer**: *"Each scene should be fully
customizable and you should be able to say (with a setting/toggle) whether to
keep the default audio/tiles or build new ones."* Built as capture-on-leave /
apply-on-arrive over `StudioControls`, so no control had to learn about scenes.
A bar above STREAM, ⌘1-⌘9, five editable starters, persisted, the two toggles,
"shared"/"this scene" on the Mixer and Framing, a Twitch chapter per switch,
and a 0.4 s crossfade measured smooth on the wire. The toggles are proved by an
in-app self-test through the real controls (8/8; its negative control fails 4).

**THE MOST IMPORTANT FIX WAS FOUND BY MEASURING THE CROSSFADE**: a new engine
started with none of the host's settings. `setAudio` forwarded to `engine?` and
kept nothing, and `attachIfArmed` rebuilt the overlay from scratch — so going
live (a SECOND engine) broadcast a microphone muted in the preview, lower-third
lines the host had turned off, and no card. The session now keeps and replays
all three; §8.46 checks them (its first version passed its own negative control
because two DEBUG-door `setAudio` calls matched). iOS had the audio half of the
same gap; tvOS did not.

**ITEM 17's SECOND CAUSE, FOUND AND GONE**: the Mac player swaps its
`AVPlayerItem` ~10 s in (a `reason=stall` fallback off Decision 067's plain-URL
path) and the engine's output and audio tap stayed on the old item. The engine
now follows the item (§8.50), and a player that feeds the program never takes
the plain-URL path, so the swap no longer happens.

**Connection**: "N watching" on all three Apple platforms (§D27, unread live —
the Debug build is signed out); YouTube at `latencyPreference: low`; Twitch
chapter markers from cards (§D30); the iPhone audience banner, SEEN on the wire
from an iPhone 12; "Share the film in chat" (§D32, unposted). The STREAM header
is a status bar (● LIVE 1:11 · 2.4 Mbps, §D28); STREAM opens largest (§D29).
The YouTube broadcast is now completed before the publisher closes, on all
three platforms — iOS and tvOS had never completed one (§8.49, unproven live).

**OVERNIGHT CI**: six of eight reds were one GitHub-side fault — a catalog asset
that uploaded cleanly then 404'd for 2-3 hours. No data lost (40,561 items in
every run). `catalog_release.py fetch` now waits six minutes for a LISTED asset
that 404s. The social poster's YouTube token is `youtube.upload` only, so
YouTube metrics have never been read — an owner call (new scope or an API key).

**MY INSTRUMENTS, AGAIN**: a Studio door that played the film out loud at the
owner (every door now mutes at player creation); cliclick clicking the owner's
MAIN display because the Studio sat on a second one (no more synthesized
clicks — a DEBUG door per UI path instead); a truncated log of a running
mediamtx; and `--terminate-existing` over a live iOS instance leaving a black
screen. Each is written into the tool or a memory, not into care.

### 2026-09-23 — the audience got a way onto the screen, and two caches were wrong about themselves

Owner /loop: *"It still doesn't fulfill the promise of live streaming a public
domain movie with your friends and having full control over the stream as you
would on OBS ... It must also be designed well and create genuine
opportunities for connection for all involved."* Ended by the owner mid-tick.

**THE AUDIT AGAINST THAT LAST CLAUSE FOUND THE THING THE FEATURE LIST HIDES:
everything the Studio could put on screen came from the HOST.** Starting soon,
Intermission, Thanks for watching, the host's own words, their face, their
guests. Chat arrived and was *displayed* — small type the audience cannot tell
is being read. Nothing a viewer did could reach the program, so a person
watching had no evidence they were heard. That is not a missing feature; it is
the difference between a broadcast and a room.

**§D26 — a host can put somebody's message ON the broadcast**, large, over the
film, under their own name, for twelve seconds. A banner rather than a card,
because §D10's card covers the film completely and stopping the film to show a
comment makes it an interruption rather than an acknowledgment.

**§D26a — and the pane it is picked from is NOT the chat column.** The rule
first said "the host picks from the chat they can already see, so there is no
second list to keep", and building it showed that was wrong: the chat a host
can see is composited into the STREAM, is eight lines because eight is what
fits beside a film, obeys the *Show chat* switch, and is made of pixels nobody
can click. So the Studio has a third pane beside FILM and STREAM — **AUDIENCE**
— carrying forty lines, post-filter, appearing when a broadcast does.

**TWO CACHE KEYS WERE INCOMPLETE IN THE SAME MORNING, IN THE SAME WAY.** The
lower third's named the title, year and provenance and not the shout-out, so a
banner could never appear and, having appeared, could never expire — nothing
about the frame had changed by the time it was due down. The chat column's
named its x and WIDTH and not its height, so a column shortened to clear the
banner was drawn at its old size and the banner went on covering
`kt_projects` however correctly the rect was computed. **A cache key that
names some of its inputs is a cache that is wrong about the rest.** Neither is
visible to a harness that builds a fresh renderer per call, which §8.48 did
until it was made to reuse one — an instrument that constructs its subject
fresh cannot see a staleness bug.

**I RESTYLED SOMEBODY'S NAME AND THE RENDER CAUGHT IT.** The first draft drew
`crazyspecz` as `CRAZYSPECZ`. Every other uppercase run in this renderer is a
label we wrote — "PUBLIC DOMAIN — PUBLISHED 1923" is ours to style — and a
handle is not. It is the same rule as the catalog's: a string that is somebody
else's data is spelled the way they spell it. §8.48's one assertion that cannot
pass with the defect reinstated is that two spellings render to different
widths, and the FIRST version of that assertion failed over a correct product
because it measured the union with the lower third's scrim, which swamps a
short banner.

**A 500-CHARACTER MESSAGE IS LEGAL AND COVERS THE FILM.** It is SHOWN in the
reader and REFUSED on air — "too long to show", no button — never truncated,
because cutting a stranger's sentence in half and putting their name under the
remainder is worse than declining. The picker's ceiling is a hand-derived
character count, so §8.48 checks it against the renderer's own wrapping rather
than letting the two drift.

**THREE OF MY OWN INSTRUMENTS AND TESTS WERE WRONG BEFORE THEY WERE RIGHT**,
which is the recurring lesson rather than a footnote. The name-case assertion
above. A clearance assertion that demanded the chat block not grow upward,
failing over a product that was right — chat is bottom-anchored, so
shortening its rect moves the conversation UP rather than cropping it, and
what matters is clearance, not a smaller block. And the macOS go-live door
muted the local monitor only AFTER its twenty-second wait for `isLive`, so
every run of it played the film out loud at the owner for twenty seconds; the
first fix then dropped `AW_STUDIO_MAC_SOUND=1`, which would have made an audio
measurement impossible.

**`AW_STUDIO_CHAT_DEMO=1` IS AN INVENTED CONVERSATION, NOT A BORROWED ONE.**
The older `AW_STUDIO_CHAT` door names a REAL Twitch channel, which is how
strangers' messages ended up over the owner's film on 09-22. Verifying an
audience pane needs lines, not a stranger. It deliberately includes an event
line and one message past the ceiling, so a run reaches the row that refuses.

**A STRUCTURAL FACT WORTH WRITING DOWN: every film the Studio may broadcast is
pre-1930.** `StudioRights.tier` is `guaranteed`, which is `safe_pd_age` AND
`year <= 1929` — so the standing rule to vary test content and the owner's
"stop picking films with no audio" collide by construction, and the only way
out is the tier widening already listed as an owner content call. This run used
**The Man Who Laughs (1928)**, which carries a real soundtrack
(`filmHasAudio=true sourceAudioTracks=1`) and has not been used before.

**ITEM 17 IS NOT CLOSED.** Two of three bench runs on that film showed a BLACK
program, and §D21's diagnostic named the state correctly in the log — *"the
film is playing but no frames are reaching the program (rate=1.00 item=present
player=30de07361c7ba51)"* — with `AWSURFACE forget ... engineHolds=no`, i.e.
the §D12a guard behaved and the torn-down surface was not the engine's. So
this is a DIFFERENT cause from the one closed on 09-22: the engine is attached
to a live player with an item, playing audio, and receives no video. The film
is a 1080p HEVC Blu-ray rip, which is the obvious next suspect and is
unmeasured.

Suite **150 pass / 2 skip / 0 fail** (§8.3's soak, off by default; §8.21's
tones, opt-in). Kotlin **103 / 0 / 0**. macOS, iOS and tvOS all build.
v1.42.498 (1510).

### 2026-09-22 (afternoon) — the Studio finished its roadmap, and four instruments reached past what they were pointed at

Owner /loop, standing prompt, redirected five times by hand: the OAuth
rejection, British spelling, chat controls, interface noise, and twice about
my own tools disturbing their machine.

**THE macOS ROADMAP IS DONE** (`docs/WATCH-TOGETHER-ROADMAP.md`). Items 2-6
were built this morning; this afternoon closed #5, #1 and #7.

- **§D19 NEXT staging**: a card prepared while another is on air, drawn
  through the PROGRAM's own `StudioOverlayRenderer` so it cannot differ from
  what the engine would send. §8.39 guards it structurally — the wire proves
  one value at one moment, the source check proves there is no path at all.
- **§D20 four columns** — Inputs · Mixer · **On screen** · Output. Found by
  screenshotting the running Studio to verify §D19 and seeing Inputs run off
  the bottom at "Crop" with the whole NEXT panel below the fold, while Mixer
  sat half empty. A camera is a source; a lower third is a drawing.
- **§D21 the film says why it stopped**, as a pure function so §8.40 reaches
  every branch AND their order — a nilled item also reads as "paused", and
  telling a host they pressed pause sends them to the wrong place.
- **§D22 chat controls**: on/off, side, hide bot commands, hide links, hide
  named people. Filtering happens BEFORE the tail is taken, or turning bots
  off would shrink the column instead of showing more conversation.
- **§D23 the call's picture** — `SCContentFilter(desktopIndependentWindow:)`,
  measured on the product path at `start=true problem=none`, 82 frames in 4 s,
  no TCC prompt for a signed sandboxed app. That was the last of this
  feature's three TCC unknowns.
- **§D23's sixth arrangement** — "Film, you, and your guests". The host keeps
  `corner`'s exact tile so switching moves nobody already framed; the call's
  rect is DERIVED from it so the two cannot drift apart.

**THE OWNER'S QUESTION FOUND THE DEEPER DEFECT, TWICE.** Shown chat over a
rehearsal: *"Shouldn't there be no chat on a stream that isn't going anywhere
and certainly isn't going to twitch to get a chat from twitch?"* Nothing
anywhere asked whether there was a broadcast (§D22a) — and the same question
exposed that **Twitch chat had no product path at all**: all three Apple
surfaces read the channel from a debug door, under a comment saying it would
come from the host's account "once sign-in exists", which it had since 09-18.
That is why a stranger's chat was on their screen. YouTube could never have
had this: its `liveChatId` comes back from the insert that created the
broadcast.

**THE BLACK PROGRAM, FOUND BY READING RATHER THAN REPRODUCING.** Item 17 sat
open all day with no signature — two black runs in eight, logs identical to
healthy ones. `PlayerSurface.teardown()` calls
`replaceCurrentItem(with: nil)` on the player IT owns, and the engine may hold
that same object. It is §D12's own fix applied one lifetime too wide: a
departing surface stopping its film is right when a WINDOW closes and wrong
when SwiftUI merely REBUILDS the view, which is the whole of the
intermittency. **And `forgetSurfacePlayer` had been printing the answer all
along** — it logs `engineHolds=YES` in precisely that case and did nothing
with it.

**AND A SELF-AUDIT FOUND THE SAME SHAPE IN THE FEATURE FINISHED AN HOUR
EARLIER.** Going live ENDS the rehearsal and builds a second engine, and the
call's picture was attached to the first: a host who framed their guests
during the preview would have dropped them silently, picker still naming the
window, capture still running. `armedChat` had had the identical fix hours
before, two lines above it — so §8.46 makes the list mechanical.

**FOUR INSTRUMENTS REACHED PAST WHAT THEY WERE POINTED AT, all one family,
and every fix went into the tool rather than into my care.**

- `winshot` matched a window by TITLE SUBSTRING and captured the owner's
  TERMINAL, whose tab was named "Watch Together Studio issues…". It now
  requires the owning application, matched exactly.
- The ScreenCaptureKit probe printed every capturable window's title into a
  log — a Slack DM naming a colleague, a Drive PDF, two admin pages — and then
  captured their REAL browser instead of my isolated test instance, because it
  matched "Google Chrome" on a substring. Both are product rules now (§D23).
- §8.21 plays audible tones through the default output device and had been
  doing so on every background suite run without saying so; killed mid-run it
  left the system volume at **100**. Opt-in behind `AW_AUDIBLE=1`, and it now
  saves and restores the volume with a trap on EXIT/INT/TERM — the trap being
  the part that matters, since it only ever went wrong on runs that died.
- The rehearsal door I wrote this morning never called
  `muteLocalMonitorForHarness()`, unlike every other door, so about nine app
  launches played *Safety Last!* out loud at them while they worked.

**TWO STANDING RULES, BOTH FROM THE OWNER, BOTH NOW MECHANICAL.** *"I thought
we had a standing rule to use US-specific english spelling"* — there was none
written anywhere, which I said plainly rather than agreeing a rule had been
broken; now CLAUDE.md plus §8.41, which caught four user-facing "catalogue"
strings across four platforms that a hand sweep of the same files had missed.
And *"not everything I say or what you discover needs to be listed in the
interface"* — eleven captions cut or shortened; a caption now earns its place
only as a refusal, a warning, or a fact a host cannot discover by looking.

**THREE TESTS OF MINE WERE WRONG BEFORE THEY WERE RIGHT**, which is the
recurring lesson rather than a footnote. The chat-wrap test PASSED with the
defect reinstated and was thrown away — it measured the rightmost pixel when
the renderer was already clipping, so what distinguishes the two cases is
whether the word WRAPPED. The player-lifetime test counted a
`replaceCurrentItem` written inside a COMMENT, and looked fourteen lines into
a function where the call sits twenty-two down; both read as the product being
wrong. And §8.42 caught my own chat-dodge guessing 16:9 for the call tile with
a comment calling that "the safe direction" — backwards, since a wider window
makes a SHORTER tile.

**READY FOR THE OAUTH RECORDING.** Google's rejection named four items; the
privacy policy is published with the data-protection disclosures it asked for,
the shot list is rewritten against the Studio as it now is (13 beats, four
columns, the checklist in Output), and a signed Release build plus an ordered
checklist are staged on the Desktop. The step that sank the first video is a
REVOKE that must happen before the camera rolls and cannot be repaired in the
edit — and the app's own "Sign out" has to happen first, since revoking at
Google does not clear the local Keychain token.

Suite **148 pass / 2 skip / 0 fail**; Kotlin 103/0/0. macOS, iOS and tvOS all
build. v1.42.487 → v1.42.496.

### 2026-09-22 — the Studio became the whole surface, and a button learned to say what it does

The owner ran the shipped macOS Studio for the first time and reported six
things. **Four of them were not defects in the build — they were rules that
were wrong, faithfully implemented** (Decision 134, macOS-DESIGN §D7-§D13).

**THE STUDIO NOW CONTAINS THE BROADCAST.** §D1 gave it a window and left the
film in a different one, so it was a window of controls for a show it did not
hold. It now carries a FILM CHOOSER (search the catalog from inside it;
rights-refused titles are SHOWN with their reason — *"This film is probably in
the public domain but nothing proves it"* — rather than hidden), the film's own
player in a **SOURCE** pane beside the **PROGRAM** preview (§D8, OBS's split),
and "Open in a separate window" that MOVES the film out for projection and
never copies it. Seen on the glass at 1300x1000 with Caligari and with Buster
Keaton's *The Scarecrow*.

**THE GO-LIVE SHEET IS DELETED.** Rule B13g asked where a host PRESSES Go Live
and never where they DECIDE to, which is how the owner found it: *"I think I may
have found it hidden behind a button on the video player (rather than in the
studio for some reason.)"* Everything it carried is the Studio's **Output**
column now — platform, the shared sign-in row (reading **"YouTube — Learning is
Change"** on this Mac), the readiness answer, the title, privacy, the rights
sentence, and a Go Live that is disabled with the reason above it. ⇧⌘L and the
player's toolbar button open the Studio.

**THE CAMERA HAD NEVER BEEN ASKED FOR.** *"I cannot seem to attach any cameras
(not even the facetime camera) to the studio."* They could not: nothing in the
macOS product path has ever called `requestAccess`, so
`authorizationStatus` was `.notDetermined` for the life of the app and the row
read **"not attached"** forever with nothing to press. The rule behind it —
*"the Studio REPORTS, never REQUESTS"* — came from tvOS, where a prompt in a
living room is a real intrusion, and on a Mac it was a dead end with a label on
it. Four states now say their own names, with **Allow the camera** on
`.notDetermined` and **Open System Settings** on denied. **OWNER STEP: press
Allow once.**

**AND THE DEVICE PICKERS ARE LIVE.** §D2 said "device changes take effect on
the next broadcast", from a true fact (an `AVCaptureSession` is built once) and
a wrong conclusion: the capture session is not the encoder, the tile is
COMPOSITED, and the wire never learns which device made the pixels. §D4's "not
while live" belongs to resolution and frame rate alone.

**A CARD OF THE HOST'S OWN WORDS** (§D10) — four lines, each ranked Display /
Heading / Body / Caption from the project's own six levels. Rendered and LOOKED
AT (`build/qa/studio-overlay/card-custom*.png`): empty lines dropped, one-line
and four-line cards both optically centered, same wordmark and rule as the three
fixed ones. **Writing it produced a chicken-and-egg bug that only the glass
found**: the picker read its value back out of `card`, and §D10 says an empty
custom card is never shown — so choosing "My own words" set `card` to nil, the
picker snapped back to "No card", and the editor never appeared. The CHOICE is
now its own state, separate from what the engine is drawing.

**THE BUTTON RULE TOOK TWO PASSES, AND THE FIRST ONE WAS WRONG.** *"Button
text should never be truncated or abbreviated."* The first answer was a
wrapping `Layout` — which kept the words and destroyed the design: seven large
buttons reflowed into three ragged rows with "Share" stranded alone on the
last. The owner, correctly: *"We don't want button wrapping. We want actual
designed buttons that say what they mean and perform like macOS buttons
should."* So `ViewThatFits` over arrangements that were each DESIGNED — at
1500 points all seven; at 1150 **Play · Favorite · Add to Playlist · More**; at
the 960 minimum **Play · Favorite · More** — with every control `.fixedSize()`
(without it the first arrangement always "fits", by squeezing) and a native
More menu that still says every word. The layout was deleted. The rule reaches
past buttons: the same screen was rendering "Rev. Arthur Di…" and "Roger Prynne
a…" under cast portraits, and the row was centre-aligned so portraits hung at
different heights.

**THE FILM THAT WOULD NOT STOP** (§D12). *"The movie continued to play and then
when I opened the interface back up, a new copy of the movie started playing …
there is no way to stop the audio at all at that point."* `teardown()` did
everything its name implies except stop the player: it removed observers,
canceled tasks and saved progress, and left the `AVPlayer` running — and macOS
keeps a closed `WindowGroup` window's `@State`, so the player survived with no
view left to pause it and the next open built a second one over the first.
**Measured**: 4.0% CPU playing → **0.0% after the red button**, and re-opening
landed on Detail rather than a second copy.

**A defect I introduced and caught by reading the projection path**:
`forgetSurfacePlayer` was keyed on the archive id, and moving a film between
the Studio and the projection window tears one surface down and builds another
for the SAME id — with no ordering promise, a late teardown would forget the
registration the new surface had just made. It compares the PLAYER now.

**THE SUITE CAUGHT MY OWN CHANGE**, which is what it is for: §8.12's
`APPLE_SURFACES` list still named `GoLiveSheet_macOS.swift`, deleted by §D9, so
three greps read a file that was not there. That is the "a harness's file list
is a second copy of the module's shape" defect again (§6.2n). The list now
points at `StudioWindow_macOS.swift` — where the gates actually live, and they
all pass — and a MISSING file is now a FAILURE in its own right, so the list
cannot quietly name a file nobody compiles.

Suite **136 pass / 1 skip / 0 fail** (the skip is §8.3's ten-minute soak, which
is skipped by default; nothing this session touched the engine's encode loop or
the publisher, which is what it exercises). Kotlin **103 / 0 / 0**. Builds green
on macOS, iOS and tvOS. v1.42.477 (1489).

**LATER THE SAME DAY — five more reports, three features and two defects, one
of which I wrote.**

**THE CAMERA CAN BE FRAMED AND PLACED** (§D14, amends §4's "presets, never
free-form"). Owner: *"I'd like to be able to move my camera around the preview
window AND crop the video (to only capture my face, etc.)."* §4's rule bought
something real and got one thing wrong: a tile's SIZE and POSITION, and the
crop of the camera's own picture, are not part of the arrangement — they are
how a host fits themselves into it, and a webcam that sees a whole room is a
framing problem no preset can solve. Zoom 1-3x with pan, size 0.5-2x, and the
tile is MOVED BY DRAGGING IT IN THE STREAM PREVIEW, which is what the preview
is for. **Verified on the glass**: the tile moved from bottom-right to
mid-left, zoom 1.5x cropped to head-and-shoulders, size 0.7x. Framing is not
per-layout — the crop follows the person, the preset follows the show.

**THE LOWER THIRD'S LINES ARE THE HOST'S** (§D15) — title, year+director and
provenance each toggle. Which of the catalog's own verified facts to show,
never what they say (§2.1). The provenance line keeps its 20-second expiry and
that expiry stays gated on a real broadcast, which is the owner's own ruling
when asked.

**"PROGRAM" IS NOW "STREAM"** (§D17). Owner: *"'Program' doesn't make sense as
a label."* It is vision-gallery jargon taken from OBS along with the split. The
panes are **FILM** and **STREAM**; the badge still says whether it is going
out, so the pane's name and its state stay two questions.

**"NO AUDIO FROM THE FILM" WAS MY INSTRUMENT, NOT THE APP** — and the owner
caught me at it. I measured the film-audio path on Buster Keaton's *The
Scarecrow* (1920), which has **no audio track at all**
(`filmHasAudio=false sourceAudioTracks=0`), and reported that as the finding.
Owner: *"I just figured out that you picked another movie to test that doesn't
have audio. I wish you would stop doing that. It makes it look like an error
every time you do."* Correct. Re-measured on *Safety Last!* (1923):
`filmHasAudio=true sourceAudioTracks=1`, and the Film meter moves. Six other
silent-era transfers all carry AAC, so a soundtrack is the RULE here and the
copy I picked was the exception — the generalisation I drew was wrong as well
as badly chosen. What survives is §D16: the Studio now SAYS "this film has no
soundtrack" when it is true, and says why the meters are dead when no engine
is running, which is what the owner was actually looking at.

**THE CALL CHANNEL THAT APPEARED AND VANISHED WAS MY RACE** (§D18). Owner:
*"it appeared in the mixer for a second and then disappeared."*
`stopCallAudio()` cleared the engine's ring inside an unstructured `Task {}`,
and `startCallAudio` calls `stopCallAudio()` first — so the order was: enqueue
the clear, attach the new ring, return, and then the clear ran and took the
channel away. Both synchronous now. And `AudioDeviceStart`'s status was
DISCARDED, so a tap macOS refuses to start reported success and drew a channel
that could never carry anything — the silent channel §D2 forbids, on the one
input whose TCC behavior has been listed as unmeasured since it was written.

**AND I KILLED THE APP UNDER THE OWNER'S HANDS.** They reported it quitting on
choosing Google Chrome from the call list; there is no crash report, and the
timing matches my own `pkill -f "Archive Watch.app"` to free the machine for
the test suite. Same family as the full-desktop screenshot: the instrument
reaching past the thing it was pointed at. **Never kill the app without
checking whether it is in use.**

**BUT THE QUESTION FOUND A REAL CRASH ANYWAY**, in exactly that path.
`StudioCallAudioTap.consume` had TWO heap overflows in a real-time CoreAudio
callback: `frames` accumulates across every buffer in the `AudioBufferList`
while the bound was checked PER BUFFER, so two 16,384-frame buffers wrote the
second one past the end of `srcScratch`; and `outCapacity` is counted in
FRAMES while the call passed `dst.count`, a SAMPLE count, letting the resampler
write 2x past `dstScratch`. A browser is the input most likely to deliver many
buffers, because the tap deliberately captures the parent AND its helpers. The
film tap and the microphone tap were always right — this one was the newest and
the odd shape. **§8.35 is a new static gate**, verified by reinstating the bug
and watching it go red.

**AND THEN THE CALL TAP WAS PROVED, END TO END, ON THE PRODUCT PATH.** The
owner left for an hour and said to keep testing until it was right. What
SCRATCHPAD item 14 has called unknown since it was written — *what a SIGNED,
SANDBOXED app gets from a process tap* — is now measured:

    AWCALL door selected=Google Chrome pid=768 objects=3 problem=none
    AWCALL app=Google Chrome samples=45568   level=0.7413 running=true
    AWCALL app=Google Chrome samples=1645568 level=0.7453 running=true   <- tone on
    AWCALL app=Google Chrome samples=1694208 level=0.0000 running=true   <- tone off
    AWCALL app=Google Chrome samples=2032128 level=0.0000 running=true

**A NEGATIVE CONTROL, not just a positive reading.** Chrome played a warbling
440/660 Hz tone; the call channel sat at 0.74 for nine ticks; closing that
Chrome dropped it to **exactly 0.0000** for eight more while `samples` kept
climbing — the tap still running, now delivering silence. **The film was
playing its own soundtrack throughout** (*Safety Last!*, `filmHasAudio=true`),
and the call channel read zero, so the tap is capturing Chrome and ONLY
Chrome. That is §8.21's 82 dB isolation, confirmed where it matters. The
sample rate corroborates too: ~48,600 frames a second is the output device's
48 kHz, resampled to the program's 44.1.

**THE TEST CHROME WAS AN ISOLATED INSTANCE**, `--user-data-dir=/tmp/aw-chrome-test`
with `--autoplay-policy=no-user-gesture-required`, because the owner's own
Chrome was full of their working tabs and clicking around in it is the same
intrusion as the screenshot and the pkill. Worth knowing for next time: the
Claude-in-Chrome extension's synthetic clicks and keystrokes do NOT grant
user activation (`navigator.userActivation.hasBeenActive` stays false), so
audio cannot be started that way at all.

`AW_STUDIO_CALL="Google Chrome"` is a new DEBUG door, for the same reason
`AW_STUDIO_CARD` is one: the picker is a two-coordinate click into a popup
menu, which is not a repeatable measurement.

**THE CROP WAS CLUNKY AND THE REASON WAS NOT "four sliders".** Owner: *"Most
people expect to crop the video frame (size and shape of the actual video
tile) rather than zoom and move ... surely, OBS has a way to do this."* §D14
modelled the tile as the preset SCALED, and a scale cannot change a
rectangle's SHAPE — so cropping was the one thing the control could not do and
zoom was standing in for it. Researched OBS's canvas (handles, drag-to-move,
corner-vs-side, Option-drag crop) and took all of it except the crop MODE:
our tile is aspect-filled, so reshaping the box IS the crop — one gesture
where OBS needs two and a modifier. **Verified on the glass**: moved, reshaped
to portrait, corner-resized, zoomed (the Pan line appears only above 1x), and
a negative control showing a scroll OUTSIDE the box changes nothing.

**Two framework facts cost a run each.** `.offset` is a render transform, so
the `NSView` behind an offset SwiftUI view stays where it was laid out — the
scroll-catcher reported `rect=690,488 650x394`, the whole pane. And AppKit
delivers `scrollWheel` to `hitTest`'s view and up ITS chain, so a
`.background` representable is never on it; a local `NSEvent` monitor is.
**And a third fault was MINE again**: the first zoom test scrolled DOWN, which
zooms out from an already-minimum 1.0x, so a working gesture read as broken
for two builds. The instrument said `inside=true` and I had not asked it.

**THE TWO SCARECROWS ARE FIXED AT THE SOURCE.** Decision 040 clusters by
normalized title before asking `_same_film`, and
`Buster Keaton's "The Scarecrow"` keyed apart from `The Scarecrow` — while
`_same_film` returns True for the pair. A double-quoted run ANCHORED AT THE
END is now the title. **Measured before shipping**: 121 titles change key into
49 clusters, every one a Keaton or Chaplin short beside its bare twin. The
first draft handled single quotes too and produced `Let's Get Movin'` ->
`s Get Movin`; the catalog said the branch was not worth its damage, so it
is double quotes only. Needs a catalog rebuild to take effect.

**AND THE SUITE FAILED ONCE FOR A REASON THAT WAS NOT THE CODE**, which is
worth writing down rather than quietly re-running. A run taken while my own
test instance of the app AND a second Chrome AND an earlier suite were all on
the machine came back **127 pass / 9 skip / 3 fail** with Kotlin degraded to
95/8/0. The same run on a quiet machine is **138 / 1 / 0** with Kotlin
103/0/0. This is the third time contention has produced a red line here
(§8.6's throttle proxy, §8.21's headset at 24 kHz), and the lesson is the
same one: **check what else is running before believing a failure**, because
a red line that really means "somebody is using this Mac" teaches a reader to
discount red lines.

Suite **138 pass / 1 skip / 0 fail** (the skip is §8.3's soak, off by default).
Kotlin **103 / 0 / 0**. macOS, iOS and tvOS all build. v1.42.480 (1492).

**TWO POST-COMMIT CHANGES, VERIFIED AFTERWARDS RATHER THAN BEFORE** — worth
naming because shipping a behavior change I had not seen is the thing this
project keeps writing rules about. Both came out of self-review, both are now
on the glass:

- a CORNER drag reads both axes (it read `dx` alone, so a corner ignored
  vertical movement): a purely vertical corner drag took the tile from the
  default 26% to **`tile 34% x 34%`**;
- changing PLACEMENT clears the tile and keeps the crop: switching to "Side by
  side" took the readout from `tile 34% x 34% · zoom 2.8x` to **`zoom 2.8x`**,
  so the placement does what it says and the host's face crop survives.

**The dedup fix needs no owner action**: `publish-db` runs daily (cron 04:30
UTC) and rebuilds the SQLite from `build_sqlite.py`, so the 49 merges land on
the next scheduled run. It is path-filtered to `series/**` on push, so this
commit does not trigger it early; `workflow_dispatch` would, if it is wanted
sooner.

### 2026-09-21 — the Mac Studio finished, and Watch Together got a transport

Owner /loop, 5-minute cron, standing prompt: *"continue to work on the
identified issues and feature buildout until you have solved for all
documented issues and we have a fully functioning OBS-like studio on MacOS for
live streaming."* Redirected repeatedly by hand — the demo video, discoverability,
code length, Tidbits, what a surface may advertise — and stopped by the owner
when the scope was done.

**THE macOS STUDIO IS BUILT AND MEASURED** (macOS-DESIGN **Part D**, §D0-§D6,
written this session and renumbered from a second "Part C" that collided with
the shipping one). A real `Window("Watch Together Studio")`: PROGRAM PREVIEW
across the top, then Inputs / Mixer / Output. All six build-order steps ship.

- The preview draws **the engine's own `CVPixelBuffer`**, published from the
  one line that hands a frame to the encoder and put on a `CALayer` as an
  IOSurface. Not a second composite — Decision 133's failure is exactly "what
  I see" diverging from "what they see". The displayed buffer is RETAINED,
  because `CVPixelBufferPool` recycles on last release and a buffer that is
  only on screen can be drawn into while the display reads it.
- **Device pickers** (§8.24). This Mac reports **four cameras** — FaceTime HD,
  Airtime, OBS Virtual Camera and the owner's iPhone over Continuity — and
  seven microphones, and `AVCaptureDevice.default` had been silently taking
  the first. A host who wanted their phone had no way to ask.
- **Output settings** (§8.25), size and frame rate locked while live because
  an RTMP ingest will not accept a change mid-publish, bitrate live because
  the encoder genuinely supports it. `config` became a `var` for one reason
  worth knowing: §6.5 restores to `config.videoBitrate` after a thermal step,
  so a stale value would have undone the host's choice minutes later.
- **A call's audio as a fourth input** (§8.26) — `AudioHardwareCreateProcessTap`
  over a named app, a third mixer channel that ducks the film as the host's
  voice does. What a SIGNED, SANDBOXED app gets from TCC is still unmeasured
  (§8.21 ran as a CLI tool under the terminal's grants), and
  `callProblem` carries the refusal so the answer lands on screen.
- **A preview that runs before going live**, which exposed that `isLive` never
  meant on-air: it has always meant "the engine is running", and on macOS the
  engine runs with no destination whenever a film is armed. Two things broke
  the moment a rehearsal existed — the Go Live button hid itself, and
  `attachIfArmed`'s `!isLive` guard silently swallowed the arm for a real
  broadcast. `isOnAir` and `isRehearsing` now say which is meant.

**PROVED ON THE WIRE**, which is the standard: settings set to 1280x720 @ 24
fps / 3000 kbps — none of them the old hardcoded default — published to a
local mediamtx and read back from the server's own recording as
`h264 High level 31, 1280x720, 24/1, 2481440 bps, aac 44100 stereo`, with the
film, the camera tile and the lower third all in one frame.

**AND THE TEN-MINUTE SOAK HAD NEVER BEEN ABLE TO COMPILE.** §8.3 is the
reliability gate and it is skipped by default; run with `--soak` it failed to
build, because its file list omits `$SHIM`. The suite's own rule found it —
*a SKIP is not a PASS* — and the case was not merely unrun but unrunnable,
which a default skip makes indistinguishable. Fixed, and it passes: 18,001
frames, **zero dropped**, 29-31 fps, queue peak 2% of cap, **memory DOWN
0.3 MB**.

**THREE DEFECTS FOUND BY RUNNING THE PRODUCT PATH ON A MAC FOR THE FIRST TIME
SINCE THE IDS WERE REGISTERED.** SCRATCHPAD had claimed since 09-18 that
"macOS can now sign in and go live"; it was true of the code and false of the
product.
1. `Info-macOS.plist` never declared `YOUTUBE_CLIENT_ID`/`TWITCH_CLIENT_ID`,
   so `info(...)` returned nil on every Mac build ever made, and it lacked the
   OAuth redirect scheme (the bundle id).
2. With those fixed, pressing Continue at Google **killed the app**:
   `ASWebAuthenticationSession` is not `NS_SWIFT_UI_ACTOR`, so its completion
   closure inherited main-actor isolation and macOS delivers it on an XPC
   reply queue. `{ @Sendable ... }` fixes it. **The Mac has now signed in.**
3. The first sign-in showed one sentence TWICE — the shared row and all three
   go-live sheets each drew the readiness warning. Removed from all three.

**AND THE OAUTH SCREEN STILL SAYS "Google hasn't verified this app."**
Verifying the BRANDING was not verifying the APP for a sensitive scope. The
demo video is recorded (`~/Desktop/ArchiveWatch-OAuth-demo.mp4`, 73 s) with
one caveat written beside it: the consent screen collapsed the scope into
"already has some access" because that brand account had granted it before.
Revoke at myaccount.google.com/permissions and re-record those 20 seconds.

**WATCH TOGETHER ROOMS: a transport, and it is DEPLOYED.** SHAREPLAY §11,
designed in answer to the owner's questions and built across five languages.
A host publishes STATE, never the playhead; clients extrapolate; the clock
comes from Cristian's algorithm keeping the **smallest** round trip, never the
average, because the error bound is RTT/2. Drift is closed by a 3% rate nudge
(Decision 081's rule for captions) and only seeks past two seconds. Joining
ships on macOS, tvOS, iOS, Android phone, Android TV, Fire TV and the web;
hosting is macOS only and that is SETTLED — the owner ruled rooms exist to
serve a live stream. **Roku has the rule and the poll task and NO surface**,
and PARITY says so.

**TIDBITS TRIVIA FOUND A REAL HOLE.** Asked what could be learned from it:
its own screen says *"The PIN is on the host screen, not the projector — the
room code alone cannot drive the show."* This transport had NO auth, so any
guest who heard a code could pause somebody's broadcast. Fixed with a
`hostKey` returned once at creation and asserted live (guest write 403, room
unchanged, a GET never carries it). **The owner corrected my reading** — 
Tidbits has one host and several surfaces, not guests who might drive — and
the correction is in §11.12 rather than smoothed over.

**DEPLOYING FOUND WHAT NO TEST COULD**: the Worker is **not** on
archivewatch.org (that is GitHub Pages) but at
`archivewatch-pulse.benwilkoff.workers.dev`, and all three clients were
pointed at the site. Every test passes a base URL, so every test was happy.

**THE ANDROID MARQUEE HAD NO RIGHTS GATE OF ITS OWN.** From the owner seeing
"Dollar Store Killers" (2025) on the hero: its archive item lists
`collections: ["prelinger"]`, so the audit bucketed it `safe_gov` while
recording `rightsEvidence: "source_unverified"` — a field no client can read.
Android's hero used the HOME gate, so it had been headlining **The Pink
Panther, The Grapes of Wrath, Gentlemen Prefer Blondes, Frankenstein (1931)**
— the owner's 09-20 complaint, only ever half-answered. Fixed on all four
platforms. **347 modern-year items sit in KEEP buckets on unverified
evidence** (Taxi Season 1 among them) and that is an owner call, not absorbed.

**WHAT A SURFACE MAY SAY.** Owner: *"You shouldn't advertise features that
don't exist on the platform you are currently on, but you should definitely be
able to share what the current platform can do."* That sharpens Decision 131,
which had surfaces explaining their own absences — an explanation of something
unavailable is still an advertisement for it. `WatchTogetherHere` derives the
list, because five surfaces describing a feature in their own words is five
chances to promise something.

**TWO INSTRUMENT FAULTS OF MINE, both the same shape.** §8.6 back-pressure
failed because I had a wrangler, a mediamtx and a soak server running at once
and the throttle proxy could not create congestion. And **§8.21 was failing
because the owner was USING their Mac**: the tap follows the default output
device, a headset in call mode runs at 24 kHz, and the test tones resampled to
nothing while the control came back louder than the signal. It now SKIPS with
the device rate in the sentence — a red line that really means "somebody is
using this Mac" teaches a reader to discount red lines.

**I leaked the owner's screen again**, and the fix is the instrument rather
than the care taken: a region capture of the Studio's own bounds caught a
Minerva grading queue with student names in it, because the window was not in
front at the shutter. Deleted unread. The memory already said "activate first,
then capture its bounds"; that is a RACE. `tools/mac_window_shot.swift` uses
`screencapture -l<CGWindowID>`, which captures a window's own content whatever
overlaps it. **Never pass `-R` on the owner's machine.**

Suite 135 pass / 2 skip / 0 fail (the soak, run and passed separately; §8.21,
machine in use). Kotlin 89/0/0.

### 2026-09-20 (evening) — both phones proven, and three things macOS had never learned
Same standing /loop. The owner supplied the two things that were blocking:
YouTube sign-in plus camera/mic on the iPhone 12, and the Pixel's adb pairing
code.

**BOTH PHONES NOW BROADCAST END TO END.** iPhone 12 to YouTube on the product
path — `AWCAM attached camera=Front Camera mic=iPhone Microphone`, `AWPUB
publishing`, `AWPROV provenance cleared 20s after going live` — **confirmed
from YOUTUBE's own side**, the channel's `liveBroadcasts` totalResults going
59 -> 61. Pixel 8a to a real server with film, camera tile and audio
(mean -27.3 dB), read back from the server's own recording. First phone-class
Android numbers ever: **20-22 fps against the Google TV dongle's 13**.

**THE FIRST PHONE FOUND TWO DEFECTS NO TELEVISION COULD.** The display pass set
`glViewport` to the whole host surface — right where both surfaces are 16:9,
wrong on a 1080x2400 phone, so the program went to 2.22:1 and the owner
reported the film "heavily stretched vertically". The §9 warning that "the
viewport belongs to the surface" was already written, from this same defect in
its other form, and it named 1920x1080 as the host's size: that is how the
assumption survived. And **`filmAspect` was declared with a 16:9 default and
assigned by NOTHING**, so every film that is not 16:9 was published stretched —
most of this catalogue, since a silent film is 4:3. Caligari went out filling a
1.778 frame with no pillarbox; it now spans x=160..1120 of 1280, exactly 1.333.

**THE OWNER'S RULE ABOUT WHAT THE FEATURE IS.** Shown that Google TV and Fire
TV were quietly offering a film-only broadcast, they gave a better rule than
either option offered: *"a broadcast with no camera and no microphone is not
watching together ... everyone might as well just watch the movie on their
own."* Decision 132 — the gate is that the HOST can be in the show. Android
Watch Together now means the phone and nothing else.

**AND THE ANDROID TWITCH PATH HAD NEVER OPENED THE HOST AT ALL.** `startIfArmed`
has two exits and the Twitch branch returned without `openHost`, so every
broadcast reaching a real Twitch destination carried the film and nothing of
the person watching it. The bench path had it, which is why the harness never
noticed. Separately `openHost` was a one-shot against a camera texture the
render thread had not created yet — the microphone had had a retry since it was
written, the camera never did, and that asymmetry was the whole bug.

**THREE THINGS macOS HAD NOT LEARNED FROM THE TELEVISION**, all found by
reading tvOS's code rather than the docs, and all the same shape — a behaviour
written into one platform's file and believed to be the product's:
camera-stall RECOVERY (lived in the tvOS view; macOS borrows iPhones and drops
the same way); the **"film's audio is not being sent" warning** (lived in the
same view, and tvOS needs it LEAST — it pulls audio by film position, while
macOS and iOS use the tap that actually fails); and the **Continuity preset
CRASH fix**, which had been applied in `StudioContinuity` alone while the
shared host-camera path still set a preset before adding its input. All three
are now shared, and the Mac was made to BROADCAST rather than merely compile:
camera, mic, both tracks, theatre at 729 px of 1920.

**`.inputPriority` IS UNAVAILABLE ON macOS**, which is the platform that fix is
most for. Copying tvOS's line verbatim would not have compiled — the macOS
verb is to leave the preset at its default `.high`, which negotiates instead of
demanding.

**PARITY WORK THE OWNER ASKED FOR**: *"close gaps that can be closed on any
platform."* Camera placement was broken everywhere — **"Theatre row (you along
the bottom)" was "corner" moved 64 pixels down**, the same tile in the same
corner, on every Apple platform. Android had two of the five placements
(a boolean and a hardcoded corner); tvOS had ONE, with `layout: .corner`
hardcoded in the request. All three fixed; `StudioLayoutTest` pins the Kotlin
numbers to the Swift ones so they cannot drift.

**FOUR INSTRUMENTS LIED TODAY**, which is the recurring lesson rather than a
footnote. `devicectl --console` captures STDOUT only, so every `awdiag` line
(NSLog) was invisible and four launches read as "the harness cannot deliver
environment variables" — it delivers them fine; the DOOR was on the tvOS root
and iOS has its own. `strings` found neither my new literal nor `AWCAP` in a
binary where `AWCAP` demonstrably prints. `-v error` suppresses
`volumedetect`'s own output, so every film read as silent. And a devicectl
screenshot SUCCEEDED against a sleeping television, producing a black frame
that looks exactly like an app rendering black.

**Corrections owed**: I said Android had no OAuth at all — it has Twitch's
device flow, a token store, a sign-in screen and a configured client id, and
that stale note is why Android platform testing kept being deprioritised. I
said the 20-second provenance expiry explained the owner's overlay complaint —
it does not, the expiry works. I wrote a comment into the codebase asserting
`devicectl` could not deliver environment variables, which was never
established, and removed it. And a scripted correction HALF-LANDED: the python
assertion failed on one file while the commit went ahead, so the repo briefly
carried the fix in PARITY and the falsehood in SCRATCHPAD.

**Still owner-gated**: a Twitch device code on the Pixel (raised 18:04, lapsed
unapproved) — one browser approval and Android is proven against a real
platform rather than a bench. And the tvOS placement picker is built and
suite-green but UNPHOTOGRAPHED: `devicectl device capture screenshot` fails on
Ben Bedroom with `com.apple.Mercury.error 1001` whenever the app is actually
rendering, and succeeds only when the panel is asleep.

Suite 110 pass / 1 skip / 0 fail; Kotlin 87 / 6 skipped / 0 fail.

**LATER THAT EVENING — one defect shape, five times, and three blockers that
were never real.**

**THE SHAPE**: a value a host sets that never reaches the engine. Found in
`GoLiveTV.request()` (`layout: .corner` hardcoded), in `DetailView`
(`setLayout(.corner)` hardcoded), in the macOS SHEET (`request.layout` simply
not read, so every Mac broadcast went out as `corner` however the host chose —
and the macOS DOOR waited for `isLive` and set it, which is why every bench run
I had ever done looked right), in Android's engine (read once at arm, so the
picker was inert on the ONE platform whose picker exists only while live), and
in the macOS panel (opening on `.corner` over a show that was doing something
else). Each was found by DRIVING the product, and each one only because the
previous made me look. `StudioSession.armLayout` now removes the timing
question rather than adding a sixth caller that remembers.

**AND I PRODUCED A FRESH INSTANCE WHILE WRITING ABOUT THE OTHERS.** The
camera-stall recovery and the film-audio warning went into
`StudioSession.startPump` and were committed as reaching "macOS and iOS".
**iOS never arms or starts that object** — its container owns an engine and a
loop of its own — so both were inert on the phone, and `StudioControls_iOS`
was reading a warning nothing wrote. The shared TYPE looked like shared
BEHAVIOUR. It surfaced not by re-reading code but by running §6.4 and finding
the publisher's counters missing from the phone's diagnostics: I went looking
for a logging gap and found a behavioural one.

**THREE BLOCKERS THE DOCS ATTRIBUTED TO THE OWNER, NONE REAL.** "Android has
no OAuth at all" (it has Twitch's device flow, a token store, a sign-in screen
and a configured client id — nobody had signed in). The iOS Local Network
prompt (an iPhone and an Apple TV both published to a local server on the first
attempt, no prompt). And item 9a's iOS encoder readout, framed as needing "a
screenshot" — it is a log line, and it says `hardware=true`. Each had been
steering what got worked on, including by me. Killing the second one closed
FOUR rows in ninety minutes: iOS placement on the wire, chat on iOS and tvOS,
and §6.6's reconnect (0.7 s, agreed by both the app and the server).

**§6.4 PASSES ON A PHONE** — queued 0 / 30 fps / 0 dropped, then 1.2-1.6 MB /
1.8 fps / 834 dropped with audio unbroken at 43.8/s, then recovery. An earlier
run of the same test "passed" while nothing happened to the stream, because I
measured `pts_time` from the recording — MEDIA time, continuous by construction
(§9.zzzzz, written down as a negative result rather than quietly re-run).

**PARITY CLOSED**: all five camera placements on iOS, macOS, Android and tvOS,
each proved ON THE WIRE; cards on Android (its panel, its words pinned to
Apple's by test); camera-stall recovery on Android, INDUCED on hardware by
making another app take the camera — where its first readout said "no camera"
over a camera that had just reconnected, because it asked a stale `problem`
string instead of what the re-open returned.

**Still owner-gated, and unlike the three above these are real**: a Twitch
device code on the Pixel (a browser approval), and whether tvOS should have
cards at all given Rule 8.8c keeps that surface to two channels and a rotation.

### 2026-09-20 (Watch Together loop) — the mixer in numbers people read, macOS and Android catching up, and a home screen that trusted the uploader
Owner /loop, 5-minute cron, same standing prompt; redirected several times by
hand — the mixer's visuals, the camera's orientation, iPhone/Android end to
end, SharePlay guest audio, and finally the home screen.

**THE HOME SCREEN WAS ASKING THE UPLOADER, NOT THE AUDIT.** Owner: *"I keep
seeing nazi movies, controversial films, and things with questionable public
domain status."* Home's whole rights gate was `rightsStatus IN
('public_domain','creative_commons') OR year <= 1977`, and `rightsStatus` is
what the ARCHIVE ITEM claims — the field `TVOS-STUDIO-RUNBOOK` §3 already
warns about, which the Studio heeded and Home never did. At the top of Home's
own popularity order: Yojimbo, The Pink Panther, The Grapes of Wrath, High and
Low, Jason and the Argonauts, all `public_domain`, all still owned. Three
tiers now, all from the audit: Home takes KEEP buckets only; `presumed_pd` may
not carry a FOREIGN film, because it is a US renewal-lapse assumption and the
**URAA (1996) restored US copyright in foreign works** (that one rule removed a
Criterion shelf — Tokyo Story, The Seventh Seal, Harakiri, Wages of Fear); and
the HERO takes positive evidence only. **Every Nazi propaganda film is
`presumed_pd` and leaves the marquee while the Allied evidence is `safe_gov`
and stays** — no other field separates those. Android and the tvOS TOP SHELF
carried the identical defect and were corrected too; Roku had it right since
Decision 113.

**macOS AND iOS HAD NOT LEARNED THE 48 kHz LESSON.** The ring and the
sample-buffer retain fixes were shared and arrived free; the resampling did
not. Both tap paths were sample-DROPPING — 35.6 dB SNR at 440 Hz falling to
**10.1 dB at 8 kHz**, aliasing nearly as loud as the signal, on a third of the
catalogue and on the host's own voice. tvOS's `AVAudioConverter` could not be
copied (the tap callback is real time), so `PolyphaseResampler` builds its
kernel once: **95-107 dB** after, guarded by §8.17 with the old hold as the
control. They were also missing the 0-10 mixer and the auto-duck TOGGLE —
`StudioSession.setAudio` had no `duckEnabled` parameter at all, it stopped at
the engine — and the camera-stall warning.

**ANDROID COULD NOT CARRY THE HOST AT ALL**, and a PARITY line I wrote that
morning said otherwise ("its faders are still raw amplitude" — there were no
faders). The manifest declared only INTERNET; there was no `AudioRecord`
anywhere; the camera's RECEIVING end was complete with nothing to feed it.
Built on the owner's go-ahead: Camera2 (no new dependency), `AudioRecord` on
VOICE_COMMUNICATION, a mixer that **mixes INTO the film's buffers and drives
nothing** — because §9.qq is what a second clock cost this platform — the
shared 0-10 scale, and permissions asked at the point of going live,
google-flavour only. 12 tests with controls. **None of it has run on hardware**
and PARITY says so.

**THE §8 SUITE HAD NOT BEEN RUN SINCE 09-19 AND FOUR OF ITS CASES WERE LYING.**
§8.2 asserted the BUG (`prompt=consent`, the thing that sent the first
broadcast to the wrong channel); §8.13 asserted two gates deliberately replaced
by better ones; §8.11 measured the harness's own keychain entitlement; §8.9
demanded a credential withdrawn on 09-18. Each had been failing since the day
its subject was fixed. And the Kotlin back-pressure case failed for a reason
none of my three hypotheses covered: **a stale listener held the proxy's port**,
so the publisher reached mediamtx unthrottled while a TCP-only readiness probe
saw "something is listening". The proxy's own log said so and the test was
discarding it. 13/4 -> **82 pass, 1 skip, 0 fail**.

**WHAT I BROKE, AND IT IS THE POINT OF THIS ENTRY.** Chasing whether SharePlay
could carry guest voice, I put a debug probe inside `WatchTogether.adopt()`,
ON BY DEFAULT, in the product's own join path — and broke SharePlay, which
shipped as Decision 098 and which the owner uses. Four separate
self-inflicted faults in a row: an unbounded 50/s flood; a verdict written
where a tap-launched app could not record it; a CRASH from `data[0]` on a
`Data` SLICE (the subscript is an absolute index, and `count` reads fine on a
slice, so the `>= 5` guard passed and the next line trapped); and confusing
launching the APP with starting the ACTIVITY. Reverted to byte-identical, and
`VoiceFrame` + §8.18's 16 assertions are what survive. **A working feature
outranks a measurement and I inverted that for several rounds.**

Also corrected: SharePlay is not FaceTime (the messenger sends raw `Data` and
guest voice IS buildable — SHAREPLAY §5 is the rule, written before the code
this time); a `GroupSession` CAN be activated programmatically when a call
exists; and the camera's orientation cannot be read at all — `AVCaptureDevice.h`
says external cameras report 0 "even if they physically rotate" — so after
trying a host-stated Portrait option and finding it both wrong-way-round and
82% of frame height, the feature is **landscape only** and the sheet says so.

### 2026-09-19 (Watch Together loop) — the Continuity camera crash and the camera tile, both fixed on the glass; the audio artifacts survive four hypotheses
Owner /loop: "get Apple TV streaming working end to end ... close all
documentation and testing gaps ... until all aspects of streaming to YouTube
and twitch work from Apple TV using continuity camera (with audio and videos
working)."

**THE CONTINUITY CAMERA WORKS END TO END ON THE APPLE TV.** Two bugs, both
found on the first runs that ever had a phone attached, both verified from the
server's own recording rather than the app's claims.

- **The crash**: `-[AVCaptureDevice _setActiveFormat:...sessionPreset:]
  Unsupported format ((null))`, signal 6, reproduced three times. A Continuity
  Camera will not let the SESSION drive its format from a preset. `.inputPriority`
  removes the call entirely. The first fix was WRONG and the device said so —
  it chose the preset with `canSetSessionPreset`, which answered TRUE for
  1280x720 and crashed anyway; logging `cam.formats` showed the camera HAS
  1280x720 twice, so the format was never missing.
- **The missing tile**: nothing retained the `AVCaptureSession`. It was a local
  inside an `if` block; ARC freed it, capture stopped, and every log line still
  said success because `startRunning()` had succeeded a moment earlier.
  `AWCAM frames=0` for a whole run, then `frames=4482 (+30/s)` after the tap
  took ownership. The tile is now in the program frame, bottom-right, measured.

**Both platforms are READY from the television** — YouTube (Learning is Change,
the `liveStreamingNotEnabled` block gone) and Twitch (licbhwilkoff) — and real
broadcasts were created from the Apple TV with the camera attached.

**THE AUDIO ARTIFACTS ARE FIXED, and the bug was one line in `AudioRing.read`.**
`start` was computed from `writeIndex - have` — the NEWEST `have` samples. The
type has no read index at all, so every read returned the most recently written
chunk and silently skipped everything buffered behind it, while `available -=
have` kept FIFO books over a LIFO read. With 120-300 ms in the ring against
~20 ms reads, the mixer took the newest 20 ms and discarded the rest, over and
over. Reading from `writeIndex - available` (the oldest unread sample) fixes it
and stays self-consistent across reads. Measured against the source film, with
the control that gives it meaning (source vs itself 0.988, source vs unrelated
content 0.002):

| | match to film | clicks |
|---|---|---|
| before | 0.189 / 0.052, positions scattered | 0.17/s |
| after | **0.973 / 0.991 / 0.998**, positions exact | **0.00/s** |

**AND THE FIX WAS TRUE OF ONE FILM.** Every measurement after it used
`steamboat_bill_ipod`. On `the-docks-of-new-york` the broadcast still failed
to match its source (0.024-0.051 against a control of 1.000) — real audio,
wrong content — because that film is **48000 Hz** and `makeConverter` built
its OUTPUT format at the SOURCE rate, so it entered a 44100 mixer 8.8% fast
and drifted for ever. `acceptExternalPCM`'s contract ("interleaved stereo
Float at the program rate") was violated by every film whose rate did not
happen to match. Output is now built at `programRate` and `AVAudioConverter`
resamples; on the wire that film went to **0.992 / 0.993 / 0.958**, and
`decodedAhead` -0.51 -> +0.42, `dropped` 449-and-climbing -> 87-and-flat.

**A SAMPLE OF THE CATALOGUE says this was a third of the feature**: of 18
readable gate-passing films, 11 are 44100, **six are 48000** and one is 8000.
Guarded by §8.16, which asserts the programme-rate contract across five
source rates with a control that builds the old format and requires it to
fail. The owner's standing "vary test content" rule is what surfaced it.

**The owner's "clicking" was the SAME bug** — the clicks were the seams where
fragments butted together — so one fix closed both complaints.

**The method is the lesson, not the fix.** Six instruments called this audio
clean for a day (click detection, packet cadence, drift, levels, spectra, a
throttle test) and every one was accurate and useless: correctly-formed chunks
in the wrong order have no discontinuities, perfect timestamps, the right level
and the right spectrum. Eliminated on the way, all measured: congestion,
pipeline state, timestamp drift, TLS (the same artifacts arrived over YouTube's
plaintext ingest), the mono fallback, queue ordering, sample rate, channel
interleaving, write length, ring overflow, and a spectrogram comparison whose
own control refuted it (unrelated film content scores 0.923). What broke it
open was the owner supplying the DELIVERED file: our own bench recording failed
to match the film exactly as badly as YouTube's, which moved the fault inside
our pipeline; dumping the DECODER's PCM one stage upstream then bisected it in
a single measurement (0.993-0.997, position advancing exactly in step), leaving
only the three files downstream of it.

**Three observability gaps closed on the way**, each one having cost a wrong
inference: `AWCAM` (a camera counter — `filmFramesPulled` existed for the same
reason and the camera had none); `AWGATE` (a rights refusal set an on-screen
sentence and returned, so a refused run and a door that never fired were
identical in a log); and `AWPUB` — `grep -c awdiag RTMPPublisher.swift` returned
**0**, so a publish that never connected left no trace, and I wrongly inferred
exactly that before the owner said the page simply had not refreshed.

**`docs/TVOS-STUDIO-RUNBOOK.md` is new** — the run recipe that existed only as
scattered facts and cost an hour: waking via `atv_scenario.wake_tv()`, the two
devices both called "Ben Bedroom", choosing a film by `rightsBucket='safe_pd_age'`
(4,210 rows) rather than `rightsStatus`, `--console` and screenshots being
mutually exclusive, and `DiagFile` truncating on every launch.

**Still open**: the artifacts; the Continuity MICROPHONE (`micPort=none` every
run — the SDK offers no way to enumerate a paired device, so `audioSessionInputs`
only exists on one the picker handed over); and the camera dropping repeatedly
(observed four times), for which detection now exists but recovery does not.

### 2026-09-18 (Watch Together loop, daytime) — the first YouTube broadcast, the television's 75-second audio lead, and a macOS studio that had never been run
Owner /loop, same prompt: stream PD films to YouTube and Twitch as "Watch
Together" / "Watch Together Studio", Apple first, research hard, test on real
devices. Mid-session the owner left home and redirected to macOS: "all of my
devices are now at your disposal ... fully build out the macOS app for live
streaming to both YouTube and twitch."

**WATCH TOGETHER NOW BROADCASTS TO BOTH PLATFORMS FROM AN APPLE TV.** The first
YouTube go-live went out to "Learning is Change", confirmed from YouTube's side
(`liveBroadcasts` 34 -> 35, id `H96F1xNoJRo`). Twitch has worked since 09-17.

- **The television's audio ran 75 SECONDS ahead of its picture**, on every
  broadcast the feature had ever made. The 8m16s soak's "15 ms" was a DRIFT
  proxy and blind to a constant offset, which is what it said it was. Cause: the
  tee was fed by the player's BUFFERING, so the first packet it ever saw came
  from the buffer head. Now +0.20 s and flat, via an architecture that DELETES
  the tee - the Studio PULLS audio by film position, so sync is a property of
  the request rather than a correction applied afterwards (§9.rrrr-§9.tttt).
- **YouTube was blocked by one undeclared `part`**: `liveStreams.insert` set
  `contentDetails.isReusable` in its body while declaring only
  `snippet,cdn,status`. And the go-live CHANNEL was the personal default because
  `prompt=consent` never offers Google's Brand Account chooser -
  `prompt=select_account consent` does (§9.vvvv).
- **macOS went from never-tested to a working studio.** It had a go-live sheet,
  platform picker and sign-in since §9.ttt and no way to reach any of it without
  a human clicking, so a bench run recorded zero bytes. `AW_STUDIO_MAC_GOLIVE`
  drives the same commit chain; camera, microphone, five layouts and three
  overlay cards are all verified from the server's own recording (§9.xxxx).
- **A crash that killed the app at the END of every macOS broadcast**: the
  `MTAudioProcessingTap` held an UNRETAINED reference, and its real-time
  callback outlives the mixer. Fixes iOS too - same tap path; tvOS is unaffected
  because it pulls instead.
- **Bitrate is settled**: 1080p30 with ZERO dropped frames at 4 and 6 Mbps
  locally, 13 at 8 and 552 at 10, and VideoToolbox delivers ~70-75% of whatever
  is asked. The uplink is 68.3 Mbps with 854 ms responsiveness under load, so
  the Twitch drops at ~4.2 Mbps are bufferbloat, not the device and not Twitch.

**THE RECURRING FAULT, named because it appeared six times in one day**: a
readout that describes the MECHANISM rather than the OUTCOME. The tvOS warning
asked "did the tap attach" - permanently false there - while the owner listened
to audio it said was absent. Three go-live gates, a camera path and a Continuity
attach all refused in SILENCE, making four different causes produce identical
evidence. A door logged "live" from intent it had just recorded. And the A/V
tool keyed on a burst's PEAK, putting half a marker of bias in every absolute
number - caught only because the bias scaled with the stimulus, which a real
offset cannot do.

**Two corrections owed and recorded rather than smoothed over**: a SKIPPED test
was reported as a passing one (the app never entered the code under test), and a
"fix" for the Continuity crash addressed the microphone when the crash was in
the camera path.

**For the owner**: sign-in on the Mac (Twitch is a phone-approvable device code;
YouTube needs the browser sheet on that machine), and one Apple TV run with the
phone attached to locate the Continuity crash - it is instrumented to name the
failing call on the first attempt. Archive Watch's own YouTube channel is inside
its 24-hour activation and needs nothing further; the token is already on it.

### 2026-09-18 (Watch Together loop, overnight) — the Studio's plumbing measured end to end, and the instruments that lied about it
Owner /loop, 5-minute ticks, same prompt as 09-17: stream PD films to YouTube
and Twitch as "Watch Together" / "Watch Together Studio", Apple first, research
hard and test on real devices.

**The night's shape: almost every defect was something believed rather than
measured, and several were in the instruments.** Rules in
`docs/WATCH-TOGETHER.md` §9.mm-§9.zz.

- **Android had never carried AUDIO on the product path.** `audioTapFor()` was
  called from nowhere — the tap, the AAC encoder, the priming correction and
  Decision 129's A/V numbers all existed, and the wire did not. A Media3 audio
  processor belongs to the `AudioSink` chain, fixed at `ExoPlayer.Builder`
  time, so the only moment it can be installed is when the player is BUILT;
  asking for it at go-live is too late to reach anything. Every Android
  broadcast had published `tracks: [H264]`.
- **Then Android's two clocks, +19.6 SECONDS apart.** Video was stamped by a
  FRAME COUNTER (`frame * 1s / fps`), audio by its sample count. They agree
  only while the renderer holds the nominal rate, and this dongle does 13 fps.
  Invisible until audio existed at all. One `showStartNanos` now feeds both,
  and the audio clock counts OFFERED bytes so refused PCM stops becoming
  permanent lag: **+19,613 ms → -315 ms over 117 s**.
- **The 10.5 fps ceiling was mostly BOXING.** Both send paths built their FLV
  tag as `mutableListOf<Byte>() + data.toList()`, boxing every byte of a 50 kB
  keyframe on the render thread. Video drain 16.5 → ~3 ms, audio 29 → ~6 ms.
  The RTMP handshake also came off the render thread (it stalled every
  broadcast's first 2.3 seconds at fps=1).
- **And what remains of that ceiling is real: the dongle has NO hardware H.264
  encoder.** Both AVC candidates are software; `Dongle R 4K` is a playback
  device. So ~13 fps is a hardware floor, and Decision 129's "37.4 ms a frame"
  was measured on a device that cannot encode in hardware at all. The encoder
  is now chosen explicitly, hardware first. **Apple's is hardware, measured**
  (`hwenc=true`, M3, 30 fps, 0 dropped).
- **The Mac bench door was broadcasting the owner's ROOM.** `StudioSession`
  attaches a mic tap whenever macOS has granted permission and `micMuted`
  defaults to false, so every bench run carried whatever could be heard near
  the Mac — and a level measured that way was reported as "the film's audio"
  when it was room tone. ~88 MB of recordings deleted; the bench now mutes the
  mic unless asked. Same family as the full-desktop screenshot: **on the
  owner's machine the instrument must not reach past what it is pointed at.**
- **What the platforms actually publish, and what we actually send.** YouTube's
  encoder page fetched (2 s keyframes, CBR, AAC 128 stereo, 4 Mbps @720p30);
  **Twitch's could not be read** and no blog was accepted in its place. Apple
  verified from the server's recording: High profile, level 4.0, keyframes at
  **2.00 s**, AAC-LC. Android moved **Baseline → Main** — asking for High had
  been inert and silent, because the codec advertises no High — and its level
  is now an honest 4.1 rather than an over-declared 5.0.
- **A change the research killed**: YouTube's table says CBR, so Apple was
  about to move to `kVTCompressionPropertyKey_ConstantBitRate`. The SDK header
  says it "is not intended for general streaming scenarios". Reading the
  framework's own header beat following the platform's table.
- **Instruments that lied, again, in both directions**: `ffmpeg -v error` hides
  `volumedetect`'s output entirely, so a normal audio track read as "zero
  samples decoded" twice; container PACKET flags reported one keyframe in 41
  seconds where frame `pict_type` showed 21 at exactly 2.00 s; mediamtx's fMP4
  parts do not decode standalone; `adb logcat -d` HANGS rather than failing
  when a device drops off network ADB; and a "control" that set a mute one line
  after `play()` tested nothing, because the engine is built asynchronously and
  `engine?.setAudio` was a no-op on nil. **A control that cannot fail is not a
  control.**
- **For the owner**: an Apple TV that is ASLEEP is not woken (item 9a) — the
  tvOS/iOS encoder reads need only a screenshot at a waking hour. Still open:
  the two OAuth client ids, the Pixel pairing (now the gate on the last Android
  performance question), and a decision the Studio should not take alone —
  Apple sends 1080p30 at 6 Mbps where YouTube recommends 10, and closing that
  means either demanding a 10 Mbps uplink of the host or dropping to 720p.

### 2026-09-17 (audit loop) — The uploader-synopsis pass is DONE; misdated moderns and off-air tapes hidden by table; a spliced catalog repaired
Owner /loop, 5-minute ticks: "uploader information and reviews instead of
information about the film ... every piece of information ... accurate and
unbiased."
- **Every visible `synopsisSource: archive` item has now been read by the
  agent** — 0 of 4,057 unreviewed (was ~8,140 on 09-16). 120 per tick via
  `metadata_review.py select --limit 120 --source archive`, decisions keyed
  by id prefix, `apply` stamps `agentReviewHash`. Totals at the end: 3,328
  rewritten, ~4,000 kept, the rest nulled. Classes closed on the way, each
  measured before it became a rule: NARA/DoD/USIA header dumps, Media History
  Project boilerplate, Hoffmann/Dewenter collection biographies, California
  Revealed `Description:/Source:/Rights:` wrappers, Prelinger "shots to be
  logged", home-movie catalog-id and `N min., color:` prefixes, `notes on
  can` tails, drive-in compilation tails, Fleischer Screen Song boilerplate
  (x25), Bill Sprague "no complaints" stubs (x20+), Public-Domain-Day tails,
  "Aired during …" commercial breaks, and the AI-colourised apologies.
- **Two new id-keyed tables**, re-applied by remediate every build:
  `shared/editorial/not_films.json` (`excluded=True`, `excludedReason:
  not_a_film` — ~350 entries: off-air VHS network blocks typed "commercial",
  full newscasts, studio cartoon/feature collections (Disney, Lantz, WB,
  Marx Brothers), fan mashups and machinima, MIT OCW courses, recipes, rants,
  conspiracy videos, and copyrighted features wearing silent-era years —
  The Crow 1919, Titfield Thunderbolt 1919, Journey to the Center of the Earth
  1910, a 2025 Dupieux feature 1912) and `year_corrections.json` (~35: The
  Third Man 1943→1949, Flash Gordon 1969→1936, Cinderella 1907→1922 …).
  Hides of television are NOT taken here — Decision 027 reserves them.
- **Incident**: a backgrounded `overlay_publish.sh` woke during a local
  apply; the two writers interleaved and the spliced 133 MB file was
  published (publish-db failed on it; no bad DB shipped). Repaired from the
  three intact segments + the rolling SQLite's blobs (minus the 2,189
  episodes build_sqlite materialises), ~150 excluded items lost to
  re-derivation. `catalog_release.py publish` now refuses a file that does not
  parse; the publish step is foreground-only and skips a tick when a build is
  in flight. Memory: `catalog_write_race_2026_09_17`.
- Also: `_COPYRIGHT_CLAIM` learned "rights are reserved for"; a
  whitespace-only synopsis is nulled; Space: 1999's "Dragon's Domain" was
  credited to Michael Crichton (Charles).
- **For the owner**: the television rights list grew (full series of Fawlty
  Towers, Space: 1999, Planet of the Apes 1974, The World at War, Here's Lucy,
  Doctor Who seasons, ITV sitcom bundles); `gov.nps.rmrs.wildfire` is a 2000s
  USDA video wearing 1929; `The White House Story` (1960s) wears 1897.
  Next audit fields per Decision 124: `director`/`cast` from the Archive
  `creator` field, subject-inferred genres.
- **Later the same night — every other displayed field, measured**:
  - *Credits*: 637 no-id directors / 249 casts, almost all right (the D125
    anchors). Nulled 13 "Unknown/n/a/Uncredited"; nine "Public Domain
    Animation 19xx" reels wore TMDb ids whose credits were Chinese generals.
  - *The rights hole the credits pass exposed*: 184 visible 1970s features
    with an anchored cast (Eraserhead, Suspiria, Young Frankenstein, A Bridge
    Too Far) sat at `rightsAudit: None` — no id, no `imdbVotes`, so D114's
    5,000-vote gate never saw them. `tools/anchor_rights_footprint.py` (local:
    TMDb → OMDb) writes `shared/editorial/anchor_footprint.json`; remediate
    carries the votes (id fields stay cleared); the audit's own rules hide
    47 + 4. Then the LOOP: a hide made the item excluded, the anchor skipped
    excluded items, the residue strip took cast + votes, the reconcile un-hid
    49. Fixed: the anchor judges excluded items, a stripped anchored cast is
    restored from `tmdb_cast_cache`, the cleared-residue strip keeps the
    footprint. Also: a government-collection item never anchors (a NASA
    "Avatar" wore Sam Worthington); an item under half its feature's runtime
    is an `excerpt` (Close Encounters' Mothership Scene, 981k-vote Twelve
    Angry Men → the promo rule).
  - *Genres*: 243 tags rested on a TITLE word; "adventures"/"noir"/"western"
    are blind there and inside the show's own name as a subject (29 Ozzie &
    Harriet episodes were "Action"). *TV items wearing an unverified FILM
    match*: 87 cleared (Betty White Show → Planet of the Apes, The Flash →
    Muriel's Wedding) — an episode has no aka. *Far-year matches*: 4.
    *Residue*: writer/studio/keyword/rating on id-less cast-less items.
  - *Titles*: brand prefix, subtitle-language and ".3gp/.HD" tails, wrapping
    quotes, all-caps audited titles (132 visible); `title_corrections.json`
    (34) has the last word. *Reviews*: 12 file-quality complaints off the
    "From archive.org viewers" shelf; a full re-score would have dropped 485.
  - *TV spines*: every episode overview is TVmaze's (unstamped). *Language*:
    122 raw values, rendered nowhere.
- **Later still (owner stopped the loop ~06:10 MT)**: OMDb's "Plot" for
  obscure silents is often an IMDb user review ("*** (out of 4)", "I strongly
  suspect some of this film is missing") — `_OMDB_REVIEW` extended, 31
  nulled; a checked API is not a checked FIELD. Reviews shelf: file-quality
  complaints and contact/licensing requests come off (`comment_fit` +
  remediate re-judge; a full re-score dropped 485 genuine ones, so only the
  NEW signals re-judge). The daily publish-db summary now reports
  `synopsis.unreviewed` / `synopsis.unstamped` (both 0); the first day's
  drift was the ~150 corruption-lost items re-ingested by discovery —
  reviewed, and a `keep` now stamps `synopsisSource: archive` (16 had
  reached the client unlabelled). The rights confirm (archive.org refuses
  CI) now runs inside the local publish step; 4 targets stay refused.
  Steady state: excluded 11,780, `un-hidden=0` over six builds, remediate
  idempotent (two runs, 0 field diffs).
- **Roku options panel** (owner, on the Roku 2 XD: "a strange circle
  selection that doesn't actually highlight the option", then "still don't
  think this selection area looks well designed"): the LabelList rows are
  now a MarkupList of `OptionRow` — the 60 px §13.5 pill, label in Inter
  Medium inset 30 px, 24 px gutters, pill loaded synchronously. Verified on
  the XD (Detail More, Party Play Up) and the Streaming Stick 4K; both are
  SIDELOADED with it — the store channel needs a 00074 package.
  ROKU-DESIGN 14.13. Found on the way: a contact-request "review" on
  Bamboo Isle (fixed above).
- **Roku Search certification FAILED the deep link** (ticket 110523: "redirects
  to the channel's home screen instead of playing"). Not the feed, not the
  params: the single-id lookup shared the service's query record with Continue
  Watching's `resolveIds`, the task served the merged record once, and the ids
  branch won — only on a device WITH history, which the harness never was.
  Own field pair `lookupId`/`lookupResult`, Decision 126; verified on both
  Rokus; 1.0.75 packaged and uploaded to beta + store. Also: last night's
  publish-db/deploy-pages failures were the spliced catalog (above), already
  repaired — every run since is green.
- **WATCH TOGETHER STUDIO, built the same day** (owner: reframe Live Riffing as
  "Watch Together" and "Watch Together Studio"; SharePlay is the private half,
  the world is the public one). Decision 127, rules in
  `docs/WATCH-TOGETHER.md`, iOS-DESIGN §8.8/§8.9, tvOS-DESIGN §8.8/§10.2a.
  Phase 0 answered: **1080p30 holds on both hardware floors** — iPhone 12
  render 8.71 ms and Apple TV 4K 2nd gen 10.70 ms of a 33.3 ms budget, 0
  dropped, thermal nominal — so §3.3's ReplayKit fallback is closed and in-app
  composition is the architecture. Our OWN `RTMPPublisher` (no encoder
  dependency) reaches all four real ingests from the Mac, the iPhone AND the
  Apple TV with an invalid key, i.e. no credential. Audio: the film tapped off
  its own mix + the mic, ducked 12 dB, A/V aligned to **10 ms over 15 s** in
  mediamtx's own recording. Rights: `audit_rights.bucket()` now rides the
  client DB (schema 2) so the client applies the AUDIT's answer, tier
  `guaranteed` → **4,210 of 24,943 films**; an unknown verdict refuses, and a
  cached schema-1 device proved that on the glass unprompted. Overlay: five
  layouts, four cards, chat in the program, all rendered over a worst-case
  stand-in film and LOOKED at.
  Findings worth the trip: RTMP's `connect` must be transaction **1** (YouTube
  hardcodes it; two other servers echoed ours and hid the bug); a cached
  full-frame overlay composite cost 5.6 ms until it was cropped to its
  content; `AVPlayerItemVideoOutput` asked for 32BGRA returns NOTHING on tvOS;
  `.playAndRecord` fails on tvOS because there is nothing to record from until
  a Continuity mic port exists; and a readout can be correct and still lie —
  it said IDLE while encoding 5.5 Mbps because it reported the publisher's
  state, not the show's.
- **Live Riffing research** written: `docs/LIVE-RIFF-RESEARCH.md` — YouTube
  and Twitch take RTMP from any encoder (no WHIP for general creators);
  HaishinKit (Apple) / RootEncoder (Android) on-device; LiveKit Egress or
  Cloudflare RealtimeKit for guests-by-link and the web; the feature bar
  from OBS/StreamYard/Moblin; a phased plan (iPhone spike → phone studio →
  **Apple TV studio via Continuity Camera (tvOS 17, Apple TV 4K 2nd gen+,
  third-party apps get the iPhone's camera AND mic through AVFoundation)** →
  Mac → Android → guests). Nothing built; no design rule changed.


Every session-log entry ever written for this project, VERBATIM, newest
first. `SCRATCHPAD.md` (loaded into every session) keeps only the two most
recent entries; when a new one is written there, the oldest of its entries
is MOVED here — moved, never edited, never summarized. Rolled here on
2026-09-14 to stop ~180 KB of history from costing every session its
context.

The appendix at the bottom is the original M0–M4 plan and the status
boards that lived in the scratchpad from 2026-04-17 until 2026-09-14,
kept as written. Nearly every line of it was superseded by June 2026;
it is history, not a to-do list.

---

## Session Log

### 2026-09-17 (Watch Together loop) — the feature built on four platforms, and the instruments that lied
Owner /loop, 5-minute ticks: "stream your watching of PD movies to Youtube and
Twitch ... reframe as Watch Together and Watch Together Studio ... start with
Apple platforms and then build out from there."

- **Apple is done but for two strings.** tvOS, iOS and macOS all carry the
  Studio: the rights gate, the go-live surface, the health readout, the
  controls panel, the overlays, our own RTMPS publisher. macOS Phase 2 landed
  whole (macOS-DESIGN §B13) and the **whole program was pulled back from a
  real publish by the shipping Mac app** — film, camera tile and lower third
  in one frame. Sign-in is written and its request shapes proved against the
  real endpoints (Decision 128): **Twitch does not support PKCE**, so YouTube
  gets authorization-code + PKCE and Twitch the device flow, and the redirect
  is the BUNDLE ID because a URL scheme must exist at build time.
- **Android is Phase 3 and proved on hardware** (Decision 129): Kotlin RTMP
  publisher, MediaCodec + GLES straight into the encoder's surface, ExoPlayer
  into an external OES texture, `TeeAudioProcessor` for the film's audio, the
  rights gate ported sentence-for-sentence with a **cross-platform parity
  test**, and a dual-surface render so an Android host sees the PROGRAM. A/V
  alignment measured at +4.5–11 ms after subtracting AAC priming (it was 47 ms
  out).
- **Every number here came from a server's own recording or a photograph of a
  screen**, because the instruments kept lying in both directions. A harness
  said PASS for five ingests while YouTube failed at the handshake; another
  said PASS while mediamtx had never accepted a publish; the Android film test
  passed while the picture was black; the A/V analyser printed a confident
  +50.5 ms while finding 16 "bursts" against 6 flashes; and a render
  comparison reported the two-pass case FASTER because the cold run went
  first. The rule that came out of it: **before believing a verdict, run the
  control that should obviously produce the opposite one.**
- **Two incidents worth keeping.** A film was left playing unmuted on the
  owner's Apple TV for about an hour, routing to every HomePod — dev doors are
  now bounded and muted by default, with a teardown step. And the owner
  stopped a soak mid-run: *"Stop using the fireplace tv for testing. I'm
  actively watching on it now."* Fireplace is off limits (owner item 9) and it
  is the only 2nd-gen Apple TV, so the Studio's hardware FLOOR cannot be
  re-measured without asking.
- **Then §6 itself was audited, rule by rule, and every one of the five had a
  defect — three of them were implemented NOWHERE.** The pattern is the
  session's main finding: *a rule written in a design doc and implemented in a
  test harness is not implemented*, and nobody notices until something is
  measured. Each is now built and proved against a real server, asserted from
  the server's own recording:
  - **§6.3 idle timer** — set only in `StudioLab` behind `#if os(iOS)`, so
    tvOS's screen saver invalidated the VideoToolbox session and killed a soak
    at 291 s. Moved into `StudioEngine`.
  - **§6.4 back-pressure** — correct in shape (audio has no drop path at all)
    but its 2 MB cap *could not fire*: at 2.5 Mbps that is **6.4 seconds of
    latency**, and a measured backlog peaked at 1.39 MB while the publisher
    kept feeding 30 fps into a queue that was pure delay. The budget is now
    **1.5 s of the show's own bitrate** (§6.4a). Proved through a throttling
    proxy: video fell to 1 fps and recovered to 30.1, and audio held **43
    frames in the worst congested second** — the picture yields, the voice does
    not.
  - **§6.5 thermal** — implemented nowhere AND wrong: it said `.serious`
    should halve the RESOLUTION, which an RTMP ingest will not accept
    mid-publish (format parameters must not change during a stream), so the
    documented response would have destroyed the broadcast it was meant to
    save. Corrected to the bitrate: 2893 → 1959 kbps, resolution held,
    `.critical` ends the show. And `AverageBitRate` alone barely works — a 40%
    step moved the wire 7% until `DataRateLimits` came down from 2× to 1.15×.
  - **§6.6 a severed link** — did not exist. The readout said OFFLINE and
    nothing acted, so a broadcast of a two-hour film would have ended silently
    at minute twelve. Now reconnected on a bounded 60 s deadline matched to the
    ingests' own grace windows, restoring transaction id 0 (Decision 127's bug
    waiting to recur), chunk size 128 and the sequence headers, opening on a
    keyframe, keeping the timestamp base. 18.9 s recorded against a control's
    5.1 s.
- **The defect none of that was looking for**: every broadcast opened with
  **59 dropped video frames — two full seconds blind** — because a fresh
  publish begins in `droppingUntilKeyframe` and only the RECONNECT path asked
  for an opening keyframe. The fix already existed and was wired to the rare
  path.
- **And the instruments went on lying, in one family**: an assertion that chose
  which sample to judge (`segs.last`) and judged the wrong one; a harness's own
  port-readiness probe that became connection 1 and ATE the event it was
  supposed to observe; a `guard ma < mb` that passed on 58.4 vs 58.3 B while
  printing "0% smaller"; a bitrate test run with no film, where a static black
  program compressed to 58-byte frames so lowering a CEILING changed nothing; a
  cap read before the code that computes it ran; and totals compared across
  windows of different lengths. Every one produced a green or a wrong red.
  **The rule that came out of it: an instrument must not be visible to its own
  test, and a measurement must not be a comparison of two things of different
  sizes.**
- **Then every rule was taken off the harness and proved on a PRODUCT path**,
  which is where the remaining defects were hiding:
  - **§6.4 back-pressure on the Mac app**: the queue pinned at its 1.15 MB
    cap, video frozen, 492 frames dropped, **audio +43/s unbroken**. The first
    run "passed" and proved nothing — the throttling proxy read from the client
    at full speed and delayed only the forward, so the app never felt
    congestion. Real back-pressure comes from NOT READING.
  - **§6.5 on the Mac and on Android**: 6000→3600→6000 kbps on cue, with both
    sentences; `.critical` ends the show. On the Google TV, driven through the
    REAL platform API (`cmd thermalservice override-status 3`) the wire dropped
    2604→1462 kbps, 44%.
  - **§6.6 end to end**: rebuilt on the Mac and on the Google TV's shipping
    app (`conn 2: open`, server re-ingesting), and its **expired deadline**
    finally exercised — the backoff read off a real run as 1, 2, 4, 8, 15, 15,
    15 s, summing to exactly the 60-second deadline, then "the connection could
    not be restored within 60 seconds".
  - **§8.3's soak re-run**: 18010 frames encoded, 18010 sent, memory flat at
    ~91 MB, peak queue 2% of the cap — the check that §6.4a's tighter budget
    does not fire on a healthy link.
- **Defects that only a device could find**: Android's reconnect supervisor ran
  on the Compose MAIN dispatcher, so `reconnect()` threw
  `NetworkOnMainThreadException` on every attempt while the JVM test passed
  (it called `reconnect()` from its own thread); the app had **no camera or
  microphone usage description** at all, which terminates the process rather
  than prompting; §6.2's audio session was configured only in `StudioLab`, so
  on iOS the show began in `.playback` and could not record; a **stream key
  could reach a television screen** through an error string; `endedReason` was
  written by the engine and read by NOTHING on Apple; and §5's adaptive-step
  sentence was rendered by no surface on any platform — the only reader was a
  diagnostic log line I had added myself.
- **And the instruments kept lying, in one family** — an assertion that chose
  which sample to judge; a readiness probe that ATE the event it was observing;
  `guard ma < mb` passing on 58.4 vs 58.3 B; a bitrate test with no film (a
  bitrate is a **ceiling, not a floor**); totals compared across windows of
  different lengths; `print` to a pipe losing everything on kill; a
  full-desktop `screencapture` on the owner's Mac catching their personal
  documents; and a doc edit whose assertion failed while the commit chained
  after it succeeded anyway. Two memories carry the rules now:
  [[instrument_must_be_invisible]] and [[mac_screenshot_window_only]].
  `tools/test_studio_all.sh` runs the whole §8 suite in one command and counts
  SKIPS separately, because four Kotlin cases had been skipping silently for a
  session.
- **Blocked on the owner, all of it small**: the two client ids (item 7), the
  Pixel pairing (item 8), Continuity pairing + camera/mic grant on the phone
  and TV, the one-tap Local Network grant (item 8a), and the rights-tier call.
  Nothing else is waiting on anything.

### 2026-09-16 (audit loop, cont.) — Credits residue, Family genre, the rights confirm run by hand (Decision 125)
Owner /loop: "uploader information and reviews instead of information about
the film ... every piece of information ... accurate and unbiased."
- **Family is subject-only**: `genres_from_subjects` matched map keywords
  against the TITLE, so "The Family Doctor" and every Prelinger "Home Movie:
  Ohio Family" wore the Family genre; 205 unvouched tags come off no-id items
  every build. `test_family_genre.py` 7/7 (3/7 on the old code).
- **916 visible no-id items carried TMDb credit rows** (D125): "501" (a
  NetZero reel) wore a 2008 Danish film entire; Godzilla 1954 wore Aaron
  Taylor-Johnson behind a Wikidata QID. Strip is evidence-based; the KEEP is
  the cast reverse-matched to a same-titled film (`anchor_orphan_credits.py`
  grew the caches, 118/253). 269 visible items lose another film's credits;
  6 upload-dated features (Three Ages 1923, Smart Alecks 1942...) get their
  year from the same anchor instead of being hidden as "confirmed modern".
- **The rights confirm has failed in CI for three days** (archive.org refuses
  the runner, 4/4 each run). Ran it locally: 112 confirmed, Wormwood (2017,
  Errol Morris) among ~110 modern items now bucketed to hide on the next
  publish. Follow-up: schedule the confirm on the owner's Mac.
- **Later ticks, each on the live catalog**: subject keywords match plurals
  ("cartoons" → Animation, 111), bare "music" ≠ Musical, Family needs an
  AUDIENCE subject; uploader-voice grew (!!, emoticons, "please click",
  10/10, ownership disclaimers in any language); a YEARLESS item is never
  cast-anchored (Follow That Man / "A Family Affair" 2024 — 90 stripped);
  director/producer library-catalog forms normalized; title tails
  (fullwidth ｜, ALL-CAPS genre, a cast name + genre word); and 1,140
  placeholder synopses ("To come.", "510", the title echoed, "The Red Dragon
  1929 Warner Oland...") become empty. Tests: test_family_genre,
  test_uploader_voice, test_title_cast_tail, test_placeholder_synopsis,
  test_unanchored_tmdb_residue. publish-db dispatched after each batch.
- **The text loops end here** (sample miss rates 4–12 of 40–50, every one a
  phrasing, none a class). The tail now goes through
  `metadata_review.py select --source archive` — the agent judges each uploader
  synopsis keep/rewrite/null, popularity-first; first batch of 60 applied and
  published (22 rewrites, 5 nulls, 33 keeps). ~8,140 remain; the top ~2,000
  by popularity is the bounded pass worth doing.

### 2026-09-14 (evening) — Party Play answers "what is this?" on every TV; playlist Share is visible; three Roku Library defects
Owner: *"I've been leaving the 'Party Play' going on my TVs ... enable sound
whenever I want ... go directly to the title that is playing ... shortcut to
simply add the item to the history"* — and a film they could not identify
("foreign language ... wheelchair chase scene down a highway").

**Audited before building.** Apple TV: sound toggle already a transport-bar
button, history automatic after 60 s, no route to the title. Google/Fire TV:
toggle in the options panel, NO history for lineups, no route. Roku: none of
the three — the player consumed no key but Instant Replay. Roku's Party pool
is the whole colour catalog (Apple's is cartoons + shorts), which is why the
unidentifiable film was a foreign feature: the catalog holds ~70 Hindi films
from 1959-78, and nothing in their metadata mentions a wheelchair, so the film
itself is still unnamed — the feature is the answer.

**Shipped, each verified on hardware** (1.42.120/1132, vc61, Roku 00073):
tvOS "Open Title" + "Remember" transport actions (tvOS-DESIGN §9.3a; console
trace + Detail on the Bedroom ATV); Android TV "Open title" + "Remember this
film" in the options panel and history-only writes after 60 s for lineups
(TV-DESIGN §5.6; Detail on the Google TV, row read out of user.sqlite); Roku
Up → OptionsList headed by the film's name with sound / open / remember
(ROKU-DESIGN §6.9; console, HUD line, Detail, Library Watched row on the
Streaming Stick). Roku defects found on the glass and fixed: Detail's Resume
judged against catalog runtime not the file's; Watched ids never resolved for
Library; a service query issued before the catalog task started was LOST
(deep-linked Library sat on "Nothing here yet"); a repaint from empty to rows
left focus on the Group.

**Earlier the same day**: playlist Share on iPhone was ONLY a leading swipe
(and Mac ONLY a right-click); now a toolbar icon on the playlist screen +
long-press menu, and a shelf-title icon on Mac (iOS-DESIGN §4.3 reserves
swipes for destructive verbs). 1.42.119 SUBMITTED for review on all three
Apple platforms (the workflow's own submit failed on empty notes; submitted
from here with notes). UI test `test_12_playlistShareIsVisible` on the
iPhone 12.

**Then, the same evening — the Minnie Mouse slideshow.** Owner: *"a slideshow
of Minnie Mouse stills ... shouldn't be a part of the database."* It was the
1922 silent *Minnie* by identity: Decision 032's wants hunt asked archive.org
for "Minnie" and `resolve_title` scored a fan gallery 115 (a one-word want gets
full overlap; no year on the gallery, so no wrong-year penalty), ingest dressed
it in the want's imdb/cast/poster, remediate adopted the canonical title. Not
one: **2,306 of 3,033 title-resolved wants were wrong**, 1,654 visible — porn as
"Her Son" (1920), a Holocaust-denial video as "The Denial", Shawn Mendes at the
VMAs as a 1921 silent. The catalog could not judge them (the title had been
overwritten), only archive.org's own title/date could: `audit_title_wants.py`
fetched all 3,033 (evidence committed), hid the 2,306 with `wrongMatchTitle`;
`audit_rights` gained the `wrongmatch_title` bucket so the reconcile keeps them
hidden; `resolve_title` now scores both ways and treats gallery/tribute/
gameplay/podcast titles as noise (`test_resolve_title.py` 8/8, 5/7 on the old
scorer). Catalog published (30,178 visible), publish-db dispatched.
The 727 kept matches are trusted on an archive title that agrees; the 1–2
stray-word band was NOT reviewed by hand.

**Legacy Roku (owner's Roku 2 XD)**: researched — Roku's store does not carry a
2026 channel on OS 9.1 (sunset 2019; cert 3.1); our package floor is already
v8.0.0; sideload works and is the only route. Write-up + the account-add test
for the owner in ROKU-SUBMISSION.md §Legacy players.

**Ship state at hand-off**: Apple 1.42.120 WAITING_FOR_REVIEW on all three
(1.42.119's submission cancelled and folded in); Play vc62 on internal
(person-on-hardware before promotion, D110); Roku 1.0.65 LIVE (Dashboard
Sep 15); a 00073 package with the Party verbs is built for the owner's
upload. Red-X emails fixed at the source: asc_release treats an in-flight
version as a warning, appstore-build skips submit with no notes, play-publish
retries a Google 5xx. Apple build 1132 + Play vc61 (internal track)
dispatched in CI; Roku package `build/roku/*.pkg` built for the owner's
Dashboard upload (00073). Per D110 the Play internal build wants a person on
hardware before promotion. Android TV's options panel still says "Play Next
Episode" in a lineup of films — a label, not fixed here.

### 2026-09-14 (later) — Context put in order: 382 KB of always-loaded docs → ~80 KB
Owner: *"Let's get our context and documentation in order so that it isn't
costing us on tokens every time we try to do something."* Measured first:
every session was loading ~382 KB (~95k tokens) before the first prompt —
SCRATCHPAD.md 192 KB (a session log back to April, imported whole),
DECISIONS.md 158 KB (past Decision 092's own ceiling), MEMORY.md 20 KB, and
a SessionStart hook that re-printed CLAUDE.md and Current State on top of
Claude Code loading them natively.

**Cut, nothing lost.** Decisions 081–115 moved verbatim into
`docs/decisions/DECISIONS-081-115.md` (35 entries, byte-checked against
HEAD); 67 session-log entries and the April plan boards moved verbatim into
`docs/SESSION-LOG.md` (69 blocks, byte-checked); MEMORY.md rewritten to one
short hook per line (124 links, all resolving); the hook now prints one
212-byte line of git + version state instead of 12.5 KB of duplication.
After: SCRATCHPAD ~16 KB, DECISIONS 41 KB, MEMORY 12 KB, CLAUDE 12 KB.

**Corrected while there, because stale context costs more than tokens.**
CLAUDE.md said the web was "an editorial dashboard, not a consumer viewer",
that `tvOS-DESIGN.md` did not exist yet, that the Xcode project sat at repo
root, and framed the product as tvOS-only; the scratchpad's Current State
said 1.1.0 build 12 with empty icon assets. All rewritten to the September
truth — and pointed at Pulse for ship state rather than restating numbers
that rot. The `amazon_appstore_api_access` memory — the confident negative
Decision 111 says cost five weeks — now says the opposite.

**New rules, written where the next session will meet them:** DECISIONS.md
stays under ~50 KB (was ~120); SCRATCHPAD.md keeps exactly two session-log
entries and rolls the oldest into `docs/SESSION-LOG.md`; `/milestone` and
`/decision` carry both.

### 2026-09-14 — Pulse becomes the console; playlist sharing verified on every Android form factor
Owner: *"The whole point of Pulse is that I never have to go into the
individual dashboards."* Binding design: **docs/PULSE-ANALYTICS.md**.

**PULSE IS NOW SEVEN VIEWS**, one per audience — Overview, Reach, Engagement,
Health, Voice, **Program** (split out: *"Social Media should not be combined
with usage metrics"*), Ops — plus a tab per platform. All 22 tabs verified
rendering, every headline number cross-checked against `ops/pulse.json`.

**THREE ROUTES THOUGHT IMPOSSIBLE, ALL LIVE:**
- **Amazon installs are in the SALES report** (corrects Decision 111): for a
  free app every install is a `$0.00 Charge` row with a timestamp and country.
  30 installs; the 09-10 spike is Decision 115's minSdk fix landing.
- **Amazon's live version** is read by creating an edit (Amazon seeds it from
  live), reading its APKs, deleting it — and the reader deletes ONLY an edit
  it created, because an existing one is somebody's in-flight submission.
  **vc57 is live.**
- **Roku delivers to our own $0 endpoint.** No API exists (Looker); its four
  dashboards POST daily to the Cloudflare Worker that already ran the web
  counter. All four parse: 51 tiles, 112 installs, visitors/viewers/bounce/
  minutes, crashes, and **40 App Stability device tiles all empty** — nothing
  crashed on any Roku model.

**WHICH FILMS PEOPLE WATCH**, from data the counter already received and threw
away at the edge. `day | id | open|play|ambient | count`, never summed. Live:
28 plays across 10 films, 47 opens across 40. **privacy.html gained the counter
section it had been promising and never had**, and its false "no servers of its
own" claim was corrected.

**FOUR READER BUGS, each silent:**
- **macOS read ZERO** — Apple has two product-type families and the Mac one
  (`F1`, `FI1`) was missing. `skippedProductTypes` now records every uncounted
  code so the next forgotten family is a line on the dashboard.
- **Play installs were called "broken"** — they never were. Two ordinary lags
  stack (~6 days, plus the month's file appearing part-way through), and
  `tools/play_bucket_probe.py` settles it by listing the bucket.
- **Roku showed 0 installs** for a platform with 112, because a missing column
  defaulted to zero. Absence is written, not drawn.
- **`HEALTH_OWNS` had a hole** — three sections were DELETED rather than
  preserved when their readers were dark. A test now asserts full coverage.

**AND A RULE THAT COST A ROUND:** a degraded run may not overwrite a good
reading. A local `--apply` without CI's credentials replaced fresh Apple data
with a stale copy; `--apply` now refuses when a third of readers are dark.

**PLAYLIST SHARING** verified through the IMPORT on both Android form factors
(release builds, persistence across force-stop), plus the old-version path: an
app that predates `/list/` correctly falls through to the web.

**Also**: US spellings throughout the user-visible copy (the shared-playlist
sentence was British on five platforms); `sw.js` SHELL v74 → v75, without which
returning visitors keep the old shell; Samsung set on 1.42.100.

**OWNER, when you are back:**
1. **Roku 1.0.65** was scheduled for 5pm PT 2026-09-14. Pulse now detects it
   automatically — App Health's crash logs carry an `App Version`, so a build
   appearing there is proof it shipped. Watch the Roku tab.
2. **Fire TV vc57 is live** and `ops/stores-manual.json` is corrected.
3. Nothing else is blocked.

### 2026-09-10 — Roku Search feed (Decision 113)
Owner: "now that the Roku app is live, we need to build out a Search Feed for
all of the content (or a large subset of verifiable public domain movies, at
least)". Read Roku's Search docs + feed spec + deep-linking spec in Chrome, then
built `tools/build_roku_search_feed.py`: **18,178 assets** (11,126 movie /
7,052 shortForm, 21.6 MB over 5 pages) from the full catalog, gated on the
public index + audit_rights KEEP buckets, no TV (never rights-audited), no
commercials, no renewal zone; `--tier strict` = 7,317. **0 errors against
Roku's published schema** (rokudev/search-feed-json), which disagrees with the
spec page twice — type casing (`shortForm`/`tvSpecial`, not lowercase) and an
IMDB externalId source the prose allows and the schema rejects (now `--imdb`,
off). Generated in `deploy-pages.yml` (fetches catalog.json AFTER the rsync,
excluded from the artifact, 10k-asset floor). Roku channel: tvSpecial deep
links now autoplay (build 00052) — the feed emits `tvSpecial` only via
`--tv-specials` once that package is the store one. Logos for the dashboard
at `build/roku-store/search_*.png`. Docs: ROKU-SUBMISSION.md §Roku Search feed.

**Then Roku's own validator rejected 8,465 of them, with 0 schema errors.**
Four rules it enforces that neither the spec page nor the schema state, each
read off its report's samples: it does NOT follow redirects (every archive.org
cover and Commons FilePath — 7,557); a main image must be 2:3 or 16:9 within a
few percent (a 300x400 and a 300x300 refused; 907); nothing under 60 s (343)
or before 1900 (every 1890s film); lengths in UTF-16 units (an emoji
description). Fixes: an `ImageResolver` (one HEAD for the covers' storage
node; Commons imageinfo API, 50 titles a call), `tools/measure_image_dims.py`
→ `ops/image-dims.json` (publish-db commits it, 3,000/day) so an off-aspect
poster is swapped for the 16:9 backdrop or dropped, and the four gates.
80/80 tests. Its "Validated content" printed **-289%** — read the issues
JSON, never the percentage.

**Then the third run: every generated cover still IMAGE_DOWNLOAD_ERROR** at
the storage-node URL that answers 200 from home — archive.org refuses image
downloads to datacenter fetchers (the CI-runner refusal of Decision 089), and
Roku's validator is one. `tools/publish_roku_covers.py` (owner's Mac) packs
the feed's 6,103 covers at 400x600 into the rolling `roku-covers` release
(137 MB); `deploy-pages.yml` restores them at `/roku-search/covers/`; the
feed points every cover at archivewatch.org. Live: 15,940 assets, every
image on a host that answers 200 to Roku.

Same session, owner asks, all shipped and verified on the glass:
- **Roku Channel Store link** on the front page (About card + footer);
  ops/stores-manual.json marks Roku LIVE.
- **Sign in with Apple on the web**: the owner granted the Chrome extension
  icloud.developer.apple.com; token "Archive Watch Web" created in the
  PRODUCTION environment (the console opens on DEVELOPMENT — a token belongs
  to ONE environment), Post Message callback, origin archivewatch.org only;
  pasted into index.html. Apple's own button renders on the Library page.
- **Sign-in buttons to brand spec**: Google's custom-button guidelines (the
  four-colour G, Roboto Medium 14px, 40px, dark theme) with the logo inline;
  Apple's via CloudKit JS `signInButton.theme: 'white'`, never restyled.
- **Mature filter on the web audited against the ONE predicate** (D105):
  index clean; three artifacts drifted — detail shards (own looser rule, two
  title-marker films), episodes-index (no gate at all, Playboy After Dark),
  aliases (32 forwarding to mature survivors). All three builders now use
  `_is_adult`; artifacts regenerated; `tools/test_web_adult_gate.py` 7/7.
**Owner then set the bar**: "only include items with professional posters
... as well as ones that are fully guaranteed to be public domain" → the
deploy runs `--tier strict --art professional`: **3,680 films** (1,973 movies,
1,707 short-form), one page, every image on a host Roku's fetcher already
passed. Roku's fifth run on the wide feed had shown its own fetcher throttling
(failures rising page by page, TMDb images dropping late in the run), which
the narrow feed sidesteps. Also: the Pages CDN ignores query strings, so
continuation pages are `feed-N-<hash>.json` and the build keeps the live chain.
**Then the bar moved twice more, each on a measurement.** "Strict" admitted
A Bridge Too Far on an uploader's CC mark and The Simpsons pilot on a CC0
dedication → `--tier guaranteed` = pre-1930 by age only. And pre-1930 admitted
My Little Pony and Journey to the Center of the Earth (1959) — catalog years
from WRONG MATCHES (Tinder Swindler → "The Swindler" 1919) — → the feed refuses
a year its own id contradicts (296). Live: **3,135 films**, Roku validates
~96% (the rest: dead posters, a few unmeasured aspects).

**Owner: "hide copyrighted content or other videos that don't align with
the scope"** → **Decision 114** applied to `audit_rights`: a bare CC claim
rescues nothing; the 1964-77 footprint gate is 5,000 votes with the PD-by-
defect cult films named; `wrongmatch_idyear` hides a modern id wearing a
pre-1964 year (narrowed four times on false positives — M, Algiers, Koko in
1999, 20,000 Leagues, Un Chien Andalou). 214 hides land with the next
publish-db (dispatched). The 1,000-5,000 band of 1964-77 (Hammer, Carry On,
Gamera, gialli) is the next call and is NOT decided.

NEXT: the New search feed form is filled in the dashboard (app, URL, both
logos, email) and waits on Submit → SearchBeta install → deep-link params →
Submit for Review.

### 2026-09-09 (later) — Play data, the crash shipped, releases off this machine
Continuation of the Pulse session. Everything on `main`; app **1.42.7 (1019)**,
Play production **1.42.6 (vc 56)**, vc 57 waiting on internal.

**THE CRASH IS FIXED AND SHIPPED.** Compose requires lazy-list keys to be
unique and throws out of `subcompose` when they are not — a stack with no frame
of ours in it, which is why five clusters read as a Compose fault for weeks.
`List.uniqueBy` dedupes the DATA at 14 call sites. Deduping beats a
uniquified key: a repeated item in a shelf is itself a defect, and appending an
index preserves it while breaking item animation and scroll restoration.
Verified on the Google TV, then published to production.

**The SECOND crash is fixed too.** `database disk image is malformed` survived
a guard because `open()` probes `meta.itemCount`, which reads pages near the
START of the file — a download torn further in opens cleanly and throws on the
first real query. A stronger probe cannot fix that, so `queryRaw` recovers:
report once, discard the download and its ETag, return empty. Every caller
already renders empty.

**PLAY'S REAL DATA IS FLOWING** — 584 installs / 28 days, 278 active devices,
uninstalls, upgrades, and splits by country (US 144, IN 65, GB 27, PH 20),
device, Android version, app version, language. It is in no API: monthly CSVs in
a Cloud Storage bucket whose id is NOT the developer id and cannot be derived.
Four traps, each a round: gzip-encoded objects (`cp` decompresses, `cat` does
not, and gzipped bytes parse as mojibake rather than failing), UTF-16 with CRLF,
a Console grant that takes hours to reach the bucket ACLs, and other apps'
reports in the same bucket. Decision **109** records every store's real route.

**RELEASES NOW BUILD IN CI** (Decision **110**). `play-release.yml` +
`play_promote.py`; `submit-play.sh` dispatches by default. The smoke test is
moved, not dropped: CI publishes to internal, which installs over a Play-signed
copy with NO uninstall — the exact thing that blocked this release — a person
uses it, and the SAME artifact is promoted. Both paths verified against the live
API.

**THE MACHINE.** The owner asked why it had slowed to a crawl. Two
`social_card.py` processes had run at **98% CPU each since 6 September** —
three and a half days, two cores — stuck in a text-wrapping loop on code from
BEFORE that loop was fixed the same day. A fix does nothing for a process
already spinning; the loop now carries a hard iteration bound as well as a
correct exit condition. Gradle's Kotlin daemon (a separate JVM, unbounded) and
worker count are capped, and `tools/ffmpeg_limits.py` gives ffmpeg half the
cores at nice 10 locally, the whole runner in CI.

**THE SOCIAL PROGRAMME, corrected.** Bluesky showed 3 posts against a ledger of
5, and the liveness check said "unknown" for all five because it built
`at://<handle>/…` — an AT-URI takes a DID. It reads the author feed now: 3 live,
2 deleted, matching exactly. The posts themselves read like database rows
because Bluesky's only hook was a quoted review and most films have none; the
name now leads and the synopsis follows it (a synopsis must never lead — that
reads as our own words). "(Laserdisc)" is stripped from titles. And **The Birth
of a Nation** went out as "Free to watch — #SilentFilm #Drama":
`ops/social-do-not-promote.json` gates BROADCAST only, never the app, because
holding a work and recommending it are different acts.

**Docs**: `docs/ENGINEERING-PROCESS.md` — ten disciplines, each naming the
incident that produced it. Decisions 108, 109, 110.

### 2026-09-09 — Pulse: one dashboard that reads every channel (Decision 108)
Owner: "a single place for me to go in order to understand what our users are
enjoying or requesting of the app AND to understand the performance of the
various platform's apps"; then "dashboards are far more useful if they are
visual." **<https://archivewatch.org/pulse/>** — unlisted, refreshed daily at
07:17 MT, 20 of 26 readers answering; every one that does not is a named owner
step ON THE PAGE.

**What it reads.** Apple version state on three platforms, every customer
review in every territory, the ratings summary, daily first-time downloads and
Apple's own field metrics; Play tracks, reviews, crash/ANR rate and named crash
clusters; Amazon, Roku, LG, Samsung and web declared by hand in
`ops/stores-manual.json` because none of them has an API; the social ledger
joined to its measurements, follower counts and replies; Reddit, Hacker News,
Lemmy, Google News, Bluesky and Mastodon for anyone talking about us; GitHub
stars, traffic and outside issues; the fleet auditor; the published catalog.

**The rule the whole thing is built on: a reader that cannot read SAYS SO.**
Every source is isolated and its failure recorded in the output, so a panel
reads "could not read — no credential in this environment" where a naive
dashboard prints 0. A confident zero from a broken reader is worse than no
dashboard: it reads as good news and nobody checks again. Three separate
routes to that same lie were found and closed during the build — a `--only`
run replacing sections it never collected, a full run dropping the sections of
a reader that failed (four Apple reviews became a hole), and a fuzzy search
that did not repeat erasing a mention it had found the day before. Mentions and
reviews now ACCUMULATE.

**The needs-you list filters by whether the USER's problem is recent, not by
whether we already replied.** The first version filtered to unanswered reviews,
which put the app's one 2★ — *"Broken: latest update will not play any films"* —
underneath a green "Nothing is asking for you."

**Visual, and the rules are binding** (docs/PULSE.md §How it LOOKS). Researched
Few and Cleveland & McGill first: a number alone means nothing, so everything
is shown against a scale, its siblings, its own past or a whole; position then
length then area then colour, so there is no pie, donut or bubble anywhere;
colour is STATE, never quantity; no gauges — `bullet()` carries measure, scale,
bands and target in 22px; zero is DRAWN and absence is WRITTEN. `pulse/charts.js`
is a hand-rolled inline-SVG kit (bullet, bars, spark, stack, legend, dots,
ratio, cadence), no library, no build step. The programme leads with a CADENCE
chart — one lane per platform, every post a mark on a shared 30-day axis —
because what a posting programme needs to see is whether they kept coming.

**Five defects found by looking at the glass, not the code:** "NOT SUBMITTED"
matched the in-flight rule because it CONTAINS "SUBMITT", so two never-sent
stores were counted as in review; the panel header set markup as TEXT so a
literal `<span>` showed where a coloured delta belonged; repeated stars clipped
so the 5-star row read as four; "vrolling"; and the live page served a reading
up to ten minutes stale because Pages caches 600s.

**Three defects OLDER than the dashboard, surfaced by it:** `asc_release.py`
carried a multi-line f-string (PEP 701) and is a SyntaxError on Python 3.11 —
appstore-submit.yml pins 3.12, which is the only reason submissions never hit
it; the Mastodon mention reader had no self-check, so our own programme post
counted as somebody talking about us; and Pulse commits with `[skip ci]`, which
also means its push triggered NO Pages deploy, so the site would have served
yesterday's numbers forever (now on deploy-pages' `workflow_run`, the idiom that
file already used for subtitles).

**Two ASC endpoints do not speak JSON and say so as a 406** —
`salesReports` wants `application/a-gzip`, `perfPowerMetrics` wants
`application/vnd.apple.xcode-metrics+json`. Through `asc_release.call` both look
like a permissions failure and are not. `analyticsReportRequests` genuinely 403s
for this key.

**Tests:** `test_pulse_collect.py` 54, `test_pulse_charts.mjs` 31, all
negative-controlled. `check_workflow_gates.py` gained a third assertion — a
reporting workflow may not exit non-zero without an explicit
`# reporter-may-fail:` marker (its first regex missed `echo ...; exit 1`, its
second flagged `git add ops/pulse.json` as reading its own findings).

**OWNER, each named on the page:** `ASC_VENDOR_NUMBER` (an identifier, not a
secret — unlocks downloads), `PLAY_SERVICE_ACCOUNT_JSON` as a repo secret,
enabling the Play Developer Reporting API for crash clusters, and a decision on
whether YouTube stats are worth widening the upload-only token for.

### 2026-09-08 — Roku SUBMITTED-ready; the social programme grew a spine; three silent pipeline failures
Long autonomous day plus a live owner loop. Everything on `main`.

**ROKU: channel 881015 exists and every Dashboard gate is green but the
final press.** Static analysis went **12 findings (one ERROR) -> 3 warnings**,
and all three survive on purpose. Package `ArchiveWatch/1.0.51`, 1,714 KB.
Listing, assets, profile, monetization, deep linking, static analysis all ✅;
App Behavior Analysis queued on Roku's lab; **Schedule publishing is the
owner's**.
- **The 16,742 BIFs were never being offered.** `MainScene` reads `it.awBif`
  from row column 15 and `build_catalog_index` emitted fifteen columns (0-14).
  There was no column 15. Days of generation sat unreferenced and cert 4.7
  would have failed on a requirement already paid for. Schema 12 adds `bif`
  (16,461 of 26,727 items). `test_index_bif_column.py` FINDS every
  BrightScript reader and asserts it reads the position Python writes.
- **`AppLaunchComplete` was missing** — the Error. Signalled when the catalog
  reports ready (not `init()`: the requirement is when the viewer can ACT),
  guarded once per launch. Verified by Roku's own SDK on the Stick:
  `[beacon.signal] AppLaunchComplete -> Duration(3286 ms)` vs a 15,000 ms bar.
- Memory APIs cost two wrong turns worth keeping: `EnableLowGeneralMemoryEvent`
  is on roDeviceInfo, the channel-scoped four are on **roAppMemoryMonitor**
  (wrong component compiles, dies at runtime &hf4, and took the beacon with
  it), and `GetChannelMemoryLimit` answers an ASSOCIATIVE ARRAY.
- **rsg_version=1.3 added then deliberately REMOVED**: it silences two
  warnings and forces minimum firmware 15.1, locking out every older Roku
  including the owner's own Roku 2 XD. The refusal is recorded in the manifest.
- Deep-link film changed twice on evidence: `el-candidato-1959` plays but is a
  poor first frame for a US reviewer; `livingDead_4k` FAILED on the device
  (`state=stop error=true`, a 3840x2560 upscale); **`TheGeneral720p1926`** wins
  on rights (`rightsEvidence: pre_1930`, not a notice defect), verified
  playback, and recognisability.
- Store screenshots recaptured after owner feedback. The channel was DELETED
  and re-installed first — a sideload keeps the registry, so the old Home shot
  was showing the tester's own Continue Watching row.
- **A Terms of Use page** was written (`terms.html`), because Roku requires
  one and the site had none. Two rows of ROKU-SUBMISSION.md were stale fiction
  (the privacy policy has been live since June; a designed poster existed).

**SOCIAL: the programme now has a spine, and it is verified.** All five
platforms carried real posts, checked by reading them back off each API.
- **A teaser is built around a LINE.** `social_line` picks the quotable line;
  `social_clip` cuts 2.2 s before to 3.4 s after; `adopt_clip_quote` makes the
  caption quote the same words.
- **The burned caption must be HEARD.** `social_hear` transcribes the cue's
  own audio window and scores content-word overlap. Calibrated, not guessed: a
  correctly-timed track scores 0.625-1.0, three mistimed/wrong-film tracks
  score 0.0 on every cue. The owner reported a caption that was not the
  dialogue; the live *Shame* teaser measured **0/4** and came down.
- **Two findings bigger than the teaser**: The Werewolf of Washington is
  published carrying *An American Werewolf in London*'s subtitles, and His
  Girl Friday and The Vampire Bat still score 0.0 despite the log recording
  them as corrected at source.
- **The frame is BANDED** (title 250-510, film 530-1160, quote 1180-1440):
  Reels/Shorts chrome was printing through our lower third. **Every** teaser
  now carries audio, refused if the render lost what the source had.
- The post writer was rebuilt: name and link RESERVED, parts added in a
  per-platform order, quotes cut at sentence ends with attribution intact. The
  selector had been ranking reviews by **length maximised** — deliberately
  choosing the longest, which on 300 characters can only be truncated.
- Cadence is per platform; window moved to 15:00 UTC + a 23:00 Bluesky second
  post; `social_metrics` samples at 20h/144h and REFUSES to rank under 10.
- Deletion matrix measured: Bluesky/Mastodon delete over API; **Instagram has
  no delete, Threads answers code 10, YouTube needs a broader scope**.

**THREE SILENT PIPELINE FAILURES, each green or invisible.**
1. **publish-db had been failing for two days** — `Persist the rights
   decisions` ran `catalog_release.py publish` with **no GH_TOKEN**, which
   skipped the SQLite build and every check, then the `if: always()` upload
   failed on "no matches found". The app's catalog was two days stale.
   `check_workflow_gates.py` now asserts every gh step has a token.
2. **The health auditor could not see it.** "Publish catalog DB" was on
   `NOT_PRODUCERS`, a list that meant "skip entirely" — the workflow that
   ships the app's catalog was exempt from the audit. Split into
   `NO_YIELD_LINE` (judged for failure, exempt from yield analysis) and
   `SELF`. 35 workflows checked before, 38 now.
3. **A "cleared" match cleared nothing.** `verify_external_match` Tier 0c
   called `adopt(it, {})` and every branch of `adopt` is `if rec.get(...)`, so
   an EMPTY record clears NOTHING. 266 items were marked cleared while wearing
   another film's identity — 223 its synopsis, 187 its studios, 121 its votes.
   The 1924 silent *The Age of Innocence* was serving Scorsese's plot, tagline,
   Oscar and Columbia Pictures credit. **This is what "the copyright gates look
   wrong" actually was**: the rights gates are provably sound (8,698 excluded
   items, ZERO reach the web index; share pages 404), but a PD film advertising
   a studio picture is indistinguishable from a leak.

**Also**: BIF coverage 189 -> 144 remaining, and the coverage that matters is
100% (top 500 by votes). 33 films fail generation because their video will not
decode — **32 are still served as playable** and want the strict verifier
pointed at them, which needs an `--ids` flag it does not have.

**New skills**: `social-video-teaser-craft` (global). `store-submission-playbook`
extended with driving a console in a browser.

### 2026-09-06 — Share links preview as the film; Mastodon; the programme feed
Owner: "do the share path work first, then mastodon, and then an RSS feed if
we think it makes sense." All three shipped, all on `main`, deploy green.

**The share path was the real find, and it was worse than reported.**
`archivewatch.org/item/<id>` is the canonical share URL on EVERY platform —
the apps' share buttons, the Roku QR card, the social programme, and the
Universal / App Links that open the native apps. Nothing existed at that path
on GitHub Pages, so it fell through to `404.html`: no per-film metadata at
all, served with **HTTP 404**, which several crawlers decline to preview
outright. Every link anyone had ever shared previewed as nothing. The one
channel that scales with the audience rather than our posting rate was the one
that looked broken. `tools/build_share_pages.py` now writes a real page per
item and series — 26,314 deployed and VERIFIED LIVE by fetching as the
Facebook crawler. Generated into the Pages ARTIFACT, never committed, which is
Decision 018's reasoning applied to ~27,000 files.

**Three defects while building it, each now locked by a test that was checked
to FAIL:** a synopsis here is often a quoted review, so clipping it left a
dangling opening quote (it shipped in the first batch); detail-shard records
have trailing nulls trimmed, so an unguarded positional read would kill the
build on one thin item; and two string patches SILENTLY DID NOT APPLY — I
matched escape sequences where the file holds literal characters — leaving
bare CSS under an orphan `</style>`. The test asserts the absence of an inline
style block rather than assuming the edit landed.

**Mastodon** (`post_mastodon`): no developer portal, no review, token minted in
the account's own settings. Two things no other adapter here can do, both
because the Fediverse is federated: it ASKS THE INSTANCE its character limit
(500 is only Mastodon's default; infosec.exchange answers 11,000 — measured
live against three servers) and only ever raises the floor; and every status
carries an idempotency key, so a re-run returns the original instead of
posting the film twice. Media always carries alt text.
**NOT VERIFIED: an actual posted status** — no Mastodon account exists yet.
Normalisation, the live limit read, the not-connected and dry-run paths and
the multipart builder are all tested; the POST itself is compile-and-dry-run
only.

**The feed** (`/feed.xml` + `/feed.json`, autodiscovered): the one channel
nobody else owns. Driven by `social/posted.json` ONLY, because re-deriving the
programme from the date-seeded selector is not stable — the selector consults
the ledger to avoid repeats, so yesterday's answer moves as the ledger grows,
and a feed entry that changes after a reader has seen it cannot be fixed for
the people it already reached. **The ledger is empty, so the feed ships with 0
entries and fills on the first live post.** Its test found a real bug: a row
with an unparseable date was stamped "now", and since a non-numeric string
sorts above every date it went to the TOP of the feed and would have stayed
in every reader's newest slot permanently. An unreadable date is now a drop.

**Researched and deliberately NOT built** (recorded in SOCIAL-SETUP.md §6 so
nobody re-walks it): X (pay-per-use since 1 June 2026, and a post with a URL
costs more — every post here has one), Reddit (self-service API registration
closed in late 2025; subreddit rules make an automated daily poster the thing
moderators remove), Pinterest (the closest call — pins compound where feed
posts die, but trial access creates pins visible ONLY to their creator and
standard access needs a screen recording plus a 1-4 week review), Letterboxd
(best audience on the list, but access is by request and it is a diary, not a
broadcast channel — worth an email, not a build), Tumblr (the most reasonable
NEXT build), Discord (worth adding the day a server exists).

**A macOS-only trap worth knowing:** two catalog ids differ only in case
(`macleanstoot` / `MacleansToot`), so a local run comes out one page short
while the Linux runner and Pages, both case-sensitive, are correct. Do not
"fix" it by folding case — the id IS the URL the apps emit.


### 2026-09-06 — QR links open the film on phones; documented leftovers closed
Owner: "make it so that the QR codes … actually open the right movies within
the mobile apps (right now they just open the app but not the movie)". Two
causes, one per platform. ANDROID: the Play-signed build's certificate was
never in assetlinks.json (upload + debug keys only) — read off the installed
APK with apksigner, added, and the Pixel now reports archivewatch.org VERIFIED;
a cold start from the https link lands on the film's Detail (verified). iOS:
`onOpenURL` resolved the item immediately and a cold launch has no catalog,
so `store.item` was nil and the film dropped; https links now go through the
IntentInbox and are retried on every catalog swap (builds; iPhone not
reachable for the on-device check). Also: `_clear_wrong_artwork` takes the
match's title residue with its ids and TV items shed orphaned residue every
build (81 — "Betty White Show" was "also known as The Life and Death of Peter
Sellers"); publish-db's index BUILD is fatal again (a NameError had left the
job green); `tools/roku.py launch` goes Home first; ledger F3 corrected (the
community shelves were already on Roku Home — AWROWS trace) and F11 closed.

### 2026-09-05 (night) — Mature content is ONE predicate (Decision 105)
Owner: the parity target is the apps' DEFAULT-OFF setting; nothing mature may
show with it off. Roku/web read the index, which has no toggle, so the index
build now IMPORTS `build_sqlite._is_adult` instead of a looser copy. Measuring
the drift found the apps' own predicate hiding Mon Oncle / Jour de Fête / Black
Girl — a user named adult_z favourited them and "fav-adult_z" matched the
substring marker; fav- lists are skipped now on every platform. Classification
gained three tiers (subjects: strippers/stag/fetish; title-start `^strippers?`;
strict TMDb keywords: early pornographic film/softcore/sexploitation/nudie),
each measured against the live catalog before shipping and narrowed where it
touched a classic. Verified cold-launched on the Roku: "stripper" 42 → 11
legitimate films, "porno" 9 → 4. Two traps: my first index edit died with a
NameError and the job stayed GREEN (the index step is non-fatal); ECP
/launch/dev on a running channel RESUMES it with the old index in memory —
press Home first.

### 2026-09-05 (later) — Roku: batches 2–3 of the owner's feedback; 18 of 22 closed (build 22)
Structural items, each verified on the glass by screenshot + trace: Surprise
twelve doors on screen, Random Film = a feature, Party Play an ephemeral MUTED
lineup (no bookmarks, Back to the doors) (F17); More Like This a real shelf on a
SCROLLING Detail page, the synopsis read from More (F12); chips open a picker on
the current value (F9); Collections a grid of curated cards → a collection grid
(F16); Back returns to the place — Home keeps its row (F8); grid title cards
(F11); **Channels rebuilt as a proportional EPG** (ruler, blocks by minutes,
now-line, accent-filled focus, Up/Down by time, paging) (F15); **archive.org
reviews on Detail** as a third zone (F4); **a QR encoder in BrightScript** —
proven cell-for-cell against a reference and decoded by OpenCV from a
screenshot (F5); hero copy bottom-anchored so two-line titles never overlap
(F22). Adult leak measured ("stripper" → 42 stag reels): archive.org tags them
only as SUBJECTS, so the pipeline's subject tier now carries strippers/stag/
fetish/grind house; lands with publish-db (F20/F21). Four BrightScript traps
recorded in the code: `rem` is a keyword; `2 ^ i` is a Float; Val("&H..") is 0;
a nested for-each over ONE roArray shares its enumerator (that one cost the
alignment pattern). FindNode with repeated ids answered the wrong block on the
device — keep direct references. Open: F3 (index columns for the community
shelves), F9's picker on Search facets is done, F11 audit of Library rows,
F20/F21 verify on the fresh index.

### 2026-09-05 — Roku: owner's 20-item feedback; ledger + first batch (build 19)
The owner used the Roku build and returned twenty defects. My "at parity" claim
was WRONG at the design-quality bar (surfaces existed; they were not finished).
`docs/ROKU-FEEDBACK-LEDGER.md` is now the binding truth and the parity doc says
so. First batch, each verified on the glass: one animated hero at most (F1),
7-tile shelf floor (F2), pills re-measured on label change (F6), Left from
Detail reaches the rail (F7), chips/doors fit their labels via the Button's
rendered width — a Label-font estimate ellipsized them ("Featur…") because
Roku's Button draws in its own font (F9 sizing, F19), captions always visible
and 3 lines with no ellipsis on grids and rows (F10), blur cache-bust so every
host decodes tiny (F13), filters reset on Movies→TV (F14), hero shuffled per
launch (F18). Still open: F3 F4 F5 F8 F9-picker F11 F12 F15 F16 F17 F20 — the
structural ones (More Like This, filter picker, Collections, Surprise, Back
memory, Channels EPG, archive.org metadata, QR, adult filter, poster audit).

### 2026-09-04 (owner ask) — Google TV: the Series scene is TV-native (TV-DESIGN §4.9)
Owner: "go ahead and close that structural gap now." `Route.Series` on the TV
rendered the shared PHONE screen (a centred poster card under a back-arrow app
bar). New `ui/tv/TvSeriesScreen.kt`, the tvOS `SeriesDetailView` on the TV
Detail's idiom: §4.7 hero (blurred poster wash + fitted poster, or a sharp
backdrop), "CLASSIC TV" eyebrow, meta "1955–1962 · 8 of 268 episodes · 8
seasons · Aired on CBS", favorite (under `series:<slug>`, as tvOS) + share
(archivewatch.org/series/<slug>), focusable overview, season chips that SELECT
ON FOCUS, episode rows (still or monogram plate, `S1 · E25`, derived name,
blurb, resume bar), and the "N of M episodes available" footer. VERIFIED on the
Google TV by screenshot + accessibility tree on 13 Demon Street (one unnumbered
group, monograms, "Episodes") and Alfred Hitchcock Presents (8 seasons + "More
Episodes"; Season 5 focus → "S5 · E24 Madame Mystery").
Three measured traps, each a wrong hypothesis first:
- The hero showed as a 300 px band "at rest". Not a scroll: bare siblings in a
  lazy item are NOT stacked — the action Row drew over the hero. The TV Detail
  wraps its hero Box + Row in ONE `Column`, and pins the list to the top 300 ms
  after the focus claim; mirrored both.
- The season chips swallowed the FIRST Right (573 → 576 → 780 px), unchanged
  by a 3 s settle or `focusGroup`, as a LazyRow AND as a `horizontalScroll`
  Row — a scrollable's bring-into-view was eating the key, while the
  non-scrolling action Row in the same column walks on the first press. Nine
  chips now wrap in a `FlowRow` (no scrolling): 573 → 817 → 1061.
- `Modifier.blur`/tiny-decode art appeared black at a 9 s capture: series
  JSON, then images — latency, not a defect; 16 s captures show the art.
`archivewatch://search` deep link + episode-name rule from the earlier pass
are in the same build. google + amazon flavors compile.

### 2026-09-04 (owner ask) — Android/Google TV: the Roku-loop design lessons applied
Owner: "do a pass on the Android/Google TV app version that can apply what you
have learned for design elements and polish from the Roku loop from tonight."
All verified on the real Google TV (SEI Dongle R 4K, SDK 34) by screenshot +
accessibility tree; both flavors compile (google + amazon).
- **Detail background** (TV-DESIGN §4.7): `BackdropImage(soft = true)` for a
  poster standing in for a backdrop — a ~96px Coil decode whose upscale is the
  blur on every API plus `Modifier.blur(28.dp)` on 31+ — under a heavier
  scrim; a true 16:9 backdrop stays sharp and vivid. Poster never hard-crops.
- **Category eyebrow + meta line** (§4.8): `KindEyebrow`/`kindLabel` above the
  Detail and Home-hero titles; meta = year · runtime · up to two Title-Case
  genres (`metaGenres` drops lowercase TMDb descriptor tags) · ★ past 100
  votes (`imdbVotes` added to the model). "1947 · 84 min · Drama · Crime · ★ 6.4".
- **Series episode names**: two rows both read "13 Demon Street"; ported the
  Roku rule — when the title is just the series name, derive the episode from
  the archive id (`13_demon_street_fever_1959` -> "Fever"). Season label
  "Episodes" when it is the only group, else "More Episodes".
- **Search**: true FTS count (`searchCount`) — "21,273 titles match" where it
  said "200 results"; facet chips use the shelf word ("Episode", not "Tv
  episode"); a miss shows the message AND the decade/theme doors (TvMessage
  fills its box, so a plain Text sits above the doors); `archivewatch://search`
  deep link added (manifest host + action) — the one deterministic harness door.
- Harness notes: synthetic taps are ignored on Android TV; the Search keyboard
  is a Compose key grid so `adb input text` types nothing — drive it by D-pad
  from the "A" key the deep link focuses (assert bounds [266,212] first).
- NOT done (structural, bigger than a polish pass): Series on TV still renders
  the shared PHONE screen (poster card, back-arrow app bar); a TV-native Series
  scene like Roku's is the next design item for Android TV.

### 2026-09-04 (owner report) — Detail background rebuilt: blurred ambient base; build 18
Owner: the Detail background cover art was "very rough ... pixelated and almost
always poorly cropped". Root cause: a 3.19:1 wash band fed 16:9 backdrops and
2:3 posters, so a poster was cropped to a thin middle slice and upscaled ~4x.
Fix (lesson 108): a `washBlur` layer fills the band from a TINY source
(scaleToZoom bilinear upscale = a real blur, no crop edges, no pixels); the
sharp layer renders only a true 16:9 backdrop; a conditional scrim (light over
a backdrop, heavy over a poster blur) keeps the copy legible; no-image ->
accent field. loadWidth alone failed (Roku's per-URL decode cache served the
inset's big decode), so `blurSrc()` rewrites to a small rendition (tmdb w92,
commons width=120, amazon _SX120). Verified on the glass across TMDb/Commons
posters, a backdrop, and reading mode. Roku build_version 18. (Loop remains
stopped; this was a direct owner request.)

### 2026-09-04 (Roku loop, evening +1) — Series polish, empty/error states, loop STOPPED at parity; build 17
Series scene: "Unsorted" -> "Episodes" / "More Episodes" (tvOS treatment,
lesson 105); the full-width empty footprint box removed (lesson 106). Reading
mode verified both ways (long synopsis expands; short synopsis correctly does
not trigger). Empty search offers genre doors; failed-load shows a banner
(lesson 107); the only imperfection is a non-user-reachable fabricated-deeplink
Detail, deliberately not gold-plated. Every consumer surface is now verified on
the glass and the feature-parity doc reads 74 verified / 5 impossible / 1
pipeline-open / 0 unverified. **The Roku parity loop was STOPPED here** — the
app is at feature parity; what remains is the keyword/studio facet (a
shared-index pipeline column) and the owner-only publish gate (genkey, rating,
privacy URL, priced BIF batch). Roku build_version 17.

### 2026-09-04 (Roku loop, evening) — parity audit + two Detail/Search polish fixes; build 16
Adversarial re-shoot of EVERY consumer surface on build 15/16 (Home, Browse,
Detail rest+reading+rating, Series+episodes, Channels, Library, Search, Surprise,
Collections, Options/Settings, Player). Player playback + resume + bookmark
VERIFIED by console trace (video plane is black in a screenshot). Two real
defects found and fixed: the no-still episode card duplicated the title in
truncated caps -> single-letter monogram (lesson 103); Search said "300 titles
match" (the render cap) when 8,990 matched -> true total via AWPlural (lesson
104). Wrote a DISTANCE-TO-PARITY assessment into docs/ROKU-FEATURE-PARITY.md:
74 verified, 5 impossible (each sourced), 1 open (keyword/studio facet = a
shared-index pipeline column, not a Roku tick), 0 unverified. Engineering for
the parity loop is effectively complete; what remains is that pipeline facet
and the owner-only publish gate (genkey, rating, privacy URL, priced BIF batch).
Roku build_version 16.

### 2026-09-04 (Roku loop, later still) — Detail reading mode, meta line, hero-under-Detail; build 14
Full lesson-94/98 focus audit across every screen (traces, not screenshots):
the only live setFocus no-op left was Detail's leave-like (fixed like the
hero). Then Detail depth: a **reading mode** for the capped synopsis (Down
expands it in place, tvOS §13.12; verified AWDETAIL reading on/off), the meta
line rebuilt to **year + up to two Title-Case genres** dropping the eyebrow's
duplicated kind (His Girl Friday "1940 · Drama", was "Drama · comedy drama"),
the audience star plumbed through the shared item builders (reaches Detail;
0 on Continue Watching nodes — a per-path follow-up), and the **hero rotation
gated off under Detail** (it advanced 8s in and Back returned to a different
film). Both sweep readers now RECONNECT across relaunch (lesson 95 in tooling).
Roku build_version 14.

### 2026-09-04 (Roku loop, later) — dead chips, focus no-ops, accent-drop titles; build 13
Console-traced verification of the two flows the last tick left "unverified",
plus what the tracing turned up. Roku `build_version` 13.
- **Search filter chips were UNREACHABLE by remote** — drawn, styled, listed ✅,
  and with no key handler at all (lesson 94). Wired; verified on the glass,
  300 → 2 titles. Roku does not deliver Fwd to a non-video screen (re-learned;
  the comment already said so).
- **Hero handoff was a focus no-op** — `m.top.setFocus(true)` from inside the
  component while its RowList held focus did nothing (measured
  `topFocus=false rowsFocus=true`); Up appeared to enter the hero while Left
  walked the row. Release the descendant first (lesson 98).
- **One lit thing at a time** — GridTile gates on `gridHasFocus`, PosterTile on
  `rowListHasFocus` (`rowHasFocus` measured insufficient). Two "hard white
  borders" were the artwork's own scan margins (lesson 97).
- **Console drops on relaunch** (lesson 95) — two false "no trace" verdicts.
- **Accent-dropped titles are a pipeline wound**: 28 `silent-*` items whose
  titles lost their é/è/ä while the canonical kept them. `_accent_dropped`
  rule in remediate_catalog + `tools/test_accent_title.py` (10/10; old code
  adopted nothing). Lands on every platform at the next publish.
- **BIF batch tool drafted** (`tools/batch_bifs.py`, dry-run default, IAS3
  keys env-only, NOT run) + the `awBif` index-flag convention wired in the
  player. The batch is the owner's priced decision.
- **NOT verified**: the tvOS Detail fix (48877fc19). The Bedroom Apple TV
  launched, but pyatv Companion presses landed nowhere — twice, including
  after a devicectl reboot — so the on-glass check needs an in-app audit door
  (the FunctionalAudit shape), not a remote.


### 2026-09-03 (later) — Android TV focus + posters, Google sign-in sync, phone player rebuilt (1.42.2/vc52)
Owner's six-item list, plus a mid-session user report on the phone player.

**1. Posters "take about 10 seconds longer to load, so it looks like it is
stuck/frozen."** Measured with a new debug-only Coil `EventListener` (AWIMG):
across five instrumented cold and warm launches on the Google TV, posters land
**0.5-2.0s after Home content**, so the ten-second stall did not reproduce as
described. Two real defects did, and both look like the reported symptom: a
tile drew a **blank dark box** until its art arrived, and OkHttp's default
**5-in-flight-per-host** cap serialized a row's posters into two waves (a Home
row is mostly one host, and archive.org cover URLs spend a 302 inside the same
call). The typographic title card now sits UNDER the poster while it loads, so
a shelf reads as films rather than empty boxes, and the shared client allows 12
per host.

**2. "The first item on each shelf is inaccessible."** Root cause, traced with
the AWFOCUS trace on the device: **Compose moves focus on KEY DOWN**, so one
Left press from tile 1 landed focus on tile 0 and then the tile's KEY UP
handler read the SAME press as the rail exit — tile focus, then rail focus
200ms later, from one press. The exit runs on key down now (and consumes it);
select stays on key up. The hero carousel had the identical shape. Verified on
the glass: Left from tile 1 rests on tile 0, a second Left reaches the rail.

**3. "It shows up as Archive Watch - Beta."** The listing was never it — the
API title and the public Play page both read "Archive Watch", and there is no
second app entry. The label is an ACCOUNT effect: the owner is an enrolled
internal tester and the **internal track was still Active serving 1.3.460**
against production 1.3.485. Track PAUSED (Play propagates in ~1h; Resume is one
click). Open testing held only a never-published draft. Memory:
`play_beta_label`.

**4. Full Android TV audit** — running as a background agent against both TVs;
first attempt died on a model session limit and was relaunched.

**5. "There doesn't seem to be any way to log in on Android (phone) or Google
TV."** Now there is, and it is **VERIFIED ON HARDWARE both directions**: a film
watched on the Pixel 8a appeared under Continue Watching in a browser that had
never played it, a favorite set on the phone arrived there, and un-favoriting
it REMOVED it rather than resurrecting it. The dormant `DriveSync` would not
have worked when switched on — it called `authorize()` and **dropped the
consent PendingIntent**, which is the answer every first-time user gets.
Tombstones were the missing half on Android AND web (`js/drivesync.js` said so
in its own header). OAuth is configured end to end: consent screen in
production, only the non-sensitive `drive.appdata` scope, one web client and
**three** Android clients — one per certificate, the trap that otherwise breaks
sync only in production. Decision **102**; `docs/google-oauth-setup.md` is now
a record rather than a to-do.

**6. Library tabs wrapping on the phone** — a fixed `TabRow` cannot fit five
labels at phone width, so plurals wrapped; `ScrollableTabRow`. **Apple login on
the web** — `js/cloudkitsync.js` signs in with Apple through Apple's own
CloudKit JS and reads/writes the SAME `AWSync` records the Apple apps use,
reusing the Drive merge so both clouds obey one set of rules. Dormant until a
CloudKit JS API token is pasted — **the one owner step left**
(`docs/web-apple-sync.md`).

**User report, mid-session: the phone player.** *"the mini player is almost
entirely unusable because of the chrome that overwhelms the actual movie ...
almost no ability to select for things you would actually want to do."* The
cause was structural: every pushed route rendered INSIDE
`NavigationSuiteScaffold`, so the five-tab bar sat over the film — and PiP
captures the Activity window, so **the tab bar rode into the PiP tile**. The
player now renders outside the scaffold and PiP gets no chrome at all
(including Media3's controller). The permanent three-line synopsis is gone from
the phone (it stays on TV, where it is right); the bar is back, title, Cast and
an options sheet with Speed, Subtitles, Copies and Autoplay. Decision **103**.
Two sizing bugs caught only on the glass: an unbounded `MediaRouteButton` in a
Row measured to the whole screen and pushed the title off, and six speed chips
overflowed the width so "2.0x" wrapped to two lines.

**Standing rule added** (owner): *"Do not use emulators. You have access to
real devices."* — memory `feedback_real_devices_no_emulators`; the AVD created
earlier in the session was deleted.

### 2026-09-03 — App Store submission fully via API; versions unified at 1.42.0 (D101)
Owner: "learn from the Tidbits Trivia repository for how to submit to the Apple
App Store fully via api instead of me having to create a new release manually…
The only issue is version numbers."

**Shipped**: `tools/asc_release.py` (status | ship) + `.github/workflows/
appstore-submit.yml`. Opens the App Store version, attaches the build, sets
What's New and SUBMITS, for all three platforms, over REST. Runs on
`ubuntu-latest` — pure API, no Xcode. Doc: `docs/APPLE-SUBMISSION-CLI.md`.

**Why it was ever manual**: `POST /v1/appStoreVersionSubmissions` answers
`403 … does not allow 'CREATE'` — deprecated, and the message never says so.
The real flow is three calls (reviewSubmissions → reviewSubmissionItems →
PATCH submitted). Tidbits had already paid for that knowledge.

**The version question, answered.** The App Store showed **1.41** while the repo
read **1.3.491** — and component-wise 1.3.491 is LOWER than 1.41 (3 < 41), so
the repo number could never have served as a store version. Now
`MARKETING_VERSION` IS the store version string, starting at **1.42.0**
(> 1.41, still three-part so per-commit patch bumps keep working). Android
`versionName` follows. Verified: App Store version 1.41 was attached to build
1009 whose short version was 1.3.491, so Apple does NOT require them to match —
but keeping them identical is the point.

**A mistake worth recording.** To test whether Apple enforces ordering I created
a TV_OS version `1.3.494` — it was ACCEPTED (creation does not enforce
ordering), and then could NOT be deleted: `409 STATE_ERROR — Only the first
version of any platform can be deleted`. Recovered by PATCHing versionString to
1.42.0, so the stray became the version we ship. `ship` now reconciles an
editable version's string for exactly this reason. Do not create a version to
see what happens.

Also ported: three platforms is THREE submissions (Connect keeps a separate
appStoreVersion + reviewSubmission each; hardcoding one silently ships one app),
and builds must be filtered by `preReleaseVersion.platform` or the first of
three same-numbered builds wins at random. `asc_build_exists.py` still has that
blind spot and is now documented as such.

### 2026-09-02 — "Also known as" (D100) + the Fire TV install failures
Owner, on `archivewatch.org/item/the_last_three`: "Why is the name of this
movie and the description different?" They are not — the item is titled "Last
Three, The" by its uploader, `tt0036423` is *Nazty Nuisance* (1943), and OMDb,
Wikidata, our director (Glenn Tryon), runtime (3000s) and rating (4.5) all
agree it is ONE film that circulated under several release titles.

**The fix was already in the data.** `canonicalTitle` sits in `item_json`,
which the apps decode — so Detail now shows `Also known as …` on all five
platforms with **no pipeline change on Apple or Android**; web needed one
append-only key (`extras.ct`) plus a SW shell bump (v31 → v32). Measured:
**1,646 items** where the primary title differs. `akaTitles` is deliberately
NOT used — 5,575 items carry one and it is mostly the foreign-language pile
(Caligari has eight translations of its own name).

**Diacritic folding is load-bearing.** Without it, 170 items are told they are
also known as their own name differently accented (Thais/Thaïs,
Tannhauser/Tannhäuser). The rule lives in Swift, Kotlin and JS and they must
agree; `tools/test_aka_rule.mjs` locks the contract against watch.js's OWN
implementation (13/13) and was checked to FAIL — 4 cases — against the unfolded
version, which is the only way to know the test works.

**Fire TV: approved, but 42/44 devices.** Both failures were the SAME error —
*install failure* — on a Xiaomi F series HD and a Panasonic 4K (2024), with no
logs offered. Cause for the Fire OS 7 class: the APK declared **minSdk 29**
(Android 10) and **Fire OS 7 is Android 9 / API 28**, so the platform refuses
the install. That floor excluded an entire Fire TV generation. Ruled out first,
by measurement: all four ABIs are in the APK, every `uses-feature` is
`required="false"`, and it is 32.8 MB. The `amazon` flavor now sits at **23**
(the measured dependency floor — `androidx.tv:tv-material` needs it, 21 fails
the merger), `google` stays at 29, and `lintVitalAmazonRelease` at 23 reports
**zero NewApi violations**. NOT explained: the Panasonic 2024 (Fire OS 8 / API
30, and a different Panasonic 4K passed) — a support case if it recurs.

**The Amazon API hypothesis is DISPROVEN.** `tools/submit-amazon.py` predicted
access would appear once the app was live. It went live 2026-09-01;
`--check` still returns `invalid_scope` and /settings/console/apiaccess still
404s. Recorded in the tool so the next session does not re-walk the nav.

### 2026-09-01 (later+1) — Offline downloads VERIFIED on hardware; 3 defects found; 1.3.493/1011
Owner: "You have the ability to test on real hardware for each platform. Please
do so and then ship to the App Store for testing."

**iPhone 12: 22/22. iPad Pro 12.9: 22/22. Mac: the offline run, genuinely
severed.** New: `DownloadAudit.swift` (`AW_DOWNLOAD_AUDIT=1|prepare|offline|
cleanup`) + `tools/download_audit.py`. Each device did a REAL archive.org
transfer, landed the file in `Application Support/Downloads` with
`isExcludedFromBackup=true`, had AVFoundation read its duration and advance a
playhead off disk, and cleaned up. OCR on the screenshots reads the Offline
scope, the row with its LOCAL poster and `480p · H.264 · 15.9 MB`, and the
banner.

**Severing the network was the hard part, and the first idea was a trap.**
`networksetup -setairportpower en0 off` would have cut the agent session driving
the test (this Mac's default route IS en0) with nothing left to switch it back
on — the owner caught it. The answer is `sandbox-exec … (deny network*)`, which
denies ONE PROCESS, validated first (unsandboxed curl 200, sandboxed curl cannot
resolve). It collides with the App Sandbox entitlement, so the run uses an
ad-hoc re-signed copy. Measured with the app unable to reach anything:
archive.org unreachable (the negative control), 26,390 items still browsable,
FTS5 search working, and the film playing to 0.93s.

**Three defects the compiler could not have found:**
1. `removeAll()` guarded on a nil `container` and returned SILENTLY — cleanup
   reported success with 67.5 MB still on disk, because it and `configure` are
   sibling `.task`s with no ordering. Files are now deleted unconditionally, and
   `reconcile()` sweeps ORPHAN files whose row is gone.
2. The fifth Library scope clipped to "Downloa…" on an iPhone 12. A segmented
   control apportions width equally, so the longest label decides for all;
   narrowing the gutter was not enough. The scope is "Offline".
3. `print` is block-buffered off a tty, so the Mac audit produced NOTHING for
   nine minutes while its verdicts sat in the buffer (`devicectl --console` is
   unbuffered — which is why iOS looked fine and macOS looked hung).

**Two harness tautologies fixed too:** a locked device gave two VACUOUS passes
(no OCR words ⇒ no clipped words), and `partial.hidden` could pass without ever
observing an in-flight state on a file that finishes between polls — it reports
SKIP now. The iPad is passcode-locked between runs; `devicectl device simulate
biometrics` is unsupported on it, but the Device Hub screen viewer wakes it to
the passcode prompt (owner unlocks).

**Still not verified:** the background-relaunch path (a download finishing while
the app is dead), and the downloaded-WebVTT overlay — every audit candidate so
far publishes no subtitles, so that check reports SKIP. A 15.9 MB test film was
left on the iPad when it re-locked mid-cleanup; it is removable from its own
Library row.

### 2026-09-01 (later) — Offline downloads on iOS/iPadOS/macOS; Decision 099; 1.3.492/1010
Owner: "start researching (and then implementing) offline viewing/downloading
movies so that you can watch them on an airplane... housed in the library
section... You should also be able to view the app without the internet with
your downloaded movies available as 'the library'."

**Shipped** (iOS + iPadOS + macOS; all three Apple targets build green,
tvOS re-verified after the shared-file touches): `OfflineLibrary` (paths,
space, removal), `DownloadedFilm` (SwiftData, device-local), `DownloadManager`
(background URLSession), `NetworkMonitor` (NWPathMonitor), `OfflineSubtitles`;
Detail download affordance on both platforms, a Downloads section leading
Library, an offline banner, Settings storage + cellular toggle. Binding rules:
**iOS-DESIGN §3.8b / §8.7 / §9.7 / §11.16–11.19**, **macOS-DESIGN §B9b**,
PARITY §6 + §7 rows, **Decision 099**.

**The research decided three things before any code:**
1. **`AVAssetDownloadTask` cannot do this.** It is HLS-only — consumes a
   playlist, emits a `.movpkg` — and every film here is a progressive MP4.
   The native path for THIS catalog is `URLSessionConfiguration.background`
   (`nsurlsessiond` finishes the transfer even if the app is killed, and
   relaunches us into `.backgroundTask(.urlSession:)`).
2. **tvOS is 🚫, not ⏳.** Apple TV gives an app a PURGEABLE `Caches` plus
   ~500 KB of `NSUserDefaults` and no Documents directory at all — the OS may
   delete the film packed for a flight between launches. The constraint was
   already written down in this repo, in `SubtitleStore`'s header.
3. **Application Support + `isExcludedFromBackup`**, per Apple's data-storage
   guidelines. Caches would be purged; an un-excluded 900 MB film in an iCloud
   backup is a rejection.

**Two shapes deliberately NOT built, each for a recorded reason.** The
downloaded film plays as a plain `AVPlayerItem(url: file://)` — the resilient
loader, node pinning and failover exist to survive a connection a local file
does not have. And its subtitles are RENDERED into the existing caption
overlay rather than wrapped in an HLS master: that master's video rendition is
a remote archive.org URL, so offline the whole asset fails, not just the
captions — and a hand-rolled local-segment HLS is exactly the unverified
player shape Decisions 054 and 065 were spent on.

**Learning-orientation gate (CLAUDE.md):** the copy picker shows the REAL
files on the item — "480p · H.264 · 575 MB — Archive derivative" — not
"Standard/High", because on a phone with 9 GB free that difference IS the
decision, and it is the honest thing about the Archive. Explicitly refused:
predictive pre-caching and "downloads for your trip" (now iOS-DESIGN §11.19).

**Caught before shipping:** `@Observable` cannot wrap a `lazy` property (the
session needed `@ObservationIgnored`, as did every piece of internal
bookkeeping); the download progress callback arrives PER CHUNK — hundreds a
second — so publishing each one would have invalidated the Library list at
that rate (now 4 Hz published, 0.5 Hz persisted); and `pause` cancels WITH
resume data, so "has resume data" could not be part of the is-this-a-cancel
test or every pause would have landed in the row as an error string.

**NOT VERIFIED ON THE GLASS** (the standing rule): a real download and offline
playback on hardware, the background-relaunch path, and the downloaded-WebVTT
overlay. Compile-verified only. Android parity (Media3 `DownloadManager`,
which does take progressive MP4) is the follow-up; web is out of scope on
browser storage quota.

### 2026-08-31/09-01 — SharePlay on all three Apple platforms, Fire TV submitted, posters fixed everywhere, devices shared between sessions
Binding docs added this session: **`docs/SHAREPLAY.md`** (Watch Together) and
**`docs/DEVICE-TESTING.md`** (how real hardware is verified here). Decisions
**097** (posters) + **098** (SharePlay).

**SHIP STATE:** app **1.3.491 / build 1009** — uploaded and **`VALID` in ASC
for all three platforms** (TV_OS, IOS, MAC_OS), confirmed per-platform through
the API. **OWNER: submit in ASC.** Play production **vc49 / 1.3.485**
(API-verified). Fire TV **SUBMITTED** to the Amazon Appstore (review ~Sep 5).

Note for the next Apple upload: `tools/asc_build_exists.py` filters by build
NUMBER only and is **not platform-aware**, so a single "already uploaded" can
mean one platform of three. Builds also appear as Apple finishes processing,
not in upload order — macOS uploaded first and appeared first here, iOS
uploaded second and appeared last, ~10 minutes later. And with no `pyjwt` in
system Python the tool prints "cannot load the ASC client" and **skips its
check silently, which reads exactly like a pass**; PEP 668 blocks
`pip install --user`, so use a venv.

**SharePlay shipped, and the audit was the valuable part.** It works end to
end on real hardware — the owner started a call from the iPhone app, the film
stayed in sync on the iPad. Then two failures worth keeping:
1. **"Watch Together" with no call just played the movie.**
   `prepareForActivation()` answers `.activationDisabled` outside a call, and
   returning a Bool there meant the viewer got silent solo playback. Now a
   three-case outcome; iOS/macOS present Apple's own sharing sheet, which
   PLACES the call. tvOS cannot — `GroupActivitySharingController` does not
   exist there (checked in the 27.0 SDK) — so it explains instead.
2. **Moving a live call from the iPad to the Apple TV dropped it.**
   `listen()` was attached to the view that appears once `store.isReady`, and
   a continuation COLD-LAUNCHES the app — so the TV sat on "Loading catalog…"
   reading ~74 MB with no listener running, during exactly the window the
   system was handing the session over. Joining the SESSION may not wait for
   data; resolving the FILM may. The Apple TV was also three builds stale
   through that whole debugging session, which is why `devicectl device info
   apps` now confirms every install.
3. **A verification pass then found three macOS gaps and one everywhere.**
   The Mac could JOIN a session but had no "Watch Together" entry point at
   all, and joining opened nothing. And `beginStallSuspension` was public and
   **called by nothing on any platform** — every player had a coordinator that
   never suspended, so a buffering viewer drifted out of sync instead of the
   group waiting. Now driven centrally from `attach` so the three platforms
   cannot diverge again.

**Posters (Decision 097), reported on the Fire TV**: `backdropURL ?: posterURL`
into a crop-scaled 2.4:1 box, on the **85.7%** of the catalog with no backdrop.
A first fix assumed all art is 2:3 and letterboxed a Commons still inside a
black box — measured properly, tmdb/omdb/tvdb/generated really are ~0.67, while
commons/archive/wikidata range 0.67–2.37. So the rule is not "2:3", it is
**never reshape it**. Home also now gates on `hasProfessionalArtwork`, not the
weaker designed-art flag. Android carried essentially all of the defect.

**AirPlay documentation corrected at the source.** The owner: "You keep on
saying (for many different sessions) that AirPlay doesn't work, but it does
work." Traced to a memory file I had written; that memory, `PARITY.md` and
`docs/TV-PLATFORM-BACKLOG.md` now lead with **AirPlay WORKS on iOS + macOS**
(Decision 051's route-swap). A wrong note in memory outlives every session
that reads it.

**Devices are now shared between concurrent Claude sessions.** Adopted
`tools/devlease.py` verbatim from the Tidbits Trivia session so both speak the
same protocol. Hold the lease for the WHOLE run in ONE process — leasing per
invocation left gaps, and the other session took the Apple TV in one of them.

**Fire TV**: submitted through the console by hand. The API path stays blocked
on `invalid_scope`; evidence says API Access appears once the app is LIVE and
an ASIN exists, so a cloud routine re-checks it Sep 5 rather than re-walking
the console. `tools/submit-amazon.py` is written and waiting (APK-only — it
rejects `.aab`).

**Also**: tvOS Detail Play buttons were truncating the runtime
(`fixedSize` + `layoutPriority`, verified on the glass reading "Play · 1h 15m").
A `| tail` on an xcodebuild once hid a `BUILD FAILED` and nearly had a fix
reported as verified — always grep for the verdict.

**NOT verified**: SharePlay under a genuinely throttled network (the new
suspension path), and the tvOS "start a call first" alert on the glass.

### 2026-08-29/31 — Device audits (iPhone 12, iPad 12.9), Android load 32s -> 6.3s, a Play rejection, a guard that never fired
Autonomous fleet session. All on `main`, tree clean. Handoff:
`session_handoff_2026_08_31` + `android_catalog_load_perf` memories.

**SHIP STATE, verified against the live APIs rather than recalled:** Play
production holds **vc48 / 1.3.484, status `completed`** (package id is
`com.archivewatch.app`, NOT the `app.archivewatch.android` namespace — that
404s). Apple **build 1002 / 1.3.480 is uploaded for tvOS + iOS + macOS**;
**OWNER: submit for review in ASC.** `AppVersion.xcconfig` still reads 1002, so
the next archive must bump `CURRENT_PROJECT_VERSION` first.

- **iPhone 12 audit CLOSED 25/25** (`docs/IPHONE-12-AUDIT.md`) and **iPad Pro
  12.9 8/8 on the real device** against a new binding **`docs/IPAD-DESIGN.md`** —
  two-column Detail, prose capped at 700pt: a distinct layout, not a scaled
  phone. Harnesses: `tools/ios_scenario.py` + two XCUITest suites.
- **Android/Google TV cold start 32s -> 6.3s.** The instructive part is the five
  theories measured and REVERTED first (serialization, network, Coil contention,
  per-row compression — which *grew* the download to 57.9 MB — and a core
  artifact without `item_json`, which breaks the app since Android builds every
  item from that blob). Real causes: the catalog downloaded TWICE, the `.zz`
  written to flash before inflating, and every list query JOINing the blob.
- **The lite row broke three things, caught by a pre-ship audit** the owner
  prompted with "Did you ship?": hero, Party Play, Cartoon Marathon. The hero
  log said `hero=true` because the list was EMPTY, not null.
- **Play rejected 1.3.479 for crashing on launch** — R8 stripped a Room
  constructor reached transitively via Glance. `tools/submit-play.sh` now runs
  the RELEASE artifact on a device and refuses to upload on a FATAL EXCEPTION.
- **TV reachability**: everything on tvOS + Google TV can be scrolled to, not
  only focusable controls; the Google TV Detail poster is visible on open
  regardless of synopsis length.
- **Data quality**: 44 titles carrying cast lists corrected; 23 modern films
  hidden by a rights gap (a yearless modern film could not be judged — how
  Tinker Bell reached vintage cartoons), no PD casualties.
- **`frame_is_home_screen()` had returned False for EVERY frame since it was
  ported**, so the tvOS backgrounded-launch guard never ran once. The port added
  a defensive branch the Tidbits original does not have, and a bare `except`
  hid it. `tools/test_home_screen_probe.py` locks it in — and was checked to
  FAIL against the old code, which is the only way to know a regression test
  works.

**NOT confirmed on the glass:** the Party Play lineup after the `full = true`
fix. No crash observed, but nobody watched it run.

### 2026-08-20 — Pipeline integrity: D089-091, alias forwarding, and an auditor that lied
Autonomous /loop. **No app-source changes, so no version bump** — pipeline, CI
and web only. Full detail: `session_handoff_2026_08_20` memory.

**The theme was a check whose "nothing to do" is a bug.** Ten payouts, ten
candidates measured and CLEARED (a clearing is a result — each is a change not
shipped into working code).

- **D089** — `--clobber` DELETES before uploading; a raw 1.17 GB member 422'd and
  took BOTH `subtitle-index` assets with it, then a `|| echo "first run"` restore
  swallowed "no assets to download" and republished from zero: **702,148 word
  timings destroyed by a GREEN run**. The incident carried its own control —
  `word-index`, lacking the swallow, hit the same condition and failed safely.
  Guard = `tools/sqlite_publish_guard.py`. Proven on a scheduled run; the index
  is recovering (90,084 -> **262,436**, verified in the published artifact).
- **publish-db** — `git diff --quiet` is blind to UNTRACKED files, so
  `aliases.json` was built every run and never committed. Stage first, ask the
  INDEX.
- **D085 amendment** — `dedupe_by_imdb` dropped **6,158 ids with no forwarding
  address** against the 551 the film merge covered. Both maps unioned and chased
  as one (551 -> 5,363). Android never queried the table; web could not. Both
  closed — web via a lazily-fetched `aliases.json` sidecar, 9/9 tested.
- **D090** — the health auditor's flat 36h lookback made **7 weekly/monthly
  workflows structurally unauditable**; tv-canonical sat FAILED four days under
  a green "Nothing needs attention". Now per-cadence, plus STALE. A follow-up
  fixed it judging manual dispatches instead of schedules — the dangerous
  direction, since a green dispatch MASKS a broken schedule.
- **D091** — tv-canonical's budget was computed AFTER `resolve_and_pool`, which
  ran a measured **54m22s** unbounded: 54 + 150 = 204m against a 180m timeout.
  Budget now starts at process start; the deadline also reaches per-EPISODE
  inside `rebuild_show`, degrading to `--no-repick` rather than dropping
  episodes. Proven in CI (218 episodes degraded, 757 shows deferred, series
  files 485 -> 485, reconcile deleted 0/0).
- Trailer re-judge: **127 stale exclusions restored** — Chaplin's *Police*,
  *The Golem*, Keaton's *The Cameraman* — with 100 real trailers still hidden.

**Four times my own tooling lied**: `head -N` truncation; grepping a run log
matching the SCRIPT TEXT in the `##[group]Run` header (step CONCLUSIONS are
unfakeable); calling a push failed when it was attempt 1 of a retry that
succeeded on attempt 2; and a TAUTOLOGICAL check (excluded items are dropped
from the served DB by construction). Also corrected an over-pessimistic D089
estimate — "months" came from reasoning in FILMS when the unit is WORDS.

**Awaiting their next scheduled run** (do not re-investigate): tv-canonical
Sunday, subtitle-index Tuesday, faststart-derivatives Sep 1 (already fixed
2026-08-09 — its budget postdates the Aug 1 run being reported).

**OWNER**: `editors-picks` has 5 eligible items against `minPerShelf=9`, so
**Editor's Picks never appears on Home** — needs more picks in `featured.json`.

### 2026-08-12 (audit) — Full tvOS feature/element audit: 6 fixes, 44/44 on-device; 1.3.369/891
Owner /loop: "fully test each feature and screen … all buttons and filters."
Product: **docs/TVOS-AUDIT.md** (living ledger, now CLOSED — every T1/T2 row
dispositioned, T3 owner-visual list collected), the on-device functional
harness (`FunctionalAudit.swift`, AW_UI_AUDIT=1 → 44/44 PASS on the Bedroom
ATV), and its Mac twin (`tools/test_catalog_audit.swift`, same shared-CatalogDB
checks against the live published DB — how the audit progressed through six
iterations of the TV being asleep). Six fixes, a pattern in them: CREATE paths
shipped on tvOS whose inverse never did, and parity that landed on iOS/Android
without returning to the platform it started on.
1. OpenSubtitles "Create a free account" was a no-op Link (no browser) → QR.
2. Channel/party/cartoon lineups persisted WatchProgress every 5s (invariant
   lost) → explicit `ephemeralLineup` gate; playlist Play All keeps resume.
3. User channels: create-only on tvOS → long-press Delete + `ch:` tombstone.
4. tvOS search had NO result filters (iOS/Android did since 06) → Type/Era
   chips, present-facets-only.
5. Playlists: no delete, no item-remove on tvOS → long-press menus, `pl:`
   tombstone.
6. `seriesCards()` had lost its designed-art-first ORDER term — poster-less
   deep series led Browse→TV (caught by the harness; shared query, all
   platforms benefit).
Ledger corrections along the way: "Length" facet + "Home shuffle button" rows
were iOS-isms/plan-language, N/A on tvOS. Device loop notes: installs work
while the ATV sleeps, launches don't ("System is asleep"), no wake verb;
`devicectl device capture screenshot` works (3840×2160).

### 2026-08-12 (final) — Captions PROGRESS on the Apple TV, ground-truth-exact; Decision 069; 1.3.367/889
Owner: first line showed at resume then froze. Traced on the paired Bedroom ATV
in five build-install-trace loops (minutes each): (1) the FREEZE = tvOS's stall
fallback REBUILDS the AVPlayer and the display loop had captured the old one —
now follows `observedPlayer` and runs until cancelled; (2) the same minute of
narration transcribed 3x = the DEFAULT pitch algorithm re-delivering tapped
audio around rate transitions AND delivering ~1x audio against a 2x position
clock — `.timeDomain` pinned explicitly + a highWater replay guard in the tap;
(3) an anchor-based time mapping was built and REVERTED same day: macOS stamps
tap buffers in FILM time, tvOS in the COMPRESSED timeline, so anchors halved
every tvOS cue — the `offset + raw × scoutRate` formula is the only mapping
that holds on both, proven against a locally transcribed GROUND-TRUTH region
("Temple of the Soul" at 1108.0 = 805 + 151.6×2 exactly). Final on-device run:
our engine leads with exact sync ("From cave wall to billboard" shown t=28.5,
spoken 28.2–28.4), Apple's generated track came alive ~30s in, ours yielded
(REVERSIBLY — 45s-quiet watchdog brings ours back), 260 windows of system
captions followed. macOS timing harness green after every change.

### 2026-08-12 (breakthrough) — LIVE CAPTIONS WORKING ON APPLE TV; Decision 068; 1.3.366/888
The Bedroom Apple TV is PAIRED to the dev Mac — `devicectl device process
launch --console` + an `AW_CAPTION_DIAG=1` hook made it a readable oracle, and
the whole mystery fell in one afternoon of minute-long iterations instead of
ASC round-trips. Measured ON THE DEVICE: the system's generated track is
offered + selected on every asset shape (local file / plain remote MP4 / HLS
wrapper) and NEVER EMITS on this beta — while OUR SpeechAnalyzer engine cued
the reference clip in 14s. **tvOS 27 ships working speech models (supported
45, installs on demand) — Decision 060 is obsolete on 27.** Production now:
engine LEADS on tvOS, system track on a concurrent 300s watch (stands down if
it ever speaks), both gated on viewerWantsCaptions. Verified end to end: a
real film through the real player captioned on the Apple TV, resuming at the
owner's watch position. handOver is now ONE poll+select+listen loop across its
patience (the OFFER itself can arrive minutes in — cold engine 180s of
nothing, warm engine offers at 0s). NOTE: probes ran on the BEDROOM unit; the
owner tests on the FIREPLACE unit (not paired) — settings differ per device.
`caption-probe.mp4` (bundled 60s narration) is the reference clip.

### 2026-08-12 (latest) — Caption Diagnostics on-device; tier matrix bound; 1.3.364/886
The Apple TV becomes SELF-REPORTING: Settings → Automatic Captions → **Caption
Diagnostics** runs the full tier probe on screen (tier availability, option
offered → selected → first cue text, loader negative control) — the decisive
experiment `tvos27_captions_open` called for, since the device's console cannot
be read from here. `handOver` stage imprecision fixed (`.notSelected`, and no
75s wait on an unselected track). **docs/CAPTIONS.md** now binds the tier
model; `tools/audit_caption_tiers.py` measures it: 32,742 visible films =
5,718 published (22.9% of sound-era) / 19,200 bare sound-era (the generated
population) / 7,824 silent (correctly none). Harnesses re-verified green after
the stage change. NOTE: the prior "still broken" report was filed 8 minutes
after 885 finished uploading — confirm the build number reads 1.3.364 (886)
before diagnosing anything.

**887 (owner tested 886 on the Apple TV):** the diagnostics screen blanked its
own results — @State was lost to view recreation ON THE ONE DEVICE it was built
for → state moved to a SINGLETON, log auto-follows, the probe player is now
VISIBLE. And the player's "produced no text" verdict came at 75s, calibrated on
a Mac that emits in 33s — tvOS now waits 300s (no fallback engine there; first
use may download a model; the track stays selected so late captions still
display). Also fixed a D062 regression the handOver era introduced on ALL
three platforms: for films WITH subtitles the published track's own emission
made handOver report "captioning" and the mistimed-file judge NEVER RAN —
handOver is now gated to films with no track.

### 2026-08-12 (later) — tvOS 27 generated subtitles ROOT-CAUSED; Decision 067; 1.3.363/885
App **1.3.363 / b885** uploaded to ASC (mac+iOS+tvOS). Memories:
`tvos27_captions_open` (READ FIRST), `session_handoff_2026_08_12_captions`.

**The bug was a mis-measurement, not a hard problem.** Measured on macOS 27, ONE
SHAPE PER PROCESS: a plain direct MP4 is captioned by the system (text in 33s),
while through our `aw-stream://` resilient loader **no subtitle track is ever
OFFERED at all**. Decision 065 had recorded "offered but silent" and built a
four-stage handover on it — wait for a track, select, listen, and only then swap
to the direct URL — so **the swap was gated behind a track that never arrives**
and on tvOS could never run. That "offered" reading came from a harness probing
four shapes in ONE process, counting a previous player's leftover track as the
current one's; the tell was a shape IDENTICAL to the passing one failing later
in the same run.

Also disproven, and it was the design expected to ship: **wrapping the MP4 in
HLS does not qualify us**, despite Apple naming "HLS and file-based content".

**Fix (067):** the asset shape is chosen UP FRONT. A film with no published
subtitles plays the plain URL on tvOS/iOS/macOS; films WITH subtitles are
untouched. `CaptionStallMonitor` rebuilds on the resilient loader if the plain
path stutters — the same trade already made for captioned films. Cost is
bounded: AVFoundation pays the /download 302 once for a progressive read, not
per chunk, which is what made it expensive under the loader.

**Observability**, because the Apple TV is the only oracle and its console
cannot be read here: `SystemCaptions.stage` renders on screen for 8s when
neither the system nor our engine can caption.

**Research:** WWDC26 §256 + "What's new in HLS 2026" — `CHARACTERISTICS`
`public.machine-generated` / `public.translation` now plumbed through
`hls_manifests` (nothing carries it; every published track is human);
`AVPlayerItemSampleBufferOutput` is Apple's own scan-ahead API for what
LiveCaptions hand-rolls; `MTAudioProcessingTap` gained HLS support only in 27,
so any future HLS wrapper must be gated to 27+.

**NOT verified: anything on tvOS.** No tvOS runtime is installed. 885 finished
uploading 8 minutes before the owner's "still broken" report, so that report is
against 884, which lacks the fix. **Confirm the build number before diagnosing
further.**

### 2026-08-09 (latest) — Dead sources on Home; CI was destroying queued runs; builds were blocked
App **1.3.331 / b853** on `main`; **1.3.330 (852) uploaded to ASC** (mac+iOS+tvOS).
Decisions **056** + **057**. Memories: `dead_sources_freshness`,
`ci_lock_starvation_and_certs`.

**056 — two recommended films never played, and every gate PASSED.** *City That
Never Sleeps* / *The Missing Juror*: two archive.org items now return `files: []`
(503), a third 404s on a renamed file. All carried `playbackVerified: true` —
probed 2026-07-18/19, passed, died after. A stale verification is invisible to the
app, and the flat 90-day TTL meant they'd not be re-checked until mid-October while
the daily run used **314 of its 8,000 budget**. TTL is now tiered by visibility
(14d for recommendable = designed art, 90d for the tail): candidates 314 → 18,681
catch-up, ~1,300/day steady. Closed the client hole too — `verifiedAnd` was on the
discovery rows but NOT `shelf()`, so curated Home shelves bypassed playability on
every platform (web gated only its hero). Measured first: 1,453 curated items, 100%
already verified. iOS + macOS also gained the load watchdog they never had (observer
+ timeout were armed ONLY on the captioned path → a plain MP4 that couldn't load
span forever; tvOS had 60s all along).

**057 — the concurrency group was destroying scheduled work.** 27 workflows share
`catalog-writers`; GitHub keeps only ONE pending run per group, so a newer arrival
CANCELS the older. **7 runs lost in 12h** (liveness ×2, colour ×2, free-subs ×2,
community signals) while a poster job held the lock 4+ hours. The sweeper refused
`cancelled` — but a superseded run has **ZERO jobs** (never left the queue), which
is the same no-side-effect guarantee as "no step of ours ran". Now re-run, idle
groups only, one per group per sweep; `DRY_RUN=1` finds exactly those seven.
`resource_posters_secondary` gained `--max-minutes 75` that PUBLISHES (a
`timeout-minutes` kill would lose the work).

**Builds were blocked entirely.** "Your account has reached the maximum number of
certificates": the cloud archive uses `-allowProvisioningUpdates` and every runner
is a fresh machine, so Xcode mints a NEW dev cert per build — 11 total, ten
"Created via API". `tools/asc_prune_certs.py` revokes only
`DEVELOPMENT` + displayName `"Created via API"` (distribution/installer excluded by
type; the owner's **"Ben Wilkoff"** cert excluded by name). Wired as an
`if: always()` post-build revoke (owner's suggestion) + a pre-archive belt-and-braces.

**Subtitles (same session):** the "Offer automatic captions" toggle was read
NOWHERE — a dead control whose wording implied the app was captioning films.
Removed; the action moved out of the share menu to a visible button next to Play on
iOS/macOS. Honest number: **15.9%** of visible titles carry `subtitleHLS`.

### 2026-08-11/12 — Subtitle timing exact + fixed at source; CI root-caused; tvOS 27 captions STILL OPEN
App **1.3.362 / b884** uploaded to ASC (mac+iOS+tvOS). Decisions **064-066**.
Handoffs: `session_handoff_2026_08_12`, `tvos27_captions_open`,
`workflow_lock_architecture`, `subtitle_quality_judging`.

**STILL BROKEN — the next session's job.** tvOS 27 automatic captions do not
appear on the owner's Apple TV, after three fixes each PROVEN on macOS 27
(select the track; generated subs do not work through our resource loader;
handOver swaps to the direct URL). Nothing has ever been verified on tvOS 27
itself — no simulator runtime installed, and the Apple TV's console cannot be
read from here. **Start with on-device observability**: ranked hypotheses in
the memory, latency first (handOver can take ~3 minutes before anything shows).

**Subtitle timing is now exact.** Three faults, each measured on The Night
Stalker: the transcript used as a RULER had been re-timed for display (pacing
only moves cues LATER, so every correction under-shot); a guard meant for large
shifts suppressed small ones; the offset search could not land precisely (added
a median-of-matched-words refinement). Iterated to a **0.0s residual**.

**Fixed at SOURCE (064)** — the only route by which web, Android and tvOS 26 get
correct subtitles at all; none of them can transcribe. Live: Night Stalker
-10.9s, Impact -22.0s, Vampire Bat -31.0s, Horror Hotel -5.0s. Sweep resumable,
popularity-first, 7,391 to go, LOCAL ONLY (CI has no speech models).

**The scout now uses ResilientStreamLoader** — it was a bare AVURLAsset with
none of 021/031/034's resilience, so a transient archive.org condition killed
captioning silently and the per-viewer correction never ran.

**CI root cause (066):** 27 workflows held ONE `catalog-writers` lock for their
whole run — **24.2h of demand against a 24h day**. Generic `catalog_delta.py`
splits compute (unlocked) from a short apply; color-classify **52m -> 21s**.
Also: step timeouts + guarded publish on 27 workflows, a publish shrink guard,
cadence matched to work on 4 drained workflows, `word-index` 0 -> 15,013 word
timings, `stock-index` 0 -> producing (`metadata=print`; scdet SETS metadata,
it does not PRINT it). New **`workflow-health.yml`** audits daily for
BROKEN/KILLED/DROPPED/DRAINED/SILENT, because every failure here has been a
GREEN tick.

**The lesson, four times in two days:** every fault hid behind a discarded or
mislabelled error, and twice the diagnostic was already in hand and walked past.
Make it say WHY before fixing it.

### 2026-08-10 — Live captions on every Apple platform; cron audit; Decisions 056-059
App **1.3.350 / b872** on `main`. Handoff: `session_handoff_2026_08_10` +
`live_captions_apple`.

**LIVE CAPTIONS (058).** Any film with no subtitle track is now captioned on
device, on iOS + macOS + tvOS. A **muted SCOUT player runs the same URL at 2x
AHEAD of playback**, tapped via `MTAudioProcessingTap` into `SpeechAnalyzer`, so
complete cues exist before they are needed and display is **pop-on**. Two of my
claims were wrong and cost days: that transcription needs a full DOWNLOAD
(AVAssetReader/-11838 only rule out reading the asset AS A FILE — a tap on a
streaming player yields 9.1s of PCM in 8.8s wall clock), and that tapping the
PLAYING item was enough (1x audio can only TRAIL the speech; every display style
is then just a way of showing late text). The owner's "can you listen ahead?" is
what fixed it.

Six wrong turns, each with an exact signature — all in `live_captions_apple`:
actor-isolation trap on the audio thread; invalid CMTime (`checkIsValidCMTime`);
`SFSpeechError 17` overlap (answer: pass NO timestamp); the OFFLINE preset
(`.timeIndexedProgressiveTranscription` is the live one); an unreserved locale
("not subscribed to transcription.en", which on a model-less runner masquerades
as "No common audio format" and cost three CI rounds); and cue times landing at
HALF because 2x time-compresses the audio.

**PACING (059).** Captions no longer overlap and are held for at least their
READING time (~2.5 words/sec); spans divide by CHARACTER COUNT, not evenly. Same
rules applied to PUBLISHED human VTTs via `pace_vtt`, so web + Android benefit.

**CRON AUDIT.** "Cancelled" hid two diseases. TIMEOUTS (work computed then
discarded because publish is last): word-index (15/15, never once completed),
resource-posters-secondary, tv-canonical (its build step ate the whole 360m so
the commit + publish were SKIPPED), stock-tags, faststart-derivatives,
community-signals — all now take budgets that PUBLISH. SUPERSESSION: tmdb-enrich
etc., recovered by Decision 057's zero-jobs sweeper. Two jobs were green while
doing NOTHING: `validate-posters` (a spoofed Safari UA drew 429s from Wikimedia,
53% of its posters; alive 5→1410) and `omdb-backfill` (its repo secret was EMPTY).

**BUILDS WERE BLOCKED** by Apple's certificate cap — the cloud archive mints a
dev cert per run (11 accumulated). `asc_prune_certs.py` + an `always()` revoke.

**Verified vs merely fixed** is recorded in the handoff memory; several
workflows are fixed but have not yet been observed to run, and `word-index`
still aligns 0 films (31/31 ffmpeg downloads fail on ubuntu runners).

### 2026-08-09 (later) — Subtitles wired end to end; Decisions 054-055; build 844 uploaded
App **1.3.324 / b846** on `main`; **1.3.322 (844) uploaded to ASC for mac+iOS+tvOS**
(owner: Submit for Review). Android vc30. Handoff: `session_handoff_2026_08_09` +
`subtitle_coverage_program`.

**The recorded problem was measured wrong.** "12.6% coverage x 70% working = ~9%
usable" — the 70% came from an audit whose regex required `HH:MM:SS` cue stamps,
and WebVTT also permits `MM:SS`, so a fifth of HEALTHY files were counted empty.
Re-measured against what the app fetches (`tools/audit_published_subtitles.py`):
**16.6% x 95.1% = ~15.8% usable**. Integrity was never the headline; sourcing is.

**054 — the seam had never been executed.** `SubtitleStore` wrote a local HLS
master with a remote segment and handed AVPlayer that `file://` URL. It does not
play, and fails SILENTLY: `.unknown` forever, **empty error log, zero access
events**. The control (same harness, published REMOTE master) passes — which is
what separated "code broken" from "harness blind". Fix = `LocalSubtitleHLSLoader`,
the Config C shape with playlists read off disk, serving the VTT too. Harness
`test_local_subtitle_loader.swift` compiles the SHIPPED files: 10/10 incl. seek.
Also measured: **AVFoundation refuses to read a remote asset for anything but
playback** (AVAssetReader "non-local URL"; AVAssetExportSession -11838), so
transcription must download the whole film — hence a separate, confirmed action
stating a HEAD-measured size, while OpenSubtitles search stays one tap.

**055 — one flag had capped coverage for weeks.** The daily harvest reported
"Backlog drained" and finished in **94 seconds**: `freeSubsChecked` was a single
boolean shared by every provider, so once SubSource swept, SubDL (configured,
keyed, selectable) could never see a target. Now per-provider. Verified against
the live catalog: SubSource **2** targets left, SubDL **10,908**. Also closed the
`|| true` tarball-restore clobber this workflow still had (fixed in subtitles.yml,
missed here) + a shrunken-set guard.

**Shipped with it:** "Get subtitles" on Detail for all three Apple platforms
(`GetSubtitlesView` + `SubtitleFinder`); players consult `SubtitleStore.cachedDir`;
OpenSubtitles key in `Secrets.xcconfig` + repo secret; Android Settings surfaces
system **Live Caption** (no public file-transcription API exists).

**CI secrets gap CLOSED** — `appstore-build.yml` writes `Secrets.xcconfig` from
repo secrets and FAILS if one is missing. **844 is the first cloud build ever to
carry the TMDb token.**

**Still open:** drop the residual ~5% broken tracks (measured, not yet applied —
and note a film with a BROKEN track is not offered "Get subtitles"); central
macOS-26 generation pending gate calibration.

### 2026-08-07/09 — Decisions 049-053 shipped; subtitle program MID-FLIGHT
App **1.3.320 / build 842** (uploaded to ASC, mac+iOS+tvOS), Android prod
**vc29/1.3.314**. All on `main`. Full handoff:
`session_handoff_2026_08_09` + `subtitle_coverage_program` memories.

**Shipped (each measured, not assumed):**
- **049 Top Shelf** — was byte-identical for 3 weeks AND resume was dead:
  `archivewatch://play` had NO IntentInbox case, `TopShelfUpdater` keyed on
  progress.COUNT (so position changes never refreshed), and the extension
  short-circuited the network feed. Now publishes POOLS and rotates on a 6h
  bucket. Rows STRIDE the priority list — a contiguous slice rendered a shelf of
  Prelinger+NASA+Newsreels while every assertion passed.
- **050 Hidden Gems** — EMPTY on tvOS/iOS/macOS/Android for 5 weeks. A client
  constant (`popularityScore <= 40`) written against a 0-89 scale the pipeline
  rescaled to 100-4500 on 2026-06-29. Membership is now a COMPUTED `hiddenGem`
  column (percentile, recomputed per build) + a build-time count warning.
- **051 AirPlay** — Apple does not support video AirPlay with a custom resource
  loader and every path here is loader-backed. iOS got a swap 08-05; **macOS
  never did** while its HUD advertised the button.
- **052 Trailers** — the Serpico TRAILER shipped as the feature. The existing
  detector was blind twice (FILM_TYPES excluded `short-film`; the runtime gate
  read an already-corrected value) and `contentType="trailer"` does NOTHING
  because no client filters it. 74 removed as DATA, 12 real films restored.
- **053 Launch double-load** — THREE db swaps per launch (seed → cached → the
  same cached file again, because `downloadDatabase()` returns the cached path
  on a 304). Now one paint from the cached catalog; seed is first-launch only.
- Plus: AirPlay **resume** (a seek issued before `.readyToPlay` is DROPPED — 4
  swap sites), the `2,010s` decade comma, Play TV banner uploaded via the Play
  API, TV artifacts rebuilt, `audit_fire_tv_gms` made minification-aware.

**MID-FLIGHT — subtitles.** Measured: 12.6% coverage x 70% working = **~9%** of
films usable. Sourcing was NOT the main problem: Pages served `404.html` as VTT
with HTTP 200 (a failed tarball restore silently republished a partial set), and
UTF-16/RAR payloads were published as `.vtt`. Fixed + guarded. Built but NOT
WIRED: `OpenSubtitlesClient` (BYO account — the DOWNLOAD quota is per USER),
`AutoCaptions` (SpeechAnalyzer, 26+, incl. tvOS), `SubtitleStore`,
`SubtitleAccount` (Keychain), `SubtitleAccountSection` in all three Settings.
Harness 23/23. **Next: the "Get subtitles" action on Detail.** Plan:
`docs/SUBTITLE-COVERAGE-PLAN.md`.

**OWNER:** Submit build 842 in ASC · OpenSubtitles Api-Key into `Secrets.xcconfig`
· ⚠️ **`Secrets.xcconfig` never reaches the cloud build, so shipped builds lack
the TMDb token too** · AirPlay on real hardware · TV stores (Amazon first).

**The lesson, three times over:** verify in the ENVIRONMENT and SEQUENCE the
pipeline actually uses. And a failing test can be the best output — the first
caption-quality gate rejected real human subtitles while accepting known-bad ASR;
deleting it rather than tuning it found the real signal.


### 2026-08-05 (later) — Play submitted · Cast PUBLISHED · Fire TV artifact · 5 silent bugs
App **1.3.312 / vc28**, all on `main`, pushed. Full handoff in the
`session-handoff-2026-08-05-tv` memory; owner steps in
`docs/TV-PLATFORM-BACKLOG.md` §OWNER.

**Stores.** Play: TV form factor opted in, owner uploaded the TV screenshots and
**submitted for review**. Cast: receiver `58AF34C3` → archivewatch.org/cast/ is
**PUBLISHED** — publishing was blocked on an undocumented prerequisite, that at
least one SENDER be declared (added Chrome + Android); device registration is
now moot since that only gates an *unpublished* receiver. Amazon: signed release
APK built and verified (zero-GMS w/ negative control, TV-G6 16 KB). webOS: a real
`.ipk` builds. All artifacts staged together at
`~/Desktop/ArchiveWatch-TV-Screenshots/`.

**Five bugs that were invisible to both a compile and a screenshot:**
1. **`file://` packaged origin** — `PAGES_ROOT = new URL('.', href)` pointed
   every catalog fetch at a path not in the package; the `.ipk`/`.wgt` would have
   launched to an EMPTY catalog on every LG and Samsung TV. Same class:
   protocol-relative `//gstatic` tags (shell AND receiver) and `cast-sender.js`
   never staged. Guarded by `tools/test_packaged_origin.mjs`.
2. **Cast lost subtitles** — the `blob:` that makes a local `<track>` work is
   document-scoped, so a receiver can never fetch it. Keep BOTH (blob local,
   https in `dataset.awSrc`). Also a track not in `activeTrackIds` is simply OFF.
3. **AirPlay was dead on every title** — Apple does not support video AirPlay
   with a custom `AVAssetResourceLoaderDelegate`, and every path here uses one.
   Now swaps to a receiver-fetchable URL on `isExternalPlaybackActive`. The
   backlog had recorded this as "already works, just document it" — wrong.
4. **Channels focused chrome** — three wrong fixes before the right rule (focus
   what is ON NOW unless <5 min left, else what's NEXT).
5. **webOS packager** aborts minifying modern JS → needs the undocumented
   `-n/--no-minify`; vendor manifests now version-stamped from
   `AppVersion.xcconfig` (they had drifted to 1.3.284).

**Harness.** Focus 9→12 (now covers the SHARED phone screens the TV routes into,
asserted via the accessibility tree since those carry no AWFOCUS trace). Browser
suite 20→30, and it no longer HANGS: it publishes progress per assertion and
time-boxes the player block, so an autoplay-blocked tab reports a named failure
instead of returning nothing. `audit_fire_tv_gms.py` gained a **negative
control** — it previously would have passed if Cast were deleted from both
flavors. New `tools/tv_screenshots.sh` (1920×1080, asserts dimensions).

**Deliberately not done, with reasons:** LG 1280×720 screenshots (capture on the
real panel during side-load — a desktop capture clips the nav, and forcing 1920
via CSS transform breaks lazy-load: 70/363 posters); Play asset upload by
automation (no file input until clicked, and clicking opens a native OS dialog).

**OWNER:** LG Seller Lounge + TV + side-load + submit · Samsung Tizen CLI +
signing cert (KEEP IT; Public Seller is US-ONLY → LG first) · free Amazon
account + upload the staged APK · device QA incl. **AirPlay on a real
iPhone+Apple TV** (Simulator has no AirPlay routes) · Roku = funded decision.

### 2026-08-04/05 — Smart-TV expansion: Android TV + web-TV shipped, verified by harness
Owner: research every TV app store, build each platform first-class, document
for reuse, "test everything you need to ensure features work the first time."
Decision **047**. Binding rules `docs/TV-DESIGN.md`; work list
`docs/TV-PLATFORM-BACKLOG.md` (incl. an OWNER section = every publish step).

**Strategy:** there are four RUNTIMES, not seven platforms. Two builds reach
five stores — the existing Android app gains a TV form factor (Google TV + Fire
TV), and the existing web PWA gains a TV layer (webOS + Tizen + VIDAA). Cast
($5) + AirPlay cover the closed sets incl. **Vizio, which has no other route**.
Roku deferred: 0% reuse (~2-4 months) AND its `Video` node owns networking, so
Decisions 021/031/034 resilience cannot be reproduced.

**Android TV (1.3.285 -> 1.3.294):** TV form-factor manifest (TV-ML/MT/LB/BN),
Compose-for-TV focus layer, TV-native Home/Browse/Detail/Search/Library,
D-pad player contract, focusable Channels EPG, google/amazon flavor split so
Cast can never reach Fire. **`tv-material` ONLY — `TvLazy*` was removed.**

**Web-TV:** additive `tv.js`/`tv.css` (vanilla; Norigin is React-only so the
~200-line spatial engine is ours), webOS/Tizen packaging staged from the SAME
root files, Cast receiver + web sender (works TODAY on Google's default
receiver CC1AD845 — the $5 upgrades subtitles + provenance).

**Ten bugs that compiled clean and looked right in screenshots** — the reason
the harness exists: rem-basis rescale; a CSS selector matching nothing; Back
leaving a film playing over Home; focus-on-logo; two racing focus claims; an
unreachable nav rail; a clipped player overlay; **dead SELECT on every leftmost
element**; a focus anchor stealing focus from real controls; and **`.clickable`
making the entire EPG + every shared grid unreachable by remote**.

**The lesson, now in the skills:** focus is invisible to screenshots, which
misled in BOTH directions (a rendered-but-unreachable EPG; a "broken" Surprise
that worked). Build a harness — route hooks + identity focus traces + scripted
assertions — and verify where a navigation LANDS, not that a screen drew.

**Verification (all green):** `verify_tv_focus.sh` 9/9 · `tv_browser_tests.js`
20/20 · `test_tv_focus.mjs` 10/10 · `test_tv_ua.mjs` 5/5 · `audit_tv_g6.py`
PASS · `audit_fire_tv_gms.py` PASS.

**Docs:** global skill `smart-tv-platform-expansion` + project skills
`androidtv-compose-focus` / `smarttv-web-app`; submission packs for
`webos` and `tizen`.

**OWNER (nothing blocks further engineering):** store accounts (Play TV form
factor, Amazon, LG Seller Lounge, Samsung Seller Office); test hardware;
**Samsung Public Seller is US-ONLY** (LG lets individuals publish globally, so
LG first); Cast $5 (optional — upgrades subtitles/provenance); Roku funding.


### 2026-06-26 — macOS player (native) + Creation Studio accuracy + title audit (1.3.195/b717)
Long session, all on `main`, builds green. Detail lives in user memory:
`session_handoff_2026_06_26`, `macos_player_native`,
`creation_studio_connection_discipline`, `creation_studio_pipeline_accuracy`.
- **macOS app player** rebuilt fully native (AVPlayerView `.floating` HUD, native
  `speeds`, window title "Title (Year)", X close). Player REPLACES the browse
  NavigationSplitView as the window root while playing (was an overlay → the split
  view's sidebar toggle + previous title bled through). CRITICAL: macOS AVPlayerItem
  has NO `externalMetadata` (verified macOS 27 SDK); the AVMutableComposition
  metadata-override BLANKS video over the resilient custom-scheme asset — tried+reverted
  TWICE, do not retry. Title rides the window title bar only.
- **Creation Studio -1004 storm fixed**: archive.org rate-limits the IP when its MAIN
  host is stormed (services/img + metadata + covers); movies kept working (storage
  nodes). Capped everything: ReencodeLimiter(2), preview/verify concurrency 2,
  `resolvedNodeURL` shared session, new `StudioNet` capped session (3/host) +
  `StudioAsyncImage` replacing all ungated `AsyncImage(url:)` in the browser/stock grids.
- **Editor accuracy**: `isPermanent`=no-video-track only (decode errors transient) +
  `Task.isCancelled` guard in the rebuild catch → killed the false/stuck "cannot decode"
  banner; reconcile resolved clips to `.ready`; timeline durations clamped to actual
  footage (was drifting vs preview); `beginInteraction/endInteraction` bracket drags so
  the playhead stops fighting; `ProjectMediaCache.sweep()` 1.5 GB LRU + `mmap_size=0`
  everywhere (disk-pressure corruption → recoverable, not EXC_BAD_ACCESS).
- **Supercut**: off-main Compose with progress; verify-pass count; "Add subtitles to
  supercut clips"; "Clip only full sentences" (sentenceRange, matched-cue anchor + span
  union + `idx_cues_aid` index + 12s cap); film-identity dedup (`filmKey`: imdbID else
  normalized title; `imdbID` column added to the subtitle index).
- **Title audit gap fixed** (`remediate_catalog.sanitize_title`): added
  `_PAREN_LEADING_YEAR`, `_TRAIL_OPEN_YEAR`, `_LANG_PAREN`, `_CREDIT_TAIL` (all behind
  `_keep_if_lettered`). Live-catalog dry-run: paren-year titles 2615→35 (98.7%), 0
  emptied. publish-db runs remediate before build_sqlite (apps) AND
  build_catalog_index/build_web_details (web) → one pass, all platforms.
- **Crons verified healthy 2026-06-26** (discover/tmdb/omdb/tvdb/wikidata/wikipedia/
  verify-matches/rights-audit/validate-posters/color/subtitle-index/free-subtitles/
  stock-index/publish-db all green today).
- **Disk-full incident**: owner's Mac hit "No space left on device" (Xcode) — freed
  ~4.7 GB of regenerable caches; disk is near-capacity (see handoff memory for the
  clearable list).

### 2026-06-16 (latest+2) — Clip Studio iOS caption preview fix + Set Start UX + re-transcribe (b47/b48)
- **b47**: auto-caption cues weren't previewing — cues are clip-relative (0-based)
  but `activeCaption` matched them against the absolute `playheadSeconds`; fixed to
  match `playheadSeconds - inSeconds`.
- **b48** (owner asks): (1) **Set Start/Set End now anchor a fresh selection** at
  the playhead (in = playhead, out = playhead + defaultClipLen when the old bound
  is invalid/too far) instead of clamping to a stale opposite bound — so the band
  + handles appear at the playhead ready to adjust on the first press. (2)
  **Transcript re-anchors when in/out change**: `captionRange` tracks the range
  cues were generated for; any range change (setStart/setEnd/trim/setFormat) when
  cues exist schedules a **debounced (0.8s) re-transcribe** for the new range
  (converges if changed mid-transcribe); panel shows "Updating captions…";
  clear/teardown cancel. Build green vs iOS 26 SDK.

### 2026-06-16 (latest+1) — Android Clip Studio full parity (native), vc6
Owner: same feature set on Android, native. Via background agent; assembleDebug
GREEN (clean --rerun-tasks), changes scoped to android/ + ANDROID-DESIGN §4.8.
Closed the recent iOS gaps the native-Android way:
- **Stream, not download** (iOS b44 parity): dropped the whole-file download —
  `ClipExporter.probeSource` (ranged `MediaMetadataRetriever`), `streamThumbnails`
  (progressive), ExoPlayer preview on `OkHttpDataSource`, and Transformer reads a
  remote clipped MediaItem via `DefaultAssetLoaderFactory`/`DefaultMediaSourceFactory`
  (only the ≤60s ranges + moov fetched).
- **CapCut-style timeline** (iOS b45 parity): new `ui/ClipTimeline.kt` — a raw
  custom `View` (not HorizontalScrollView, so programmatic follow composes with
  pinch/drag — same reason iOS owns a raw UIScrollView): filmstrip scrolls under
  a fixed center playhead (scroll = scrub → live tolerant seekTo),
  `ScaleGestureDetector` pinch-zoom (keeps center time), `OverScroller` momentum,
  selection band + handles, Set Start/End primary, `follow()` auto-scroll during
  playback stopping at the out point, tap preview = play/pause.
- **Caption styling + live preview** (iOS b46 parity): `CaptionStyle`
  (normalized position, font/size/color/background); draggable Compose `Text`
  over a controls-free `PlayerView`; burn-in renders the same text to a
  canvas-sized `Bitmap` (`renderOverlayBitmap`) placed via `BitmapOverlay` —
  WYSIWYG. Font/Size/Color/Background SegmentedButtons; credit pinned bottom.
- Looks + speed kept working with the rebuilt UI.
- **DEFERRED (documented, ANDROID-DESIGN §4.8):** blurred-fill (Media3 1.9.4 has
  no scaled-blur-fill effect → needs custom GlEffect/AGSL shader), auto-captions
  (no native file transcription; SpeechRecognizer is mic-only; no cloud/ML-Kit by
  rule — styling still applies to typed captions), GIF (no native encoder). Font
  divergence: Round→SANS_SERIF (stock Android has no rounded system family).
- Emulator-verify pending (scrub-vs-stream, pinch/drag/follow interplay,
  caption burn-in position vs preview, remote export without buffering whole film).

### 2026-06-16 (latest) — Clip Studio: styleable, positionable, live-preview captions
Owner: show captions on the preview + control where they go (on video / below
video / location) and how they look (font, etc.). Shipped (1.3.0 b46, green):
- **`CaptionStyle`** (ClipExporter): normalized `position` (drag-anywhere),
  `font` (Sans/Round/Serif/Mono via UIFontDescriptor design), `sizeScale`
  (S/M/L), `color` (white/yellow/black), `background` (shadow/box/plain).
- **Live preview**: the active caption (timed cue at the playhead, else the
  static caption) renders on the `AVPlayerLayer` preview in the chosen style and
  is **draggable** to position — on the video OR into the letterbox bars
  ("below video"). WYSIWYG because the preview box shares the export aspect.
- **Burn-in honors the style**: a shared `renderCaptionImage` draws the caption
  to a content-sized image (font/color/size/box/shadow) placed at
  `style.position` — video via image CALayers (timed cues keep their opacity
  keyframes), GIF via Core Graphics. Provenance credit still pinned bottom.
- UI: Captions panel gained Font/Size/Color/Background segmented pickers (shown
  once a caption/cues exist) + a drag hint. SwiftUI↔UIKit style mappings kept in
  lockstep. NOT yet: editing the transcribed cue TEXT (easy follow-up).

### 2026-06-16 (later) — Clip Studio trim UI rebuilt CapCut-style + stream-not-download
Owner on-device feedback: (1) "Cannot Open" — v1 downloaded the whole film;
fixed by editing off the ResilientStreamLoader remote stream (b44). (2) The
custom trim UI was unintuitive — two rigid handles you alternate-drag, no zoom
for long videos, and a preview play/pause + scrubber disconnected from the clip
timeline. Researched CapCut + iMovie idioms and rebuilt:
- **`iOS/ClipTimeline_iOS.swift`** (new): `ClipTimelineView` on a real
  `UIScrollView` — filmstrip **scrolls under a fixed center playhead** (scroll =
  scrub, preview follows live), **pinch-to-zoom** (rescales points/sec, keeps
  center time), selection **band + drag handles**, and **Set Start/End at the
  playhead** as the primary mark (kills the two-handle dance). During playback
  the strip auto-scrolls to keep the playing frame under the playhead.
  `PlayerLayerView` = controls-free `AVPlayerLayer` so the timeline is the ONLY
  scrubber (removed the AVKit `VideoPlayer` whose own scrubber was the
  "disconnected" one). Tap preview = play/pause selection.
- Model gained playheadSeconds/isPlaying + a periodic time observer (auto-stops
  at the out point), scrub/trim/setStart/setEnd/togglePlay/teardown; scrubbing
  uses tolerant seeks for fluidity (clip BOUNDS stay frame-accurate via the
  exact playhead/handle time). Thumbnails: 12 → 30, and the editor now shows
  immediately while the strip fills in (no block on remote thumbnail fetch).
  Removed the old SwiftUI `TrimStrip`. Build green vs iOS 26 SDK (b45).
  On-device gesture feel = owner-verify.

### 2026-06-16 — Clip Studio: native clip/GIF/fan-edit creation on iOS (Decision 033)
Owner: differentiate the native phone apps from tvOS/web — "phones are meant to
create content and not just consume it." Build a feature set for clipping
public-domain archive.org content into "fan edits", GIFs, and social-ready
content, launched from Detail / Now Playing. Researched, planned, iOS v1
foundation built (**iOS generic-device build green** — `BUILD SUCCEEDED`
against the iOS 26 SDK; no iOS 26 sim runtime installed here so no on-sim run).
- **Research** (2 briefs): `docs/research/social-clip-creation.md` (formats:
  9:16@1080×1920 universal, 4:5 feed, H.264/AAC MP4 30fps; GIF ≤480px/12fps;
  burned-in captions; blur-pad fill for archival 4:3; the fan-edit craft +
  attribution culture — wedge = auto provenance credits) and
  `docs/research/video-clipping-native-frameworks.md` (the native tool suite,
  iOS + Android parity, capability→framework matrix, v1 scope).
- **Plan**: `docs/CREATE-STUDIO-PLAN.md` (binding) — learning-orientation test
  (PASS, with the no-one-tap-auto-edit guardrail), rights gate, v1 set, v2
  backlog on the same composition spine, Android parity, **§5b native-first
  audit**.
- **iOS v1 foundation shipped** (all native frameworks, no 3rd-party):
  `Services/ClipExporter.swift` (actor engine — download-to-Caches, trim +
  reframe + caption + provenance-credit MP4 via AVMutableComposition/
  AVMutableVideoComposition + CALayer tool; GIF via AVAssetImageGenerator +
  ImageIO with Core Graphics caption; PhotoKit save), `Models/VideoClip.swift`
  (SwiftData, registered in the iOS schema), `iOS/ClipStudioView_iOS.swift`
  (@Observable model + editor: VideoPlayer preview, custom trim filmstrip,
  segmented format/aspect Pickers, caption TextField, progress, result →
  Save/Share), `Catalog.Item.isClippable` + `clipCreditLine` +
  `sourceDetailsURL` rights gate, scissors "Create" button on `DetailView_iOS`
  (hidden when not clippable), `NSPhotoLibraryAddUsageDescription` in Info.plist.
- **Native-first** (owner mid-task ask): verified vs current API docs — engine
  + every UI surface use native primitives; the ONLY custom piece is the trim
  timeline because neither Apple (`UIVideoEditorController` = trim-only) nor
  Google (Media3 = demo UI only) ships a reusable trimmer; Apple's own sample
  editors build it custom on AVFoundation. Logged + the
  `UIVideoEditorController`-for-trim swap noted as an option (Decision 033 §
  native-first). **Asked owner** which trim UI they prefer.
- **v1 committed/pushed** to main (df941c0, 1.3.0 b39). Owner picked the
  integrated custom timeline.
- **v2 (same session, owner: "proceed with v2 and all documented next steps"):**
  iOS v2 shipped + green (1.3.0 b40) — **Color-grade Looks** (Silent/Noir/Faded/
  Technicolor/B&W; native CIFilter chains, two-pass video [grade pass → proven
  reframe+overlay pass, since the CIFilter handler and the CALayer overlay tool
  can't co-exist in one videoComposition] + per-frame GIF + live grade preview
  on the player), **Speed** (0.5/1/2× via scaleTimeRange), **Clips library**
  (Library "Clips" section: share render / revisit source / delete).
  **Android port shipped + assembleDebug GREEN** (vc4 / 1.3.0): Media3
  `Transformer` (trim via ClippingConfiguration, reframe via Presentation,
  caption+credit via OverlayEffect+BitmapOverlay), custom filmstrip trim
  (MediaMetadataRetriever), MediaStore save + ACTION_SEND share, rights-gated
  ContentCut button on DetailScreen, user.sqlite clips table + Library "Clips"
  tab, Route.ClipStudio nav. **MP4 only** (no native GIF encoder); editor shows
  a static first-frame preview (Media3 preview player later). ANDROID-DESIGN
  §4.8 added. Emulator run owner-pending.
- **Deferred wave (same session, owner: "keep working on the deferred ideas… test
  the full thing"):** more deferred items shipped, both build-green.
  **iOS (1.3.0 b41):** *blurred-fill* reframe bg (CIGaussianBlur, unified into a
  Core Image grade+reframe pass → overlay pass; GIF via CG blur; toggle per
  non-Original aspect) + *auto-captions* (`SFSpeechRecognizer` on-device, m4a
  extract → cues ~7 words/2.2s → timed CALayer opacity-keyframe overlays,
  speed-mapped; MP4 only; `NSSpeechRecognitionUsageDescription` added).
  **Android v2 (vc5):** color Looks (Media3 `RgbAdjustment`/`RgbFilter`/
  `HslAdjustment`/`Contrast` — export only, no live preview/vignette) + Speed
  (`SpeedChangeEffect` + `SonicAudioProcessor`, A/V synced). Both via background
  agents, verified.
- **iOS 26/27 API migration (owner: "anchor on 26/27, not iOS 18"):** the
  Xcode-Cloud deprecation warnings (`AVMutableVideoComposition` etc.) are GONE —
  migrated the whole video pipeline to the **Configuration-based API**
  (`AVVideoComposition.Configuration` + `AVVideoCompositionInstruction/
  LayerInstruction.Configuration` + `AVVideoCompositionCoreAnimationTool.Configuration`
  + async `AVVideoComposition(applyingFiltersTo:applier:)` returning
  `AVCIImageFilteringResult`). Custom renderSize for the CI pass via
  `AVMutableComposition.naturalSize`. Discovered the exact (Swift-only) API by
  probing the iOS 27 SDK with swiftc + swift-api-digester. Clean build, ZERO
  deprecation warnings (1.3.0 b42). Binding API note: CREATE-STUDIO-PLAN §5c.
- **STILL deferred** (CREATE-STUDIO-PLAN §4): multi-clip stitch + transitions
  (the "montage" — largest remaining), beat-sync, range-download optimization,
  clip-definition sync, Android GIF/blurred-fill/auto-captions/live-preview.
- **NOT YET**: on-device run (needs iOS 26 sim/device — owner; only iOS 18.5
  sims on this box, so iOS is compile-verified via `-destination
  'generic/platform=iOS'`, not run).

### 2026-06-15 (later) — Top Rated shelf + rating sort (tvOS/iOS/Android)
Owner (after noticing the IMDb star on Detail): "we should allow for
sorting by star rating as one of the filters on browse and it should be
its own shelf on the Home Screen." App 1.2.25 (b38) / Android vc3; all
three platforms build green.
- **Shared CatalogDB**: Sort gains `.rating` (NULLS LAST + votes
  tiebreak, demote-aware); new `topRated(limit:24, minVotes:1000)` —
  home-gated, designed-art, votes floor so tiny-sample 9.8s can't outrank
  classics. SQL-verified against the live DB: City Lights / M / Citizen
  Kane / Sherlock Jr. / The Gold Rush lead.
- **tvOS**: TopRatedShelf (above Hidden Gems on Home); Browse sort menu
  "Top Rated" (TVShowsView switch made exhaustive — series sort by rating
  then episode depth). **iOS**: Home shelf + Browse Picker option (cross-
  shelf dedup includes the new shelf). **Android**: BrowseSort.RATING
  (menu auto-includes), CatalogDatabase.topRated, Home row above Hidden
  Gems. **Web**: ⏳ — catalog-index has no rating column; additive schema
  bump then trivial (PARITY row notes it).


### 2026-06-15 — Title-first PD discovery: the inverted pipeline (Decision 032)
All four store submissions are IN REVIEW (tvOS approved; iOS, Play internal
track submitted). Owner: "use our multiple APIs ... to instead go the other
direction and identify all of the titles that we should be searching
archive.org for that are public domain or have otherwise lost their
copyright."
- **tools/discover_pd_wants.py** — three metadata-first feeds emit
  iaid-less WANTS into the existing discovery_candidates.json queue; the
  EXISTING ingest step hunts archive.org per want by title+year
  (archive_lib.resolve_title) and everything downstream (enrichment,
  Decision-026 match verify, Decision-027 rights audit) applies unchanged:
  W = Wikipedia's curated "List of films in the public domain in the United
  States" (row carries the lapse REASON → pdEvidence; NOTE: it's a LIST
  page — the category does not exist); T = TMDb /discover pre-PD-cutoff
  (rolling current_year−95), popularity-first, imdb id resolved only for
  survivors of dedup; A = Wikidata pre-cutoff films with imdb but NO P6216
  flag, SHARDED BY DECADE (one big query or deep OFFSET pages 504/truncate
  on WDQS).
- **First production run: 2,907 wants queued** (2,466 wikidata-age, 440
  tmdb, 1 wikipedia), 2,900 with an IMDb id attached. The single Wikipedia
  find is a gem — March of the Wooden Soldiers (1934 Laurel & Hardy, PD by
  notice defect); the other 125 curated US-PD films were ALREADY held
  (validates both the back catalog and the dedup).
- Wired into discover-content.yml (wants step before ingest;
  wants_tmdb_pages dispatch input). Report: shared/editorial/
  wants_report.csv per run. DECISIONS 032 logged.
- **First hunt (CI run 27373679696, same day): 223/600 wants matched on
  archive.org → +216 new films ingested** (137 matched items had no
  playable video; 547 resolver hits were items already held — the
  ingest-level archiveID/imdb dedup is the real guard). ~2,300 wants
  remain; the nightly run drains ~600.
- CI caveat: WDQS 504s EVERY decade shard from GitHub runners (datacenter
  IP throttling) — the wikidata-age feed effectively runs only from a
  residential IP (like discover_loc); Wikipedia + TMDb feeds run fine in
  CI. The locally-run age feed's 2,466 wants are committed in the queue.
- **Full local drain (same day, owner ask)**: top-up +2,297 wants
  (residential IP gets past the WDQS 504s), then resolver matched
  1,542/4,164 (37%) → **+1,487 films ingested, 0 errors — catalog 40,189
  items**. Remediated, rights-stamped, published; publish-db dispatched.
  End state: 1,694 ingested / 2,999 unresolved / 40 no-video / 31 dup.
- Next ideas (not built): --retry-unresolved sweep as new uploads appear;
  more curated feeds (national archives, AFI) as additional sources in the
  same tool.


### 2026-06-14 (later) — Android polish: channel icons, search filters, designed-art parity
Owner: "add the correct icons for channels interface on Android and
filtering on the search tab as well. Also, can you apply the same
poster/title filtering on Android that we do for iOS (only professional
posters, etc.)" All emulator-verified (release build).
- **Channels rail icons**: Material twins of the iOS preset SF Symbols
  (TheaterComedy/Mood/Search/Bolt/Nightlight/Landscape/Science/Movie/
  Brush/Newspaper/Public/Tv; user channels = Star), white on the accent
  chip.
- **Search filters**: type/decade FilterChips + dropdowns over FTS results
  (only facets PRESENT in the results are offered; active chip shows ✕ to
  clear) — iOS Search-filter parity.
- **Designed-art/browse parity (CatalogDatabase)**: POPULAR sort is now
  demoted-last + designed-art-first + popularity + episodesCount (the iOS
  CatalogDB order verbatim); browseWhere got the explicit tv-series branch
  (series cards, hasRealArtwork-gated) — the contradictory WHERE meant
  Android Home NEVER showed the Classic TV tile (count=0 → gated out);
  seriesCards orders demoted-last + designed-first; featured.json
  deprioritizedSeries now decodes into CatalogDatabase.demotedIDs (SNL
  no longer leads any TV list). Verified: Classic TV tile on Home opens a
  poster-gated series grid; SNL absent from the top.


### 2026-06-14 — tvOS APPROVED; iOS submitted; Google Play prep complete
tvOS 1.2.24 approved by App Review; owner submitted iOS/iPadOS same day
(listing Part 2 + 7+7 screenshots, commit c1785da). Then full Play Console
prep (owner: "walk me through the steps"):
- **docs/play-store-listing.md** — complete walkthrough (account → app →
  declarations → listing → Play App Signing → production) + paste-ready copy
  (short/full description, release notes), exact Data Safety answers
  (nothing collected), IARC guidance, the personal-account 12-tester/14-day
  gotcha, and the post-enrollment assetlinks step (add the Play signing cert
  SHA-256 — REQUIRED or App Links break in the Play build).
- **Assets** at ~/Desktop/ArchiveWatch-PlayStore-Assets/: signed AAB
  (1.2.24/vc1, upload-key verified = assetlinks print), icon-512, feature
  graphic, 8 Pixel 9 Pro screenshots (deep-link-driven; SystemUI demo mode).
- **ICON INCIDENT (twice)**: Play assets were first generated from
  assets/app-icon/icon-1024.svg — the OLD illustrated moon the owner has
  repeatedly said to delete. The photographic 1902 still
  (AppIcon.appiconset/icon-1024.png) is THE icon. The SVG masters +
  preview.html + tools/render-app-icon.sh are now DELETED from the repo;
  memory file app_icon_photographic_only.md written.
- **Android fixes found via screenshots** (all in the uploaded AAB):
  versionName 1.0.0→1.2.24; manifest now resolves archivewatch://surprise +
  /channels (only ://item was declared — external links failed);
  archivewatch.org/series/{slug} App Link routed to a dead movie Detail
  ("Not playable") instead of SeriesDetailScreen (AppRoot now strips the
  series: prefix → Route.Series); DetailScreen got the SeriesDetail-style
  8s-timeout error state (an id missing from the live DB — e.g. a copy the
  IMDb dedup dropped — used to spin FOREVER; screenshot ids must come from
  the LIVE DB, not the seed).
- Emulator lesson: boot ONE sim/emulator at a time (iOS 26 sims dual-boot
  wedged "Waiting on System App"; the user had to close them).


### 2026-06-13 (later) — Background play + PiP for iOS and Apple TV
Owner: "Can you enable background play and Picture in Picture for iOS and
Apple TV?" App 1.2.24 (b37); iOS + tvOS sims both build green.
- **Info.plist**: `audio` added to UIBackgroundModes (shared universal
  target — enables background audio on iOS and PiP on both).
- **tvOS** (`AVPlayerScreen.swift`): both player containers set
  `allowsPictureInPicturePlayback = true` — swipe up / TV button while
  playing → corner PiP window.
- **iOS** (`PlayerView_iOS.swift`): already had PiP + auto-PiP from
  inline; ADDED background play via the supported AVKit technique —
  Coordinator is now NSObject + AVPlayerViewControllerDelegate, detaches
  `vc.player` on didEnterBackground (audio keeps running on the .playback
  session) and reattaches on willEnterForeground; PiP-aware (skips the
  detach while PiP owns the video; PiP state tracked via delegate
  callbacks; restore handler completes true since the full-screen player
  stays in the hierarchy).
- PARITY: PiP tvOS cell n/a → ✅; new "Background play" row (tvOS n/a —
  TV apps suspend; Android ⏳ MediaSessionService).
- Owner spot-check on device: background a playing film (audio should
  continue + lock-screen controls), Home-swipe auto-PiP on iPhone, tvOS
  PiP via the TV button.


### 2026-06-13 — Autonomous full-queue parity wave (web + Android)
Owner: "Go ahead and do all of them autonomously." App 1.2.23 (b36);
Android assembleDebug green; web JS-checked + headless-verified
(collections, cartoons render).
- **Web**: MediaSession (lock-screen/media-key play/pause/seek/next/prev),
  PiP button (Chrome + Safari APIs), persisted playback-speed selector,
  series-page Share; Collections (#/collections via the index's NEW
  collections map — build_catalog_index schema 5, 26 curated collections);
  Cartoon Mode (#/cartoons: character shelves + Marathon from the cartoon
  channel pool); user channels (type/era form — index has no genre; IDB v3
  'channels' store; lazy URL resolution via detail shards; rail tap
  deletes). SW v10.
- **Android**: media3-session MediaSession + subtitle button; Collections
  (byCollection over item_collections + bundled collection_metadata.json);
  Cartoon Mode (Surprise → Cartoons); cast tap → PersonScreen (FTS); user
  channels (user.sqlite, chip-picker dialog, guide rows lead, long-press
  deletes); static App Shortcuts (Surprise/Channels deep links).
- **Deliberately deferred** (PARITY notes say why): Google Cast, Android
  Activity-PiP, Glance widgets, web subtitles; OWNER-blocked: Drive OAuth
  (sync W+A), Pages→Actions flip (web FTS → person browse/real search).


### 2026-06-12 (night) — Parity completeness audit + gap closures
App 1.2.22 (b35); all three app builds green. Owner: "audit all features to
ensure we have identified all of the items that should go in the parity
matrix."
- **Audit found 5 missing rows** (added): Share titles/series; Commercial-
  break controls; Search result filters; Cast → person filmography; Now
  Playing / lock-screen media controls (MediaSession gap on web+Android).
- **Audit found 4 wrong/stale cells** (corrected): user-channel "(synced)"
  claim was FALSE (AWSync never carried channels; ch: tombstones never
  applied) — now REAL: AWSync gains a `channels` blob (same record type, no
  new schema deploy needed) + ch: tombstone application + UserChannel
  merge, both Apple platforms; Android autoplay = toggle-only (🚧, engine
  wiring pending); web director shelves blocked on index data; web
  hide-watched blocked on a settings surface.
- **Gap closures shipped**: iOS Channels commercial-breaks toolbar toggle
  (AppStore_iOS setting; weave gated — was unconditional; per-ad length cap
  stays tvOS-only, noted); Android Home director shelves (topDirectors/
  byDirector were already in CatalogDatabase).
- Remaining ⏳ queue (by size): Cartoon Mode W+A; Collections W+A; user
  channels W+A; MediaSession W+A; subtitles/speed W+A; PiP/Cast; Android
  cast-tap person browse; widgets/App Shortcuts; OWNER-blocked: Drive OAuth
  (sync W+A), Pages→Actions flip (web FTS5 → person browse, real search).


### 2026-06-12 (later) — Channels everywhere: iOS true EPG grid + Android & Web ports
App 1.2.21 (b34). Owner: "both the channels port to the other platforms and
a rework of the channels view on iOS... the true grid that is essential for
it to feel like you are looking at a tv listing... native to their
respective platforms."
- **iOS rework** (iOS-DESIGN §2.5b): the now/next LIST replaced by a
  proportional EPG grid — pinned half-hour ruler (LazyVStack stickyHeaders),
  fixed channel rail (tap → full-day schedule), runtime-proportional blocks
  on a 120/180-min window (compact/regular), chevrons + deliberate
  horizontal swipe page the window ±90 min (clamped to the broadcast day),
  NOW snap-back + red now-line. Sim-verified (screenshot: real TV listing).
- **Android** (ANDROID-DESIGN §3.1 five tabs + §4.6): Kotlin
  ChannelScheduler port (FNV-1a + SplitMix64 + 6 AM local anchor + per-type
  runtime defaults — same constants), ChannelsScreen Compose guide (sticky
  ruler, custom Layout placing blocks by minute offset), Channels tab.
  Tuning rides the Media3 queue with commercials woven, startPositionMs
  join-in-progress, persistProgress=false (channels never pollute Continue
  Watching — PlaySpec gained both fields). assembleDebug green.
- **Web** (WEB-DESIGN §4.13): `tools/build_channel_pools.py` emits
  channel-pools.json (14 channels × ≤90 programs + 60 commercials, 219 KB —
  the index lacks runtime/genre; wired into publish-db's index step); the
  browser runs the JS Scheduler port (BigInt SplitMix64) so the day anchors
  to the viewer's LOCAL 6 AM; #/channels renders a sticky-rail/ruler CSS
  listing (rows width:max-content — the sticky-containing-box gotcha) with
  now-line + auto-scroll-to-now. Player gained startAt + persist:false.
  Headless-verified (screenshots).
- docs channel skipped on web (4 documentary items total — same data gap as
  the category tile). User-created channels on W+A remain next wave.


### 2026-06-12 — Cross-platform parity wave: Web + Android close the launch gaps
User: "continue working on our parity matrix across all platforms to make
sure we can launch on all platforms with the same features across the
board." Two waves, both verified (web headless screenshots; Android
assembleDebug green).
- **Web** (commit 947901f): Home discovery rows (category accent tiles
  count-gated ≥30, Hidden Gems from the popularity tail, PD Day shelf, era
  tiles LAST), #/surprise re-roll grid in the topnav, More Like This on
  Detail, IndexedDB playlists (schema v2; Detail dialog + Library +
  #/playlist/{id}), season-queue episode binge. SW shell v7. WEB-DESIGN
  §4.1 amended + new §4.9–4.12.
- **Android**: category/era tile rows + Home shuffle → Surprise grid
  (Route.Surprise/Filtered/Playlist + DiscoverScreens.kt), playlists
  (user.sqlite table + Detail dialog + Library tab + PlaylistScreen),
  hide-watched Settings toggle filtering Home, episode binge via native
  Media3 queue (per-item progress; next/prev buttons enabled).
  ANDROID-DESIGN §4.1 amended; §7 updated.
- **REMAINING launch gaps** (PARITY ⏳): Channels EPG on Web+Android
  (ChannelScheduler ports — biggest single item), Cartoon Mode (W+A),
  Collections (W+A), director shelves (W needs index data; A has query),
  user channels (W+A), web FTS5 (OWNER: Pages→Actions flip, WEB-DESIGN
  §2.5), Drive App Data sync W+A (OWNER: Google OAuth client), subtitles/
  speed + PiP/Cast (player wave), Android widgets/App Shortcuts.


### 2026-06-11 (night) — Playback optimization: streaming loader + node pinning (Decision 031)
App 1.2.20 (b33), both sims green. Owner: "nearly every video [has] at least
one or two pauses... sometimes a dozen or more."
- Diagnosed with NEW env-gated diagnostics (AW_PLAYBACK_DIAG=1 →
  AWSTREAM/AWSTALL/AWBUF logs; AW_AUTOPLAY=1 + AW_START_ITEM = unattended
  sim playback). Baseline (8 min, high-bitrate BluRay title): every 2MB
  chunk paid the archive.org/download 302 (~0.5-1.0s TTFB vs node-direct,
  curl-measured), bytes reached the player only at chunk COMPLETION (2.6s
  avg holes), mid-chunk timeout re-downloaded the whole chunk; effective
  8.7 Mbps; buffer never reached its 300s target.
- ResilientStreamLoader rewrite (Decision 021 invariants kept): per-task
  URLSessionDataDelegate streams every Data slice to AVFoundation as it
  arrives (byte-exact resume), post-redirect storage node PINNED from the
  first probe (dropped on failure — nodes rotate; 416 = clean EOF), 8MB
  chunks. AFTER, same title: 34.9 Mbps (4×), 0.9s/8MB turnaround, 100%
  requests on the node, buffer fills in seconds; startup metadata reads
  1.5s → 53ms. Second content type (65MB cartoon) verified: fully buffered
  in ~6s. Shared loader → tvOS gets it identically (tvOS build green;
  PlaybackDiag attached in tunePlaybackBuffering).
- Real-world stall conditions (living-room wifi, busy nodes) can't be
  reproduced on the dev box — owner should judge on-device; if stalls
  persist, run with AW_PLAYBACK_DIAG=1 and read AWSTREAM retry lines.

### 2026-06-11 (evening) — Classic TV poster gate + SNL editorial demotion
App 1.2.19 (b32), both sims green. Owner: poster-less items in Classic TV
("source them or not show them") + SNL rights caution ("searchable and at
the end of the list on browse... I'd rather not highlight it").
- **Classic TV category grid now requires hasRealArtwork** (190 of 218
  cards qualify; the 28 poster-less stay reachable via Browse→TV + Search).
  SOURCING follow-UP for the 28: TVDB didn't match them (obscure clusters:
  Beat the Clock, Grand Ole Opry…) — try TVmaze artwork or frame covers.
- **Editorial demotion mechanism**: featured.json `deprioritizedSeries`
  (seeded with series:saturday-night-live-1975) → Featured model →
  CatalogDB.demotedIDs (set on every DB swap, both stores) → ORDER BY
  prefix sorts demoted ids LAST in browse-popular + seriesCards (category
  grid, Browse→TV, tvOS TV Shows). Still searchable/playable — only never
  the marquee. SQL-verified: SNL is the final row; Four Star Playhouse etc.
  lead. Curate dashboard round-trips the new key (exportJSON serializes
  whole object).
App 1.2.18 (b31), both sims green. Owner: "the Classic TV category contains
no items and there are a few others with very few or poor quality titles."
- **Classic TV was empty on BOTH apps**: `CatalogDB.browseSQL/browseCount`
  unconditionally excluded `tv-series` THEN appended `contentType =
  'tv-series'` for the category filter — contradictory WHERE → 0 rows. Now
  an explicit tv-series request browses the 218 SERIES CARDS (routing to
  SeriesDetail already existed on both platforms).
- **Popular sort is designed-art-first** everywhere browse is used:
  `(hasRealArtwork AND artworkSource != 'generated') DESC, popularity DESC,
  episodesCount DESC` — series cards have NULL popularity, so episode depth
  breaks ties (SNL/Four Star Playhouse lead). SQL-verified against the DB.
- **Category tiles count-gated (≥30)** on iOS + tvOS — documentary (4 items
  total!) no longer shows a dead tile.
- **iOS Home: decade tiles moved to LAST row** (tvOS parity); iOS-DESIGN
  §5.1 amended + new §5.1b (robust-category rule).
- NOTED for the pipeline: top "newsreels" include misclassified modern items
  (e.g. council-meeting uploads tagged newsreel) — a contentType remediate
  rule, not an app fix.

### 2026-06-11 — CloudKit sync root-caused + rewritten; Detail width-overflow fixed
App 1.2.17 (build 30), iOS + tvOS sims green.
- **Why sync NEVER worked** (owner tested iPhone↔Apple TV, nothing synced):
  pulls used `CKQuery(NSPredicate(value: true))`, which requires a queryable
  index on `recordName` that CloudKit never auto-creates — every pull failed
  "recordName is not marked queryable" and the silent catch hid it. Pushes
  worked; devices never converged. REWRITTEN: four fixed-ID records, one type
  (`AWSync` / tombstones·favorites·playlists·progress, JSON payloads),
  fetched by record ID — no queries, no indexes; merge semantics unchanged
  (tombstones → union favs → LWW playlists/progress). Sync status is now
  @Observable + surfaced in Settings→Account (Last sync / error / Sync Now)
  on BOTH platforms — never silent again. Owner deployed the schema to
  Production and **VERIFIED CROSS-DEVICE SYNC WORKING iPhone↔Apple TV
  (2026-06-11)** — #11/#11b finally closed end-to-end. Runbook updated
  (Production deploy step; don't mix Dev/TestFlight builds when testing).
- **Detail view "often not rendering correctly"** (owner screenshot: text
  clipped off both edges): reproduced via AW_START_ITEM + diagnosed with
  temporary width probes — a fill-mode AsyncImage reports its COVER size and
  `frame(maxWidth:.infinity)` ADOPTS the oversized child; items WITH a 16:9
  backdrop blew the hero to 604pt on a 402pt screen (poster-only items were
  fine → intermittent). Fix: ambient/hero art moved to `.background` (can't
  influence layout) in DetailHero + Home HeroCarousel. Probes removed.
  PATTERN for the playbook: never put a fill-mode image in a
  maxWidth:.infinity frame; use .background + .clipped().
- AW_START_ITEM hook now retries on dbVersion (items beyond the seed open
  once the full DB swaps in).

### 2026-06-10 (late) — iPhone/iPad wave: Channels tab, contrast audit, tappable cast, live sync, framed posters, search filters
Owner's 7-item iOS punch list, all sim-verified (iPhone 17 Pro + iPad Pro 11"
26.5; tvOS re-verified green). App 1.2.16 (build 29). iOS-DESIGN §2.1 amended
(five tabs incl. Channels), PARITY rows updated.
- **Channels = top-level tab**; Home modes pill row REMOVED (Surprise/Cartoon/
  PD Day live behind the Home shuffle button → Surprise grid).
- **Contrast audit**: root cause = global AccentColor #0047FF under forced
  dark mode (bordered buttons/links drew dark-blue-on-dark). Fix: dark-
  appearance AccentColor variant (#4D7DFF) + Apple-style white SiwA button.
  Everything else already white/secondary/orange.
- **Cast/crew bubbles tappable** → BrowseFilterRoute(person:) →
  FilteredGridView via CatalogDB.byPerson (tvOS PersonChip parity; director
  leads the row with role captions).
- **Library sync**: iOS only synced at launch + after local edits — added the
  tvOS live triggers (foreground + 60s timer), sign-in gated. NOTE: most
  likely the owner never signed in on iPhone because the SiwA button was
  unreadable; on-device cross-device verify still owner-pending
  (cloudkit-setup runbook).
- **Detail poster framing**: hero rendered FILL-cropped (top of art cut off).
  Rebuilt DetailHero: explicit-height aspect-FIT 2:3 poster (rounded+shadow)
  over blurred ambient backdrop; 340pt iPhone / 460pt iPad; TMDb w185/342/500
  → w780 + OMDb _SX300 → _SX800 upsizing on Detail only.
- **Search filters**: type/decade Menu (Browse facet vocabulary) over FTS
  results, filled-icon active state + clear action; tv-series results route
  to SeriesDetail.
- **iOS screenshot hooks**: AW_START_TAB / AW_START_ITEM env vars now work on
  iOS (tvOS RootView twin) — drive Detail/tab screenshots via
  SIMCTL_CHILD_AW_START_ITEM=… simctl launch; cold start needs ~25s before
  the shot.
User found a South Park frame on the AitF page — it was the thumbnail of a
bliptv REVIEW VLOG about an AitF episode (the vlog opens with a South Park
clip; archive.org auto-thumbnailed it). New tool
`tools/audit_series_episodes.py` (report-first, Decision-026-style: the
Archive item's OWN title/collections are the authority; TVmaze resolves S/E
disputes) + `--apply`. Removed 23 confirmed-bad episodes across 9 spines:
review vlog (AitF), 14 GoAnimate "Caillou Gets Grounded" parodies (Caillou +
Bayou Classic — incl. genuinely awful content on a kids' show), Pingu ×2 in
The Snowman, One Step Beyond ep "The Avengers" in The Avengers, Green Acres
"Eb's Double Trouble" in Double Trouble, Mystic Knights in The Challenge,
The Chase UK (contestant "Alf") in ALF, Catch 21 (contestant "Angie") in
Angie. Root pattern: episode-title/contestant-name collides with another
show's name. Backfill ingest now also rejects vlogs/bliptv collections +
parody markers (`meta_ok`) and parody-titled candidates. CI: audit runs
--confirm --apply in discover-content after the backfill, CSV artifact
`episode-audit`. False-positive guards verified: "S3E28 The Avengers"-style
uploads, Degrassi franchise cross-refs, real episode titles containing
"review"/"reaction" all KEEP. south-park-1997 spine is dormant (card
excluded by rights audit, not in public index).
User-reported fixes, all on `main`, web changes live after Pages deploy.
- **Web images**: archive.org throttles poster bursts (transient 503s);
  `wireArt()` now retries the fallback chain ×2 with jittered backoff;
  typographic placeholder card (`card-ph`, Decision-013 accent) when art
  fails for good — and ALWAYS for poster-less `series:` ids, which were
  pulling the Archive's generic gray placeholder on Browse (71/218 series
  rows). About & Attribution rebuilt in the viewer card language with ✕ +
  Back affordances. SW shell → v6. WEB-DESIGN §6.3 updated.
- **Adult filter on web**: upstream-only by design (§8.3) — verified
  build_catalog_index drops excluded/isAdult/adult-collection items; no
  client toggle until the §2.4 data layer.
- **TV mismatch audit** (user found an Arabic Facebook video in All in the
  Family): backfill_tv_episodes accepted (a) transcript-dump titles that
  defeat word-overlap matching, (b) candidates whose S/E matches but whose
  title puts the show name AFTER the SxxEyy marker (Murphy Brown S08E12
  "All in the Family"). Added `candidate_ok()` guards (scrape-id prefixes,
  200-char title cap, show-before-marker rule) to BOTH search paths.
  Removed both bad eps from the AitF spine; TVmaze-verified + fixed 6
  misassigned episodes (WKRP, Death Valley Days, Rocky Jones, Vicar of
  Dibley ×2, Hill Street Blues). REMAINING (flagged, unverifiable without
  watching): ~15 "colorized SxEy" uploads (AHP ×7, Twilight Zone ×3,
  Doctor Who, Outer Limits, Out of the Unknown ×2, Avengers ×2) assigned
  to different episodes than their id claims — likely compilations or
  fuzzy-title mismaps; also sigmund S1E3-id→S1E2, space-patrol S1E1-id→
  S5E2. Degrassi Jr High vs Junior High = duplicate spines of one show
  (separate cleanup). Catalog-card episodesCount syncs on next CI pass.
All on `main`, pushed, LIVE at archivewatch.org. App version unchanged (1.2.15).
- **Share links → archivewatch.org everywhere**: tvOS ShareSheet QR (items
  /item/{id}, series /series/{slug}, loc: stays loc.gov), iOS Detail + new
  SeriesDetail toolbar ShareLink (slug percent-encoded), Android Detail share
  action (ACTION_SEND). Web Detail shows the share MENU (<dialog>): Open in
  app (archivewatch:// on Apple; intent:// w/ fallback on Android), Share
  link, archive.org. All three app platforms re-built green.
- **Owner follow-ups DONE**: Associated Domains entitlement in
  ArchiveWatch.entitlements (applinks+webcredentials; registers at next
  archive); Android App Links (autoVerify manifest filter + MainActivity
  routes /item + /series); **upload keystore ~/keystores/archivewatch-
  upload.jks, creds in ~/.gradle/gradle.properties — NEVER in git**; signed
  assembleRelease verified; assetlinks.json LIVE (upload+debug SHA256s; add
  Play App Signing print at enrollment); .nojekyll (Jekyll was dropping
  .well-known); docs/app-store-listing.md URLs → archivewatch.org (ASC paste
  = owner; no API key on this machine). HTTPS enforced (owner).
- **Web fixes (user reports)**: detail SHARDS details/{00..ff}.json
  (build_web_details.py, FNV-1a low byte, in publish-db daily) carry
  downloadURL/synopsis/director/cast(+TMDb profilePath)/genres/runtime/
  backdrop → Detail + playback are catalog-first (archive.org metadata API
  hangs 30s+ on some items; now a bounded fallback only). Cast/crew bubble
  row on Detail. Per-visit random hero/shelves. Rail scroll-padding inset
  fix. **Home = professional art only** (index schema 4 `pro` col); **TV
  shelves = series cards** (decade from shelf id → SeriesDetail). Editor's
  Picks (2/7 pro) + Newsreels (3) dropped off Home until ≥4 pro posters —
  flagged to owner; exemption for curated shelves is a one-liner if wanted.
- **Verification pattern that works**: execute the real watch.js in a Node
  DOM shim (headless Chrome --virtual-time-budget distorts timers/
  AbortSignal; --timeout dumps at load, pre-hydration). Pixel-measure
  layout via PIL on screenshots. Pages CDN caches 600s — cache-bust checks.
- **Resume next**: owner archive (registers Associated Domains → verify AASA
  via Apple CDN), ASC URL paste, decide Editor's Picks exemption vs art
  refresh, Android next wave (ANDROID-DESIGN §7), web FTS5/SQLite upgrade
  (WEB-DESIGN §2.5), iPad/device spot-checks.

### 2026-06-10 — archivewatch.org goes live: viewer at root, curator at /curate/
Owner purchased archivewatch.org + pointed Pages at it (CNAME committed).
Restructured per Decision 030: the consumer viewer moved /watch/ → site ROOT
(index.html + watch.js/.css + sw.js + manifest at /, SEO/OG meta added); the
editorial dashboard moved root → /curate/ (assets via ../, js/app.js fetches
featured/catalog-index root-absolute; its own manifest). 404.html forwards
/item/{id}, /series/{id}, and legacy /watch/* (GitHub 301s the old
bhwilkoff.github.io/Archive-Watch/* URLs to the apex, hash intact). App share
URLs + SeriesStore now use archivewatch.org. Universal Links UNBLOCKED: AASA
for L2G756LY8N.app.archivewatch.tvos (/item/*, /series/*) ships at
/.well-known/ — owner step remaining: add the Associated Domains capability
(applinks:archivewatch.org) in Xcode (kept out of entitlements to protect
in-flight signing). robots.txt added. Earlier same day: Marquee responsive
hero (container-query fluid, WEB-DESIGN §4.7), working TV series surface
(§4.8 — series: ids were hitting the archive.org metadata API and failing),
editorial shelves map in catalog-index (schema 3, Decision 029 amendment —
live scrape was returning identical unvetted lists), brand logo + footer
chrome. Owner ASC follow-up: update marketing/support URLs to
archivewatch.org.

### 2026-06-09 (later) — Autonomous all-platform buildout: iOS P1/P2 closed, Web PWA live, Android P4 shipped
User: "finish all phases of our buildout for the ArchiveWatch app across all
platforms that we have documented should receive full parity." All on `main`
(merged from `ios-universal`), every step build-verified; PARITY.md updated per
change set. App version 1.2.15 (build 28).
- **iOS/iPadOS — P1/P2 parity gaps CLOSED** (all sim-verified, tvOS re-verified
  green after each shared-file touch): Home discovery (category + decade tile
  rows → new generic `FilteredGridView`, Hidden Gems, Director shelves, Public
  Domain Day shelf, Modes capsule row), Surprise grid (11 re-rollable tiles;
  Home shuffle now opens it), Public Domain Day year-chip explorer, **Channels
  touch guide** (shared date-seeded ChannelScheduler; now/next rows, tune-in
  joins in progress, commercial breaks woven, full-day schedule view, Create
  Channel Form sheet + swipe-delete with tombstones; `Channel` presets moved to
  shared Models/Channels.swift), **Cartoon Mode** (kid-safe color-leaning pool,
  character + theme shelves, marathon via new lineup player), playlists
  (AddToPlaylistSheet + Detail button + swipe-delete), manual prev/next episode
  overlay (binge auto-advance reports back via onAdvance), hide-watched +
  per-category Settings toggles (HomeView now feeds completedArchiveIDs).
  Channel/lineup playback never persists WatchProgress. xcuserdata untracked
  (merge friction fix).
- **Web PWA (P3) — SHIPPED + LIVE**: `/watch/` viewer (vanilla, no build step,
  mobile-first, URL-driven hash state) — Home hero + shelves, Browse with
  chips/facets + infinite scroll, client search, Detail hydrated from the
  archive.org metadata API, `<dialog>` player with the Decision-021-analog
  reconnect wrapper + IndexedDB resume, Library, About (verbatim TMDb notice +
  donate), installable PWA + service worker, and `404.html` forwarding the
  canonical `/item/{id}` share URLs the apps already emit. **Decision 029**
  (data plane: index + metadata API now; chunked SQLite via Actions-Pages
  later) after live CORS/Range measurements (Pages = 206+CORS on GET; Release
  assets + archive.org download = 206 without CORS). `build_catalog_index.py`
  → schema 2 with designed-poster column (additive). Live at
  https://bhwilkoff.github.io/Archive-Watch/watch/ (verified 200s + forwarder).
- **Android (P4) — v1 spine SHIPPED** (`android/`, Kotlin + Compose M3,
  `app.archivewatch.android`, from TriAppTemplate simplified to manual DI +
  sealed-route nav): contract-compliant data layer (bundled seed → ETag .zz
  download → raw-DEFLATE inflate → ≥10MB floor + open-probe → atomic swap;
  BundledSQLiteDriver for guaranteed FTS5; build-time copy of seed/featured
  from the repo), Home/Browse/Search/Detail/SeriesDetail/Library/Settings,
  Media3 player with OkHttp + patient LoadErrorHandlingPolicy (Decision 021
  analog), archivewatch:// deep link, dark brand theme. assembleDebug GREEN +
  emulator-verified (Browse showed 27,029 titles from the downloaded full DB).
  Deferred next wave in docs/ANDROID-DESIGN.md §7 (Channels, modes, widgets,
  Drive App Data sync, Cast, playlists).
- **Docs/skills**: docs/CATALOG-CONTRACT.md (the Decision-028 shared-schema
  artifact; notes build_sqlite docstring drift), docs/iOS-DESIGN.md,
  docs/WEB-DESIGN.md, docs/ANDROID-DESIGN.md binding docs; project skill
  `web-catalog-data-layer` (verified CORS/Range matrix).
- **Owner-pending**: on-device spot-checks (iOS Channels/Cartoon tune-in, iPad
  landscape hero), CloudKit cross-device verify (existing), Pages→Actions flip
  when the web SQLite upgrade is wanted (WEB-DESIGN §2.4), Play Store record
  for Android (none yet), Google OAuth client for Drive sync (Android/Web wave
  2). Universal Links remain blocked: a project Pages site can't serve root
  `/.well-known` (needs a user site or custom domain).

### 2026-06-09 — Multi-platform plan + iOS Phase 1 kickoff
- **Plan + parity** (Decision 028): expanding tvOS → iOS → iPad → Web → Android per
  the TriAppTemplate (`docs/MULTIPLATFORM-PLAN.md`, `PARITY.md`). Feature-parity-not-
  design-consistency; shared `catalog.sqlite` data plane reused untouched; per-
  ecosystem sync on the user's OWN cloud (CloudKit for Apple; Google Drive App Data
  for Android + Web), NO separate backend.
- **iOS Phase 1 — foundation + core spine (in `ios/`, NOT yet an Xcode target):**
  - **Shared Core extracted + COMPILE-VERIFIED for iOS** (`ios/Core/` + `ios/Package.swift`
    → `xcodebuild -scheme ArchiveWatchCore -destination generic/platform=iOS` =
    BUILD SUCCEEDED). 15 files: Catalog/UserState models, CatalogDB, CatalogRefreshService,
    ResilientStreamLoader, ContinuousPlayback (decoupled via a `ContinuousPlaybackSource`
    protocol so Core doesn't import the app store), ChannelScheduler, CollectionMetadata,
    SeriesStore, CatalogLoader, ImageLoader, CloudKitSyncService, HTMLStripper, SplitMix,
    Color+Hex. Every "tvOS" reference in these was a comment/UA string, not an API —
    proving the ~60-70% reuse thesis.
  - **Native iPhone UI written** (`ios/App` + `ios/Views` + `ios/Components`): App entry +
    ModelContainer, AppStore (loads featured + seed→full DB swap; conforms
    ContinuousPlaybackSource), Router (bottom TabView), RootView, Home (hero+shelves+
    Continue Watching), Browse (grid+facet/sort menu+paging), Detail (Play/Favorite/
    Share/More-Like-This/cast), Player (AVPlayerViewController + PiP + ResilientStreamLoader
    + resume), Search (.searchable FTS5), Library (Favorites/Watched/Playlists), Settings
    (mature toggle+attribution+donate). Deep links (archivewatch:// + Universal Link twin).
  - **Config:** `ios/Info-iOS.plist`, `ios/ArchiveWatch-iOS.entitlements` (SAME CloudKit
    container `iCloud.app.archivewatch.tvos` → iPhone syncs with the Apple TV), README
    with the exact Xcode target-creation steps.
  - **One remaining step (owner, Xcode GUI):** create the iOS app target + add the
    `ios/{Core,App,Views,Components}` folders + bundle seed.sqlite/featured.json. See
    `ios/README.md`. The in-review tvOS Xcode project was deliberately NOT touched;
    Core is duplicated for now (unify to a package post-review).
  - Out of scope this phase: TV Shows drill-in, Collections, Surprise/Channels/modes,
    iPad NavigationSplitView, WidgetKit, sign-in/sync UI — queued next.

### 2026-06-08 (later) — Rights audit applied + CloudKit #84 (v1.2.12, build 25)
**State**: all on `main`, app builds clean tvOS 26.5 sim. The pre-submission
copyright/rights audit is DONE and APPLIED; CloudKit deletion/live sync shipped.

**Rights audit (Decision 027)** — `tools/audit_rights.py`, report-first + network
confirm. Buckets every item by PD confidence (US year tiers x colorMode x gov/CC
collections x the Archive item's OWN licenseurl). Confirm phase (CI, archive.org
blocked from local sandbox) fetched licenseurl+date for ~5,100 modern PD-labelled
items: **475 rescued** by a genuine CC0/CC dedication (kept), wrong-dated old films
re-anchored, **failed fetches left UNCONFIRMED (never wrongly hidden)**. Applied:
**6,168 items hidden** via a reversible `excluded` flag (4,596 modern copyrighted
films w/ no real license — Schindler's List, Fargo, Peanuts Movie…; 1,040 modern
brand ads ≥1995; 528 commercial slop/compilations; 4 modern no-year). **32,309
visible.** `build_sqlite` (full DB + bundled seed) and `build_catalog_index` skip
`excluded`; item stays in catalog.json (flip to restore). Owner policy: keep all
1964-77 (PD-by-defect era incl. Night of the Living Dead); commercials cutoff 1995.
Manifest `tools/rejected_audit.csv` (gitignored; CI artifact) carries per-item
Archive evidence + a `SUSPECT_old_video` flag — all 284 suspects reviewed, none
are wrong hides (genuinely-modern B&W films). CI: `rights-audit.yml` (confirm),
`apply` done locally then published + publish-db. **48 modern items remain
unverifiable** (archive.org didn't respond; 4 dark) — left VISIBLE pending a
decision/re-confirm (a couple are mislabeled-old PD like a 1933 Bosko cartoon
tagged 2018, which must not be wrongly hidden).

**CloudKit #84 (#11b)** — deletion propagation via `Tombstone` model (a removed
favorite no longer resurrects on pull; re-add newer than the tombstone clears it),
playlist merge by `modifiedAt` recency (removals propagate), and LIVE triggers
(foreground + post-edit debounce + 60s timer). Builds clean. On-device verify
across 2 Apple TVs is owner-pending (checklist in `cloudkit-setup.md`). APNs push
subscription deferred.

**#88 status**: reached TestFlight; no hidden engineering left. Real blocker is
**#87** (blank ASC icon / stretched iPhone SiwA icon — owner must resolve in ASC).
Then: paste listing from `docs/app-store-listing.md`, archive build 25, submit.

### 2026-06-08 — Pre-submission compaction handoff (v1.2.11, build 24)
**State**: all on `main` (HEAD `c1034dd`), builds clean tvOS 26.5 sim. Catalog
(~38,405 items) on the GitHub Release (Decisions 017/018). This session shipped a
large wave; next up is the **App Store submission push** + a **copyright/rights
audit** before submitting.

**Shipped this session** (each committed + version-bumped where app-facing):
- TheTVDB enrichment: professional posters + cast for TV (217 series) and movies
  (`enrich_tvdb_tv.py`/`enrich_tvdb_movies.py`, `tvdb_lib.py`, `tvdb-movies.yml`).
- Cast/crew profile images (`enrich_cast_images.py`, `cast-images.yml`).
- Cover pipeline WIRED: ~19,134 frame covers applied (apply_covers → publish).
- **Color/B&W flag** `colorMode` (Decision 025): `classify_color.py` (ffmpeg
  signalstats saturation, threshold 8; cover-frame fast-path), `color-classify.yml`
  (every 8h), ~97% classified. Wired into Catalog.Item (`isColor`/
  `isBlackAndWhite`), Cartoon Mode/Channel color-emphasis, remediate B&W
  wrong-match rule, and the match verifier.
- **Archive-anchored match verifier** (Decision 026): `verify_external_match.py`
  (Tier 1 Archive imdb → Tier 2 Archive date → Tier 3 color), `verify-matches.yml`.
- Home hero carousel: final design = single full-width swapping banner + an
  invisible left focus-"catcher" (Left = previous until leftmost → sidebar; Right
  wraps; Down → shelves; no neighbor slivers). Playbook §9.2.
- Button legibility audit → `BarButtonStyle` (Channels header + secondaries).
- CloudKit sync ENABLED (`CloudSync.entitlementConfigured = true`); runbook
  container id fixed to `iCloud.app.archivewatch.tvos`.
- Cartoon Mode excludes silent / B&W de-emphasized; Cartoon Channel ≤10% silent.
- Playlist tile fixed (matches PosterTile spacing 28 — no focus-overlap).

**FINAL SCOPE before submission** (start here after compaction — full detail in
the `submission_push_handoff` memory):
1. **Copyright/rights audit (main task):** 8,121 items are year ≥1978 (≥2010:
   2,767) yet 37,001/38,405 are `rightsStatus=public_domain` — modern,
   clearly-copyrighted titles are mislabeled PD (e.g. "The Stranger" 2025, "The
   Peanuts Movie" 2015). Build a report-first `tools/audit_rights.py` that buckets
   wrong-match-fixable (old video, modern metadata → fix via
   `verify_external_match.py`) vs. genuinely-modern-copyrighted (drop/hide).
   Signals: year ≥1978 AND not gov/PD-collection AND not CC AND a confident modern
   external match; cross-check Archive `date`/`external-identifier` + `colorMode`.
   `_PD_BY_AGE = 1929`; removal must be additive-safe (Decision 020).
2. Complete outstanding: #88 submission (ASC record, listing from
   `docs/app-store-listing.md`, screenshots, Push capability, archive, submit),
   #87 ASC/iPhone icon (UNSOLVED), #84/#11b CloudKit deletion+live sync, #86
   color no-frame tail (~783).
3. Full test pass on device.


Implemented the mac-based screenshot protocol that gives a real poster to every
catalog item no third-party source covers. Audit: **56% of the catalog (20,962
items) lacked designed art** — all 2,390 commercials + the long tail. Three
resumable stages (committed `dfce40e`, Decision **023**, runbook
`docs/runbooks/cover-generation.md`):
- `tools/batch_covers.py` (wraps `frame_cover.py`: ffmpeg + opencv face/sharpness
  scoring) — grabs the best real frame per item, popularity-first, concurrent,
  resumable via `manifest.jsonl`. Pure measurement, nothing hallucinated.
- `tools/upload_covers.py` — publishes covers to ONE archive.org item
  `archivewatch-covers` (IAS3 API; keys env-only, never committed); per-cover URL
  `https://archive.org/download/archivewatch-covers/<slug>.jpg`. Verified
  end-to-end (200 image/jpeg). Hosting = owner choice (archive.org, on-brand).
- `tools/apply_covers.py` — wires posterURL + artworkSource="generated" +
  hasRealArtwork into the catalog; additive + count-guarded (Decision 020).
- Fixed `frame_cover.py` to write proper-quality JPEG (was applying a PNG flag).
- **LIVE**: full ~20,900-item run is going under `caffeinate -i` (workers 16),
  nohup, resumable — a ~1.5-day unattended batch (~8/min, network-bound). Finish
  with: `upload_covers.py` → `catalog_release.py fetch`/`apply_covers.py`/`publish`
  → publish-db. `tools/covers_out/` is gitignored. See `cover_generation_protocol`
  memory for the live state + remaining steps.

### 2026-06-05 — Commercials, real Channels EPG, Browse pagination, public tool, App Store prep
App now **1.1.0 (build 12)**, all on `main`, builds clean (tvOS 26 sim). Big batch:
- **Commercials**: ingested ~2,390 PD/CC0 vintage commercials as a new
  `commercial` contentType (Duke AdViews excluded — no license). Kept OFF Home
  (`CatalogDB.notCommercial`); surface via the Commercials collection, Random
  Commercial (Surprise), and channel breaks. New `tools/discover_commercials.py` +
  `--prioritize-source` ingest flag; wired into discover-content.
- **Channels → a real EPG**: deterministic date-seeded schedule
  (`ChannelScheduler`) rendered as a **proportional guide** (3-hour window, blocks
  sized to runtime on a shared ruler, vertical-scroll-only for native tvOS focus),
  with vintage commercial breaks between programs, join-in-progress, rating chips.
  (Replaced an earlier uniform-column version that looked "regimented".)
- **Playback fix**: next video / next episode loaded + seeked but never played —
  both players now `play()` on `.readyToPlay`.
- **Browse (Movies)**: shows the REAL total (`CatalogDB.browseCount` → "30,615
  titles") instead of the 500 cap, + **infinite scroll** (300/page) with the JSON
  decode moved off-main for smooth fast scroll.
- **Home modes row (#82)**, **idle screensaver (#83**, opt-in, never over
  playback), **redesigned Create Channel + Add to Playlist** (native pills/cards).
- **Public web tool**: editorial dashboard → public **Suggest & Curate** with a
  full-catalog search index (`catalog-index.json`, refreshed by publish-db),
  mailto submissions/export, real branding + square favicon. README rewritten.
- **App Store prep**: `docs/app-store-listing.md` (full listing + TestFlight notes
  + Copyright `© 2026 Ben Wilkoff`); 10 screenshots (3840×2160) on
  `~/Desktop/ArchiveWatch-AppStore-Screenshots/`; screenshot env hooks
  (`AW_START_TAB`/`AW_START_ITEM`, no-ops in prod). `tools/frame_cover.py` built +
  validated for commercial covers (hosting/wiring remains).
- **Backlog to continue**: #88 App Store submission (owner: add Push capability,
  create ASC record, paste fields, upload screenshots, archive build 12, submit);
  #84 CloudKit on-device flip; #87 ASC icon (tvOS platform limit, see memory);
  #86 commercial-cover hosting; #82 cartoon wonderland shell; #92 in-program
  breaks. Curation loop PAUSED (resume only on explicit ask). Full handoff in the
  `session-handoff-2026-06` memory.

### 2026-06-04 — Metadata quality program + pipeline crash fixes
- **Metadata quality program** (`docs/architecture/metadata-audit.md`): tiered,
  popularity-weighted, sustainable. Tier 0 `tools/audit_metadata.py` (measure,
  wired into publish-db daily report); Tier 1 `remediate_catalog.py` text
  sanitization (clean synopses/titles every build — items-with-a-blocker 27%→~0%,
  avg score 75→83); Tier 2 = existing enrichment workflows; **Tier 3 = the agent
  loop IS the LLM** (`tools/metadata_review.py` select/apply, loop item **B6** in
  `docs/autonomous-curation-loop.md`) — owner runs the loop nightly for one full
  pass, then only new titles (tracked by `agentReviewHash`).
- **Decision-018 crash class fixed**: 4 tools (omdb_backfill, ingest_candidates,
  discover_loc, enrich_movies) were crashing in CI loading the removed committed
  seed catalog.json — silently freezing cast/director, halting ingestion (5.8k
  candidates piled up) + LoC discovery for days, masked by error-tolerant steps.
  Fixed to use the full catalog only. Also: `fetch_omdb` now tolerates non-JSON
  replies (OMDb key verified valid). omdb-backfill re-dispatched; **validation
  pending** (confirm omdb_cache schema 3 + identity, cast climbing).
- **Ops**: killed 2 stuck `until`-loop background shells (~2 days old). All 9
  crons green + intact; nothing overridden.
- Closed all session tasks. Sidebar "full height" (#1) = native tvOS behavior
  (won't-fix unless custom sidebar — separate decision).

### 2026-06-03 — Home cleanup, player-year fix, catalog clobber + recovery
- **App (shipped on main, builds clean tvOS 26.5 sim)**: Favorites is its own
  sidebar tab (above Surprise), not a Home shelf; player no longer shows the
  MP4's embedded creation year (1969/2035/2045) — suppressed via empty
  `externalMetadata` override on BOTH movie + episode players (see
  `docs/tvos-playbook.md` §8.6); Browse-by-Era "1,960s" comma fixed
  (`Text(verbatim:)`) + implausible decades clamped (1890-2029); curated Home
  shelves drop the year<=1977 rights gate (it starved NASA/post-1977 + classic
  TV) and order real-artwork first; stub shelves (<9 tiles) hidden.
- **Pipeline (remediate_catalog.py, runs in every writer)**: precise
  wrong-external-match fix (modern TMDb/OMDb poster+year on a vintage title →
  clear + fix year: CInderella→2015 Disney, Pink Panther); PD-animation
  compilation reels stripped of single-film posters; gov/PD-by-age rights
  inference; Méliès shelf query widened; build_sqlite date-seeded shelf rotation
  (#10). NOTE: a blunt "clear any shared poster" rule was BUILT then DROPPED
  after measuring it would wipe ~2,500 correct posters (foreign titles/AKAs/
  serials share posters legitimately) — precise wrong-match only.
- **INCIDENT + recovery (Decision 020)**: dispatched `rebuild-catalog`, which
  runs `build-catalog.mjs` and OVERWRITES the catalog with a fresh ~1.1k build —
  it clobbered the full ~30k catalog on the release. Recovered the 30,645-item
  pre-Decision-018 `catalog.json` from a dangling git commit (`5ef1795`, via the
  activity-API force_push SHA), remediated + republished. Now 30,374 items.
  Fixed the footgun: `tools/merge_catalogs.py` makes rebuild-catalog additive +
  enrichment-preserving + shrink-guarded (Decision 020); weekly cron kept.
  Re-applied lost enrichment by dispatching the idempotent workflows (Commons
  posters back to 1,873; Wikipedia synopses upgraded; OMDb cast drains daily).
  Runbook: `docs/runbooks/catalog-recovery.md`.
- **Docs**: Decision 020; runbook; tvOS-playbook §7.6 (locale comma) + §8.6
  (player metadata); this entry.

### 2026-05-31 — Full audit + v1.0 hardening pass
- **State found**: this scratchpad was ~6 weeks stale (claimed M0 blocked
  on "create the Xcode project"). Reality: app builds clean on tvOS 26.5,
  ~44 Swift files, six-tab shell, 25k-item catalog, TV-series support,
  Surprise actions — effectively M1–M3 in code. Corrected the playback
  scare (field is `downloadURL`, `itemsPlayable: 25000` — playback is
  fine). Build env note: default `xcode-select` points at
  CommandLineTools; use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- **Work done** (all builds exit 0 on the Apple TV 4K sim):
  1. Rewrote Current State to match reality.
  2. **Adult filter enforced (Decision 012)** — `AppStore.hideAdultContent`
     (default on, persisted) applied once in `rebuildDerived()` to a new
     `visibleItems` source; every direct `catalog.items` reader migrated
     (Home hero, Search, Surprise ×3, Collections, Detail "More Like This").
     `"fav-"` excluded from adult markers.
  3. **Settings/About tab** (new `SettingsView` + Router/RootView wiring):
     required verbatim TMDb notice (007), source credits, mature toggle
     (012), donate QR + archive.org/donate (010), version.
  4. **`PrivacyInfo.xcprivacy`** — no tracking/collection; UserDefaults CA92.1.
  5. **App icon + Top Shelf PNGs** generated from the master SVG via
     `tools/render-app-icon.sh` (qlmanage + sips — no rsvg/magick on this
     box); authored the `.brandassets` Contents.json. Flat single-layer
     for v1; layered parallax is later polish.
  6. Version 0.1.0 (1) → 0.2.0 (2).
- **Native tvOS 26 pass** (same session, after the user asked to confirm
  modern-tvOS / native-API usage): audit found the app was *already* well
  modernized — `FocusableStyles` uses native `.glassEffect` Liquid Glass +
  `@Environment(\.isFocused)` everywhere, plus native `.buttonStyle(.card)`,
  `.searchable`, `TabView(.sidebarAdaptable)`, `@FocusState`. Genuine
  changes made:
  - GlassPolish + episode-player transport → native `.glassEffect` (the
    last `.ultraThinMaterial` holdouts).
  - Settings rebuilt on native `Form`/`Section`/`Toggle` + nav title.
  - **Playback → `AVPlayerViewController`** (UIViewControllerRepresentable)
    with `externalMetadata` so the native Info panel / scrubber / Now
    Playing show title + synopsis + genre. Verified on-sim.
  - **App Intents + Siri** (Decision 015): Surprise Me / Random Film /
    Random Category via `AppShortcutsProvider` → `IntentInbox` → RootView.
  - **NSUserActivity** on Detail (Siri/Spotlight/Handoff).
- **State left**: all of the above committed on branch `v1-hardening`
  (6 commits), each verified to build clean on the tvOS 26.5 sim; app
  launches, Home + Settings + native player all confirmed on-sim. NOT
  pushed.
- **Second wave (same session) — finished the documented backlog**, all
  committed on `v1-hardening`, each built clean + (where visible)
  sim-verified:
  - **Manual `Info.plist`** (GENERATE_INFOPLIST_FILE = NO): archivewatch://
    URL scheme, `NSUserActivityTypes` (completes Up Next), BG task IDs +
    `UIBackgroundModes`. Deep links route via `ContentView.onOpenURL` →
    `IntentInbox` → RootView.
  - **Top Shelf snapshot writer** + invisible `TopShelfUpdater` (App
    Group, no-ops until the group exists) + **BGAppRefreshTask** (SwiftUI
    `.backgroundTask`, armed on background).
  - **Top Shelf extension target created by hand in `project.pbxproj`**
    (`ArchiveWatchTopShelf`, TVTopShelfContentProvider) + **App Group**
    `group.com.bhwilkoff.archivewatch` on both targets + entitlements.
    Verified: `xcodebuild -list` shows both targets; the `.appex` embeds
    in `PlugIns/` with NSExtensionPointIdentifier `com.apple.tv-top-shelf`;
    full build clean on sim. (Ruby `xcodeproj` gem unavailable + would
    risk the objectVersion-77 synchronized groups, so the pbxproj was
    edited directly.)
  - **Layered-parallax app icon** (Back orange / Middle film frame /
    Front moon) for App Icon + App Store imagestacks; Top Shelf flat.
    At rest identical to the flat icon; actool-validated.
  - **Catalogs slimmed** (`tools/slim-catalog.py`) by dropping `fav-*`
    pseudo-collections: bundled seed 12.6MB → 5.4MB (3,120 items) and the
    root refresh source 74.5MB → 40.9MB (25,417 items). (Earlier commit
    messages said "74.5→33.9" — that conflated the two files; these are
    the real per-file numbers.)
  - **Icon-layer dimension fix**: `qlmanage` renders square thumbnails,
    but tvOS imagestack layers must be landscape (400×240 / 800×480 /
    1280×768). A clean from-scratch build caught this (actool
    GenerateAssetSymbols failure) where incremental builds had masked it;
    fixed by center-cropping each layer to 5:3 (Pillow). Re-confirm the
    clean build in Xcode — the final from-scratch verification this
    session was blocked by a tooling/output issue. If it still fails,
    `git revert` the layered-icon commit to restore the flat icon.
- **State left**: M1/M2/M3 features + the M4 Top Shelf/Up Next/BG-refresh
  surfaces all landed on `v1-hardening` (~13 commits), built clean on the
  tvOS 26.5 sim. NOT pushed — owner to review, build in Xcode, and test on
  Apple TVs.
- **Only owner step remaining for full Top Shelf on-device**: enable the
  App Group capability for the App ID in the Apple Developer account (sim
  needs nothing). See `docs/top-shelf-setup.md`.
- **Next (future)**: confirm the layered-icon parallax + Top Shelf on real
  hardware; make the `tools/` catalog pipeline drop `fav-*` at the source;
  App Store screenshots + metadata for submission.

### 2026-04-17 — Archive Watch foundation
- **State found**: Empty dual-app template on `claude/archive-org-apple-tv-5bKXB`
- **Work done**:
  - Researched Archive.org API, TMDb, Wikidata, Wikimedia Commons, Library of Congress
  - Studied Apple TV / UHF / Channels for tvOS design patterns
  - Wrote `docs/research/metadata-sources.md` (enrichment pipeline, taxonomy, schema sketch)
  - Wrote `docs/research/design-reference.md` (visual + structural spec)
  - Logged Decisions 006–010 (tvOS-only, TMDb, identifier chain, no accounts, free release)
  - Filled CLAUDE.md project identity (Archive Watch, tvOS primary)
  - Rewrote SCRATCHPAD with M0–M4 milestones
  - Scaffolded `ios/Networking/` and `ios/Models/`: HTTPClient, ArchiveClient,
    TMDbClient, WikidataClient, DerivativePicker, ArtworkResolver,
    EnrichmentService, ContentItem, Taxonomy, response types
- **State left**: Ready for Xcode tvOS project creation (M0 final gate before M1 UI work).

### 2026-04-19 — Categorization schema + seed catalog pipeline
- **State found**: Editorial + icon + tvOS integration plan complete; owner asked to start the categorization schema and the cache database of popular videos for launch.
- **Work done**:
  - Authored `docs/taxonomy/collections.json` as the authoritative
    Archive-collection registry. 15 major collections with category
    mapping, display names, weights (for disambiguating overlapping
    collection membership), adult deny-list, and an extended
    subject-keyword → Genre map shared between Swift and JS.
  - Added `ios/Models/CollectionRegistry.swift` reading the bundled
    JSON, exposing `info(for:)`, `isAdult(_:)`, `containsAdult(_:)`,
    `genre(forSubject:)`, `dominantCollection(from:)`. Rewired
    `ContentTypeClassifier.classify(...)` to consult the registry
    first, fall back to the string-contains heuristics for
    unregistered collections.
  - Defined `catalog.json` (root) as the tvOS seed-catalog schema,
    initialised as an empty placeholder so the repo always compiles.
  - Built the browser catalog generator (`build-catalog.html` +
    `js/build-catalog.js` + `css/build-catalog.css`). Reads
    `featured.json`, resolves every dynamic shelf against Archive's
    scrape API, fetches per-item metadata, and — if you paste a TMDb
    v4 bearer token — enriches each result with poster/backdrop/
    credits/runtime. Concurrency-limited, stop-able mid-run. Outputs
    a downloadable `catalog.json`. Works from a phone.
  - Added `ios/Services/SeedCatalog.swift` — `@MainActor enum`
    `SeedCatalog.prime(into:)` that reads the bundled `catalog.json`
    and inserts non-existing items into the app's SwiftData store
    on first launch. Idempotent. Maps catalog fidelity to
    `EnrichmentTier` (fullyEnriched / identifierResolved /
    archiveOnly) so the live refresh knows which items to
    prioritize.
  - Wired the primer into `AppNameApp.body` via a tiny `RootView`
    wrapper that pulls `@Environment(\\.modelContext)` from the same
    `.modelContainer(for:)` the content views use.
- **State left**: Seed catalog schema + loader + generator are
  shipped, but `catalog.json` itself is still empty — needs a run
  of the browser generator (blocked on GitHub Pages going live).
  All other M0 boxes done.

### 2026-04-18 (later) — Méliès moon, What's New ticker, tvOS integration plan
- **State found**: Editorial pipeline + decisions in place; owner approved going forward with Méliès moon icon + What's New ticker, asked for tvOS home-screen integration research.
- **Work done**:
  - Researched tvOS home-screen integration surfaces (Top Shelf
    extension styles, NSUserActivity for "add to Up Next" via Siri,
    App Intents for voice-launched random actions, Apple TV App
    partner program). Wrote
    `docs/research/tvos-home-screen-integration.md` covering
    architecture, App Group plumbing, deep-link routes, milestone
    landing, and known gotchas.
  - Logged Decision 015: ship Top Shelf (`.sectioned`) + NSUserActivity
    + App Intents in M2 + M4; defer Apple TV App partner program to v2.
  - Designed and implemented the Méliès moon as a hand-illustrated
    SVG (`assets/app-icon/melies-moon.svg`) — anthropomorphic moon
    face with rocket lodged in right eye, scaled to read clearly
    from 64px to 1024px. Composed full app icon master
    (`assets/app-icon/icon-1024.svg`) with bold orange field,
    sprocketed black film frame (10 perforations top + bottom),
    charcoal photo gutter, and the moon centered inside.
  - Built `assets/app-icon/preview.html` — multi-size icon preview
    plus a Home Screen mock with Apple TV / Netflix / Disney+ / Plex
    neighbors so the brand signal can be evaluated at a glance.
  - Built the What's New ticker (`whats-new.html` +
    `js/whats-new.js` + `css/whats-new.css`) — collection-tabbed feed
    of the 8 major collections, sorted by `-publicdate`, with
    seen-tracking in localStorage, IMDb + Playable badge hydration
    per item, copy-to-clipboard, and "Send to Picks" which queues
    archiveIDs in `aw_pending`. Dashboard now shows a banner when
    pending items are waiting and offers a one-click "Add to
    Editor's Picks" merge.
- **State left**: Curation tooling fully assembled (dashboard +
  ticker + pipeline validator). Icon master ready for export. tvOS
  integration plan documented end-to-end. Still awaiting owner-at-desk
  steps: Xcode project, GitHub Pages enable, validator run.

### 2026-04-18 (earlier) — Editorial pipeline, validator, decisions, app icon spec
- **State found**: Owner away from desktop; needed productive non-Xcode work.
- **Work done**:
  - Tried to live-validate the cascade against the 7 personal favorites via `curl`
    and `WebFetch` — both blocked by sandbox policy on archive.org. Pivoted.
  - Drafted `featured.json` seed (8 categories with accent colors, 1 curated
    "Editor's Picks" shelf with the 7 favorites, 9 dynamic popularity shelves,
    `adultCollections` filter list, `randomActions` config).
  - Built the editorial dashboard (`index.html` + `js/app.js` + `js/api.js`
    + `css/styles.css`): loads `featured.json`, lets the curator add/remove/
    reorder/edit-note Archive IDs with live metadata preview from
    Archive.org. Each row surfaces an "IMDb ✓ / No IMDb" badge and a
    "Playable ✓ / Not playable" badge — same checks the Swift
    `EnrichmentService` will run, so the dashboard doubles as a pipeline
    validator that runs in any browser.
  - Wrote `tools/validate-pipeline.sh` — a Bash + curl + jq script that
    runs the same checks from the command line for the desktop
    smoke-test workflow. Optional `--tmdb` flag probes TMDb /find when
    `TMDB_BEARER_TOKEN` is set. `--json` for machine output.
  - Logged Decisions 011 (hybrid curation: editor's picks + dynamic
    popularity shelves), 012 (adult content filter on by default),
    013 (per-category accent palette), 014 (random actions in M1).
  - Drafted `docs/design/app-icon.md` — photographic film frame on
    bold category color; layered tvOS icon variants; recommended
    starting still: Méliès moon.
- **State left**: Editorial pipeline live (pending GitHub Pages enable).
  Validation harness ready for desktop. Scaffold + dashboard + decisions
  in sync. Next time at desk: create Xcode project, run validator,
  enable Pages.

---

## Appendix — the original plan and status boards (historical; last touched 2026-05-31)

## Scope Note

Archive Watch is a **tvOS-first** app (see Decision 006). The `index.html`
/ `css/` / `js/` scaffold is retained only as the future editorial
dashboard for curating `featured.json`. The Dual-Platform Feature Parity
Model does not apply here.

---

## When to add a binding design doc

The project has grown past ~5 views (Home, Browse, Detail, Player,
Settings, Search, TV series shelf, …). A `tvOS-DESIGN.md` binding
design doc would be earning its keep — quote the rule before
proposing any new view / sheet / overlay / shelf type. Invoke
`binding-design-doc-discipline` when adding it.

Until that doc exists, `docs/tvos-playbook.md` is the closest thing
this project has to a binding spec — consult it first for any tvOS
UI change. The playbook lives in user memory (see CLAUDE.md "How we
build" table) and should be the first stop before iterating on
focus / layout / animation bugs.

---

## Milestones

### M0 — Project Setup
- [x] Research docs (`docs/research/metadata-sources.md`, `docs/research/design-reference.md`, `docs/research/tvos-home-screen-integration.md`)
- [x] Architecture decisions logged (DECISIONS 006–015)
- [x] Networking + model scaffold in `ios/`
- [x] CLAUDE.md identity filled in
- [x] `featured.json` seed (curated picks + dynamic shelves + categories)
- [x] Editorial dashboard (replaces template `index.html`; doubles as live pipeline validator)
- [x] What's New curation ticker (`whats-new.html`) with seen-tracking + dashboard handoff via localStorage
- [x] `tools/validate-pipeline.sh` (CLI smoke test for the cascade)
- [x] App icon spec (`docs/design/app-icon.md`) + master SVG (`assets/app-icon/icon-1024.svg`) + Méliès moon (`assets/app-icon/melies-moon.svg`) + multi-size preview page (`assets/app-icon/preview.html`)
- [x] tvOS home-screen integration plan (Top Shelf + NSUserActivity + App Intents)
- [x] Categorization schema: `docs/taxonomy/collections.json` + Swift `CollectionRegistry` (expanded subject-to-genre map, collection weights, adult deny-list)
- [x] Seed catalog pipeline: browser generator (`build-catalog.html`), `catalog.json` schema, Swift `SeedCatalog.prime(into:)` first-launch loader wired into the app shell via `RootView`
- [ ] `catalog.json` generated from real Archive + TMDb data (owner runs build-catalog.html once Pages is live + TMDb token is in hand)
- [ ] Xcode tvOS project created at repo root as `ArchiveWatch`
- [ ] Swift files moved from `ios/` into Xcode group, `ios/` deleted
- [ ] `AppVersion.xcconfig` wired to tvOS target (Debug + Release)
- [ ] `Secrets.xcconfig` created (gitignored) with `TMDB_BEARER_TOKEN`
- [ ] Empty tvOS shell runs on Simulator
- [ ] GitHub Pages enabled (so the dashboard goes live)

### M1 — Watch a film end-to-end
> User launches the app, lands on Home, sees shelves of enriched titles
> with real posters, opens a detail page, plays the film through native
> AVPlayer transport controls with resume-on-reopen, and can hit
> "Surprise Me" to be sent to a random film.

- **Learning check** (via `learning-orientation-design` skill):
  [x] Deepens understanding [x] Invites participation [x] Supports agency
  [ ] Clarity over cleverness
- **Acceptance criteria**:
  - [ ] Home reads `featured.json` from GitHub Pages and renders curated + dynamic shelves
  - [ ] Every card shows a TMDb-sourced poster (not Archive thumb) for titles with IMDb IDs
  - [ ] Detail page shows synopsis, cast, year, runtime, source attribution
  - [ ] AVPlayerViewController plays the h.264 MP4 derivative end-to-end
  - [ ] Playback position persists across app launches (SwiftData)
  - [ ] Rate limit handling on 429 (Archive + TMDb) works under load
  - [ ] Three random actions wired: Random Movie, Random Category, Random Collection (Decision 014)
  - [ ] Adult-content filter on by default; toggle in Settings (Decision 012)
  - [ ] Per-category accent colors applied to shelf titles + focus glow (Decision 013)

### M2 — Search + Favorites + Siri reach
> User searches the Archive, filters by facets, favorites titles, and
> can launch random actions or save items via Siri.

- **Acceptance criteria**:
  - [ ] Siri Remote keyboard + dictation search
  - [ ] Facet chips (Type / Decade / Length)
  - [ ] Favorites tab with SwiftData persistence
  - [ ] Continue Watching shelf (second row on Home), timecode not percent
  - [ ] Deep link routing: `archivewatch://item/{id}`, `/play/{id}`, `/random/...` (Decision 015)
  - [ ] NSUserActivity declared on Detail screens — "Hey Siri, add this to my Up Next" works (Decision 015)
  - [ ] Three App Intents: SurpriseMe, RandomCategory, RandomCollection (Decisions 014 + 015)

### M3 — Browse + Taxonomy
> User browses by decade, genre, and collection; list/grid toggle
> persists; can correct a wrong TMDb match.

- **Acceptance criteria**:
  - [ ] Browse tab with facet panel
  - [ ] Inline-expanding collection cards (UHF pattern)
  - [ ] Grid/list toggle persists
  - [ ] "Wrong match? Re-link." escape hatch on Detail (Channels pattern)

### M4 — Polish + App Store submission
> Top Shelf extension, ambient dim, Shuffle Collection, and full App
> Store / TestFlight submission.

- **Acceptance criteria**:
  - [ ] Top Shelf extension target with `.sectioned` content (Continue Watching + Editor's Picks + What's New) — Decision 015
  - [ ] App Group container `group.com.bhwilkoff.archivewatch` with snapshot writers in main app
  - [ ] BGAppRefreshTask updates the What's New cache periodically
  - [ ] Ambient dim on focus-hold > 2s
  - [ ] Shuffle Collection action on each shelf
  - [ ] App icon shipped (master at `assets/app-icon/icon-1024.svg`; layered tvOS variants exported per `docs/design/app-icon.md`)
  - [ ] App Store screenshots + promotional copy
  - [ ] Attribution screen (TMDb logo + notice, Archive, Wikidata, Commons, LoC)
  - [ ] Privacy policy (trivial: "no data leaves your device except API calls to public services")
  - [ ] TestFlight → App Store

---

## Enrichment Pipeline Status

### Done
- [x] Research (`docs/research/metadata-sources.md`)
- [x] Architecture decision (DECISION 008)
- [x] `ArchiveClient` — scrape / metadata / download URL
- [x] `TMDbClient` — find-by-IMDb / movie detail / image URLs
- [x] `WikidataClient` — P724 SPARQL fallback
- [x] `DerivativePicker` — pure video-file selection logic
- [x] `ArtworkResolver` — cascading poster/backdrop resolution
- [x] `EnrichmentService` — orchestrator that produces a `ContentItem`
- [x] `ContentItem` SwiftData model + `Taxonomy` controlled vocabulary
- [x] `CollectionRegistry` — Archive collection → category + weight + adult filter, shared by Swift and JS via `docs/taxonomy/collections.json`
- [x] `SeedCatalog` — Swift loader that populates SwiftData from bundled `catalog.json` on first launch
- [x] Browser catalog generator (`build-catalog.html`) — produces `catalog.json` from live Archive + TMDb data, runs on any device

### Next for Enrichment
- [ ] `Secrets.xcconfig` with TMDb bearer token (M0)
- [ ] Smoke-test harness: 5 Archive IDs across decades, print full
      enrichment results to the console (M0)
- [ ] Background enrichment job (actor-gated, batched) for when titles
      arrive from scrape without IMDb IDs (M1)
- [ ] `featured.json` curated picks on GitHub Pages (M1)

---

## iOS App Status

### Completed
- Research, decisions, and networking/model scaffold in `ios/`

### Next for iOS (tvOS)
- Create Xcode project, wire scaffold, build empty shell

---

## Web App Status

### Completed
- Editorial dashboard (`index.html` + `js/app.js` + `js/api.js` + `css/styles.css`) — live `featured.json` editor with metadata preview that doubles as a pipeline validator
- What's New ticker (`whats-new.html` + `js/whats-new.js` + `css/whats-new.css`) — recent uploads from each major collection, tracks "seen" in localStorage, hands off picks to dashboard via `aw_pending` queue
- `featured.json` seed with 7 personal favorites + 9 dynamic popularity shelves + 8 categories + adult-content filter list + random-action config
- App icon master + Méliès moon SVG + multi-size preview at `assets/app-icon/preview.html`

### Next for Web
- Enable GitHub Pages on `main` (Owner action — Settings → Pages → branch: main, root)
- Once live, link the dashboard URL in README
- Open `build-catalog.html` once Pages is live to generate the real `catalog.json`
- (Future) Drag-and-drop reorder for shelves and items (currently up/down buttons)
- (Future) Node CLI equivalent of build-catalog for scheduled GitHub Actions refresh

---

## Open Questions

- Méliès moon icon shipped as vector master at `assets/app-icon/icon-1024.svg`; production version may swap the illustration for a high-res photographic still from the 1902 film (PD via LoC / Wikimedia Commons). Owner to decide post-launch.
- Silent preview clips on Detail focus — ship without, or generate server-side?
- Serif body type on tvOS — Fraunces in dashboard works; prototype the same on tvOS panel before committing
- Should the Top Shelf "What's New" section pull from the editorial-picks list or directly from the Archive recent-uploads feed? (See `docs/research/tvos-home-screen-integration.md` open questions.)

---
