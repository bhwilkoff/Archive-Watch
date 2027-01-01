# Archive Watch — iOS / iPadOS Design (BINDING)

**Binding.** Every new view, tab, shelf, sheet, grid, route, or toolbar item in
the iPhone/iPad app must trace to a rule in this document. When something feels
overwhelming or inconsistent, **fix this document first, then fix the feature.**
Proposals (and commits) cite the rule they implement, e.g. "per iOS-DESIGN §2.3."

Division of labor with the other docs:
- **This doc** = the *binding contract* for the iOS/iPadOS surface: navigation
  shell, touch idioms, Home composition, player rules, state rules.
- **`docs/tvOS-DESIGN.md`** = the tvOS contract. The two share verbs, never
  idioms (PARITY "same verb, native idiom"). When a rule below inverts a tvOS
  rule, that inversion is deliberate — do not "harmonize" them.
- **`PARITY.md`** = what ships where. Updated in the SAME change set as any
  user-facing feature (§12.4).
- **`DECISIONS.md`** = the why behind non-obvious rules (esp. 013, 017, 021,
  022, 025, 028).

All iOS UI lives in `ArchiveWatch/ArchiveWatch/iOS/*_iOS.swift` inside
`#if os(iOS)` guards, in the same universal target as tvOS. Shared logic
(CatalogDB, ResilientStreamLoader, ChannelScheduler, ContinuousPlayback,
SeriesStore, CloudKitSyncService) is consumed from Core, never duplicated —
the few deliberate iOS copies (SplitMix, Color hex, KidsContent) carry a
"don't let them drift" comment and are unification debt, not a pattern.

---

## §1 — Principles (the why)

1.1 **Same verb, native idiom** (Decision 028). The feature set matches tvOS;
the expression is whatever iOS users already know — tab bar, `.searchable`,
segmented pickers, swipe-to-delete, ShareLink, sheets with detents, pull
navigation. Never port a 10-foot layout to the phone; never invent a custom
control where a native one exists (`native-platform-first`).

1.2 **Touch replaces focus.** There is no focus engine. The tap is the verb;
the tile is the chrome. Density comes from removing decoration, not adding it
(`mobile-first-density-design`). Design for iPhone portrait first (~3 visible
poster tiles per shelf), then let iPad adapt (§2.2, §5.6).

1.3 **One shared data plane** (Decisions 017/028). The phone consumes the same
`catalog.sqlite` (seed → cached → downloaded), the same `featured.json`, the
same `series/*.json`, and the same CloudKit private database as the Apple TV.
No iOS-only catalog reads, hosts, or pipelines.

1.4 **Lean-in companion.** The Apple TV is the lean-back cinematheque; the
phone is where you wander, search, queue, and carry the archive with you.
Pure lean-back idioms (idle screensaver, muted Party wall) do not belong on
the phone (§10).

1.5 **Depth ≤ 2 from any tab root.** Tab → list/grid → detail. A would-be
third push must be a scope (segmented picker, Menu facet), a sheet, or a
different tab. Player and pickers present modally and don't count as pushes.

1.6 **Highest quality, faithfully presented.** Same as tvOS §1.6: never
degrade source quality (Decision 021); never crop or zoom real artwork into a
sliver (the Detail hero fits, never fills, §4.6); never ship a modern poster
on a vintage title.

1.7 **Voice: a programmer's note, never a parser's.** Shelf/section subtitles
follow tvOS-DESIGN §1.8 verbatim — evocative, ≤ ~8 words, no pipeline language
("most downloaded", "items", raw counts as the whole subtitle). Titles stay
plain. Copy lives in `featured.json` / `collection_metadata.json`, not Swift.

---

## §2 — Navigation shell

2.1 **Five content tabs, hard set: Home · Browse · Channels · Search ·
Library.** (Amended 2026-06-10, owner: "Channels should be a top level
navigation and not just a pill on the home page" — Channels graduated from
the Home modes row, which was removed in the same change.) Settings is
intentionally NOT a tab — it lives behind the gear in Home's nav bar,
presented as a sheet (a destination, not a peer of the content verbs). The
tab bar is reserved for content verbs; adding a sixth tab requires amending
this rule first. Search uses `role: .search` so the system places it
natively.

2.2 **One shell, both form factors.** The root is
`TabView(selection:)` + `.tabViewStyle(.sidebarAdaptable)` — bottom tab bar on
iPhone, sidebar on iPad/regular width. Do not add a parallel
`NavigationSplitView` code path; adaptivity comes from the one control. Views
adapt to regular width via `@Environment(\.horizontalSizeClass)` (the Home
hero's width-capped card is the pattern), never via `UIDevice` checks.

2.3 **One destination registry: `withItemDestination()`.** Every tab's
`NavigationStack` applies the single shared registry in `RootView_iOS.swift`
(`Catalog.Item` → Detail, `SeriesRef`, `CollectionRef`, `BrowseFilterRoute`,
`SurpriseRoute`, `PublicDomainRoute`, `ChannelsRoute`, `CartoonRoute`,
`ChannelScheduleRoute`). **A new pushable destination MUST be a `Hashable`
route registered there — never a per-view `navigationDestination`.** This is
what lets Home's tiles, Surprise's actions, and Search results all push the
same screens from any tab.

2.4 **Router owns navigation state.** `Router` (@Observable) holds the
selected tab and one `NavigationPath` per tab. Views navigate via
`router.push(_:)` / `router.openDetail(_:)`, which append to the *active*
tab's path — never construct `NavigationLink(destination:)` to a catalog
screen and never mutate another tab's path directly (Library's in-place
playlist drill-in is the one allowed `NavigationLink`, a value-less local
push).

2.5 **Siri, widgets, and deep links land in the `IntentInbox`** — the intent
or `onOpenURL` drops a `Request`; `RootView` consumes it once foregrounded.
New entry points (intents, widget URLs, `archivewatch://` hosts) extend
`IntentInbox.Request` + the `RootView.handle` switch; they never touch
`Router` directly from outside the view tree.

2.5b **Channels is a true EPG grid** (owner direction 2026-06-12: "the true
grid that is essential for it to feel like you are looking at a tv
listing"): pinned half-hour ruler (LazyVStack section header), fixed channel
rail (tap → full-day schedule), program blocks proportional to runtime on a
shared window (120 min compact / 180 min regular), vertical scrolling only —
the window pages via chevrons or a deliberate horizontal swipe (±90 min,
clamped to the broadcast day), with a NOW snap-back and red now-line. Never
regress it to a tile list.

2.5c **On a phone, Channels opens on "On Now"; the grid is one tap away.**
Owner, 2026-09-27: *"I'd also love to figure out better ways to display the
channels interface to allow understanding of each item on smaller screens and
allowing users to navigate easily around the channels."* Measured on the
iPhone 12 (390pt): the 2.5b grid gives ~2.5pt a minute, so a five-minute
cartoon was a 20pt sliver whose title broke into a column of single letters,
and the rail and start times used 9pt type (a §6.1 violation). At compact
width a segmented **On Now | Guide** control sits under the title (the choice
is remembered); **On Now** is a List, one row per channel: the channel's icon
and name, the program on now in full (`.headline`, two lines), a progress bar
in the channel's accent, "Ends 1:06 PM", and "Next: <title> · <time>". The row
tunes in (joined in progress); a trailing calendar button opens the day. This
follows the phone guides that work (Samsung TV Plus defaults to a now list;
YouTube TV's 2026 phone guide keeps names readable) and is not the tile list
2.5b forbids: every row is a channel, not a program. **Guide** is the 2.5b grid,
with two repairs: a block narrower than 44pt draws no text (its title is its
accessibility label and is on the schedule), a start time needs 72pt, and
nothing uses a fixed point size. The **day schedule** folds three or more
consecutive programs under fifteen minutes into one "N short films · Until
<time>" disclosure row, and the day opens scrolled to what is on now (it
began at the broadcast anchor, hours earlier). Regular width (iPad) keeps the
grid alone.

2.5d-a **Channel controls say what they do, and a user channel is deleted where
it is seen** (2026-11-21). A viewer: *"there is a TV button ... that turns blue
when enabled, but seemingly does nothing else. TV enable or disable applies to
what?"* and *"can I delete a channel that I create?"* The commercial-break
toggle lives in a Channel Options menu (`ellipsis.circle`) in words,
"Commercial Breaks" (the longer "Between Programs" did not fit on an iPhone 11,
2026-11-30), never as a bare icon toggle. A user
channel deletes by swiping its On Now row or long-pressing its rail cell in the
Guide, as well as from its schedule page, always with the `ch:` tombstone.

2.5d **You can change channel without leaving the picture.** Owner,
2026-09-27: *"allowing users to navigate easily around the channels."* The
research's warning case: Pluto's 2026 redesign removed channel surfing and its
rating fell from 3.15 to 2.32. AVPlayerViewController takes no custom transport
buttons on iOS, so a channel tuned from On Now or the Guide plays inside
`SurfPlayer`: a capsule over the video — ▲ previous channel, the channel and
what is on, ▼ next channel — that shows on tune-in and comes and goes with
AVKit's controls: a tap toggles it (a tap recognizer that never cancels the
player's own) and it fades after four seconds, on the episode capsule's
`PlayerChromeTimer`. A viewer, 2026-11-13: the strip "did not auto-hide in sync
with the other controls", because a tap that hid AVKit's controls re-showed it. A channel change joins that channel's program at its current
second, or the next program if it is between two, with the same commercial
weave. The day schedule's own taps play without it (they are not live).
Seen on the iPhone 12, muted (DEBUG doors `AW_TUNE_CHANNEL`, `AW_SURF`,
`AW_MUTE`): Drama Theater, then Comedy Hour · The Rage of Paris, then faded.
**The capsule is the way to change channel for everyone**, because most iPad
users have no keyboard (owner, 2026-09-28): at regular width it is
finger-sized — 60 pt chevrons, headline text — and a TAP on ▼ is asserted on
the iPad Pro (`IPadInputUITests.test_25`: Drama Theater to Comedy Hour, read
off the capsule's own Previous-channel button).
**The capsule's middle opens what is on**: a viewer, 2026-11-14, asked for
"a short info description of what is currently playing". A tap shows the
program's synopsis and its source (Decision 124) under the capsule, holds the
chrome 15 seconds so it can be read, and closes with the chrome; a program
with no synopsis leaves the middle inert. Tapped on the iPhone 12
(`IPadInputUITests.test_27`).

2.6 **Modes are pushes on iOS, not takeovers.** Cartoon Mode, Surprise, and
Public Domain Day are ordinary pushed screens reached from Home's shuffle
toolbar button → Surprise grid (and registered per §2.3) — back-swipe always
works. (Channels is a tab per §2.1 since 2026-06-10; the Home modes pill row
was removed the same day — owner: the pills "are all accessible from the
'shuffle' button".) Only the player goes full-screen (§4.4). This
deliberately inverts tvOS-DESIGN §9 ("a mode replaces the shell"): on the
phone the nav bar IS the exit affordance.
**The Animation lists open Cartoon Mode** (2026-12-09): a viewer who had once
found its shelves wrote "I think cartoon mode is disabled ... just a huge list
of animations", which describes the Animation grid. Browse → Type: Animation
and the Animation category both lead with a Cartoon Mode row
(`CartoonModeRow`), the shape of Browse → TV's TV Specials row.

2.7 **Library is a list of places.** Owner, 2026-09-27: *"I'd like to figure out
if there are better design patterns for Browse and Library (many different tabs
with different, sometimes competing, purposes)."* Measured on the iPhone 12:
five segments were the width limit of a 390pt row ("Downloads" had been cut to
"Offline" to fit), the tab opened on an empty Favorites grid, and nothing said
what the other four held. Now the tab is an inset-grouped List: Downloads,
Favorites, History, Playlists, Clips, each a row with its icon and its count
("None" when empty), pushing that one place (`LibraryPlaceRoute`, registered
per §2.3). **Recently Watched** (the last twelve played) sits beneath as a
poster row, so the tab is never an empty screen. Join a Room stays a toolbar
button (it opens a room; it is not a collection of yours). Offline with
downloads, the tab still opens straight onto Downloads (Decision 099). This is
the shape of Apple Music's and the Apple TV app's libraries. A new kind of
saved thing is a new ROW, never a segment.

2.8 **iPhone Duo is an iPhone with two size classes, not a third app.** Owner,
2026-10-08: *"if it is an option on the Duo, we should implement the newly
possible features on the latest device type for Apple."* Apple's guidance
(HIG "Designing for iPhone Duo", research in `docs/research/IPHONE-DUO.md`): the
outer display is compact width, the inner display regular width, and every
pose (open, partly folded, set down, standing) is one of those two.

- **Built with the iOS 27.1 SDK or later**, the app fills both displays and the
  system moves the tab bar, toolbars and back button into a strip on the right
  edge (the outer display, and the inner one in landscape). We get that from
  §2.2's one `TabView` and from `.toolbar` on each `NavigationStack`; **no
  custom bar, ever**, because a custom bar cannot move.
- **Every icon toolbar item is a `Label` with a title and a symbol.** The strip
  shows only symbols, the overflow menu needs the title, and a title-only item
  stays in a horizontal bar. The ellipsis is reserved for the system's overflow.
- **Regular width is not "iPad".** Everything §2.2 and the regular-width rules
  give an iPad (sidebar places, two-column Detail and Series, the Channels grid
  alone per 2.5c, Clip Studio side by side) is what the OPEN Duo shows. Code
  and comments say "regular width", never "iPad", for these.
- **Sidebar places exist only while there IS a sidebar** (2026-11-10, on the
  owner's Duo). The open Duo in landscape is regular width but puts the tabs
  in its vertical strip, and the strip shows every tab whatever its
  `defaultVisibility`: Films and TV sat beside Browse (two film icons) and
  Collections fell into the "…" overflow. So places are added only when
  `hSize == .regular` AND iOS 27's `isTabViewSidebarAvailable` is true; in the
  strip the five phone tabs stand alone and Browse's scopes, Library's rows and
  Home's Surprise button reach the places, exactly as on the phone. Anything
  hidden "because the sidebar lists it" keys on `router.showsSidebarPlaces`,
  never on the size class.
- **A push lands in the stack on screen, not the selected tab's.** The strip's
  overflow shows a tab WITHOUT selecting it, so `Router.push` keyed on
  `router.tab` sent a tapped collection to Home's hidden stack and nothing
  opened (the owner's report). Each tab's `NavigationStack` reports itself with
  `tracksStack`, and pushes go to `Router.stackTab`. A new tab or place must
  carry `tracksStack`.
- **Folding keeps the person's place.** A place lost when the window loses its
  sidebar (the Duo closed, turned to its strip, a window narrowed) hands its
  stack to the tab that holds it: a collection stays open under Browse, a
  Library place under Library. Never drop a stack on a size change (Bsky
  Dreams: closing the Duo pushes the open conversation onto the main stack).
- **Measure the container, never assume its height.** Regular width says
  nothing about height: the open Duo in landscape is 951×669pt. Detail's hero
  takes at most 55% of the height it is shown in (40% under 480pt), at either width (it was a
  fixed 460pt and pushed Play off screen); a series page on a phone on its side puts the art
  beside the title and Play (2026-12-31, as on iPad); Clip Studio's timeline rescales its zoom and keeps
  its moment when its width changes.
- **A width change never rebuilds a control.** The strip collapses and expands
  as the page scrolls, moving the content width between 867 and 951pt. Detail's
  header was a `ViewThatFits` (two columns, else stacked), and two columns
  needed 948pt, so it flipped as the strip moved; each flip built a NEW More
  button and SwiftUI closed the menu it had opened (owner, 2026-11-11: *"the
  interface element closes before I can select anything"*). A header that
  changes arrangement uses one `AnyLayout` over the same children, which keeps
  their identity, and decides from the measured width. Never wrap a `Menu`,
  `Picker` or text field in `ViewThatFits`.
- **Testing.** `ArchiveWatchUITests/DuoAuditUITests` taps through the Duo in
  whatever pose it is in (it needs Settings ▸ Developer ▸ Enable UI Automation
  on the device); `tools/ios_scenario.py` captures the ACTIVE display, because
  `devicectl` captures the outer one by default even while it is dark. The
  inner display follows the hinge, not `XCUIDevice.orientation`: an upright
  pose needs the device turned by hand.
- **Art under the strip.** A hero or backdrop that reaches the trailing edge
  extends under the vertical strip with `backgroundExtensionEffect()` instead
  of stopping short of it. Its subject stays where §1.6 puts it.
- **The fold.** When the inner display is partly folded, system sheets, alerts,
  menus and split views move off the fold on their own. **Our own controls stay
  pinned to an EDGE** — the §8.5 episode capsule top-trailing, the 2.5d channel
  capsule at the top — and a fold, vertical or horizontal, runs through the
  middle, so they are clear of it by position. A new overlay control that
  would sit mid-screen reads `GeometryProxy.reservedRegions(kind: .division)`
  instead. Captions stay with the picture (they belong to the film, which
  itself crosses the fold); scrolling content crosses it too, as Apple's own
  apps do.
- **A second window on the open Duo.** "Open in New Window" (iPad, §3) is
  offered wherever the system says a new window can open, so the inner display
  has it and the outer display does not. It stays gated on
  `supportsMultipleWindows`, never on the device.
- **Clip Studio's editor: an `ArrangementView` split is the plan, NOT built.**
  Partly folded, the preview would sit on one half and the settings on the
  other instead of a column crossing the fold. Written and withdrawn
  2026-10-08: the default split also stacks the iPad's portrait editor, and the
  partly-folded pose it exists for could not be reached (Device Hub's pose
  buttons did not respond in the simulator). Build it on the owner's Duo.
- **Not adopted, deliberately**: hinge-angle effects (`onHingeChange` is for
  effects, and we have none worth adding); a camera capture accessory (the
  Studio films its HOST with the front camera, and the accessory serves the
  rear one); per-pose layouts (Apple: never).

---

## §3 — Surface taxonomy (the only allowed shapes)

Every iOS screen maps to exactly one. A new shape needs a new rule here first.

3.1 **Tab** — one of the four §2.1 verbs. `NavigationStack` +
`withItemDestination()`.
3.2 **Shelf row** — horizontal `ScrollView` + `LazyHStack` of `PosterTile`,
title + optional subtitle header, `.scrollIndicators(.hidden)` (Home, Detail
"More Like This", Cast, Cartoon shelves).
3.3 **Grid** — `LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))])` of
`PosterTile`, infinite-scroll paged where the set is large (Browse,
FilteredGridView at 60/page). The adaptive minimum is what makes one grid
serve iPhone and iPad.
3.4 **List** — native `List`/rows where the content is textual or row-shaped:
Channels guide, episodes, playlists, schedule. Swipe actions for
destructive verbs (§4.3).
3.4a **A collection's card shows its films** (2026-12-16; iPhone, iPad, Mac, from the Apple TV, as
TV-DESIGN §4.9a): three of its posters, darkened under the count, the name and two lines of words.
One column on a phone; cards of 320 points and up on an iPad and a Mac. Ten titles or no card.
3.5 **Detail** — scroll view: hero artwork → title/meta → action row (Play
prominent, Favorite, Add-to-playlist, Share) → synopsis → cast shelf → More
Like This. Series detail is the variant with season Menu + episode list.
3.5a **Watch Together is in the action row**, as one bordered menu (icon
`person.2.wave.2`, two named items: *With friends…* and *With the world…*),
after Add-to-playlist. It was two menus deep inside "Share and more" until
2026-09-23 (launch audit: "iOS Watch Together two menus deep"); a watch-along
is a way to watch this film with people, which is the app's purpose, not a way
to send a link. The row's `ViewThatFits` scrolls rather than squeezes if it no
longer fits.
An "Also known as …" line sits directly under the title when the film's
primary title differs from the Archive uploader's (Decision 100) — quiet and
secondary, never a second title competing with the first.
3.6 **Sheet** — transient pickers and forms: Settings (from the Home cog),
Add to Playlist (`presentationDetents([.medium, .large])`), Create Channel,
Go Live (§8.9). Pickers default to medium detent; forms that need a keyboard
may open large.
3.7 **Full-screen cover** — the player, and ONLY the player (§4.4).
3.8b **Banner** — a full-width strip pinned above the tab shell, stating a
CONDITION that changes what the app can do (currently: offline). One line,
one action at most, no dismiss (it is not a message; it goes away when the
condition does). It is not an error toast and never carries content. A second
condition needs a rule here first — two stacked banners is a redesign signal,
not a layout.

3.5b **Detail's actions are four labeled buttons, and the rest are in More.**
Owner, 2026-09-27: *"Further research for the best ways to display detailed
information without overwhelming the user is likely warranted."* Measured on
the iPhone 12: up to nine unlabeled bordered icons (favorite, playlist, Watch
Together, watched, subtitles, clip, copy, download, share) in a row that
scrolled off the screen, so most could be neither read nor reached. HIG: one
primary action; a pull-down menu for the rest, of three or more items. Now:
**Play** alone on its row (unchanged); beneath it four equal tiles, an icon
over a word — **Favorite** (Saved), **Download** (its state), **Together**
(the §3.5a menu), **More** — and More holds Add to Playlist, Mark as Watched,
Subtitles, Create a Clip, Choose a Copy, Share Link, Callsheet, Cast to a TV,
View on archive.org and "Something wrong with this film?". A synopsis over
240 characters opens at four lines with More/Less; the studio, writer, music,
cinematography and awards fold into one **Details** disclosure, shown only
when there is a fact to disclose. Regular width keeps the facts beside the
artwork and caps the tiles at 480pt (IPAD-DESIGN §2.2).

3.5c **Every redesigned surface holds at the accessibility text sizes.**
Checked on the iPhone 12 at `accessibility2` (the DEBUG `AW_TYPE_SIZE` door
renders the app at a size without touching the phone's settings): On Now
reflows, its icon square is a `@ScaledMetric`; Detail's four tiles become two
by two (`dynamicTypeSize.isAccessibilitySize`) with a scaled height, where four
across truncated "Downl…"; a Library row moves its count under the name
(`ViewThatFits`) where "Downloads" broke in two. The Guide grid stays cramped
at these sizes by nature — which is one reason a phone opens on On Now
(§2.5c).

3.8 **Tile** — `PosterTile` (2:3 poster + caption) for content;
gradient-on-accent compact tiles (category/decade/mode/surprise) for
navigation chips. New tile shapes extend these two, not a third family.

---

## §4 — Touch idiom (binding)

4.1 **`.buttonStyle(.plain)` on tiles is CORRECT on iOS.** Poster tiles,
category/decade tiles, and shelf cards wrap in
`Button { router… } label: { tile }.buttonStyle(.plain)`. This is the exact
inverse of the tvOS guardrail (tvOS-DESIGN §6.1) — there is no focus engine to
destroy here, and `.plain` keeps the artwork from being tinted as a button.
List rows that contain two tap targets use `.borderless` so both hit-test
(the Channels row pattern). Never apply the tvOS rule to iOS files or vice
versa.

4.2 **Native controls only.** Scopes = segmented `Picker` (Browse; Channels at compact width, §2.5c — Library is a list of places, §2.7).
Facets and sort = the filter row (§4.2a); a pushed grid's sort is a toolbar `Menu`. Forms =
`Form`/`Section` (Settings, Create Channel). Search = `.searchable` with
`.navigationBarDrawer(displayMode: .always)` + a ~180 ms debounced
`.task(id: query)`. Sharing = the `share`
action over `presentsShareSheet()` (`ShareSheet_iOS.swift`), never `ShareLink`
(Decision 190). Empty/error =
`ContentUnavailableView` (every list/grid/sheet declares loading · loaded ·
empty · error — `universal-feature-states`).

4.2a **Browse's filters combine, and what is set is on screen** (2026-12-16; it
replaces the 2026-09-27 row of six menu chips, whose Keyword and Studio opened a
different grid and dropped the other filters). Under the scope, one row
(`FilterBar`): **Filters**, **Sort: Popular**, then a chip for each filter that is
set, which removes it. Filters opens `filterInspector`: Type, Genre, Decade,
Length, Theme and Studio with their values, each opening its list in place. A list
offers only values that give results under the others, with the count; the films
change at once. It is a sheet on a phone, closed by its one orange button ("Show
156 titles"), and at regular width the system's trailing panel beside the films.
TV offers Genre and Decade. Why (tvOS-DESIGN §5.5 has the research): Baymard's
testing says a phone's filters need their own layer and that set filters must stay
visible, never a bare number. **No `NavigationStack` inside an inspector**: its bar
and pushed pages attach to the page underneath, which put "Filters" over Browse
and opened the Genre list behind the sheet while every tap test passed.

4.2b **Search leads with films, and filters once.** Measured on the iPhone 12:
"keaton" opened on four episode rows (one a Saturday Night Live sketch with
Michael Keaton) and the films sat below the first screen; the Type and decade
filters existed twice, as chips and again in a toolbar menu. Now Films & Shows
come first, Episodes after them at five rows with "Show all N episodes", and the
chip row (Type, Decade — the word Browse uses) is the only filter.
Search uses Browse's filters (§4.2a) inside its own query (2026-12-16): a Type or
Decade menu over the first 200 hits found almost no documentaries and ignored
episodes. The page never says "no results" before it has looked.

**Length** (2026-09-26, from the Orphaned Films research): Browse filters by how long the upload runs — *Any length · Under 60 minutes · 60 to 90 minutes · Over 90 minutes* — the same bands on every platform (Apple/Android `RuntimeBand`, web `LENGTHS`, index column 17 `minutes`). Bands were chosen from the catalog (~12% / ~60% / ~28% of features); an unknown runtime never matches. Words, never abbreviations.

**A pasted archive.org link opens what it points at** (2026-09-26): an archive.org or archivewatch.org `details`/`download`/`embed` link typed or pasted into Search returns the film we keep, or the film a merged upload became (`item_aliases`), and otherwise nothing — never a guess. One rule in the shared search query (`CatalogDB.search` / `CatalogDatabase.search`, parser `ArchiveLink` / `archiveIdFromLink`), the same table as the web (WEB-DESIGN §4.3b).

**"Something wrong with this film?"** (2026-09-26, from the Orphaned Films research): a quiet way to report a wrong match, synopsis, a film that will not play, or a rights question. It opens a pre-filled GitHub issue form (`.github/ISSUE_TEMPLATE/film-problem.yml`) carrying only the film id and where it was seen — nothing is sent until the viewer submits it, and it needs no server. Phones, tablets, Mac and web open the form; a television shows it as a QR code for the phone. Never a primary control: a menu item or a closing link.

4.3 **Destructive verbs are swipe actions** (`onDelete`) on List rows —
playlists, user channels. Deletion of synced models goes through
`SyncNudge.recordDeletion`, never a bare `ctx.delete` (§9.4).

4.2c **A sort is remembered, and television starts A–Z.** A viewer,
2026-10-25: *"Sorting Menu resets to first menu item, not keeping what we
previously chose"*; the owner, 2026-10-27: *"A-Z sorting by default makes sense
with the ability to change and have it remember."* Every grid's Sort is one
`Picker` over `CatalogDB.Sort.allCases` — Popular · Top Rated · A–Z · **Z–A** ·
Newest · Oldest, worded by `CatalogDB.Sort.label` — and its choice is kept per
KIND of grid in `SortMemory` (`browseSort.tv|browse|category|collection`, one
key name on every Apple platform, §9.5): television grids (series cards, TV
Specials) start on A–Z, the rest on Popular. Browse→TV's series grid carries
the same Sort chip as Films (§4.2a). Top Rated orders by `ratingRank`
(Decision 171): the largest crowd's rating against that crowd's own average,
discounted for a small crowd, so an 8.6 from 90,000 votes leads a 9.2 from 13;
it breaks every tie, ending in title — with none, 400 unrated series came back
in insertion order and read as A–Z. **A rating names its crowd** (Decision 171):
the film Detail and the series page show "IMDb 7.8" in their meta line, or
"TVmaze 8.9" for a series IMDb does not rate; archive.org's reviewers keep the
community row.

4.2d **A to Z is an index, not a string sort** (2026-12-16, Apple and Android; one rule, `titleOrder`). A
title is filed at its first word, past a quotation mark and past The, A or An; numbers follow Z, in
both directions.

4.3b **A playlist plays.** Owner, 2026-11-04: *"I'd like for it to be easy to set up
playlists as 'Series' that you want to play through. I'd also like to add the
ability to 'shuffle' the playlist to allow it to play in any order."* The same rule
on every platform:
- **Play** and **Shuffle** at the head of the list; there is no setting to turn on.
  Play appears with one playable title, Shuffle with two.
- Play follows the order on screen (the viewer's sort), starting at the first title
  not marked watched, or the top if all are. Shuffle is a fresh random order, each
  title once, from the start.
- Titles follow one another whatever the Autoplay setting says, and at the end of
  the list playing stops and the viewer is back on the list.
- The player offers Previous and Next and says where it is ("3 of 12"), in the
  platform's episode controls (§8.5).
- A title with no file of its own (a series card) is skipped. Nothing new is stored
  or synced: the place comes from watch history (Decision 170's rule on sync writers).

4.3a **A playlist is edited where it is seen, and a swipe is never the only
way to a verb.** A viewer, 2026-10-23 to 10-27: he could not remove a film,
rename a list or arrange either, and found Delete by swiping by accident; the
owner had not found swipe-only Share either (1.42.119). So:
- A film in a playlist: long-press → **Remove from Playlist** (the
  `removeFromPlaylist` environment action the film menu reads; tvOS's verb).
- A playlist: **Rename** from its title menu (`RenameButton`) and the row's
  menu; **Delete Playlist…** in the row's menu and the playlist's toolbar
  menu, always confirmed — "It is removed from your other devices too." The
  swipes stay as shortcuts.
- **Sort** (a toolbar `Menu`, §4.2): My Order · A–Z · Z–A · Newest · Oldest,
  remembered per playlist (`playlistSort.<id>`) and for the list of playlists
  (`playlistSort.lists`). **My Order** is the viewer's arrangement ("Popular
  sorting by us users is our own rearrangement of the items being respected").
- **Edit** arranges, in My Order only: the films become rows (`.onMove`,
  `.onDelete`) and the grid returns on Done; the list of playlists drags in
  place. A list's order among lists is `Playlist.sortIndex`, synced with it;
  a list with none (a new one) sorts first (`Playlist.inMyOrder`).

4.4 **`fullScreenCover` is for playback only.** Everything else transient is
a `.sheet`. Cover presentation binds to an **item**, not a Bool, whenever the
content is data-dependent — `fullScreenCover(item:)` for episodes and
`ChannelLineup` boxes (the `isPresented:` race shipped a black player once;
see the `unsolved_tv_episode_playback` memory). The cover content applies
`.ignoresSafeArea()`.

4.4a **Picture-in-picture leaves you in the app.** Owner, 2026-09-27: *"You can
also make in-app picture-in-picture work well to allow for playing a movie while
browsing for another movie to watch or add to playlists."* The full-screen
player used to stay over the app while PiP ran, so there was nothing to browse.
Now, when PiP starts, `PiPKeeper` holds the AVPlayerViewController and its
coordinator (progress, the episode or channel queue, captions) and the player's
screen closes; the film floats over Home, Browse, Detail, anywhere. Restore
presents the same controller again, full screen, with the picture moving back
into it; closing the window, or closing the restored player, saves progress and
stops. Starting another film ends the floating one. The app's background
handler no longer detaches a PLAYING film's player when PiP is about to take it
(that left the window on a frozen frame). Seen on the iPhone 12, muted: The
General floating over Settings, then over the app's own Detail page, frames
changing (mean pixel difference 51 over six seconds; 0 before the fix).
Restore is built on AVKit's delegate and not yet driven on a device (it needs a
tap on the window).

4.5a **A title that comes from data is drawn by the screen, not the bar.**
Measured on the iPhone 12: an inline navigation title is one line, so
"Japanese Jidaigeki (Period Dramas)" read "Japanese Jidaigeki (Period D…" and
a Detail bar repeated a film's title cut short above the full one; a principal
toolbar item does not wrap either (tried). Collection, category/person/keyword
grids and Detail use `titleInContent(_:)`: the title stays the screen's
navigationTitle (back button, VoiceOver) with `.toolbar(removing: .title)`, and
the screen shows it in full — `ContentTitle` (`.title2.bold`, wrapping, a
header trait) at the top of a grid; Detail's own title under the hero. Fixed
titles ("Library", "Channels", "Settings") keep the bar.

4.5 **Pickers open at medium detent.** Selection sheets that act on the
current screen (Add to Playlist) use `presentationDetents([.medium, .large])`
so the context stays visible behind them.

4.6 **Artwork is never silently cropped where it is the subject.**
`PosterImage` defaults to `.fill` for fixed-frame tiles; the Detail hero shows
the real art `.fit` over a blurred fill of itself so letterboxing reads as
intentional. `Text(verbatim:)` for years and decades ("1,960s" locale bug,
playbook §7.6).

4.7 **Image loading** rides `AsyncImage` over the launch-configured
`URLCache` (64 MB / 400 MB) with the quiet film-frame placeholder. Don't add
per-view caches or third-party loaders.

---

**Public Domain Day** (2026-12-16, one page on every app; the rule is here and in the other two design docs). Chips are the years the films were MADE, as printed under them, newest class to 1923: no class entered by age between 1998 and 2019. The sentence says when each entered. Until January 1 a phone, tablet or Mac offers **Remind Me**: three reminders kept on the device, in the owner's words (`docs/PUBLIC-DOMAIN-DAY-COPY.md`), never a fourth, with a way to turn them off; a refusal names itself and opens Settings. A television has no notifications and shows no button. The page leaves out what is never recommended (Decision 149). **From December 26 to January 8 its Home row stands directly under the hero** (owner, 2026-12-16) and claims its films before any other row; the rest of the year it keeps its place. The row opens the page all year: a heading with a chevron on a phone, a See All button on the Mac, a See All tile at its end on a television.

## §5 — Home composition (binding)

5.1 **The order is fixed:** hero carousel → Continue Watching → category
tiles → first two featured shelves → Hidden Gems → Public Domain Day →
director shelves → remaining featured shelves → decade tiles (last, matching
tvOS Home — owner direction 2026-06-11; the Modes row was removed 2026-06-10,
see §2.6). Inserting a section means amending this rule, not appending
wherever.

5.1a **New to Archive Watch** (`new-arrivals`, owner 2026-09-25: "Yes, all platforms"): the films the catalog GAINED in the last 45 days, from each item's `addedAt` stamp. Membership is computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050) and gated by the MARQUEE's evidence bar rather than the shelf rule (`new_arrival_rights_ok` = `hero_safe`; owner 2026-10-14, *"often items that are not fully vetted"*: the newest titles have had the least time in the audits, and studio features on `presumed_pd` and wrong-match years were reaching the row), plus professional art and plays. Only the stamp counts: an item with no `addedAt` is not new. It is the SECOND featured shelf in the canonical order, after `popular-features`, and it obeys this platform's shelf floor: a quiet month has no row, never an apology. (It is therefore one of the "first two featured shelves" above.)

5.1b **An Hour or Less** (`hour-or-less`, 2026-09-26, from the Orphaned Films research, adapted): feature films (not documentaries, which have their own shelf) whose upload runs 40–60 minutes — the B-westerns, second features and programmers this catalog is rich in (about 1,200 titles). A plain rule over `runtimeSeconds` and `contentType`, computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050), gated like every shelf; no model picks it and no copy is written for it (CLAUDE.md). "Under 90 minutes" was measured and refused: 8,093 of 11,006 features already run under 90, so it would describe the catalog rather than help someone choose. It sits after `wikidata-pd` in the canonical order.

5.1d **Tonight** (2026-09-26, WEB-DESIGN §4.1c): the hero leads with the pipeline's film for the device's local date, read once a launch from `tonight.json` (`Services/Tonight.swift`, the same schedule every platform reads) and gated again by `isHeroRightsSafe` and a backdrop; its eyebrow reads TONIGHT. No file, no entry, or a film that fails the gate: the hero is unchanged. iPhone and iPad show the eyebrow only on that card.

5.1c **A collection's grid sorts like Browse** (2026-09-25; a viewer on iPad:
*"Would be nice to have sort features like by year browsing through film
noir"*). tvOS opens a collection THROUGH Browse and so always had Browse's
sort; iOS and macOS draw their own collection grid, which had none. The grid
carries the same `Picker("Sort")` as Browse — Popular, Top Rated, A–Z, Newest,
Oldest — in the toolbar, applied with `CatalogDB.ordered` to the loaded set.

5.1b **Category tiles must open robust grids.** A tile only shows when its
content type has ≥30 browseable items (`browseCount` gate, both platforms —
the classifier emits almost no "documentary", and a near-empty grid reads as
broken). The grid's Popular sort leads with designed (non-generated) artwork,
then popularity; the tv-series category browses SERIES CARDS (deepest shows
first by episode count) and routes to SeriesDetail.

5.2c **Scenes** (2026-09-26, WEB-DESIGN §4.4e): on Detail, between the community section and More Like This, up to 12 of archive.org's own per-minute frames of the copy that will PLAY (`ArchiveVersions.scenes`, through `preferredURL`), each labeled with its time; a frame opens the player at that second (`PlayerView(item:…, startAt:)`). Hidden under four frames. iPhone and iPad; the Mac and tvOS need their own rule (a separate player window; a focus row).

5.2 **Shelves resolve by id through the prebuilt `item_shelves` map**
(`store.items(forShelf:)`, Decision 017). Never resolve a featured shelf by
browsing its `contentType` — that is the duplicate-shelf bug (every
feature-film shelf returning the same popular list).

5.3 **Dedup downward.** An item shown in the hero, Continue Watching, gems,
Public Domain Day, or a director shelf is excluded from later featured
shelves; each shelf also excludes items an earlier shelf took
(`dedupedPayloads`). Home must never be five aliases of the same popular list.

5.4 **Min 6 per shelf (the stub rule).** A phone shelf shows ~3 tiles; below
6 items a row reads as a ragged stub — drop the shelf entirely rather than
show it thin. Featured shelves additionally require professional artwork; the
hero requires designed, non-generated art and prefers wide backdrops.

5.5 **Shuffles are seeded once per Home lifetime** (`SplitMix` + per-shelf
seed) so the layout is stable across body recomputes and re-rolls only on a
fresh Home.

5.6 **Hero adapts by size class:** full-bleed ~16:9 banner on iPhone
(compact), width-capped centered card (~760 pt) on iPad/regular so a wide
screen never stretches the strip into an extreme crop. Auto-advance every 7 s;
page dots always visible; tap opens Detail.

5.7 **Hide-watched (#17) applies to Home only.** Completed titles
(`WatchProgress.isComplete`, fed into `store.completedArchiveIDs` by the view
that owns the @Query) are filtered from hero + shelves via
`store.filteringWatched`; Search, Browse, and Library are unaffected.
Continue Watching is exempt (it shows in-progress, threshold > 10 s, by
timecode).

5.8 **Home feeds the widgets.** Whenever Home rebuilds, it writes the App
Group snapshot via `WidgetSnapshotWriter` (Continue Watching + Editor's
Picks). New widget data extends that one writer/snapshot shape — the widget
target duplicates the Codable shape, so both sides change together.

---

## §6 — Typography & density (binding)

6.1 **Native Dynamic Type styles only** — `.title`, `.title3`, `.headline`,
`.subheadline`, `.body`, `.caption`, `.caption2`, with weight modifiers. The
ONLY sanctioned custom sizes are inside compact navigation tiles (decade
numeral, tile icon), where the tile is effectively an illustration. A new
`font(.system(size:))` outside a tile is a rule violation; refactor to a
style.

6.2 **Six hierarchy levels, period** (CLAUDE.md density rule). Three weights ×
two sizes per surface; refuse a seventh — refactor.

6.3 **Synopsis lives on Detail (and episode rows, 2-line clamped).** Hero,
shelves, tiles, and the channel guide never carry synopsis — title, year, and
one meta line at most (the touch analog of tvOS-DESIGN §4.2).

6.4 **Section headers are `.title3.semibold` + optional `.subheadline`
secondary subtitle**, padded horizontal — the one shelf-header pattern,
everywhere (Home, Detail, Cartoon).

6.5 **One poster grid** (`[GridItem].posterGrid`, 2026-12-16). Tiles fill the
width: three across on every phone, about eight at regular width. A grid tile is
`PosterTile(width: nil)`; only a shelf tile has a width. The year sits directly
under its title, and the spare line of a one-line title falls below both.

---

## §7 — Color & materials (binding)

7.1a **Three buttons and one chip** (owner, 2026-12-16, the quiet cinematheque;
tvOS-DESIGN §5.3). One **primary** per page, `.borderedProminent` tinted
`Brand.primary`, never blue and never a category color. Everything else is neutral:
tabs, sidebar, toolbar icons, links and list icons are white, switches are orange.
Say `.primaryButton()` / `.secondaryButton()` (`Components/ButtonRoles.swift`). The
shell tints the app (`RootView`); where there is a sidebar that tint is a gray,
because the selected row is filled with it and written on in white. Every control
is at least 44pt to touch, and a symbol alone has an accessibility label.
A chip is `ChipStyle`: neutral, inverted when it is on, 44pt to touch.

7.1 **Brand vs semantic split is absolute** (Decision 013, tvOS-DESIGN §5.1).
Chrome and CTAs use `Brand.primary` (`#FF5C35`) / `Brand.accent` (`#0047FF`)
from `Design_iOS.swift`. Per-category semantic accents carry *content meaning
only* — category tiles, collection cards, surprise/mode chips,
channel icons — sourced from `featured.json` / `CollectionMetadata` /
`Channel` definitions via `Color(hex:)`, never hardcoded into a chrome role.
Never a brand color for meaning, never a semantic color for chrome.
Decade era tiles are neutral, their label `.caption2` or larger and the tile
growing with text size (tvOS-DESIGN §6.0a).

7.1b **No page turns by itself under Reduce Motion or VoiceOver** (WCAG 2.2.2):
the hero keeps manual paging. The same on tvOS, macOS, and Android.

7.2 **Dark-first.** The app pins `preferredColorScheme(.dark)` — a cinema, not
a settings app. System semantic styles (`.primary/.secondary/.tertiary`,
`.quaternary` fills) do the rest; no hand-rolled grays.

7.3 **Accent tiles use the gradient-to-black pattern** (accent →
`accent.mix(with: .black, …)`) with white text — the one decorative device for
navigation chips. Content tiles get no decoration; the poster is the design.

---

## §8 — Player (binding)

8.1 **`AVPlayerViewController` owns transport; assets ALWAYS come from
`ResilientStreamLoader.makeAsset(for:)`** (Decision 021). Never
`AVPlayerItem(url:)` for remote video. Retain the returned loader on the
Coordinator (the delegate is weak), set
`preferredForwardBufferDuration = 300`, enable PiP. We add only overlays;
never a parallel transport.

8.2 **Activate the audio session before playing.** iOS requires
`AVAudioSession` category `.playback` (mode `.moviePlayback`) set + activated
before `play()`, or AVPlayer stalls, fails to start, or plays silently behind
the ringer switch — this is the documented iOS-vs-tvOS playback gap. Every
playback entry point goes through `PlayerView`, which does this; do not
create a second player surface that skips it.
**The one exception is Watch Together Studio** (§8.8), which needs the
microphone and therefore `.playAndRecord` + `.default` +
`[.mixWithOthers, .allowBluetooth, .defaultToSpeaker]`. `.moviePlayback` is a
playback-ONLY mode and pairing it with `.playAndRecord` returns OSStatus −50
(measured on an iPhone 12); the Studio restores the §8.2 session on exit.
A failed activation silently prevents playback altogether, so it is reported,
never swallowed (docs/WATCH-TOGETHER.md §6.2, §9).

8.3 **One queue family.** Continuous play is the shared `ContinuousPlayback`
engine surfaced through the `PlaybackQueue` protocol — `MovieAutoplayQueue`
(gated by `store.autoplayMode`; `.off` returns nil), `EpisodeQueue` (binge
always advances), `LineupQueue` (channels straight through, skipping
unplayable). Advancing swaps items on the SAME `AVPlayer`
(`replaceCurrentItem`), never re-presents. A new "what plays next" behavior is
a new `PlaybackQueue`, never a second engine (tvOS-DESIGN §9.5 spirit).

8.4 **Resume is per-title `WatchProgress`,** persisted every 10 s and on
dismantle, resumed when saved position > 10 s. **Channel/lineup playback never
persists progress** (`persistsProgress = false`) — live TV doesn't resume, and
a 30-second commercial must not pollute Continue Watching or Watched.
Join-in-progress (`startOffset`) beats per-title resume.

8.5 **Episode prev/next is the overlay capsule.** AVPlayerViewController has
no custom-transport API on iOS, so manual episode navigation lives in
`EpisodePlayerContainer`'s top-trailing capsule (chevrons + SxE label);
switching recreates the player via `.id(episode.archiveID)`, and auto-advance
reports back through `onAdvance` so the capsule stays anchored to what's
actually playing. New in-player affordances follow this overlay pattern, through
`PlayerChrome`: inside the safe area, below AVKit's top row, faded with the
controls and back on a tap. A viewer, 2026-11-01: *"in portrait view, all three
are cut-off mid-height; and in landscape view the Captioning button overlaps the
movie."* The player alone ignores the safe area; a parent `.ignoresSafeArea()`
puts the capsule under the notch.

8.6 **Channels weave commercials** between programs (vintage PD ads from
`randomCommercials`), and emphasize color for animation pools (Decision 025,
B&W capped to a minority, now applied once in the pipeline's pools).
Commercials stay off Home. **One clock (2026-09-27)**: Owner, 2026-09-27: *"Move forward with a single clock. If you need a time zone to organize around, you can choose UTC, but all times should show as their local times when they look at channels. This should only be to sync all titles to the same time."* Preset channels,
the guide AND the per-channel schedule list, play the published UTC timeline
(`channel-schedule.json` via `Services/ChannelSchedule.swift`); times show in
the viewer's zone; the guide's shift floor is the local broadcast day but never
before the file's first program; no file and no cache is an error state with
Retry. User channels keep the local date-seeded `ChannelScheduler`.

8.7 **A downloaded film plays as a plain local file** (Decision 099).
`OfflineLibrary.videoURL(for:)` is checked FIRST in `makeUIViewController`
and in `makeLocalItem()`; when it answers, the item is
`AVPlayerItem(url: fileURL)` with no resilient loader, no HLS wrapper and no
node resolution — that machinery exists to survive a connection, and a
`file://` URL has none to lose. This is the ONE carve-out from §11.5, which
governs REMOTE video. `directVideoURL` still holds the remote URL so AirPlay
keeps a receiver-fetchable target (Decision 051). Subtitles for a downloaded
film are the downloaded WebVTT rendered into the caption overlay
(`OfflineSubtitles`), selected by the existing caption-type control, never a
second overlay drawn on top of the first.

8.7a **A download held for wifi says so** (2026-10-09). Cellular downloads are
off by default, and the system holds a wifi-only transfer on cellular with no
error, so the bar sat at "Zero KB" with nothing saying why. While a transfer
is active, cellular is off and the path is expensive, the sheet shows
"Waiting for Wi-Fi" and a **Download Over Cellular** button that restarts that
one transfer with cellular allowed. Turning the Settings toggle on restarts
the transfers that are waiting, because a task keeps the policy of the
request it was made with.

8.7b **A downloaded film can leave the app** (2026-12-09). A viewer asked to
download "so we can use a different media player if preferred"; the films are
free to keep. A finished download carries **Save or Share File**
(Decision 190) on its Library row and in its sheet;
the receiver gets its own copy named "Title (Year).mp4", and the app's file
stays where §8.7 looks for it. The Mac says **Save a Copy…** and opens a save
panel. Never move the stored file, and never expose the Downloads folder in
Files: deleting there would leave a row with no film.

8.8 **Watch Together Studio is the PLAYER in a production mode, not a new
surface.** The host is watching the film; the Studio adds camera, layout,
audio faders, health and go-live as **overlay affordances** in the §8.5
pattern, over the same `AVPlayerViewController` and the same
`ResilientStreamLoader` asset. It is emphatically NOT a sixth §3 shape, NOT a
`fullScreenCover` of its own (§11.4), and NOT a second player (§8.2) — three
things it would have been if the shape had been invented before the rule.
Specifics:

- The film's frames reach the encoder through `AVPlayerItemVideoOutput` added
  to the existing item, and its audio through an `MTAudioProcessingTap` on
  the existing audio mix. Both are *outputs*, not a parallel transport, so
  §8.1 holds.
- **Never set the film's broadcast level with `AVPlayer.isMuted` or
  `.volume`.** The tap is `PostEffects`, so local muting silences the stream
  too (measured). The on-air level is `StudioAudioMixer.filmGain`.
- Channel/lineup playback never enters the Studio: a broadcast is authored,
  and §8.4's `persistsProgress = false` surfaces are not.
- Only films `StudioRights.canGoLive` clears are offered (WATCH-TOGETHER
  §3.4). The entry point is *shown* for an ineligible film and *disabled with
  its reason* — never hidden, because a missing control teaches nothing.
- **Ending a live show asks** (macOS §D37 on the phone): "End the broadcast"
  raises a confirmation dialog titled **End the broadcast?** with **End
  Broadcast** (destructive) and **Keep Streaming**. One tap used to end what an
  audience was watching; the Mac and the television already asked.
- **"Show chat from YouTube" is in the Audience section while live**, not only
  on the go-live sheet, so a host who went live with it off can turn it on
  (and off, to save the shared quota — Decision 136) during the show.

8.9 **Go live is a §3.6 form sheet** at the large detent (it needs a
keyboard for the title): platform, title pre-filled from the catalog,
category, privacy, then one primary action. It states the rights policy in a
sentence, and it never asks for a stream key — the key is fetched from the
platform's own API (WATCH-TOGETHER §4). The only field that accepts a URL is
the **custom destination** used for diagnostics.

8.10 **Cast hands the film to a Google Cast TV and the phone becomes its
remote** (Reddit r/classicfilms, 2026-09-13: *"Would it be possible to use
this app to stream from iPhone to a Chromecast?"*). It is an item in Detail's
"Share and more" menu ("Cast to a TV…", which reads "Casting to <TV>…" while
this film is on one) — not a row button: most iPhone owners reach a TV by
AirPlay, which the player already offers, so Cast is there to be found, not
promoted (owner, 2026-09-25). It opens a §3.6 sheet at the medium detent — NOT a button over
the player: `AVPlayerViewController` has no custom-transport API on iOS, an
overlay cannot fade with its controls, and AirPlay already owns the player's
route button. Resume makes the two equivalent: close the player, press Cast,
and the TV starts where the phone stopped.

- **The sender is ours**, CASTV2 over `Network.framework`
  (`Networking/CastClient.swift`), to the same custom receiver `58AF34C3` the
  web and Android senders use, with the LOAD request field for field what
  `cast-sender.js` sends. No Google Cast SDK (Decision 127's reasoning).
  Proved on a real TV from the RECEIVER's MEDIA_STATUS; check it there again
  after changing the sender.
- **Discovery starts when the sheet opens, never at launch.** Browsing
  `_googlecast._tcp` raises iOS's Local Network prompt, and a prompt with no
  visible reason is a prompt people refuse. It stops when the sheet closes.
- **Four states**: searching; the devices found; none ("No Cast devices on
  this Wi-Fi network."); refused (Local Network denied — the refusal and
  Open Settings).
- **While casting the sheet is the TV's remote**: its name, a scrubber with
  elapsed and remaining time, back 30 / play-pause / forward 30, the TV's
  volume, a Subtitles switch when the film carries a track, and Stop. The
  receiver is the clock; the phone only fills the seconds between its
  statuses. (The first cut had play/pause, back 30 and Stop alone; the owner
  asked, 2026-09-25, *"Why are only the skip back and pause controls on the
  casting sheet?"* — a remote with no position and no way to move is not a
  remote.)
- **When a cast ends, the TV's position is recorded as `WatchProgress`**
  (§8.4), so the phone resumes where the television stopped.
- The TV needs a URL it can fetch: the viewer's chosen copy, never a
  `file://` download or a loader scheme (`AirPlayRouting.isReceiverFetchable`).

---

## §9 — State, persistence & sync (binding)

9.1 **`AppStore` (iOS) is the only catalog read path.** Views call
`store.*` pass-throughs; nothing touches `CatalogDB`, SQLite, or URLSession
directly. Load order is fixed: bundled `seed.sqlite` for instant first paint →
cached full DB → freshly downloaded DB (Decision 017), each swap bumping
`dbVersion`. Any view that caches query results re-queries via
`.task(id: store.dbVersion)` (and `.id(store.dbVersion)` where the whole body
must rebuild).

9.2 **Filters are baked into the DB layer once.** Adult (Decision 012,
default-deny) and hidden categories set `db.hideAdult` / `db.hiddenTypes` at
swap/change time so every query is filtered at the source — never re-filter
per-view.

9.3 **SwiftData models are shared with tvOS verbatim** (`WatchProgress`,
`Favorite`, `Playlist`, `UserChannel`, `Tombstone`), in the App Group
container, `cloudKitDatabase: .none` with manual `CloudKitSyncService` sync —
the same CloudKit container as the Apple TV, so an iPhone syncs WITH the TV
(Decision 022). Sign-in is optional and gates ONLY sync; never call CloudKit
on a signed-out install (the launch gate).

9.4 **Every synced mutation goes through `SyncNudge`.** Insert/update →
`ctx.save()` + `SyncNudge.nudge(ctx)` (debounced push/pull). Delete →
`SyncNudge.recordDeletion(key, in: ctx)` (tombstone, #11b) INSTEAD of a bare
`ctx.delete` — a bare delete resurrects on the next pull. Tombstone key
prefixes in use: `fav:`, `pl:`, `ch:`.

9.5 **UserDefaults keys are shared with tvOS by name** (`hideAdultContent`,
`hiddenCategories`, `autoplayMode`, `hideWatchedOnHome`) so a preference means
the same thing on both platforms even though the value is per-device. New
preferences reuse the tvOS key, or define one key for both — never an
`ios`-suffixed twin.

9.7 **A model that names a FILE on this device is device-local and never
synced** (Decision 099). `DownloadedFilm` is registered in the container but
excluded from `CloudKitSyncService` and from §9.4's tombstone discipline: a
bare `ctx.delete` (via `DownloadManager.remove`) is CORRECT here and nowhere
else. Favorites and progress record an intention, which is true on every
device; a download records bytes on one. Syncing it would put a title in the
iPhone's Downloads that exists only on the Mac. Any future model of this kind
(a cached render, an exported file) follows the same rule and says so here.
Whether a film is present is asked of the FILE SYSTEM, never of the row —
a row can outlive its file.

9.6 **No new state without a home** (tvOS-DESIGN §1.7). Persisted user state
maps to the §9.3 models (+ sync per §9.4) or a §9.5 default — nothing ad-hoc.

---

## §10 — Out of scope on iPhone/iPad (intentional)

Per PARITY §5, lean-back/10-foot idioms do not port to the phone:
- **Party Play** (muted ambient wall) — 🔮 iPad-leaning at most; not iPhone.
- **Cover-art screensaver with idle auto-trigger** — idle takeover is a
  10-foot idiom; at most a future explicit ambient mode on iPad.
- **Top Shelf** — n/a (WidgetKit is the iOS analog, §5.8).
- **VHS effect overlay** — future polish, reuse the Metal shader if ever.
- **A second sync island** — Apple devices sync via CloudKit only; Google
  Drive App Data is the Android/Web island (Decision 028). No cross-ecosystem
  sync.
- **Custom transport chrome** — §8.1/§8.5; we don't rebuild the scrubber.

---

## §11 — Anti-patterns (never)

11.1 A fifth content tab, or Settings as a tab (§2.1). 11.2 A per-view
`navigationDestination` for a shared route (§2.3). 11.3 `NavigationLink` to a
catalog screen instead of `router.push` (§2.4). 11.4 `fullScreenCover` for
anything but playback, or `fullScreenCover(isPresented:)` around
data-dependent content (§4.4). 11.5 `AVPlayerItem(url:)` for remote video, or
playback without the audio-session activation (§8.1–8.2). 11.6 A second
autoplay/queue engine (§8.3). 11.7 Persisting WatchProgress from channel
lineups (§8.4). 11.8 Resolving a featured shelf by contentType (§5.2). 11.9 A
shelf under 6 items (§5.4). 11.10 A bare `ctx.delete` on a synced model
(§9.4). 11.11 Direct `CatalogDB`/URLSession access from a view (§9.1). 11.12
A brand color for content meaning or a semantic accent for chrome (§7.1).
11.13 Custom font sizes outside navigation tiles (§6.1). 11.14 Porting a tvOS
focus rule into iOS files or this doc's inversions back into tvOS (§4.1).
11.15 A grid/list/sheet without all four states (§4.2). 11.16 A tombstone or
`SyncNudge` call on a device-local model (§9.7). 11.17 Answering "is this
downloaded?" from a database row rather than the file system (§9.7). 11.18
Wrapping a downloaded file in a resilient loader or an HLS master (§8.7).
11.19 Auto-downloading anything the viewer did not ask for by name — no
predictive pre-caching, no "for your trip" suggestions (the learning-
orientation gate: the viewer chooses what they carry).

---

## §12 — The tests (run before any surface ships)

12.1 **Competent-designer test** — could a peer rebuild this screen from a
one-paragraph description? If no, you added decoration; strip.
12.2 **Verb test** — what verb does this own? Colliding with one of the four
tabs' verbs (browse-curated / browse-all / find / saved)? Structural bug;
resolve first.
12.3 **Depth test** — count pushes from the tab root. >2 → scope/sheet/tab,
not another push (§1.5).
12.4 **Parity discipline** — `PARITY.md` is updated in the SAME change set as
any user-facing feature, and the proposal/commit quotes this doc's rule
numbers (e.g. "per iOS-DESIGN §5.3"). A feature that exists on tvOS but lands
differently here must be the *native idiom* of the same verb — name the tvOS
rule it mirrors or deliberately inverts.

## §8.8c — the mix controls are a 0–10 level, and auto-duck is a control

The same rule as tvOS-DESIGN Rule 8.8c, because it is a statement about people
rather than about televisions. Owner, 2026-09-20: *"a scale of 0 to 10 rather
than ... decibles that most people won't understand."*

- **0–10, with 8 as unity** — the source's own level and the default, so a host
  who never opens the panel is already there. 0–8 cuts 5 dB a step to silence;
  8–10 boosts 3 dB a step to the mixer's +6 dB ceiling. `MixLevel` in
  `Studio/StudioAudio.swift` is the one conversion, shared with the television.
- **`Slider` stays.** It is the native control on this platform — it is
  `@available(tvOS, unavailable)`, which is the only reason the television
  draws its own. Only the SCALE and the readout changed, and the value is
  shown beside it because a host needs a number they can say out loud.
- **The meter reads on the fader's own scale**, not linearly. A linear 0–1
  meter draws 2% for speech at RMS 0.02, which is how a working microphone
  reads as a broken one.
- **Auto-duck is a toggle, not a sentence.** Both panels used to STATE that
  "the film drops 12 dB automatically while you are talking". A host who sets
  Film to 9 and then speaks hears it drop anyway and reasonably concludes the
  fader is broken. Manual has to mean manual.
