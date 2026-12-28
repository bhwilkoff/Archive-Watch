# Archive Watch — Non-Apple TV Design (BINDING)

**Binding.** Every view, row, overlay, key handler, or focus behavior in the
**Android TV / Google TV / Fire TV** build and the **web-TV (webOS · Tizen ·
VIDAA · aggregator)** build must trace to a rule here. When something feels
wrong, **fix this document first, then fix the feature.** Commits cite the rule,
e.g. "per TV-DESIGN §3.2."

Division of labor:
- **This doc** = the binding contract for the two *non-Apple* 10-foot builds.
- **`docs/tvOS-DESIGN.md`** = the binding contract for Apple TV. **This doc
  inherits its information architecture wholesale** (§2 below) — Archive Watch is
  one product, and the IA is not re-litigated per platform.
- **`docs/tvos-playbook.md`** = Apple-specific mechanics. Its *principles*
  (ten-foot type, focus does the work, dark-first) transfer; its *APIs* do not.
- **`docs/TV-PLATFORM-EXPANSION.md`** = platform viability, fees, submission.
- **`docs/TV-PLATFORM-BACKLOG.md`** = the ordered work list.
- **`DECISIONS.md` 047** = why this expansion exists and why two builds, not six.

---

## §1 — Principles (the why)

**1.1 One product, five remotes.** A TV build is not a port of the phone app and
not a reskin of the Apple TV app. It is the same product expressed in the native
idiom of its platform — Material focus on Android TV, DOM focus on web-TV. The
*verb* is identical (PARITY.md rule); the *idiom* is local.

**1.2 Focus does the work.** Inherited from tvOS-DESIGN §1.2. The focused element
is the chrome; everything around it stays quiet. Density comes from removing
chrome, not adding decoration. On a 10-foot screen this is not taste — an
unfocusable or ambiguously-focused element is *unusable*, and it fails Google's
TV-DP and LG's/Samsung's function tests outright.

**1.3 D-pad reachability is agency, not a checkbox.** CLAUDE.md's "Why we build"
asks whether a design invites the user to engage more fully. On a TV, the remote
*is* the entire vocabulary of engagement. Any function reachable only by pointer,
gesture, or text entry is a function that platform's users do not have. This is
the learning-orientation gate expressed as an engineering rule.

**1.4 No opaque "for you" feed.** Every TV platform offers a home-screen
recommendation surface (Google TV channels, Roku Continue Watching, Fire TV
integration). We may publish to them, but **what we publish is our own editorial
shelves and the user's own Continue Watching** — never a model's opinion the user
cannot inspect. Archive Watch exposes the structure of the catalog (categories,
decades, collections, community signals) so a viewer learns how the archive is
organized. A black-box row teaches nothing. *(Learning-orientation guardrail 1.)*

**1.4a** **New to Archive Watch** (`new-arrivals`, owner 2026-09-25: "Yes, all platforms"): the films the catalog GAINED in the last 45 days, from each item's `addedAt` stamp. Membership is computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050) and gated by the MARQUEE's evidence bar rather than the shelf rule (`new_arrival_rights_ok` = `hero_safe`; owner 2026-10-14, *"often items that are not fully vetted"*: the newest titles have had the least time in the audits, and studio features on `presumed_pd` and wrong-match years were reaching the row), plus professional art and plays. Only the stamp counts: an item with no `addedAt` is not new. It is the SECOND featured shelf in the canonical order, after `popular-features`, and it obeys this platform's shelf floor: a quiet month has no row, never an apology. It passes 1.4 because it is inspectable: the row is exactly "what arrived", ranked by nothing a viewer cannot see.

**1.4b** **An Hour or Less** (`hour-or-less`, 2026-09-26, from the Orphaned Films research, adapted): feature films (not documentaries, which have their own shelf) whose upload runs 40–60 minutes — the B-westerns, second features and programmers this catalog is rich in (about 1,200 titles). A plain rule over `runtimeSeconds` and `contentType`, computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050), gated like every shelf; no model picks it and no copy is written for it (CLAUDE.md). "Under 90 minutes" was measured and refused: 8,093 of 11,006 features already run under 90, so it would describe the catalog rather than help someone choose. It sits after `wikidata-pd` in the canonical order.

**1.4c** **Tonight** (2026-09-26): Android TV and Google TV lead the hero with the day's film from `tonight.json`, KindEyebrow reading TONIGHT in the film's accent; see ANDROID-DESIGN §4.1c.

**1.5 No lean-back-only degraded build.** It is tempting to ship TV as "hero +
autoplay + nothing else." Browse, Search, Favorites, Playlists, Channels and
Surprise are what make the catalog explorable rather than consumable. A TV build
that drops the participatory surfaces is a *smaller product*, not a simpler one.
Deferrals are allowed and must be recorded as deliberate-defer cells in
PARITY.md with a reason. *(Learning-orientation guardrail 2.)*

**1.6 Lean-back, then lean-in.** Inherited from tvOS-DESIGN §1.1. Every surface
must work as pure browse but should offer one door to curiosity — a synopsis, a
cast connection, a "part of this collection" link. *(Learning-orientation
guardrail 3.)*

**1.7 Back is sacred.** Back never gets swallowed. On Android TV, Back from the
root returns to the launcher (TV-DB). On webOS, Back is keyCode **461**; on
Tizen it is the `tizenhwkey` event — both must navigate back, and exit from the
root. Intercepting Back is a certification failure on all three.

**1.8 Highest quality, faithfully presented.** Inherited from tvOS-DESIGN §1.6.
Progressive H.264 MP4 over HTTPS plays natively on every one of these platforms —
no DRM, no transcode, no bitrate ceiling (Decision 021).

---

## §2 — Information architecture (inherited, not re-derived)

The top-level surfaces are **exactly** those of `docs/tvOS-DESIGN.md §2`: Home,
Movies, TV, Channels, Collections, Search, Surprise, Library, Settings. Adding,
removing, or renaming a top-level surface on a TV build is a change to
tvOS-DESIGN, not a local decision.

**Android TV's rail, as built** (2026-09-29): Home, Browse (Movies and TV are
its scopes), Channels, Search, Library, Collections, Surprise, Settings.
Cartoons and Party Play open from Surprise (tvOS-DESIGN §2.2a), never the rail.

**Depth ≤ 2 from any root** (tvOS-DESIGN §1.4) binds here too and binds *harder*:
a third push on a D-pad is a maze. Tab → row/grid → detail. A would-be third
level becomes a scope, an overlay, or a different root.

**Per-platform launch scope.** A platform may ship a subset, in this order, and
must record the rest as deliberate-defer in PARITY.md:

| Wave | Surfaces | Rationale |
|---|---|---|
| **v1 (required to ship)** | Home · Movies · TV · Search · Detail · Player · Library · Settings | The spine. Below this it is not Archive Watch. |
| **v1.1** | Channels · Surprise · Collections | The participatory surfaces (§1.5). Defer only for a launch date, never permanently. |
| **v2** | Cartoon Mode · Playlists · platform home-screen integration | Depth. |

**Never on a TV build:** Clip Studio and Creation Studio (Decisions 033 / 042 —
creation requires text entry and direct manipulation; a remote has neither).

---

## §3 — The focus contract (binding)

This is the section that separates a TV app from a resized app. It binds both
builds; §6 and §7 give the per-platform mechanics.

**3.1 Something is always focused.** There is no state in which the user presses
a direction key and nothing is highlighted. On view entry, focus is claimed
imperatively — never left to a default. (This is the same lesson as the Apple
build's initial-focus rule; it is universal to focus engines.)

**3.1a Focus is claimed until it is given.** `FocusRequester.claim()` is the one
way to ask. The no-argument `requestFocus()` returns nothing, so "it did not
throw" passed for success and a page could open with focus on the wrong control.

**3.2 Focus is visible from ten feet.** The focused item is distinguished by
**at least two** of: scale (1.06–1.10×), a border/ring, and an elevation/shadow
lift. Color alone is never sufficient — it fails for color-blind viewers and
washes out on a bright living-room panel. The unfocused state carries no
competing decoration.

**3.3 Focus never leaves the screen.** Focusing an item scrolls it into view with
its row header and neighbors visible. A focused element under an overscan margin
or behind a sticky header is a bug.

**3.4 No focus traps and no dead ends.** From every focusable element there is a
path back to the root by pressing Back and a path to a neighbor in at least one
direction. Rows wrap or stop deliberately; they never strand.

**3.5 Directional intent is preserved.** Up/Down moves between rows, Left/Right
within a row. A grid moves in both axes. Never remap an axis for cleverness — the
mental model is a physical grid.

**3.6 Text entry is the last resort.** On-screen keyboards are slow. Search must
be reachable and usable, but every *browse* path must be complete without typing:
category rows, decade rows, collections, and Surprise exist so that a viewer can
find something without ever opening a keyboard.

---

**3.7 A held Select is a card's second verb, and a question gives focus back.**
Holding Select on a card (Android TV's long press; tvOS's context menu) offers
its one secondary action — Remove from History (owner, 2026-09-29: *"You should
be able to remove items from history if you want."*). The release that ends the
hold never also opens the card. The question that follows (`TvConfirm`) focuses
Cancel, and when it closes focus returns to the grid: the same card on Cancel,
its neighbor on Remove. Left to itself, focus fell to the nav rail (seen on the
Google TV, 2026-09-29).

## §4 — Layout, type, and color (binding)

**4.1 Canvas.** 1920×1080 is the design baseline for both builds. Android TV
scales by density; web-TV uses a fixed 1920×1080 viewport with CSS scaling.

**4.2 Overscan-safe margins.** **5% inset on every edge** (96px horizontal, 54px
vertical at 1080p). Nothing meaningful — text, focus rings at rest, controls —
crosses that line. Full-bleed artwork may, and must be designed to be cropped.

**4.3 Type scale.** Six levels and no seventh; on Android TV they are `TvType`, and
a size is never written as a number (2026-12-16: there were eighteen, and a page
title was 14sp on Library and 44 on Surprise). At 1080p a television is 960dp wide,
so each is twice this in pixels: Hero 36 (a film's own title), Title 28 (a page's),
Heading 20 (a row's or panel's), Body 16, Label 14, Meta 12, which is the 24px floor.
Line height follows the size. Every row on Home, tile rows included, starts on the
§4.2 inset.

**4.4 Dark-first.** The canvas is near-black. Living rooms are dark and a bright
UI is fatiguing at 10 feet. Light mode is not offered on TV.

**4.5 Color follows the shared system.** Brand chrome (`--color-primary`
`#FF5C35`, `--color-accent` `#0047FF`) and the per-category semantic accents are
**exactly** those in CLAUDE.md and Decision 013. The split is binding: never a
brand color for content meaning, never a semantic color for chrome.

**4.5a Three buttons, one look each** (owner, 2026-12-16, the quiet cinematheque;
tvOS-DESIGN §5.3). One **primary** button per page, marquee orange on every page,
never the film's category color (a newsreel's gray Play read as disabled). Every
other text button is **secondary**: a neutral fill, never bare text. A symbol alone
is an **icon** button of one fixed size. A choice that is set carries a checkmark;
focus is the ring, so set and focused are never the same look. On Android TV these
are `TvActionPill` (with or without an icon) and `TvRefineChip`, and nothing else:
there had been two buttons and seven copies of the chip.

**4.7 The Detail background is a scene, never a cropped poster.** The hero box
is ~2.4:1; a true 16:9 backdrop crop-fills it crisply and is the hero. A 2:3
POSTER never renders as a hard background — crop-filled it becomes a pixelated
slice of its middle (the Fire TV report of 2026-08-31 and the Roku Detail fix of
2026-09-04). With no backdrop the poster is decoded tiny and blurred into an
**ambient wash** of the film's own colour (`BackdropImage(soft = true)`: a ~96px
decode whose upscale is the blur on every API, plus a Gaussian blur on 31+),
under a heavier scrim than a backdrop gets, and the poster itself is shown WHOLE
as the fitted inset (Decision 097). The two scrim weights are deliberate: a
backdrop stays vivid, a blur recedes behind the copy.

**4.8 The category eyebrow states the kind once.** Above a hero or Detail title,
the content kind (`kindLabel`: Feature Film, Silent Era, Classic TV, Television,
Ephemera…) sits in its Decision-013 accent as tracked small caps. Because the
eyebrow says it, the meta line below never repeats it: that line carries year,
runtime (Detail), up to two CANONICAL genres (`metaGenres` keeps Title-Case
entries and drops the lowercase TMDb descriptor tags that duplicate them), and
the audience star only past 100 votes. Same table and same rule as tvOS and
Roku §13.7, so the four screens read as one product.

**4.9 A series is a scene, never the phone screen scaled.** `Route.Series` on
Android TV renders `TvSeriesScreen`, the tvOS `SeriesDetailView` in this
platform's Detail idiom: the §4.7 hero (a sharp 16:9 backdrop, or the poster
blurred into an ambient wash with the poster fitted whole at the trailing
edge), one orange Play that names its episode and holds the focus ("Play S1, E1",
"Resume S2, E4", "Next S2, E5"; tvOS-DESIGN §3.4b; the phone has it too, 2026-12-16),
the §4.8 eyebrow ("Classic TV"), a meta line of year range · episode
count ("32 of 431 episodes" when the canonical run is known) · seasons ·
"Aired on <network>", favorite + share for the whole series (favorited under
its `series:<slug>` id so it agrees with tvOS), the full overview (focusable,
never cut), season chips that **select on focus** with no extra press while they fit one row (a press past six:
over wrapped rows, the way down to the episodes crossed the last one and chose it), entered at the
open season, and
episode rows: a 16:9 still or a monogram plate (never the title repeated), the
`S1 · E3` number label, the episode name derived from the archive id when the
title is only the series name, a two-line blurb, and a resume bar. The shared
phone `SeriesDetailScreen` (poster card under a back-arrow app bar) is a phone
surface and does not ship on the ten-foot build.

**4.9a A collection's card shows its films** (2026-12-16, Google TV, Fire TV and Android phone, from the
Apple TV): three of its posters, darkened under the count, the name and two lines of words. Two
columns on a television, one on a phone, one height; ten titles or no card. A grid leaves 14 dp above
its first row, the room a focused poster grows into.

**4.6 Rows over grids at the root.** Home is horizontal rows (the 10-foot idiom).
Grids are for a *chosen* scope — a category, a decade, search results — where the
user has already narrowed and wants density.

**4.6a Browse filters by length** (2026-09-26): *Under 60 minutes · 60 to 90 minutes · Over 90 minutes*, the same bands as every platform (`RuntimeBand`, index column 17 `minutes`). Words, never abbreviations, even at ten feet. On Android TV it is a facet of the panel below; web-TV keeps it as a chip group.

**4.6g Filters are a panel beside the films** (Android TV, Google TV, Fire TV, 2026-12-16; tvOS-DESIGN §5.5 has the research). Google's TV guide has no filter guidance; Apple's recommends a split view for exactly this, and it is the only layout counted that keeps the films in view. `TvFilterPanel` lists Type, Genre, Decade, Length, Theme and Studio with their values; Select opens a facet's list in place, Back returns to it, Back again closes the panel. Every facet combines with every other (`CatalogFacets.where`), a list offers only values that give results with their counts, the films change at once, and Clear all appears once anything is set. Sort opens the same panel at its own list. On Search it takes the keyboard's place, and its lists count the search's own matches. TV Shows is a Type, and offers Genre and Decade only. Up from any poster in the first row reaches the header (`exitUpTo`): Compose's own search picks the nav rail, which is nearer.

**4.6b Scenes** (2026-09-26, WEB-DESIGN §4.4e): Android TV / Google TV Detail shows a **Scenes** row before More Like This — archive.org's own frames of the copy that will play (`ArchiveVersions.scenes`), 4:3 cards with the shared `tvFocusable` ring, each labeled with its time; Select opens the player at that second (`PlaySpec.startPositionMs`, which beats resume). Seen on the Google TV dongle (The General: 0:54, 8:54, 17:54, 26:54). Roku keeps its BIF trick-play and gets no row.

**4.6c Channels are on ONE clock** (2026-09-27, ORPHANED-FILMS #2). Owner: *"Move forward with a single clock. If you need a time zone to organize around, you can choose UTC, but all times should show as their local times when they look at channels. This should only be to sync all titles to the same time."* Every preset channel on Android TV, Google TV, Fire TV and web-TV plays the pipeline's published timeline (`channel-schedule.json`, `tools/build_channel_schedule.py`): the same program at the same instant for every viewer, drawn with the viewer's own zone and 12/24-hour setting. No television computes a preset schedule of its own — the old 6 AM local anchor and per-device shuffle are gone for presets; a viewer's own channels keep the local scheduler, since they are theirs alone. No schedule and no cached copy is an error row with Retry, never a guessed guide. Seen on the Google TV dongle 2026-09-27: Drama, Comedy, Crime & Mystery, Thriller and Horror matched the file program for program.

**4.6h The guide names what is focused** (2026-12-16, tvOS-DESIGN §9.1b; Android TV, Google TV, Fire TV): title, channel, times and year over the ruler, neutral blocks that never change size, the program on now lighter with a bar of its channel's color. The guide and its ruler sit on the §4.2 inset. Earlier, Later and Now are the page's buttons, beside Create channel; deleting a channel asks first.

**4.6i A channel with nothing to play stays in the guide** (2026-12-16, every app): its playlist was deleted or emptied. Its row says "Nothing to play"; selecting it asks whether to delete it. Left out, it stayed saved on every device and could not be removed. Surfing skips it. Android TV creates a channel on a page of chips (Playlist, Genre, Type, Decade), named from the choices, with no keyboard (§4.6d); a held Select's menu and the delete question use the television's own buttons, Cancel first.

**4.6d The web-TV guide reads at ten feet and is driven by the remote** (2026-10-03, Samsung submission pass). The program crossing the sticky rail keeps its title and start time beside the rail, wrapping to two lines in the width that shows; a program stepped to with Left/Right lands beside the rail, never under it; the half-hour ruler is caption size. A channel the viewer made is created from two lists — what kind, then which decade, named from the choices — never a keyboard box, and its rail is a stop: Left from the row's first program reaches it, OK asks before deleting. The line that says so shows only when such a channel exists. The guide opens at half an hour before now on every open (a guide rendered while hidden had dropped that scroll one time in three).

**4.6e A remote arranges channels from each channel's options** (2026-11-21, a viewer's requests, owner-approved; tvOS-DESIGN's long-press equivalent). On web-TV every channel's rail is a stop, and OK opens its options: **Move to top**, **Move up**, **Move down**, and **Delete channel** for one the viewer made (asked through the TV confirm sheet). A remote has no drag, so the web's Arrange dialog is hidden on a television. Focus follows the channel to its new row, so a second OK moves it again. The order is the one synced guide order every platform reads (WEB-DESIGN §4.13a). New channel first asks what the channel **Plays** when the viewer has playlists — Titles that match (then kind and decade, as before) or one playlist, which names the channel. The line under the title says the rails are controls ("Select a channel's name to move it.", "... to move or delete it." once the viewer has a channel of their own).

**4.6f A held Select arranges the guide** (Android TV / Google TV / Fire TV, 2026-11-21, tvOS-DESIGN long-press rule). The remote has no drag, so holding Select on any program in a channel's row opens that channel's menu: **Move to top**, **Move up**, **Move down** (each only where it moves something) and, for a channel the viewer made, **Delete channel**. The first item takes focus, and after a move focus follows the channel to its new row. The order is the one every platform shares (ANDROID-DESIGN §4.6e): synced through Drive on Google TV, kept on the device on Fire TV. Create channel offers the viewer's playlists under **Plays**, as on the phone.

**A pasted archive.org link opens what it points at** (2026-09-26): an archive.org or archivewatch.org `details`/`download`/`embed` link typed or pasted into Search returns the film we keep, or the film a merged upload became (`item_aliases`), and otherwise nothing — never a guess. One rule in the shared search query (`CatalogDB.search` / `CatalogDatabase.search`, parser `ArchiveLink` / `archiveIdFromLink`), the same table as the web (WEB-DESIGN §4.3b).

**"Something wrong with this film?"** (2026-09-26, from the Orphaned Films research): a quiet way to report a wrong match, synopsis, a film that will not play, or a rights question. It opens a pre-filled GitHub issue form (`.github/ISSUE_TEMPLATE/film-problem.yml`) carrying only the film id and where it was seen — nothing is sent until the viewer submits it, and it needs no server. Phones, tablets, Mac and web open the form; a television shows it as a QR code for the phone. Never a primary control: a menu item or a closing link.

---

## §5 — Player surfaces (binding)

**5.1 The native transport is the transport.** Per `native-platform-first` and
Decision 037's hard-won lesson: never build a custom scrubber over a platform
player. Android TV uses the Media3 `PlayerView` TV controls; web-TV uses the
platform `<video>` element's controls plus our key handler.

**5.1a Where the film is, always** (2026-12-16). Media3's controller cannot run on Android TV (it takes
the focus, 2026-09), and nothing had replaced it: a viewer paused and skipped with no time and no bar.
While the overlay shows, the foot of the picture says paused or playing, the time so far, a bar and the
length (`TvTransportReadout`), as web-TV's transport does. A readout, never a scrubber. Captions rise
over it. Returning to a film that leaving had paused shows the overlay.

**5.2 Key contract (both builds).** D-pad **center** toggles play/pause; **left/
right** seek (rewind/fast-forward); dedicated media keys (`KEYCODE_MEDIA_PLAY_PAUSE`
on Android; the registered Tizen/webOS media keys) toggle during playback. Back
exits the player to the previous surface, never to the launcher mid-playback.

**5.2a A channel changes channel** (Android TV, 2026-09-29; tvOS-DESIGN §9.1c,
iOS-DESIGN §2.5d). While a channel from the guide plays, D-pad **Up/Down** (and
CH+/CH− where a remote has them) step to the row above or below and join its
program at the current second (`ChannelSurf`, Apple's `GuideChannel.surf`); the
overlay names the channel above the program. Up no longer opens Player Options
there, so a held **Select** opens it (the Android TV long-press), as **Menu**
does everywhere. A channel's options offer no skip and no autoplay: the
programs keep the one clock (Decision 144).
The overlay also says what is on: the program's synopsis under its title, then
the synopsis's source (Decision 124), never the channel's name a second time.

**5.3 Title + description overlay** appears and disappears **with** the transport
controls, per Decision 037. It is non-interactive and never blocks the controls.

**5.4 ⚠️ Video pauses on switch-away; no background media controls.** Android's
TV-NP is explicit: a *video* app must not surface Now Playing / system media
controls and must pause when the user switches out. The phone build's
`media3-session` `MediaSession` (shipped 2026-06-13) **must be gated off on TV.**
This is a rule, not a preference — it is a quality-review failure otherwise.

**5.5 Subtitles side-load, never burn in.** The `captions[]` contract (Decisions
039 / 043) is directly usable: Media3 `SubtitleConfiguration` on Android TV, a
`<track kind="subtitles">` on web-TV. If captions exist they must be
user-selectable — a rule on every platform.

The pipeline already emits WebVTT (`vttURL`) for 404 of 411 SRT sources, so
client-side conversion is a fallback, not the main path.

**⚠️ On web-TV the track MUST be fetched into a same-origin blob.** A
cross-origin `<track>` fails silently, and the usual fix — `crossorigin` on the
media element — is UNAVAILABLE here: archive.org 302s video to a storage node
that sends no CORS header (Decision 029, re-verified), so `crossorigin` on
`<video>` would break PLAYBACK. This bites the PACKAGED apps hardest: a webOS
`.ipk` / Tizen `.wgt` serves the page from a local app origin, so a remote VTT
is always cross-origin. On archivewatch.org the VTT is same-origin, which is
exactly why the bug hid.

**5.6 Playback resilience is per-platform, and it is not optional.** Archive.org
resets idle connections (Decisions 021 / 031 / 034). Android TV inherits the
phone build's Media3 `LoadErrorHandlingPolicy`, and keeps the film ahead on its
storage, because a stick's memory holds only a couple of minutes (Decision 212); web-TV inherits the web viewer's
nudge-reconnect. A platform whose player owns networking and cannot be made
resilient (Roku) must have that regression recorded before work starts.

---

5.6 **An ephemeral lineup's player offers three verbs** (binding, 2026-09-14).
Party Play, a channel tune-in, a marathon: a wall of films the viewer did not
choose. Its player options (D-pad Up on Android TV; Up on Roku) carry, beside
Mute/Unmute: **Open title** — leave the lineup for the film's own Detail, so
it can be favorited, put in a playlist, read about — and **Remember this
film** — write the watch-history record now. An ephemeral lineup also enters
the history AUTOMATICALLY once a title has run 60 seconds (the tvOS rule since
2026-08-15: a full record of everything watched; a channel-surf is not
"watched"), with NO resume position, so Continue Watching never sees it —
the rule that made `persistProgress=false` in the first place still holds.
Why: the owner watched a Party Play film they could not identify, and the
only thing the player offered was to keep watching. tvOS twin: tvOS-DESIGN
§9.3a. Roku twin: ROKU-DESIGN §6.9.

5.7 **Audio Sync is the last item in Player Options** (Android TV, 2026-11-21;
ANDROID-DESIGN §5.4). An "Audio Sync" heading over **Earlier / value / Later**
pills, 100 ms a press, -2.0 s to +2.0 s, + meaning the sound comes later. It
lasts for the title it was set on and is never saved. It is a power-user
control, so it never moves up the panel and never appears outside it.

## §6 — Android TV mechanics (binding where marked)

**6.1 Dependency (binding).** `androidx.tv:tv-material` **only**. `tv-foundation`
and every `TvLazy*` composable were removed once their behavior merged into
`compose-foundation` — use standard `LazyRow` / `LazyColumn` /
`LazyVerticalGrid`. Any code or tutorial using `TvLazy*` is stale.

**6.2 One app, two form factors (binding).** The TV build is the **same
`applicationId` and the same AAB** as the phone build, with
`android.software.leanback` and `android.hardware.touchscreen` both declared
`required="false"`. TV is a form factor of one Play listing, not a second app.
Never fork the app.

**6.3 Manifest contract (binding).** `LEANBACK_LAUNCHER` intent filter (TV-ML);
touchscreen and all TV-absent hardware `required="false"` (TV-MT); 320×180 banner
containing the app name, localized per supported language (TV-LB / TV-BN);
≥160×160 xhdpi icon; landscape without letterboxing (TV-LO).

**6.4 Platform floors (binding).** `minSdk` ≤ 31 (TV-PS — ours is 29). **64-bit +
16 KB page-size compliance across every bundled native library (TV-G6, live since
2026-08-01)** — `sqlite-bundled`, Media3 and Coil must each be verified, not
assumed. AAB is mandatory (TV-G1).

**6.5 Device branching, not device forking.** TV layouts are selected at runtime
by `UiModeManager` type (`UI_MODE_TYPE_TELEVISION`), not by a build flavor. The
data layer, repositories, player engine, and navigation routes are **shared
verbatim** with the phone build — only the composables differ.

**6.6 Fire TV divergence.** Fire OS is the same build with **no GMS**. Our
dependency set is already GMS-free. The standing rule: **anything GMS-dependent —
Cast first and foremost — is excluded from the Fire variant.** Media3 (not the
stale `amzn` ExoPlayer port) is the player, validated on real Fire hardware.

---

## §7 — Web-TV mechanics (binding where marked)

**7.1 Vanilla, no build step (binding).** Inherited from CLAUDE.md and
`docs/WEB-DESIGN.md`. The TV build is the **same** `watch.js` / `watch.css` PWA
plus a TV layer — not a fork, not a framework rewrite. **Norigin Spatial
Navigation and every other React-based focus library are therefore out**; the
focus engine is ~200 lines of our own vanilla JS.

**7.2 The focus engine (binding shape).** A single module owning: a registry of
focusable elements, a spatial "nearest in direction" resolver over
`getBoundingClientRect()`, roving `tabindex`, `scrollIntoView` on focus change,
and one `keydown` listener. Views register and unregister their focusables on
`showView()` — the same lifecycle discipline that already governs
IntersectionObservers (CLAUDE.md).

**7.3 Per-platform shims only (binding).** The differences between webOS, Tizen
and VIDAA are **key codes, lifecycle events, and packaging** — nothing else. Each
lives in a small adapter; no view code may branch on platform.

| Concern | webOS | Tizen |
|---|---|---|
| Back | `keydown` keyCode **461** | `tizenhwkey` event |
| Media keys | standard `keydown` | `tizen.tvinputdevice.registerKey()` first |
| Lifecycle | `webOSLaunch` / `webOSRelaunch` | `visibilitychange` |
| Pointer | Magic Remote cursor — **must coexist** with D-pad focus | none |
| Package | `.ipk` via `ares-package` | signed `.wgt` via `tizen package` |

**7.4 Magic Remote coexistence (binding).** LG's pointer mode is not optional to
support. Hovering moves focus; the D-pad continues to work from wherever the
pointer left focus. Two input models, one focus state.

**7.5 TV breakpoint, not TV fork.** The mobile-first CSS gains a TV media query.
Existing `min-width` discipline (CLAUDE.md) is preserved — the TV layer is
additive.

**7.6 Service-worker discipline.** The TV build ships through the same versioned
SW as the web viewer. Bump the shell version on every TV change, or TVs serve a
stale app for days (`web-platform-patterns`).

---

**7.7 The web-TV player (binding, 2026-10-03).** The owner, starting the
Samsung submission: *"update all features and design to the current state on
other platforms."* The web-TV player had the transport readout and nothing
else a remote could reach — subtitles could not be chosen, the end-of-film
card could not be operated, a muted Party Play could not be unmuted, and
there was no way between channels or episodes. It now carries the verbs the
other TVs carry, in the shape Android TV and Roku already settled on:

| Press | In a film or episode | In a channel |
|---|---|---|
| OK | play / pause | play / pause |
| ◀ ▶ (and REW / FF) | 10 s back / forward | 10 s back / forward |
| **Up** | opens **Player Options** | the channel above, joined at the current second (§5.2a) |
| Down | — | the channel below |
| CH+ / CH− | — | as Up / Down |
| **held OK** (0.6 s) | opens Player Options | opens Player Options |
| ⏭ ⏮ (MediaTrackNext / Previous) | next / previous in the queue | next / previous channel |
| Back | closes Options first, then the player | same |

**Player Options** is one row of full-word buttons over the transport, focus
on the first; ◀ ▶ move along it, OK acts, Down or Back closes it. A button
appears only where it applies, and says its current state:
**Subtitles: Off / English / …** (cycles through the film's tracks; §5.5),
**Speed 1×** (not in a room — a room plays at the host's rate),
**Previous episode / Next episode** (a queue; **Previous / Next** in a
playlist, whose position reads after the duration on the transport, iOS-DESIGN
§4.3b), **Sound on / Sound off** and
**Open title** and **Remember this film** (an ephemeral lineup: Party Play, a
channel, a marathon — §5.6), **Choose copy** (two or more copies; not in a
room or a channel), **Autoplay next: On / Off** (a single film).
A playlist (iOS-DESIGN §4.3b) is a queue: **Previous / Next** without the word
episode, and its place ("3 of 12") above the title in the overlay, which shows
again when a new title starts. On Android TV these are rows of the options
panel, because the remote's D-pad seeks and most remotes have no ⏭ ⏮. The
playlist page leads with Play, then Shuffle, and Play takes the first focus.

**The transport names the film**: its title above the progress bar, with the
synopsis's first lines while paused (§5.3, Decision 037) — never painted over
the picture while it plays.

**The end-of-film card owns the keys while it is up**: the player's OK and
◀ ▶ yield to focus navigation, focus lands on its first film, and "Stop
autoplay" is a button like the others.

This supersedes §5.1's "web-TV uses the platform `<video>` element's
controls": those are Chrome's pointer widgets and were removed on TV in
2026-09 (TIZEN-GLASS-FINDINGS). The transport is a readout, not a scrubber —
the anti-pattern §8 names is a custom SCRUBBER, which this is not.

---

**7.8 Web-TV Detail is a scene (binding, 2026-10-03).** Owner, on the S90C:
*"The individual item view seems not particularly well designed. The cast/crew
seems to go off the right side of the screen and the left side of the screen
seems almost entirely unused."* Measured: the web's 1200px column centred
(360px empty each side), its body track with no minimum, so the cast row blew
it out to 2,620px. The rule, from the `ten-foot-detail-design` skill as Roku
and Android TV already apply it: the page spans the title-safe width; the
poster stands WHOLE on the left beside the film's head (eyebrow, title, meta,
tagline, actions with Play first, synopsis, facts — `.detail-head`); cast,
scenes, More Like This and the reviews are full-width rows below, each
scrolling within itself, so nothing reaches past the safe band. The ambient
wash (`.detail-ambient`) stays the only thing that may crop.

---

## §8 — Anti-patterns (never)

- ❌ Shipping the phone/tablet layout with bigger fonts and calling it a TV app.
- ❌ A focusable element with no visible focus state, or a screen with no initial
  focus.
- ❌ Intercepting Back, or exiting to the launcher from mid-playback.
- ❌ A custom scrubber or custom transport over a platform player (Decision 037).
- ❌ Background media controls / Now Playing on a TV video app (TV-NP, §5.4).
- ❌ `TvLazyRow` and friends (§6.1) — removed from the platform.
- ❌ A React or framework dependency in the web-TV build (§7.1).
- ❌ Any browse path that requires typing (§3.6).
- ❌ An opaque "recommended for you" row (§1.4).
- ❌ Forking the Android app for TV, or forking the web app for TV.

---

## §9 — The three tests (run before any TV surface ships)

1. **The remote test.** Unplug every input but the D-pad. Can you reach and
   operate *every* function of the surface, and get back out? (§1.3, §3.4)
2. **The ten-foot test.** Sit back — or shrink the screenshot to 25%. Can you
   tell what is focused, and read the primary text? (§3.2, §4.3)
3. **The parity test.** Is this verb already defined for another platform in
   PARITY.md? If yes, implement *that verb* in this idiom. If no, it needs an IA
   rule in tvOS-DESIGN §2 first — a TV build never invents a top-level surface.

---

## §10 — Out of scope (deliberate, for the first TV wave)

- **Clip Studio / Creation Studio** — permanently out (§2).
- **Sign-in and cross-device sync** — no CloudKit off Apple; Google Drive App
  Data sync is the Android-family path (Decision 028) and is deferred past the
  first TV wave. TV state is local until then.
- **Platform home-screen integration** — Google TV channels, Fire TV catalog
  integration, Roku Continue Watching. All are v2, all constrained by §1.4.
- **Roku** — a separate funded decision (Decision 047); no code here applies.

## Android TV: which routes are still the phone's (audited 2026-09-13)

`TvAppRoot` renders a TV screen for Detail, Series, Library, Home, Browse,
Search, Party and (since 2026-09-13) SharedList. **Eight routes still render
the PHONE screen**, and four of them are in the nav rail, so they are not
obscure corners:

| Route | In the rail? | Screen |
|---|---|---|
| Collections | yes | ~~`CollectionsScreen`~~ → `TvCollectionsScreen` (2026-09-13) |
| Cartoons | yes | ~~`CartoonScreen`~~ → `TvCartoonScreen` (2026-09-13) |
| Surprise | yes | ~~`SurpriseScreen`~~ → `TvSurpriseScreen` (2026-09-13) |
| Settings | yes | `SettingsScreen` — TV LAYOUT branch (2026-09-13), deliberately not a copy |
| Filtered | no | TV branch (2026-09-13) — sort is CHIPS, not a dropdown |
| Playlist | no | TV branch (2026-09-13) — share now RENDERS, delete now ASKS |
| Collection | no | `GridScaffold` TV branch (2026-09-13) |
| Person | no | `GridScaffold` TV branch (2026-09-13) |

**Measured on the Google TV, not inferred.** A `uiautomator` dump of Surprise
puts film captions at x=32 and out to x=1888, against an overscan-safe band of
96..1824 — so the leftmost and rightmost columns are both inside the 5% a
television cuts. The page chrome is phone chrome too: a Material3 `TopAppBar`
with a small circular back arrow at roughly (20, 30), which is outside the
band on both axes.

The fix is NOT eight bespoke screens. Three of the four rail ones (Collections,
Cartoons, Surprise) are the same shape — a titled page over a grid — so a
shared TV page scaffold carrying the overscan inset, the title block (no eyebrow
since 2026-12-16: "SURPRISE" over "Surprise Me" said it twice)
and the action row is the economical answer, and `TvSharedListScreen` is the
worked example of what that page should look like.

### Driving Android TV from a harness — two notes

`KEYCODE_DPAD_CENTER` does NOT activate a `tvFocusable`; `KEYCODE_ENTER` does.
Focus was demonstrably on the card (uiautomator `focused="true"` with its
bounds) and Center did nothing, which reads exactly like a dead control.

And a focused element is SCALED about its centre, so its reported bounds move
OUTWARD — the leftmost grid card measured x=69 while focused against an
overscan edge of 96. For a card that is harmless: the TEXT inside it is inset
and stays well clear. For a WIDE row it is not (see Settings). When reading a
uiautomator dump, judge the TEXT bounds, never the container's.

### uiautomator cannot see inside a merged Compose node

Measuring Home looked clean at "8 text nodes, 0 outside" — and the hero's
"FEATURE FILM / Yanks Are Coming / 1942" was not among those eight. A focusable
Compose container merges its descendants, so the dump carries ONE node whose
`content-desc` is the joined string and whose bounds are the CONTAINER's. For a
full-bleed hero that box legitimately reaches the screen edges, so neither the
text nor a useful box is available.

Two consequences. Read `content-desc` as well as `text`, or whole surfaces go
unmeasured. And treat a low node count as a warning: the hero is the largest
type on Home, and a measurement that never saw it is not a measurement of Home.

### Every Android TV route measured (2026-09-13)

Deep links now exist for every rail destination AND for Party, so each surface
can be opened deterministically and measured. Final state against the
overscan-safe band (96..1824 x, 54..1026 y at 1920x1080), reading BOTH `text`
and `content-desc`:

| route | result |
|---|---|
| home | clean (the hero is a merged full-bleed node; its text is inset) |
| browse / search / library | clean |
| surprise / collections / cartoons / settings | clean |
| detail / series | clean after the action-row wrap and the poster inset |
| playlist / shared list / filtered / collection | clean |
| party | clean |

The only recurring flags are poster tiles scrolled past the RIGHT edge of a
horizontal LazyRow. That is what a scroller does — the tile is off screen, not
clipped chrome — and it is the reason the right-edge check is read rather than
trusted.
