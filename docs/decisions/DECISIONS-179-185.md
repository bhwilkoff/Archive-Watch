# Archive Watch — Decisions 179–185

Archived verbatim from DECISIONS.md (Decision 092).

## 179 — A printed renewal is read to its chapter and its damaged date, a compilation is judged file by file, and a stored year yields to a later date of the item's own
*Date: 2026-11-04*

`fetch_cce_renewals` treats the text between two renewal numbers as one entry and
reads "a series of photoplays" and its chapters (`s`, `ch`, `sr` for a serial), the
1974-77 "(Cody of the pony express, episode no. 5)" form, chapters a cross-reference
names, and a year OCR ruined, from the renewal date. `corroborate_copyright` matches a
serial by its series, a chapter's name never as a film, and refuses a row whose printed
reels contradict the file. `compilation_claims` asks each file of a whole-series item by
its own title; `audit_tv_rights` writes `<item>@<token>` lines to `takedowns.json` with
`until`, the year the work leaves copyright, and `"rule": "file"`. `build_bundle_series`
gives a file the date its own title prints, else its film record's release.
`remediate_catalog.own_later_year` moves a pre-age-line year when the item's id, a
decade opening its title, or the uploader's account of the making names a later one;
`audio_track` hides an audio upload wearing a film's identity.

**Why**: the owner, 2026-11-04: *"The goal is the best possible data and the best
possible database,"* and *"everything that can be displayed is displayed."* The reader
needed an entry whole in one paragraph with a clean date: 123 serial headers in print,
2 in the table, every October lost to "0ct". It had read 11,910 of about 21,000 renewals,
so Laura, The Killers, Notorious and Scarface passed as presumed public domain. A renewal
falls in a work's 28th year, so its date fixes the original's: 8,109 of 8,319 clean
entries agree, and the rest are OCR'd years ("31Mar59" for 39). Flip the Frog had to come
down whole because a bundle stamps one year on every file. The rights audit trusted a
bare date, and a stock-footage house types the subject's: Yesterday's Newsreel, a 1950s
TV show, read 1915.

**How to apply**: a title alone is not a claim in a compilation: the bare match took The
Mechanical Cow (Oswald 1927) for a CBS cartoon of 1937. A row counts for a claimant who
renewed three titles of that compilation, or in the same filing batch, and a release
before the age line is free whatever year its registration carries. A year in an id must
be date-shaped; read as any number, it took Space: 1999, Studio One's "1984" and KNTV's
accession numbers (Decision 169). A person's lines in `takedowns.json` and an
`agent-reviewed` year are never touched by a rule. `CCE_RULE` re-asks every pre-1950
title when the table changes. Tests: `test_cce_renewals`, `test_compilation_claims`,
`test_date_plausibility`.

**Consequences**: the first rights-audit after this lands hides 830 or so visible items
on printed renewals. Flip the Frog's renewed files return from 2027 to 2029 by `until`
and the next rebuild. A compilation's file with no film record and no printed date keeps
the item's year and is judged by its renewal's date. Sermons in folksoundomy (no sermon
collection, feature length) wear film identities still; the rule leaves them.

## 180 — On a TV box the catalog refresh waits, runs at background priority, and is applied off screen
*Date: 2026-11-05*

A television re-checks the catalog every 24 hours, not 6. With a downloaded catalog in
place a refresh waits 45 seconds after launch, runs at `THREAD_PRIORITY_BACKGROUND`, and
parks its result as `catalog.sqlite.next`; it swaps in when the app leaves the screen or
at the next launch. Only the seed is replaced at once. Coil decodes two images at a time,
television posters do not crossfade, and `baseline-prof.txt` compiles the app's screens
ahead of time. Catalog-fed lazy lists pass through `uniqueBy` (`test_android_list_keys.py`).

**Why**: the owner, 2026-11-05: Play's user-perceived crash and ANR rates are too high.
Measured over 28 days: ANR 1.5% (limit 0.47%), crash 0.69% (limit 1.09%). 21 of 22 ANRs
were on Android 14 TV boxes, and their other threads were downloading, inflating 246 MB,
querying and decoding at once; stacks with an idle main thread were the CPU taken from
it. Reproduced on the Google TV: 353 frames skipped in a row (5.9 s, over the 5 s limit)
during a refresh, 166 (2.8 s) after, one debug run each. The Cast crashes were already
fixed in versionCode 70.

**How to apply**: never swap the catalog under a viewer once one is working. A new heavy
background job runs at background priority and waits out launch. To measure, delete
`catalog.lastcheck` with a real `run-as rm`: an `sh -c` through adb silently did nothing
and produced a false improvement. The price is a catalog up to a day old on a TV, plus
the session it is staged in, so a takedown can take that long to reach one.

## 181 — A film page carries archive.org's own words about the item from a file the viewer never loads, and its lastmod is the day it changed
*Date: 2026-11-09*

`build_web_details.py` writes `page-extras/{shard}.json` beside `details/`: the
uploader's full description (to 1,500 characters), archive.org subjects with
search keywords removed (`page_subjects`), named collections and language.
Only `build_share_pages.py` reads it; deploy-pages leaves it out of the site.
Each deploy publishes `page-state.json` (hash and date per sitemap URL) and the
next reads it from the live site, so `<lastmod>` is the day a page's bytes last
changed. A 404 seeds every page with today; an unparseable file starts over; a
site that cannot be reached fails the deploy.

**Why**: the owner, 2026-11-09, on Search Console: *"fix the site map and
database to the extent that we can without making it worse for our users."*
22,493 pages sat "Discovered, currently not indexed" and 454 "Crawled", and
13,116 of 40,601 film pages had no synopsis over 200 characters, no cast and no
reviews, while 33,667 items carry archive.org subjects no page showed. The
sitemap had no dates at all. Putting the fields in `details/` would have added
about 15 MB across shards the viewer fetches on every Detail. The subjects
include uploaders' keyword lists (2,384 "stock footage" is real; 416 "silent
film streaming" is not), which on a page read as keyword stuffing.

**How to apply**: a field only the film pages need goes in `page-extras/`,
never `details/`. A new subject filter rule gets a case in
`test_share_pages.py`. Never date the sitemap from the deploy or catalog
time. Search Console's 404 and redirect rows are hidden titles and merged ids
by design (WEB-DESIGN §3.2a); start a validation only on a row a change fixed.

## 182 — On the iPhone Duo a push lands in the stack on screen, and sidebar places exist only while there is a sidebar
*Date: 2026-11-10*

`Router.push` appends to `Router.stackTab`, the newest `NavigationStack` that
reported itself on screen (`tracksStack`), and only falls back to the selected
tab. `RootView` adds the sidebar places only when the width is regular AND
iOS 27's `isTabViewSidebarAvailable` is true; when the places go away, a selected
place hands its stack to the tab that holds it. Detail's hero takes at most 55%
of the measured height, and Clip Studio's timeline keeps its span and moment
when its width changes. Rules: iOS-DESIGN §2.8.

**Why**: the owner, 2026-11-10: *"I saw that the collections do not open
correctly."* On the open Duo in landscape the tabs move into a vertical strip
that shows every tab regardless of `defaultVisibility`, so Collections sat in
the "…" overflow. The overflow shows a tab without selecting it, so a tapped
collection was pushed onto Home's hidden stack. Found by tapping it on the
device (`DuoAuditUITests`), after a launch door had opened the same collection
fine: a door selects the tab, and a person does not. The same strip put Films
and TV beside Browse, and Surprise vanished because Home hid it on "regular
width" rather than on "there is a sidebar". Bsky Dreams' Duo work supplied the
other rules: measure the container, keep a person's place across the fold,
capture the display that is on.

**How to apply**: a new tab or place carries `tracksStack`. UI that is hidden
"because the sidebar has it" keys on `router.showsSidebarPlaces`. A size class
is not a height: anything sized for an iPad's height reads the measured height.
Test the Duo by tapping, not only by doors; a door can reach a state a person
cannot, and miss one a person can.

## 183 — A layout that changes with width keeps its controls: one AnyLayout, never ViewThatFits around a menu
*Date: 2026-11-12*

Detail's regular-width header (`DetailView_iOS.regularHeader`) is one
`AnyLayout` that switches between an `HStackLayout` and a `VStackLayout` over
the same hero and text column, chosen from the ScrollView's measured width:
two columns when the hero plus a 360pt text column fit. It replaced a
`ViewThatFits` whose two alternatives each built their own action buttons.

**Why**: the owner, 2026-11-11: *"very often when I press the more button
within the individual item detail page, the interface element closes before I
can select anything."* On the open Duo the vertical strip collapses and expands
as the page scrolls, so the content width moves between 867 and 951pt. Since
1.47.40 capped the hero at 55% of the height, two columns needed 948pt, right
between the two, and the header flipped as the strip moved. `ViewThatFits`'s
alternatives are separate views, so each flip destroyed the More button and
SwiftUI dismissed the menu it anchored. It could not reproduce on the iPhone 12
(compact width takes the other branch), and it did not exist before 1.47.40
(the fixed 460pt hero never fit two columns on the Duo).

**How to apply**: never put a `Menu`, `Picker`, text field or anything with
open state inside `ViewThatFits`; a width-dependent arrangement is one
`AnyLayout` over shared children. A threshold that sits between two widths a
screen really moves through is a defect: pick it so the common widths land
firmly on one side. `DuoAuditUITests.test_07`/`test_09` hold the menu open for
4 seconds at several moments after Detail appears.

## 184 — Every renewal the law allows is read: a 1964-77 work's renewal counts whenever it was registered
*Date: 2026-11-13*

`corroborate_copyright.renewal_in` accepts a Copyright Office renewal of a work
from 1964 to 1977 registered at any time from its 27th year on
(`renewal_fits`); a work from before 1964 keeps the 27-to-29-year window. A
record titled for a season or volume ("Monty Python's flying circus.  Ser. 1,
ep. 1-13") is matched as its series (`_SEASON_TAIL`, after punctuation only).
`RULE` is 3, so every title checked under the old rule is asked again.

**Why**: the owner, 2026-11-13: *"You should look at more recent renewals. I
can't think of a reason for not looking at all of the renewals."* A viewer had
found Monty Python's Flying Circus (1969) on screen; Python (Monty) Pictures
registered its four renewals in 2006, 37 years on, and Decision 177's window
threw them away. From 1964 renewal is automatic (the Copyright Renewal Act of
1992) and registering it is optional at any point in the second term, so a
late record is the work's own. Before 1964 the renewal had to be filed in the
28th year: a later record under that title can only be another work, so that
window stays. Every renewal is of a pre-1978 work (later works have no renewal
term), which is what keeps an open window from catching a remake. Measured
before shipping: 0 of 10 public-domain canon titles matched (Night of the
Living Dead, The Last Man on Earth, Manos, Spider Baby...).

**How to apply**: never narrow a renewal window to what is common; bound it by
what the law makes possible. A wrong late match goes in
`copyright_evidence_overrides.json`. Test: `test_copyright_evidence.py`, seen
failing on the old rule.

## 185 — The viewer arranges channels and makes one from a playlist; every sync writer carries both, and an audio nudge never moves the player's clock
*Date: 2026-11-21*

A viewer's channel order is one synced record of guide ids (`drama`,
`user-<id>`): `ChannelArrangement` on Apple and its own CloudKit record
`channelOrder` (`[{ids, at}]`, seconds), `channelOrder {ids, at}` (ms) at the
top of the Drive blob, newest `at` wins. Channels it names come first in its
order; the rest follow where they stood; numbers stay with their channels. A
user channel may carry `playlistID`: it plays that playlist's first 300 stored
titles, minus series cards and titles with no file, IN ORDER, on
`ChannelScheduler.loop`, one clock from 2026-01-01 UTC. Audio Sync (±2 s, 0.1 s
steps, this title only) shifts only what is drawn or heard, never the player's
position: on tvOS the sound track's `tfdt` in the on-device remux, on Android a
`ForwardingRenderer` that hands the video renderer position + offset.

**Why**: a viewer, John Howard, 2026-11-17: *"People will want their favorite
channels grouped nearby"*, his own playlists *"as series programs for my custom
channels"*, and a 1971 Hee Haw tape whose sound drifts from the picture. The
owner, 2026-11-21, approved all three, the last *"with native tools ... a power
user feature"*. No player here has an audio-offset API. Offsetting Media3's
audio-sink clock (the obvious route) would have moved the scrubber, saved
progress and the Watch Together room clock and frozen on every step back;
shifting tvOS's video `tfdt` instead would have moved the scrubber and
captions. The playlist rule had three versions (Apple uncapped with series
cards, Android uncapped, the web with series cards), and any difference puts
one platform's clock off the others'.

**How to apply**: any code that writes channels or the order to a sync store
carries `playlistID` and `channelOrder` (Decision 170's lesson: a writer that
rebuilds an entry from the fields it knows erases the rest on every other
device). A change to which titles a playlist channel plays is made on every
platform at once. An audio offset never touches the position the player
reports. iOS and macOS have no Audio Sync: they play through the paced proxy
to keep the system's generated captions (Decision 147), and the remux would
lose them; that trade is the owner's. Roku has no user channels and no audio
delay. Tests: `test_web_channel_order.mjs`, `ChannelArrangementTest`,
`PlaylistChannelLoopTest`, `AudioSyncTest`, `test_fragmenter_audio_offset.swift`,
`test_audio_sync_offset.swift`; iPhone `AuditUITests.test_40`/`test_41`.
