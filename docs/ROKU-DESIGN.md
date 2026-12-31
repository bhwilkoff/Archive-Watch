# ROKU-DESIGN.md — the binding design doc for Archive Watch on Roku

**This document is binding.** Before proposing any new Roku view, sheet, row,
dialog or overlay, quote the rule here that justifies it. If no rule fits, the
proposal needs a NEW rule added here first, and a reason. That is the
`binding-design-doc-discipline` contract, the same one `docs/TV-DESIGN.md` and
`docs/tvOS-DESIGN.md` operate under.

Written from `docs/research/roku-design.md` (design) and
`docs/research/roku-platform.md` (engineering). Where this doc and the research
disagree, this doc wins; where this doc is silent, the research is guidance, not
licence.

The owner's instruction this serves: *"each platform should have a design that
works specifically for it and all of the design should take cues from the system
interface and other first-party apps on the platform."* This is therefore a
**Roku-native** design. `docs/TV-DESIGN.md` governs Android TV and web TV and is
NOT inherited here except where a rule is explicitly restated below.

---

## 1. First principles

**1.1 Differentiate on content, never on interface.** Roku's own guidance
discourages visual uniqueness through unconventional navigation. This is the
sharpest cultural break from tvOS, where a distinctive shell is expected. On
Roku, looking native IS the design goal, and our identity comes from the films,
the curation and the copy.

**1.2 One screen, one purpose.** Roku's rule. A screen that answers two
questions is two screens.

**1.3 Blank space is essential.** Roku states this explicitly, and it is the one
place our house density rule needs translating rather than porting. Our rule is
that density comes from REMOVING chrome, not adding decoration — that survives
unchanged. What changes is the target: a Roku screen sits noticeably airier than
the Android TV build. Remove the chrome, then spend the reclaimed pixels on air
rather than on more tiles.

**1.4 Everything critical is reachable with the d-pad, OK, Back and Home
alone.** No hidden gesture, no discovered menu, is ever the only route to a
feature. `*` may be the BEST route to a verb; it may never be the ONLY route to
a feature the viewer needs.

**1.5 The shelves are ours; the recommendation engine is not.** Restated from
`TV-DESIGN §1.4`. Every row says where its ranking comes from. Roku's Continue
Watching and Save List are compatible with this rule because they carry the
viewer's OWN state, never a model's opinion about them.

**1.6 Respond within 250 ms.** A certification number and a design constraint: a
shelf that re-queries or re-decodes on every focus move fails it on entry-level
hardware.

---

## 2. Information architecture

**2.1 The shell is a LEFT rail, never top tabs.** `ButtonBar` with
`alignment="left"`, `autoHide=true`, `overlay=true`. Roku's own 2026 home screen
is a condensed left icon rail, and the two large publishers who moved Roku
sidebars to top tabs — Plex and Pluto — drew sustained user complaints that it
costs more button presses on a d-pad. Top tabs are forbidden here.

**2.2 Seven rail surfaces, and no more:** Home · Movies · TV · Channels ·
Collections · Search · Library. An eighth requires an amendment to this section.

**2.3 Settings is NOT a surface.** It lives behind `*` on Home, per Roku's
stated best practice that settings "do not belong in primary UI such as the Home
screen of your app." This is a deliberate divergence from every other Archive
Watch platform and is recorded as such in §10.1.

**2.4 Surprise is an ACTION, not a surface.** It is the first tile of the first
Home row, an entry in the `*` dialog, and the Play/Pause shortcut target when
nothing else is featured. Roku's rail is short and its currency is surfaces; a
verb does not earn one.

**2.5 Depth is at most 2, and the panel is how we keep it there.** Rail →
surface → item. Where another platform would push a third screen, Roku shows a
right-hand panel beside the list (`GridPanel`). Series → season → episode is the
one permitted exception, and only because the season list is a panel, not a push.

**2.6 Back is sacred and it EXITS from Home.** Back returns to the previous
screen or state. From our Home it shows exactly one "Exit Archive Watch?"
confirmation and leaves to Roku Home. Never trap it. Never make Back mean
"go to our Home" from our Home.

---

## 3. The remote

**3.1 The contract, and it is not negotiable:**

| Button | On a UI screen | During playback |
|---|---|---|
| d-pad | Move focus | Left/right scrubs; up reveals our HUD |
| OK | Activate the focused item | Reveal the HUD |
| Back | Previous screen; from Home, exit | Exit playback to the referring screen |
| `*` | Options for the focused item | **Reserved by Roku.** Ours only while our HUD overlays the video |
| Instant Replay | — | Rewind **15 s** |
| Play/Pause | Play the featured item **without moving focus** | Toggle |
| Rew / FF | **Page** through grids and rows | Speed increments |

**3.2 `*` on a focused item opens that item's verbs.** Add to Favorites, Add to
Playlist, Play from start, Resume, Mark watched, More Like This, Share, Open on
archive.org, and Remove where the row is a Library row. This is where Android TV
puts a long-press and tvOS puts a context menu; a Roku remote has neither.

**3.3 `*` on Home with nothing item-specific focused opens Settings + About.**

**3.4 Rew/FF paging is required on any grid that can exceed one screen.** With
25,000 titles it is the difference between usable and not.

**3.5 Text entry is the last resort, and the keyboard is the platform's.**
`DynamicMiniKeyboard`, which brings voice entry for free. Search always offers
no-typing doors (§6.4).

---

## 4. Canvas, grid and safe area

**4.1 Design at 1920×1080.** Roku autoscales FHD→HD at exactly 2/3.

**4.2 EVERY dimension is divisible by 3.** Position, width, height, gutter, type
size, focus step. Two-thirds of a multiple of three is an integer; anything else
lands on fractional pixels at 720p. No other platform we ship has this rule, and
it is the one most likely to be forgotten.

**4.3 Two insets, and they are different.**
- **Action-safe, 96 × 54** — every interactive element, focus ring at rest, row
  title and poster caption. Identical to `TV-DESIGN §4.2` and to Roku's own
  action-safe offset.
- **Title-safe, 192 × 108** — any block of prose the viewer is meant to READ: a
  synopsis, an empty-state explanation, the TMDb notice, settings body copy.
  This is new against every other Archive Watch platform and it is Roku's rule.

**4.4 Content column is 1728 px** and begins at y = **169** (Overhang 115 +
inset 54).

**4.5 A focus ring may bleed 9 px** toward the screen edge. Nothing else may
cross the action-safe line except full-bleed artwork.

**4.6 Poster geometry.** Resting and focused sizes are STATED, never derived
from a scale factor:

| Use | Resting | Focused | Gutter |
|---|---|---|---|
| Home shelf poster | 224 × 336 | 248 × 360 | 24 |
| Browse grid poster | 192 × 288 | 210 × 315 | 24 |

(§13 amendment: the shelf poster came down from 264 × 396 so two rows sit
under the hero; the CELL (posterFW/FH) stays 24 px larger than the drawn tile
because the caption is anchored at the cell height — see ROKU-PARITY lesson 67.)
| 16:9 shelf item | 384 × 216 | 420 × 237 | 24 |

**4.7 Never reshape the art.** Decision 097 binds here without amendment: a hero
renders the image at its OWN aspect over an ambient wash of itself. Our catalog
is 2:3 for most sources and arbitrary landscape for Commons, Archive and
Wikidata stills.

---

## 5. Type, colour and focus

**5.1 Six levels, all divisible by 3. A seventh is refused.**

| Level | FHD | HD | Weight | Use |
|---|---|---|---|---|
| Marquee | 66 | 44 | Bold | Hero title, Detail title |
| Screen | 45 | 30 | Bold | Overhang title, screen headings |
| Row | 33 | 22 | Bold | Shelf titles, buttons |
| Body | 27 | 18 | Regular | Synopsis, settings rows |
| Item | 27 | 18 | Medium | Poster captions, list titles |
| Meta | 24 | 16 | Regular | Year · runtime · category · counters |

The floor is 24. Body and Item share a size and differ by weight — the "three
weights × two sizes" discipline on a ten-foot canvas.

**5.2 Superseded by §13.1:** Fraunces and Inter are bundled, and a Roku control that
draws its own words (`Button`) is given them.

**5.3 Colour. The `CLAUDE.md` split is binding and uncrossed: brand for chrome,
semantic for content meaning.**

| Token | Value | Use |
|---|---|---|
| Canvas | `#0B0B0C` | The ground. Dark-first; no light mode |
| Surface | `#16161A` | Overhang, rail, panels, dialogs |
| Marquee orange | `#FF5C35` | Focus ring, footprint, Play, trick bar, selected rail item, progress |
| Text primary | `#EBEBEB` | Titles, body |
| Text secondary | `#9A9AA0` | Meta, disabled |
| Category accents | per `CLAUDE.md` | **Content meaning only** — category tiles, the Detail category chip, a row's accent spine. Never a focus ring, never a button |

**5.3b No channel may exceed 235.** Roku requires broadcast-safe graphics:
pure white fails certification outright, and so does any fill at 255. Text
primary is therefore `#EBEBEB`, not `#F2F2F2`, and the marquee orange used in
FILLS on Roku is **`#EB5531`**, the broadcast-safe rendering of `#FF5C35`.
`#FF5C35` remains the brand value everywhere else and is what the palette in
`CLAUDE.md` still means; this is a Roku output rule, not a new brand colour.

**5.4 Accent blue `#0047FF` is not used on Roku.** It is a web link colour;
Roku has no links, and at ten feet on a dark ground it fails contrast — the same
finding that produced the iOS dark variant. Where web would use it, Roku uses
marquee orange for interactive and text-secondary for informational.

**5.5 Focus is a ring, a size step and a reveal — never a shadow, a tilt or a
scale transform.** At least two of the three are present at all times:
1. the resting/focused size pair of §4.6;
2. a 9-patch focus bitmap, 3 px, blended to `#FF5C35`, drawn ON TOP so it reads
   against a bright poster;
3. the item's caption appears only on focus.

**5.6 The footprint is required.** When a row or grid loses focus, leave a
dimmed ring at the last position. This is a Roku affordance with no tvOS or
Android TV equivalent, it is how a viewer finds their place after a trip to the
rail, and it is what lets the rail auto-hide without disorienting anyone.

**5.7 Use the Overhang's `(*)` indicator** on every screen where Options are
available. It is the platform's own "there are options here" affordance and the
cheapest way to look native.

---

## 6. The screens

**6.1 Home** is a hero row over shelves. Full-bleed hero art at its own aspect,
Marquee title, a Meta line, a focused Play button and Details. Play/Pause
anywhere on Home plays the hero without moving focus. Rows below are the shared
shelf set in the shared order: Continue Watching first when non-empty, then
curated and dynamic shelves, Top Rated, Hidden Gems, community shelves, director
shelves, Public Domain Day, then category tiles, and **decade tiles last** —
matching every other platform. Each row shows its title and, on focus, the
platform row counter. Shelf subtitles from `featured.json` render at Meta.

**6.1a** **New to Archive Watch** (`new-arrivals`, owner 2026-09-25: "Yes, all platforms"): the films the catalog GAINED in the last 45 days, from each item's `addedAt` stamp. Membership is computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050) and gated by the MARQUEE's evidence bar rather than the shelf rule (`new_arrival_rights_ok` = `hero_safe`; owner 2026-10-14, *"often items that are not fully vetted"*: the newest titles have had the least time in the audits, and studio features on `presumed_pd` and wrong-match years were reaching the row), plus professional art and plays. Only the stamp counts: an item with no `addedAt` is not new. It is the SECOND featured shelf in the canonical order, after `popular-features`, and it obeys this platform's shelf floor: a quiet month has no row, never an apology. Roku orders featured shelves by `featured.json` FILE order, so the entry sits after `popular-features` there too.

**6.1b** **An Hour or Less** (`hour-or-less`, 2026-09-26, from the Orphaned Films research, adapted): feature films (not documentaries, which have their own shelf) whose upload runs 40–60 minutes — the B-westerns, second features and programmers this catalog is rich in (about 1,200 titles). A plain rule over `runtimeSeconds` and `contentType`, computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050), gated like every shelf; no model picks it and no copy is written for it (CLAUDE.md). "Under 90 minutes" was measured and refused: 8,093 of 11,006 features already run under 90, so it would describe the catalog rather than help someone choose. It sits after `wikidata-pd` in the canonical order. Roku orders featured shelves by `featured.json` FILE order; the entry follows `wikidata-pd` there.

**6.1c** **Browse filters by length** (2026-09-26; a filter of §6.3's panel since 2026-12-17): *Any length · Under 60 minutes · 60 to 90 minutes · Over 90 minutes* — over index column 17.

**6.1d** **"Something wrong with this film?"** in Detail's More panel (2026-09-26): the share card shows the pre-filled GitHub issue form as a QR code (`scanOnly`: the address is for the camera, never printed cut off). Only the film id and where it was seen; nothing is sent until the viewer submits it on their phone.

**6.1e** **Tonight** (2026-09-26, WEB-DESIGN §4.1c): the index's `tonight` {date: id} for the device's LOCAL date leads the hero, its kind line reading TONIGHT; the rest of the pool rotates as before. The pipeline only picks films with a backdrop, since the Roku hero is built on one. No `tonight`, or no entry for today, and the hero is exactly what it was.

**6.2 Home gates on `hasProfessionalArtwork`** (Decision 097). A shelf that
cannot field seven professional posters (one full row) hides rather than padding
itself with frame grabs. This does NOT apply to the viewer's own Favorites. No
title appears twice on Home, and a shelf takes its twenty from the films no
shelf above it has shown, as tvOS's does, so an overlap costs it films and not
the row.

**6.3 Browse** is a grid under two pills on one focusable row, **Filters** and
**Sort** (2026-12-17; TV-DESIGN §4.6g, the panel every television app has). Filters
opens the right-hand panel beside the films, which stay in view: Type, Genre,
Decade, Length, Theme and Studio with their values. Select opens one's list in
place, Back returns, Back again closes. Every filter combines with every other; a
list offers only values that give titles, with the count; the films change at
once; Clear all appears once anything is set. The line under the heading names
what is set, and says "Looking…" when an answer is slow. TV Shows
browses series cards, never loose episodes (Decision 036). Its Type list adds Specials.
A grid holds 280 films and asks for the next as focus nears the end. Top Rated sorts on
the index's `ratingRank100` (column 19, Decision 171), with unrated titles at
the tail as in the apps; an older index keeps the 1,000-vote floor.
A to Z files a title at its first word, past quotation marks and The, A or An, with
numbers and other alphabets after Z both ways (iOS-DESIGN §4.2d, every platform).

**6.4 Search** is the platform keyboard on the left, results on the right,
updating incrementally. **Below an empty query it shows browse doors** —
Categories, Decades, Collections, Surprise — because a viewer who never touches
the keyboard must still be able to leave with a film. **One Filters pill stands over
the results** and opens the panel Movies and TV have (`Filters.brs`, 2026-12-17); its
lists count this search's own matches. The order is every platform's (tvOS-DESIGN
§3.3b): a show stands before the loose clips named after it.

**6.5 Detail** is art, title, "Also known as" when the canonical title differs
(Decision 100), a meta line, a capped synopsis, then a horizontal button row with
**Play auto-focused** and labelled with the runtime or "Resume · 21m left". Then
Cast, More Like This, and the collection it belongs to. The category chip is the
only semantic colour on the screen. The full synopsis is reachable through `*`.

**6.6 Player.** The `Video` node owns the transport; we recolour the trick bar
and change nothing structural (Decision 037, which Roku enforces anyway). OK
reveals a non-interactive HUD carrying title and description. Instant Replay
rewinds 15 s. Captions are configured through Roku's Options dialog with its four
required states, fed by our published captions — **note that side-loaded WebVTT is not confirmed
to work on Roku and SRT may be required**; measure on the device before claiming
subtitles work. Our own in-player options — speed,
subtitle track, autoplay — live in an up-revealed HUD row, because `*` belongs to
Roku during full-screen playback.

**6.6b The resilient stream loader does not exist here, and cannot.** The
`Video` node's HTTP client lives in firmware: BrightScript cannot intercept it,
issue its own ranges, proxy it, or even observe it. Decisions 021, 031 and 034
have NO Roku equivalent — this was investigated at the owner's request before
building on top of it, and the answer is not "partially", it is "not at all".
What remains is coarse and must all be used: pin redirects with
`StreamStickyHttpRedirects`, tolerate transient errors with `ignoreStreamErrors`,
and run our own position-stagnation watchdog that re-issues play at the last
known position. Every recovery is a visible cold re-buffer, and the viewer will
see it. This regression is recorded in PARITY rather than hidden.

**6.6c A film that will not play** (tvOS-DESIGN §8.0, Decision 194; 2026-12-17). The
player asks for another copy of the same film at the same place, up to four, with
nothing said; only when none plays does the page it returns to say so, where Play is
the way to try again. It lives in `PlayerScreen`, the one place every playback passes
through. In a Watch Together room the host's copy stands (Decision 143).

**6.7 Channels** uses the platform EPG: channel rows, programmes sized by
duration, a now-line, join-in-progress, commercial breaks woven. **The content
source is the published schedule, `channel-schedule.json`** (amended
2026-09-27): one UTC timeline per channel, built by
`tools/build_channel_schedule.py` and played by every platform, so a viewer on
any screen finds the same program on the same channel at the same minute. The
owner: *"Move forward with a single clock. If you need a time zone to organize
around, you can choose UTC, but all times should show as their local times when
they look at channels. This should only be to sync all titles to the same
time."* So every second in `Sched.brs` is UTC epoch seconds, and local time is
applied only where a clock is printed (`clockLabel`). The 6 AM local broadcast
day and the on-device FNV-1a/SplitMix shuffle are retired; `channel-pools.json`
is read only for commercials. With no schedule there is
no guide: the screen says it could not load, and OK or the next visit asks again — never a local
stand-in, which would put this Roku on a different program from every other
screen. The viewer's own channels are queries, not schedules, and are
unchanged. The layout is the platform's. The Now/Next view
is the degradation path for low-end hardware, not a reduced grid we invent.
Presets ship first; creating a channel needs text entry and is deferred with a
recorded reason.

**6.8 Collections** is a list with a right-hand panel describing the focused
collection, updating as focus moves. OK enters it as a grid.

**6.9 Library** is Continue Watching, Favorites, Playlists and History — and it
is **capacity-bounded**, see §7.2. It has no Clips tab; creation tools are never
on a TV.

**6.10 Settings and About** is the right-hand panel behind `*`, on the same rows as
every other list (§14.13) with each setting's value at the right: hide watched, autoplay,
commercial breaks, clear Continue Watching. No mature-content switch, because the index
this platform reads carries no mature titles (Decision 105). Then the **verbatim TMDb
notice** (Decision 007), source credits, **Donate to the Internet Archive**
(Decision 010) as a QR, and the version.

**6.11 Every list, grid, shelf and dialog defines four states beyond the happy
path** — loading, empty, error, offline (`universal-feature-states`). On Roku the
first-run loading state is a DESIGNED screen, not a spinner, because there is no
bundled catalog to paint from (§7.1).
**While the catalog cannot be fetched every page says one line, `AWUnreachable()`
(2026-12-17)**, under its own heading; Home asks again by itself and a waiting page fills
when it answers. Library says it too, never "Nothing here yet" while the viewer has saved
films it cannot name. A film or a show that could not be fetched says so; "may have been
removed" is only for one the catalog does not hold. A line says "try again" only where
something does. `selftest:offline` / `selftest:online` is the harness's network switch.

---

## 7. The platform's hard limits, and what they mean for design

**7.0 Home must render within 20 seconds on a Roku Express**, the weakest
device certification tests. Our own measurement on a Streaming Stick 4K is a
1.06 s download and a 364 ms parse of the 6.2 MB index, so the web data plane is
comfortable HERE; it is not proven on an Express. If the Channel Store becomes
the goal, the answer is a small hydrated `roku/home.json` for the first paint
with the existing detail shards behind it — not a rewrite.

**7.1 The package is capped at 4 MB, so there is no bundled catalog.** Decision
053's "first paint from the cached catalog" has no Roku equivalent on first
launch. Design an honest, branded loading state that says what is happening. Do
not fake an instant paint.

**7.2 Persistent storage is a 32 KB registry**, and `cachefs:` is evictable at
any time so it is not storage at all. Thirty-two kilobytes is roughly 800–1,000
saved ids across favorites, playlists and progress with a compact encoding. Design response: publish progress
to Roku's own Continue Watching so it lives in Roku's cloud and syncs across the
viewer's devices, cap Favorites at a stated number, and render a real "Library is
full" state with a Remove affordance. Silent truncation is forbidden.

**7.3 There is no durable storage for media, so Downloads is `n/a`** — the same
reasoning as tvOS in Decision 099, for the same reason.

**7.3a A channel left open refreshes itself.** Closing the channel always starts it
afresh, but one left open behind a television that is off keeps the Home and guide it
had. After six hours everything is fetched again, the moment someone is back: Roku's
screen saver stops the channel's clock, so a late tick is the sign they were away
(`onAge`). Never over a playing film; Home keeps the row the viewer was in.

**7.4 A screensaver is prohibited** in a streaming app. Our cover-art idle mode
cannot ship inside this channel.

**7.5 Deep links have two meanings and must not be conflated.** A link from
voice or from Roku's Continue Watching row must begin **playback immediately** —
it may not land on a details screen. A link from browse or search lands on
Detail.

**7.6 A node the firmware lacks is a state, never a halt.** OS 9.1 has neither
`StandardKeyboardDialog` nor `StandardMessageDialog`: `CreateObject` answers
invalid, and writing a field to that halted the channel at "New playlist…"
(Roku 2 XD, 2026-11-04). Ask `CreateObject`, never the firmware's version, and
go through `openEntry` / `showRoomProblem`, which fall back to `EntryPanel`. It
uses `MiniKeyboard`, the node Search already ships through certification, and
never `KeyboardDialog`, which 4.12's static analysis flags.

**7.7 OS 9.1 stretches a 9-patch as a flat bitmap**, so a pill comes out a lens. On
the legacy tier (`AWIsLegacy`) a Browse or Search chip lights its own slice pill,
the one Detail draws, and a `LabelList` takes a PNG at its exact row size with its
text centered. Every such branch is behind that test, so a modern Roku is unchanged.

---

## 8. What is deliberately not built, and why

| Verb | Why |
|---|---|
| Cover-art screensaver | Prohibited in a streaming app |
| Clip Studio / Creation Studio | Never on a TV (Decisions 033/042) |
| Downloads / offline | No durable storage (§7.3) |
| Hosting a Watch Together room | Rooms serve a live stream, and hosting is the Mac (SHAREPLAY §11.13) |
| Cast / AirPlay send | Roku is a receiver; sending is meaningless |
| Picture-in-Picture | Not a Roku app affordance |
| Background media controls | A video app pauses on switch-away |
| Sign-in / cross-ecosystem sync | **Blocked by Roku policy, not by plumbing.** Certification prohibits off-device sign-in, which is structurally what Google's limited-input device flow is — the one route that would have reached Drive App Data. CloudKit is doubly out. Roku's own Continue Watching gives cross-device progress without an account of ours, and that is the whole answer here |

---

### §8a Watch Together — JOIN a room (2026-09-24)

The line above said "Watch Together — Apple-only framework". That was true of
SharePlay and stopped being true of Watch Together when rooms shipped on the
Worker (SHAREPLAY §11): a room is plain HTTPS polling, which a Roku does as
well as anything. So a Roku JOINS; it never hosts.

- **Where**: Library ▸ Options ▸ *Join a Watch Together room…* — the same place
  Android TV puts it (§11.9), and the one options panel that is not about the
  focused film.
- **How**: `openEntry` (`StandardKeyboardDialog`, or §7.6's `EntryPanel`), the
  code normalized by the shared
  alphabet rule (§8.34), the room read ONCE off the render thread, then that
  film starts AT THE ROOM'S POSITION through the same DetailTask every id-play
  uses, and `PlayerScreen.roomCode` follows.
- **What is said**: only failures (not a code / no such room / cannot reach it
  / a film this Roku cannot play) in a `StandardMessageDialog`, and "The host
  ended the room." as the player's notice. Nothing while in step.
- **Coarser than the others, by platform limit**: a Roku `Video` has no
  playback-rate control, so there is no 3% nudge — inside a second it is left
  alone, beyond it is seeked.

## 9. The ship gate — "does this read like an Android app on a Roku?"

Any of these fails the gate:

- a top tab bar, or Settings in the navigation;
- a focused card that lifts and shadows instead of ringing;
- a scrubber we drew;
- a long-press where `*` belongs;
- no `(*)` indicator in the Overhang;
- a Back that goes to our Home from our Home;
- text entry that is not the platform voice keyboard;
- any dimension not divisible by 3;
- prose starting at the action-safe inset instead of the title-safe inset.

---

## 10. Divergences from the house rules, recorded

**10.1 Settings leaves the navigation** (§2.3) and **Surprise is demoted to an
action** (§2.4). `TV-DESIGN §2` says the IA is inherited and not a local
decision. The exception is granted here because Roku states the opposite rule
for settings, and because Roku's rail is a scarcer surface than a sidebar. This
divergence is Roku-only and does not amend `TV-DESIGN`.

**10.2 The platform row counter is kept** even though `tvOS-DESIGN §1.8` bans
raw counts in our own voice. On Roku the counter is platform chrome that a
viewer already reads as chrome, not as us talking.

**10.3 Our density rule is translated, not ported** (§1.3).

**10.4 Accent blue is dropped** (§5.4).

---

## 11. Open, and needing the owner rather than a rule

1. **Trick-play thumbnails.** Roku certification requires them for every title
   over fifteen minutes. Nothing in the catalog has one, and generating them
   across ~25,000 films is a real pipeline programme. It does not block
   sideloading. It may decide whether the Channel Store is worth it.
2. **A separate Archive Watch screensaver app** is permitted where an in-channel
   screensaver is not. On-brand, a second listing, unpaid work.
3. **How large should the Library cap be**, given §7.2 — a stated number with an
   honest full-state, or lean harder on Roku's own Save List?
4. **Should Surprise get a rail icon anyway?** Roku convention says no. The
   product says it is one of the best things about it.

---

## 12. Operational warnings

**12.1 Back up the `genkey` signing password AND one signed `.pkg`** the way the
Android upload keystore is backed up. There is no documented recovery from
losing both, and changing the key **wipes every user's registry** — which is
their favorites and their watch progress.

**12.2 ECP defaults to Limited on Roku OS 14.1 and later.** `/keypress` then
returns 403 while `/launch` and `/query/device-info` keep answering, so a
reachability check passes with every input silently rejected. No API can change
it; it gates the endpoints that would. The path is Settings → System → Advanced
system settings → Control by mobile apps → Network access.


---

## Amendments from device work (tick 9)

### §2.1a — The rail COLLAPSES; content is laid out against the collapsed width

The rail is **84 px** by default and expands to **288 px only while it holds
focus**, drawn OVER the content rather than pushing it. Content is laid out
against 84 px and never moves.

Collapsed, each surface is a 42x6 bar; the current one carries marquee orange.
That gives position — which of seven you are on — with no label to read and no
icon asset to invent, and it is legible at ten feet because it is the only
coloured thing in an 84 px column.

**Why**: a permanent 216 px rail spends 11% of a 1920 px screen on navigation
the viewer is not using, on every shelf and every grid. Measured on the glass:
the same Home row shows **6 posters collapsed where it showed 4**. Expanding
over the content rather than beside it is what keeps this cheap — a rail that
pushed 26,000 posters sideways on every focus change would be the most
expensive animation in the app.

**The trap**: the selection pill must shrink WITH the rail. Left at its
expanded width it painted a 264 px highlight across the collapsed column and
over the hero title beside it — invisible in code, obvious in a screenshot.

### §6.6a — The player draws NO transport of its own

Superseded: §6.6's custom HUD carrying title and description. Roku's `Video`
node draws its own transport overlay on OK — title, progress, trick play — and
measured on the device it rendered "The Clairvoyant" and a clock straight over
ours. Drawing a second one is not our design; it is a duplicate of something
the platform already does better. OK is no longer consumed by the player.

What remains is the one thing the system cannot say: that this film HAS
subtitles which the viewer's own device setting is suppressing. One line, at
the bottom, clear of the system overlay, only when there is something to say.

### §6.6b — Captions are the DEVICE's setting, and we never override it

Roku owns closed captions globally (`roDeviceInfo.GetCaptionsMode()` →
`On` / `Off` / `Instant replay`). An app must not override that. Measured on
this device the mode is **"Instant replay"**, which is why a correctly
side-loaded track legitimately draws nothing during normal playback.

Also measured, and better than Roku's own documentation implies: the `Video`
node **accepts our published WebVTT directly** via `SubtitleUrl` — one track,
offered and auto-selected (`eng:1:English`). No SRT conversion is needed.

### §4.2a — Chrome never composites over a playing film

The rail, the overhang, the brand mark and the clock are all hidden during
playback, and the player is full-bleed at `[0, 0]` rather than inset by the
rail. This is Decision 103's rule arriving on a fourth platform: chrome that is
right for browsing is never right over a picture.


### §2.1b — The collapsed rail carries ICONS, not bars

Amends §2.1a. The first collapsed rail drew a 42x6 bar per surface, which
carries POSITION — which of eight you are on — and not IDENTITY. Identity is
the whole point of a collapsed rail: it has to answer "which one is Search"
without expanding, or the viewer expands it every time and the collapse saved
nothing.

Eight single-colour 48x48 PNGs under `images/nav/`, tinted through `blendColor`
so one asset serves the dim, selected and focused states. The icon does NOT
disappear when the rail expands — the label appears BESIDE it — because a rail
whose glyphs vanish on expand reads as two different navigations.


### §5.4a — The selection ring goes around the ART, not the CELL

A shelf cell is always 2:3. The artwork often is not — a 16:9 still or a wide
lobby card fitted into that cell leaves broad empty margins, and a ring drawn
at cell size then encloses mostly nothing. The owner's words were "much bigger
than the poster", which is precisely what it was.

The tile therefore draws its own ring, sized from `Poster.bitmapWidth` /
`bitmapHeight` once the art has loaded, and the LIST is told to draw none. Two
traps, both found on the glass:

* A list with no `focusBitmapUri` does not draw nothing — it falls back to its
  own grey box at cell size. Silencing it needs an explicitly transparent
  9-patch (`focus_none.9.png`).
* A `.9.png` only has its guide border stripped when a LIST consumes it as
  `focusBitmapUri`. Assigned to a plain `Poster` the guide pixels are part of
  the picture, which is why the first hand-drawn ring rendered as a pale block.
  Four `Rectangle` nodes are exact and cheaper.

### §5.2a — A tile shows a title card until its own art arrives

A `RowList` RECYCLES its item components, and a `Poster` keeps the previous
bitmap until the new one finishes loading. A rebound tile therefore showed the
WRONG film's poster under the right film's caption — worse than showing no
poster. Clearing the uri first makes the typographic card the thing on screen
until the real art lands, and the card hides on `loadStatus = "ready"` (it is
declared after the Poster, so it draws over it if left visible).

### §4.4a — The hero is a picture, and the chrome sits over it

Superseded: a 792px image floating top-right of an otherwise empty band, which
read as a placeholder rather than a marquee. The hero is now full-bleed for its
whole 480px: a real landscape backdrop fills it, a poster-only item gets a
zoomed dimmed copy of itself as the surface plus the fitted poster at right
(Decision 097 — a poster is never cropped). Roku has no gradient node, so the
left-to-right fade is four stacked rectangles; at ten feet the steps do not
read.

The Overhang moved AFTER the content in the child order and became a scrim
rather than a solid bar. Chrome belongs above content, and an opaque bar would
slice the top off the picture.

An item with no art of its own leaves the previous picture up. Blanking the
marquee because the viewer moved onto a poster-less title looks like a
failure; holding the last image looks like a marquee.


### §4.4b — There is no persistent overhang

Superseded: §4.4's 115px brand bar with a clock and a "(*)" indicator. All
three were permanent elements telling the viewer nothing they did not already
know, and the owner's question — "what is the (*) in the top right corner?" —
is the whole argument against it. Roku's own channels carry no persistent title
bar, every surface already names itself in its heading, and removing it returns
115px to the hero. `*` remains the options key; it is a platform-wide
convention and does not need a badge to announce it.

### §5.2b — Every tile carries its title

Superseded: a caption shown only under the FOCUSED tile. That left a shelf of
unlabelled pictures, which is not how any other platform in this project
presents a shelf. The title is always on; the META line (year, type) stays
focus-only, because six of those per row is noise. The caption is pinned to
the UNFOCUSED poster height so it does not jump as focus travels — a row of
titles that dances while you scroll is worse than no titles.

### §4.4c — The hero ROTATES

Superseded: a hero that followed the focused tile. It changed the marquee on
every key press, and a poster-less title blanked the whole band. It now
rotates through the backdrop pool on a 9-second timer, which is what a hero is
on every other platform in this project.


---

### §6.9 — An ephemeral lineup answers Up with its three verbs (2026-09-14)

Party Play and channels play films the viewer did not choose, and on this
channel the player consumed no key at all but Instant Replay — a Party could
not be given sound, could not name what it was showing, and could not keep it.
**Up** in the player of an ephemeral lineup opens the same `OptionsList` every
`*` panel uses, headed by the FILM'S NAME (the answer to "what is this?" is
the panel's whole reason; a row would ellipsize it), with **Play with Sound /
Mute**, **Open Title**, **Remember This Film**, **Back to the
film**. Up, not `*`: Roku reserves `*` during playback for the device's own
captions setting (§6.6b), and Up is the key Google TV uses for its player
options. Only an ephemeral lineup takes Up — a chosen film has Detail behind
Back and needs none of this. A channel's program offers it too (2026-12-23;
its queue carries ids now), and a commercial does not: an advert is no title.

The panel also says **what is on** (a viewer, 2026-11-14): the film's synopsis
and its source (Decision 124) under the heading, above the verbs. It arrives
after the panel opens, from the record Detail reads; a film with none shows the
heading and the verbs alone.

*Remember* writes the film as WATCHED (`awSetProgress(id, dur, dur)`): Roku's
Library has no history row, and its record of what was seen is the Watched
row, derived from a completed progress entry; a completed entry can never
reach Continue Watching. The confirmation is the HUD's own line, four seconds,
no dialog over the film. Three defects found while proving it on the glass,
each fixed: Detail judged "Resume · Nm left" against the catalog's listed
runtime rather than the file's (any finished film shorter than its listing
read as resumable); `requestUserItems` never resolved the Watched ids, so a
watched film absent from Home's shelves could not be drawn in Library; and a
service query issued before the catalog task started was lost (Library opened
by deep link sat on "Nothing here yet" under a header counting its rows), then
a repaint that turned an empty Library into rows left focus on the Group.

### §6.4a — Search reads strings, not rows (2026-11-04)

The rule is the web's (watch.js): every term in the folded title, blob or director,
commercials left out unless asked for, ordered by `AWSearchRank`, which is
`searchRank`. Search draws the first 300, or 96 on the legacy tier; past that the
status says "More than 300 titles match", because the exact count cost 2-3 s on a
Roku 2 XD and nobody acts on it.
A row-by-row scan took 7-14 s there: a firmware call costs ~30 us, and it made three
per row. `CatalogService` therefore builds the folded text once, in idle time after
the index loads, as short strings, and a query is native `Instr` over them. The
row-by-row rule stays in `runQuery` for a filtered or commercial query. It is also
the check: any change here is compared with it on the device. Never use `roRegex`
on the whole text; it reads 200 KB/s on that box.

### §6.9b — A playlist plays (2026-11-04)

iOS-DESIGN 4.3b binds here. A Roku playlist is a Library row, so its head is the
row's own first tiles: **Play** (one playable title) and **Shuffle** (two), in the
language of Home's `browse:` tiles, ids `listplay:<id>` and `listshuffle:<id>`. A
series card stays in the row and is left out of the lineup and the count. In a
playlist row `*` no longer offers "Play all in this row", and on these two tiles
no "Remove this film"; Favorites and Watched keep Play all.

It runs on the id lineup Play all already used (`startIDLineup`), which advances
before the Autoplay setting is read, stops at the end of the list, and bookmarks
each title under its own id. Nothing new is stored: the start comes from
`awFirstUnwatched` over the progress rows.

Previous and Next are **Up** and **Down**, the only pair the `Video` node leaves
free. The HUD line says "3 of 12" as each title starts, and the title in Roku's
own transport carries it too, so OK always answers. The first title of a run adds
"Up and Down move through the list". That is the one exception to §13.8, on
§6.9's ground: a verb with nothing drawn for it cannot be found by looking.

A title that will not play is passed in the direction of travel, so Previous
keeps going back. Pressing past a dead title at either end leaves the film
playing where it is; a film the player itself refused going back returns to the
one the viewer left. The `Video` node reports `finished` straight after `error`,
and that second report is ignored: read as an ending it skipped the next good
title too, in every queue on the channel.

Once watched stays watched (2026-11-04). A progress row carries a `w` on its
duration once it has reached 95%, so leaving a rewatch early keeps its place AND
its Watched mark; the title can then sit in both Watched and Continue Watching.
Only **Mark as not watched** takes it back. **Start from the beginning** moves
the bookmark and leaves the mark.

A playlist is arranged and kept where it is seen, as iOS-DESIGN §4.3a asks: `*` on
a film offers **Move this film earlier / later** and Remove; on any part of the
row **Rename this playlist…** and **Delete this playlist…**, always confirmed.

## 13. The design upgrade (2026-09-04) — from functional to designed

**Binding.** The owner, after the channel reached functional parity: "Everything
still looks incredibly boxy and rudimentary and not as if a professional
designer actually put it together." This section is the answer, researched
against Roku's own principles ("celebrate artwork", "blank space is essential",
"one explicit primary action", "the UI is invisible"), the tvOS ramp and hero
(`docs/tvos-playbook.md` §4, §9), and the two apps this one should stand
beside — Mubi for warmth and the size of its imagery, and the Criterion Channel
as the cautionary case of an institutional grey screen with a dead corner.
Every rule below amends the section it names; §1–§12 otherwise stand.

**13.1 Typography is real, and it is the house typography.** Amends §5.1/§5.2.
The six levels were six named system fonts at whatever size Roku chose, so a
hero title, a row title and a caption were three sizes of one sans — that was
most of "rudimentary". Fraunces (the serif every other Archive Watch surface
leads with) and Inter are bundled as Latin subsets, 516 KB for six faces.

| Level | Face | Size | Use |
|---|---|---|---|
| Marquee | Fraunces Display Black | 66 | Hero title |
| Title | Fraunces Display Black | 57 | Detail / series title |
| Screen | Fraunces Display SemiBold | 45 | Screen headings |
| Row | Inter SemiBold | 33 | Shelf titles, buttons |
| Body | Inter Regular | 27 | Synopsis, prose |
| Item | Inter Medium | 27 | Captions, list rows |
| Meta | Inter Regular | 24 | Year · runtime · counters |

Two VOICES on existing sizes, not new levels: the **eyebrow** (Meta, Inter
SemiBold, caps, tracked with hair spaces because `Label` has no tracking) and
the **tagline** (Body, Fraunces Text Italic). Every size still divides by 3.

**13.2 A category is a word, never a slug.** `feature-film` was printed as
`FEATURE-FILM` on the hero and the Detail chip. `KindLabel()` is the one
place a contentType becomes a label, and nothing prints a slug.

**13.3 Focus is a light ring with a soft edge, and there is only ever ONE.**
Amends §5.5/§5.6. Orange marked focus everywhere, so it marked nothing — and
on Series and Channels two orange rectangles were lit at once. Focus is now a
3 px near-white (`#EBEBEB`) rounded ring with a 12 px soft glow; the
footprint is the same ring at 35% with no glow, and a list that is not the
active zone shows the footprint, never the ring. Marquee orange is reserved
for Play, progress, the selected rail item and the trick bar — meaning, not
attention. Tiles draw the ring from corner and edge slices
(`images/slices/ring_*`), because a `.9.png` on a plain `Poster` keeps its
guide pixels; lists take the real 9-patch (`ring_focus.9.png`).

**13.4 Corners.** Every poster, still, tile plate and button is rounded at
9 px. Roku's `Poster` has no radius, so posters take four canvas-coloured
corner overlays (`slices/corner_*`), and plates and buttons are built from
end-cap slices. A hard-edged rectangle in this channel is a bug.

**13.5 Buttons are pills; there are at most three, and one is primary.** A
button is a 60 px pill: resting = 11% white on the canvas, focused = solid
`#EBEBEB` with canvas-dark type, the primary (Play) = marquee orange with
light type when focused and outlined when not. Never a flat rectangle plate.

**13.6 No tinted-box backgrounds on rows or cards.** Restates the house
density rule for this platform: separation comes from spacing and type, not
from a `#16161A` slab behind every row. The surface colour is for the rail,
panels and dialogs — the chrome — not for content.

**13.7 Detail and Series are scenes, not forms.** Amends §6.5. Backdrop
full-bleed across the top 60% with the §13.3 gradient; the poster inset
lower-left over the seam at its own aspect (Decision 097); title in Fraunces
to the right of the poster with eyebrow above and meta below; the pill row at
the seam with Play focused; synopsis at the title-safe inset below; then
cast, More Like This. A film with no backdrop gets its own POSTER as an
ambient wash at 0.6 behind the copy (the Apple TV app's treatment for
poster-only titles) — measured on the glass against a flat accent field, the
ambient read as a designed page and the field read as a missing image. The
HERO keeps the accent field, because a hero is a rotation and a missing
picture there is one of twelve. A film whose only art is LANDSCAPE is a
still, not a poster: no inset, the copy takes the column.

**13.8 Nothing on screen tells the viewer how to navigate.** "Press OK on a
channel to tune in", "Press Right past the keyboard", "OK to open · Left /
Right for more" — all removed. A status line states a result ("300 titles
match 'noir'"); the layout carries the rest.

**13.9 No engineering talks on a consumer surface.** "121 bytes of 32 KB
used" is gone from Library. The §7.2 budget surfaces as a designed
nearly-full / full state with a Remove affordance, not as a counter.

**13.10 Rhythm.** Amends §4.6 for Browse: the 8-column grid left 126 px of
dead space between rows. Rows sit on a 24 px gutter both ways; captions ride
INSIDE the cell reserve, and the reserve is exactly caption + gutter.

**13.10a A focus bitmap that is opaque draws UNDER the text.** Roku's
`drawFocusFeedbackOnTop` was true on the option lists; with the light pill
it hid the focused row's own label. Rings go on top, fills go underneath.

**13.11 The ship gate gains four lines** (amends §9): a raw slug on screen; a
second lit focus ring; a hard-edged poster; an instruction sentence.

## 14. Amendments from the owner's feedback (2026-09-05)

**Binding.** The owner used build 18 and returned twenty defects
(`docs/ROKU-FEEDBACK-LEDGER.md`). Each rule below amends the section it
names; everything else stands.

**14.1 (amends §6.3) A chip opens a PICKER, never cycles.** The rule
already said "a chip opens a dialog"; cycling in place was the wrong
reading of it. Select on a chip opens the options panel ON the current
value; the pill states the value chosen. Applies to Browse and Search.

**14.1b (2026-12-17, amends §13.7) A show leads with Play**, the one action every app's
show page has (tvOS-DESIGN §3.4b, `findNext`), then Favorite and More. Its copy stands at
the top of the page, over the picture's darkened side, so the seasons and four episodes
are on screen with it. Seasons and episodes draw their own focus at their own size; a
show with one season has no season list.

**14.2 (amends §6.5 / §13.7) More Like This is a shelf, and the page
scrolls.** The Detail is one Group. Down from the pill row slides it up so
the "More like this" row label sits at the heading line and the poster row
under it, exactly as the tvOS detail page scrolls; Up returns. The row is
the same PosterTile shelf Home draws. A synopsis the page had to cut is read
from More → "Read the full synopsis" (§13.12's reading block) — Down is never
a stop on the description.

**14.3 (amends §6.8) Collections is a grid of curated CARDS.** Two columns
of 852×324 cards: a three-poster montage under the §13.3 gradient, an
accent rule, the count (index column 20, every member), the title in the display face, the blurb. A card opens the
collection as the Browse grid under its own name, with the same Filters and Sort
(2026-12-17).

**14.3a (2026-12-17) Cartoon Mode is every app's** (tvOS-DESIGN §9.2): one orange Play
All, then a row for each character and theme from the shared lists, with the shared
children's rule: nothing frightening and no health or sex-education film, which
archive.org types as animation too. Play All is a lineup of films like Party Play, with
sound: it writes no bookmark, Up opens its options, and Back returns to the page.

**14.4a (2026-12-17, amends §14.4) Surprise is places and picks.** The places
(Public Domain Day, Party Play, Cartoon Mode, Cover Art Wall) are pills, as on
Android TV; the nine random picks are cards, three rows of three, in their
category's color, with no written line under them.

**14.4b Public Domain Day** (iOS-DESIGN's page, every app) is Browse narrowed to one
class: a pill with the year opens the list of years, newest to 1923, with counts,
and the line under the heading is `PublicDomainDay.sentence`. Only titles that may be
recommended. Home's row ends in See All and stands first under Continue Watching from
December 26 to January 8. No Remind Me: a television has no notifications.

**14.4 (amends §6.12) Twelve doors, all on screen.** Four rows of three;
a door below the fold is not a door. Random Film is a FEATURE; Random TV
Series opens a show, never a loose episode. Party Play is an ephemeral,
muted lineup: it writes no bookmark and Back returns to the doors.

**14.5 (amends §2.6) Back returns to the PLACE, not the top.** Every
surface keeps its focus while hidden; Back into Home restores the row and
tile; a grid opened from a door, a tile or a card returns to that door,
tile or card; a series opened from a grid returns to the grid. Choosing
Home from the rail is the one path to the top.

**14.6 (amends §5.2b) A grid tile carries the title card too.** Every
tile type draws the designed accent-rule-and-name card until its art
arrives, and keeps it when the art never does. Home, the hero, random
picks, More Like This and collection cards require professional art;
Browse and Search may show a frame cover, never a blank plate.

**14.7 (amends §13.1) The meta line sits under the caption's rendered
height**, never under the three-line reserve — pinned to the reserve it
floated 100 px below a one-line title.

**14.8 (amends §6.7) Channels is a proportional guide grid** (tvOS-DESIGN §9.1b since
2026-12-17). A ruler across a three-hour window (NOW in marquee, then half-hour ticks),
one row per channel with its name cell on its accent, blocks whose width is their
minutes, a now-line, join-in-progress. What is focused is named above the ruler: the
title, then its channel, times and year. No block changes size or takes a color: the
program on now is the lighter fill with a thin bar of its channel's accent. A block
carries its title in two lines, one where a word would break, none in a sliver.
Up/Down land on what is on the air at the same time in the next row; Right past the
last block pages the window ninety minutes. The rail cell or the block on now tunes
in; a later block opens its page.

**14.9 (amends §6.5) The Detail page carries archive.org's viewers.** Below
More Like This: the stats line (rating, views, favorites) and the reviews
as cards — stars and title, the body capped at six lines, a byline; Select
opens a long one. Third zone down the scrolling page; Up returns to the
shelf.

**14.10 (amends §8) The QR code is built here.** "Watch this on another
device" draws a card with a QR code (our own encoder, `QR.brs`), the film's
title and the URL — the sheet every other platform draws. A URL stated as a
sentence is not a share affordance at ten feet.

**14.11 (amends §4.4a) The hero copy is anchored from the bottom.** The meta
line keeps its place above the page dots; a two-line title grows upward from
it, and the eyebrow rides above the title. Nothing on the hero may overlap
whatever the title's length.

**14.12 (amends §8.3) Mature content: the same rule as every app, applied
upstream.** The apps hide mature titles behind a default-off setting; this
platform reads the web index, which is built by dropping exactly what that
setting hides (Decision 105 — one predicate, imported, never copied). There
is no toggle here because nothing mature reaches the device to turn on; a
switch that reveals nothing is a dead control.

**14.13 (amends §13.5 / §6.9) An options row is a 60 px pill with its label
inset, drawn by `OptionRow`, not a `LabelList` row.** The owner on the Roku 2
XD, 2026-09-17: *"a strange circle selection that doesn't actually highlight
the option"* — and, after a first fix, *"I still don't think this selection
area looks well designed."* Two faults, one cause: a `LabelList` sizes its
focus bitmap to the whole row and draws the text flush against it, and Roku
OS 9.1 stretches a 9-patch there as a plain bitmap, so the 62 px pill came out
as a lens with its curved ends over the first letter. The panel rows are now a
`MarkupList` of `OptionRow`: a pre-rendered 822×60 pill (`Poster`, loaded
synchronously — 3 KB) that lights on focus, the label in Inter Medium 27 inset
30 px from the end cap and centred in the pill, rows on a 24 px gutter. The
same pill as the Play / Save / More buttons (§13.5), so the panel and the page
it opens over agree. Verified on the XD (Detail More, Party Play Up) and the
Streaming Stick 4K. The Browse/Search chips are `Button` nodes and keep their
9-patch; if they show the lens on the legacy tier they take the same treatment.

**14.14 (2026-12-31, amends §4.4, §5.2b, §5.3, §5.4a, §13.1) What the channel's own
pictures showed, read at full size.**
- **One left edge.** Home's hero copy, its rows, and every page's heading start 42 px
  from the rail. Home had 192 for the copy and 96 for the rows.
- **Art of another shape stands on its caption.** It is drawn whole (§4.7), on the
  bottom edge of its cell, so a landscape still is next to its own title and a row of
  mixed shapes shares a floor. Episode stills start on their box's left edge.
  `AWSeatArt` is the one place this is done.
- **A row's name stands 12 px clear of its posters.**
- **A title is text primary at rest and in focus**, in grids as on shelves. The ring and
  the size say what is focused.
- **A lit row stands at the top of its grid**, as on a shelf, so its titles are on
  screen (§4.3). Movies, Search, and Collections used to light a row that ran off it.
- **Home's first shelf shows the top of every shape** while the hero is up. The band is
  744 tall; the picture in it is still drawn 880 tall and cut by the same amount.
- **The meta line over a picture is text primary.** Text secondary on a mid-gray wall
  was about 3:1.
- **A length of time reads "1h 50m left", never "110m left"**, as the Apple and Android apps say it.
- **The keyboard is still the platform's (§3.5); its focus fills the key.** Roku's own
  focus picture stood over the field and the keys beside it. The Roku 2 keeps Roku's (§7.7).
