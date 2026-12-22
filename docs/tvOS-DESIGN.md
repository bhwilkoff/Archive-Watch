# Archive Watch — tvOS Design (BINDING)

**Binding.** Every new view, tab, shelf, sheet, overlay, mode, filter, or
toolbar item on the Apple TV app must trace to a rule in this document. When
something feels overwhelming or inconsistent, **fix this document first, then
fix the feature.** Proposals (and commits) cite the rule they implement,
e.g. "per tvOS-DESIGN §2.3."

Division of labor with the other docs:
- **This doc** = the *binding contract*: information architecture, surface
  taxonomy, the design system, and the per-feature IA decisions.
- **`docs/tvos-playbook.md`** = the *implementation recipes* (focus APIs, card
  sizes, image pipeline, animation values). Non-binding how-to; cite it for
  mechanics.
- **`DECISIONS.md`** = the *why* behind non-obvious rules. Each binding rule that
  isn't self-evident has a DECISIONS entry.

---

## §1 — Principles (the why)

1.1 **Lean-back, then lean-in.** The default mode is wandering a repertory
cinema at 10 feet. Every surface must work as pure browse, but should offer at
least one door to curiosity (a connection, a "what is this?", a fact). A surface
that only enables passive consumption violates CLAUDE.md "Why we build" — give it
one lean-in affordance. (Applies hardest to the ambient modes, §9.)

1.2 **Focus does the work.** The focused element is the chrome. Surrounding
elements stay quiet. Density comes from removing chrome, not adding decoration.

1.3 **One verb per top-level surface.** Each tab owns a distinct user verb
(browse / tune in / search / save). Two surfaces competing for the same verb is a
structural bug — resolve before shipping (the verb test, §12.2).

1.4 **Depth ≤ 2 from any tab root.** Tab → list/grid → detail. A would-be third
push must instead be a scope, a sheet/overlay, or a different tab (§12.3).

1.5 **Back is sacred.** Never intercept Back outside the player or a modal
(playbook §8.2 — App Store rejection risk). Every full-screen mode (§9) has a
visible exit and honors Back.

1.6 **Highest quality, faithfully presented.** Archival content gets the same
visual dignity as modern streaming. Never degrade source quality for convenience
(Decision 021); never show a placeholder where real art can be earned (§7).

1.7 **No new state without a home.** Any persisted user state (favorites,
playlists, progress, watched, preferences) maps to the data model in §10 and, for
synced state, the account store (Decision 022).

1.8 **Voice: a programmer's note, never a parser's.** Every shelf/section
**subtitle** reads like a line from a repertory cinema's programme — a knowing,
warm invitation to *watch*, written the way the curator actually talks. It names
what makes the films worth your evening, not how the database found them. This is
the operational form of CLAUDE.md "Why we build": copy should open a door to
curiosity.
- **Banned** (the parser tells): pipeline/metric language — "Most downloaded",
  "catalogued on Wikidata", "filter: X", "Pre-1970 animation", "items", "results",
  "tap to…", raw counts as the whole subtitle. The viewer never sees how the
  sausage is made (downloads, sources, tiers, queries).
- **SUPERSEDED 2026-09-27 for anything a model would write.** Owner,
  2026-09-26: *"I don't want AI making lists and writing copy. Any time we can
  use metadata or user copy/categorization from archive.org."* A shelf subtitle
  is now a plain fact about where the list comes from ("Highest rated on IMDb",
  "Most reviewed on archive.org", "Rarely watched on archive.org"), or the
  words of a human editor or of archive.org; the voice below applies only to
  what an editor writes by hand.
- **Wanted** (the programmer's note): evocative + specific, ≤ ~8 words, present
  tense, concrete nouns. The bar is the copy that already works —
  *"The magician who invented cinema"*, *"How they reported the 20th century"*,
  *"Shadows and second thoughts"*, *"High craft, low traffic"*. Popularity becomes
  *"What everyone's watching this week"*, not "Most downloaded".
- **Titles stay plain.** Nav/section *titles* ("Collections", "Continue Watching",
  "Directors") and empty-state guidance stay clear and scannable (§1.2, clarity
  over cleverness) — the voice lives in the **subtitle**, not the label. Don't make
  a heading cute at the cost of legibility at 10 feet.
- Shelf copy lives in `featured.json` (`subtitle`) and
  `shared/editorial/collection_metadata.json` (`blurb`); curators edit it there,
  not in Swift. New shelves cite this rule.

---

## §2 — Information architecture

2.1 **Tab budget = 9, hard ceiling.** The sidebar (`TabView(.sidebarAdaptable)`)
currently holds 8. A new surface earns a tab ONLY if it owns a distinct top-level
verb (§1.3) AND would be buried if nested. Default to nesting. Adding a 10th tab
requires removing or merging one first.

2.1a **The sidebar is the system's and opens collapsed, focus on Home's hero** (owner, 2026-09-28: *"We want native
implementations wherever possible, so a custom sidebar doesn't make sense."*; 2026-12-21: *"Can you apply the same fix
for the sidebar on Archive Watch if it is working so much better (1 second vs 20 seconds) or at least document it for
that project so that it gets picked up?"*). This replaces the 2026-09-28 reading that the launch hold was to be accepted:
the sidebar stays Apple's (`TabView` + `.sidebarAdaptable`, the pill, Left or Menu to open it, Select to choose) and
nothing about it is hand-built. Only launch focus changes. A bare TabView hands its sidebar first focus and keeps it
until the sidebar's own timer (Ben Bedroom, tvOS 27.4: about 8 s after the sidebar appears); while it is open the
content is not in the focus tree, so no SwiftUI focus call reaches it. `SidebarLaunchFocusHost` hosts the TabView in a
`UIHostingController` containing both the sidebar and Home; when the sidebar takes focus without a press it names
`SidebarLaunchAnchor` (an invisible view behind Home) as its preferred focus environment for one update. Focus in the
content collapses the sidebar, and the anchor hands it to the hero banner (`HeroCarousel`, `launchClaim`).
Measured 2026-12-21, Release, 5 cold launches each, milliseconds from process start to the hero focused:
**3.26 to 3.34 s** against **10.99 to 11.19 s** for the bare TabView (same build, `AW_LAUNCH_FOCUS=system`). About
2.7 s of both is catalog load before the shell exists.
Launch links and doors (cold deep link, Top Shelf, `AW_START_*`) wait until the host's `viewDidAppear` (`shellReady`):
a path set before the host was on screen left Home in the focus tree under the pushed page (the hand-off focused Home's
anchor behind Detail, and Play got focus at 12.3 s). Detail carries its own anchor that hands launch focus to Play, so
a cold deep link focuses Play at 3.6 to 3.8 s and `play/` starts the player at 4.6 s (Release, Ben Bedroom,
2026-12-21). An anchor made after the hand-off ends never takes focus.
Limits: it stands down at the first swipe or arrow that moves focus, a Menu press, focus reaching content another way,
or 5 s; a launch into another tab or a pushed page other than Detail has no anchor and keeps the system behavior; it depends on the
sidebar being a `UICollectionView` (re-measure on each tvOS release). Anything added around the TabView that is a
preference (`preferredColorScheme`) stays outside the host. `AW_LAUNCH_DIAG=1` logs `AWFOCUS` lines and mutes players.

2.2 **The canonical tab set** (v1 target):
Home · Movies · TV Shows · **Channels** · Collections · Search · **Library** ·
Surprise · Settings. Changes from today: **Channels** is added (§9.1 earns a tab
— a distinct verb, "tune in," and the flagship differentiator); **Library**
replaces the standalone Favorites tab and absorbs Favorites + Playlists + Watched
(§10). That is 9 — the ceiling. Anything else nests.

2.2a **Modes open from Surprise** (owner, 2026-09-28: *"All of the other platforms put party play, screensaver and cartoons in the surprise section. Is there any way to put them into that section on Apple TV as well?"*). Cartoons, Party Play and the cover-art wall are Surprise tiles that push their page (`ModeRoute`) onto Surprise's own stack; Back returns to Surprise. They are not sidebar entries. The sidebar holds ten: Home, Movies, TV Shows, Channels, Collections, Search, Library, Surprise, Watch Together, Settings.

2.3 **What nests, and where** (binding placement for the backlog):
- **People / cast / crew / characters (#4)** → reached from Detail; a
  detail-class destination in the active tab's `NavigationStack`. NOT a tab.
- **Documentary (#7)** → a category: a Movies facet + a Home shelf. NOT a tab.
- **Public Domain Day (#15)** → a Home seasonal section + a "by year" scope
  inside Browse. NOT a permanent tab.
- **Cartoon mode (#2), Party/background play (#3)** → **modes** (§9), launched
  from Home and Settings, NOT tabs.
- **Cover-art screensaver (#14)** → system idle surface (§9.4), not navigable.
- **Sharing (#16)** → an action on Detail/player (§8), not a surface.

2.4 **Home is the front page, not a junk drawer.** Home composes hero + a bounded
set of shelves (curated, dynamic, Continue Watching, category, decade, director,
hidden gems, seasonal). New Home shelves must declare a removal/empty rule
(universal-feature-states) and respect the post-1977 rights gate
(home_filters memory / CatalogDB `homeAnd`).

2.4a **New to Archive Watch** (`new-arrivals`, owner 2026-09-25: "Yes, all platforms"): the films the catalog GAINED in the last 45 days, from each item's `addedAt` stamp. Membership is computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050) and gated by the MARQUEE's evidence bar rather than the shelf rule (`new_arrival_rights_ok` = `hero_safe`; owner 2026-10-14, *"often items that are not fully vetted"*: the newest titles have had the least time in the audits, and studio features on `presumed_pd` and wrong-match years were reaching the row), plus professional art and plays. Only the stamp counts: an item with no `addedAt` is not new. It is the SECOND featured shelf in the canonical order, after `popular-features`, and it obeys this platform's shelf floor: a quiet month has no row, never an apology.

2.4b **An Hour or Less** (`hour-or-less`, 2026-09-26, from the Orphaned Films research, adapted): feature films (not documentaries, which have their own shelf) whose upload runs 40–60 minutes — the B-westerns, second features and programmers this catalog is rich in (about 1,200 titles). A plain rule over `runtimeSeconds` and `contentType`, computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050), gated like every shelf; no model picks it and no copy is written for it (CLAUDE.md). "Under 90 minutes" was measured and refused: 8,093 of 11,006 features already run under 90, so it would describe the catalog rather than help someone choose. It sits after `wikidata-pd` in the canonical order.

2.4c **Tonight** (2026-09-26, WEB-DESIGN §4.1c): the hero leads with the pipeline's film for the device's local date, read once a launch from `tonight.json` (`Services/Tonight.swift`, the same schedule every platform reads) and gated again by `isHeroRightsSafe` and a backdrop; its eyebrow reads TONIGHT. No file, no entry, or a film that fails the gate: the hero is unchanged. On tvOS the eyebrow replaces the category line.

2.5c **Scenes** (2026-09-26, WEB-DESIGN §4.4e): Detail carries a row headed **Scenes** before More Like This: up to 12 of archive.org's own per-minute frames of the copy that will PLAY (`ArchiveVersions.scenes`), 360x270 in the native `.card` button style (never `.plain`), each labeled with its time, in its own focus section; Up returns to Play as it does from More Like This. Select opens the player at that second, and a chosen frame beats every saved resume position (`PlayerScreen(sceneStart:)`). Hidden under four frames.

2.5 **Every list/grid/shelf/sheet declares all states.** loading · loaded ·
empty · error — each user-visible (CLAUDE.md). Empty states must contain a
focusable element or focus traps (playbook §2.5; the Favorites empty-state bug).

---

## §3 — Surface taxonomy (the only allowed shapes)

Every UI maps to exactly one. A new shape needs a new rule here first.

3.1 **Tab** — a top-level verb (§2.1). Sidebar entry + `NavigationStack`.
3.2 **Shelf row** — horizontal, lazy, focus-reveals title (playbook §3.3, §9.3).
3.3 **Grid** — paged/lazy browse with facets (Movies, Collections, search results).
3.3a **Length** (2026-09-26, from the Orphaned Films research): Browse filters by how long the upload runs — *Any length · Under 60 minutes · 60 to 90 minutes · Over 90 minutes* — the same bands on every platform (Apple/Android `RuntimeBand`, web `LENGTHS`, index column 17 `minutes`). Bands were chosen from the catalog (~12% / ~60% / ~28% of features); an unknown runtime never matches. Words, never abbreviations.
3.3b **Search leads with films** (2026-09-28, iOS-DESIGN §4.2b parity): Films & Shows first, then Episodes as one row of five with "Show all N episodes" at its end; result titles wrap to two lines. Before a query the surface shows only a quiet glyph — the field's prompt already names what can be searched. **Ranking** (shared `CatalogDB.search`, every Apple platform): an exact title, then a title that starts with the query (or with "The" + it), then a title or director containing it, then designed art, then popularity; FTS rank only breaks ties. **Since 2026-12-16** a director's full or last name leads with their films, then a television show whose name holds the query as a word (four letters or more) leads titles that merely start with it, and an upload that belongs to a show never stands ahead of one: "ozzie" -> The Adventures of Ozzie and Harriet (was an episode), "buster keaton" -> Cops (was a documentary). Measured on the catalog: "metro" -> Metropolis (was a 1896 park film), "his girl" -> His Girl Friday (was a cartoon), "hitchcock" -> his films (was a TV series and newsreels).
3.4 **Detail** — hero backdrop + metadata + actions + "more like this"; Play
auto-focused (playbook §9.4). People pages are a detail variant.
3.4a1 **A rating names its crowd** (2026-10-27, Decision 171): a series page's facts carry IMDb's rating of the show with the film Detail's star (white, not gold, since 2026-12-16: color is for the one main button and for category tags) and vote count, or "TVmaze 8.9" where IMDb has none; archive.org's reviewers keep the community row. Top Rated orders by `ratingRank`, never by a raw rating.

3.4a3 **A row in a panel** (Choose Version, Add to Playlist; 2026-12-16): `PanelRowStyle`, one rounded
shape that lightens and takes a white outline under focus, its check white. The system `.card` drew a
square highlight inside the rounded row.

3.4a2 **An episode wears its own picture** (2026-12-16, every platform; done in the pipeline). A still
from TVmaze or TMDb when it is that episode's alone; otherwise a frame of the episode's own file
from archive.org. One picture is never repeated down a season. Cards in a row share a top edge,
whatever the length of their titles.

3.4b **A series page leads with one play action** (2026-09-28): a Play button, auto-focused, that names the episode it plays — "Resume S2, E4" when the most recently watched episode was left partway, "Next S2, E5" when it was finished, otherwise "Play S1, E1" (the first playable episode). It plays in the episode player; the episode cards still open each episode's own Detail.
3.4c **Prose shares an edge with what is above it** (2026-09-28, owner: *"Is there a reason why the summary/description text … doesn't take up the same space as every other interface element?"* — answered "align to a column"; IPAD-DESIGN §3.1a). On Detail the tagline, synopsis, its provenance and the facts are exactly as wide as the action row (Play and its circles, measured), so their right edge is the row's. On a series page the row is three controls (~620 pt), too narrow to read, so the overview takes the width of the hero text above it (title, facts, actions), held between 900 and 1100 pt.
3.5 **Sheet / overlay** — transient, dismissible, focus-restoring (player info,
settings, share, skip). Never a nav push (§1.4).
3.6 **Mode** — a full-screen lean-back takeover that replaces the shell while
active, with a visible exit + Back (§9). Channels, Cartoon, Party, Screensaver.
3.7 **Player** — `AVPlayerViewController` baseline + the resilient loader
(Decision 021). Custom chrome only as overlays (§8).

**A pasted archive.org link opens what it points at** (2026-09-26): an archive.org or archivewatch.org `details`/`download`/`embed` link typed or pasted into Search returns the film we keep, or the film a merged upload became (`item_aliases`), and otherwise nothing — never a guess. One rule in the shared search query (`CatalogDB.search` / `CatalogDatabase.search`, parser `ArchiveLink` / `archiveIdFromLink`), the same table as the web (WEB-DESIGN §4.3b).

**"Something wrong with this film?"** (2026-09-26, from the Orphaned Films research): a quiet way to report a wrong match, synopsis, a film that will not play, or a rights question. It opens a pre-filled GitHub issue form (`.github/ISSUE_TEMPLATE/film-problem.yml`) carrying only the film id and where it was seen — nothing is sent until the viewer submits it, and it needs no server. Phones, tablets, Mac and web open the form; a television shows it as a QR code for the phone. Never a primary control: a menu item or a closing link.

---

## §4 — Typography (binding; mechanics in playbook §4)

4.1 **Six levels, period.** Three weights × two sizes, on the tvOS ramp
(76/57/38/29/23). Body floor 29pt; never below 23pt. A seventh level is refused —
refactor (CLAUDE.md density rule). Use the tokens (`TVType`), never a number:
`tools/test_tv_type_scale.py` refuses one (2026-12-16: there were thirty sizes; a
poster's title was 19pt, its tag 15, and a section heading outsized its page's
title). Page titles are `.title`, every row's heading `.heading` semibold, with no
colored dot before it. An icon may have its own size.

4.1a **Reading surfaces follow Text Size** (tvOS 27 Dynamic Type, 2026-09-28).
Detail, the series page, the full-text page, Subtitles, Choose Version and the
playlist sheets set type through `.scaledFont(_:weight:design:)`
(`Components/TVType.swift`): the default Text Size renders exactly the ramp, and
every other size scales it with the ramp level the size belongs to. Tokens:
`TVType.display` 76 · `.title` 57 · `.heading` 38 · `.body` 29 · `.meta` 23. Never
a fixed `.system(size:)` beside a semantic font on these surfaces — at large sizes
the two read as different apps. What would run off the screen stacks instead
(`isAccessibilitySize` + `AnyLayout`: the facts row, and Detail's icon circles
under Play); a hero grows downward from its backdrop's height.

**Browsing surfaces (second pass)** scale the same way: page titles, the Home
hero's eyebrow/title/facts, poster and episode captions under their art (Home,
Browse, TV Shows, Continue Watching, Cartoons), shelf headers, the poster zoom and
Cartoons' headings and Play All. Art never resizes; a caption takes its lines (a
Cartoons caption's fixed 50pt became a minimum). **Held at the default size, on
purpose**: text INSIDE a fixed-size card — category and decade tiles, Collections
cards (320pt), Surprise tiles (200pt), a Continue Watching card's time-left line,
the poster category chip — because a card that grew would break its row's grid
and one that did not would clip; the card's subject is repeated on the page it
opens. And the **Channels guide** (`.dynamicTypeSize(...DynamicTypeSize.large)`):
its blocks are sized by minutes and its rows by the rail, so text cannot reflow
into them; focus names a program in full. Icons stay fixed everywhere.

4.2 **No synopsis at 10 ft on transient surfaces** (hero, shelf, channel banner).
Synopsis lives on Detail and the player info overlay only.

---

## §5 — Color & materials (binding)

5.1 **Brand vs semantic split is absolute** (Decision 013). Brand chrome:
marquee orange `#FF5C35` (primary/CTA), accent blue `#0047FF`. Per-category
semantic accents (Feature Film/Classic TV/Silent/Animation/Newsreel/Documentary/
Ephemeral/Short) carry *content meaning only* — never use a brand color for
meaning, never a semantic color for chrome.

5.2 **Dark-first.** Reserve brightness for the focused element. Liquid Glass
(`.glassEffect`, tvOS 26) is the material; no `.ultraThinMaterial` holdouts
(prior native pass). Per swiftui-liquid-glass: glass on key interactive surfaces
only, never decorate everything.

5.3 **Three buttons, one look each** (owner, 2026-12-16: *"buttons are malformed
... significant updates to our overall design language"*; chose the quiet
cinematheque). A page has ONE **primary** button (`PrimaryCTAStyle`, marquee
orange on every page, never the film's category color). Every other text button,
including a Menu in a page header, is **secondary** (`BarButtonStyle`: neutral
capsule, white with black text when focused). An action that is only a symbol is
**icon** (`CircleIconStyle`, one fixed diameter). A label never draws its own
background inside a styled button: that is how Sort became a capsule in a capsule.
Call sites say `.primaryButton()`, `.secondaryButton()` or `.iconButton(isOn:)` and
nothing about type, padding or color (`FocusableStyles.swift`; iPhone and Mac use
the same names, `Components/ButtonRoles.swift`). The primary keeps its orange when
focused and takes a white ring; the others fill white. An icon that is set
(favorited, watched) is the filled symbol in orange.

5.4 **A choice has four looks, not two.** Unset, set, focused, and focused-and-set
are all different (`ChipButtonStyle`, `FilterRowStyle`): focus is the white fill,
set is the checkmark. Pressing a focused control must visibly change it.

5.5 **Filters are a panel beside the films.** Apple's guidelines: pop-up and
pull-down buttons are not supported in tvOS, and *"a split view can work well to
help people filter content. When people choose a filter category in the primary
pane, your app can display the results in the secondary pane."* Counted on our own
lists (2026-12-16), Genre plus Decade costs 25.7 remote presses on six chip rows,
21.7 in a panel and 20.7 in a row of menus; only the panel keeps the films in
view. So `FilterPanel` opens on the leading side, lists each facet with its current
value, and a facet opens its values in place. Every facet combines with every
other; a list offers only values that give results, each with its count; the films
update at once, with no Apply (people here are exploring); Clear all appears once
anything is set. Same component on Movies, TV Shows and Search. **In Search the filters are part
of the query** (`CatalogDB.search(_:facets:)`), so a count is of every match, not of
the first 200; TV Shows there means series, specials and episodes; filters hold
while a search is typed and clear with it.

5.5a **A channel is made from the same lists** (2026-12-16). Create Channel offers
Genre, Type and Decade from `facetOptions`, each narrowed by the others and showing
its count, on every app. Fixed lists let a viewer save a channel that matched
nothing and then never appeared. **A category hidden in Settings hides exactly what
its own page shows**, in collections too: Documentary by genre, TV with its specials
and episodes, and Surprise drops its tile. Commercial breaks keep their own switch.

5.6 **A poster grid fills the width between the margins**: seven 200pt posters (Movies,
Search, Library), six 240pt (TV Shows, playlists, Public Domain Day), or
five and four beside an open panel.

---

**Public Domain Day** (2026-12-16, one page on every app; the rule is here and in the other two design docs). Chips are the years the films were MADE, as printed under them, newest class to 1923: no class entered by age between 1998 and 2019. The sentence says when each entered. Until January 1 a phone, tablet or Mac offers **Remind Me**: three reminders kept on the device, in the owner's words (`docs/PUBLIC-DOMAIN-DAY-COPY.md`), never a fourth, with a way to turn them off; a refusal names itself and opens Settings. A television has no notifications and shows no button. The page leaves out what is never recommended (Decision 149). **From December 26 to January 8 its Home row stands directly under the hero** (owner, 2026-12-16) and claims its films before any other row; the rest of the year it keeps its place. The row opens the page all year: a heading with a chevron on a phone, a See All button on the Mac, a See All tile at its end on a television.

## §6 — Focus contract (binding; APIs in playbook §2)

6.0a **Nothing is printed over a poster but the watched mark** (2026-12-16). The
kind ("SHORT", "SILENT") covered the title on many posters and no other app had it;
runtime and the page say it. A Continue Watching card is one size, 320 × 180, for
every kind: a still fills it, a poster is shown whole (Decision 097), the bar is on
the card and the time left is under the title, rounded up, never "0m left". Era
tiles are neutral: the category colors mean a kind of film (Decision 013).

6.1 The five unbreakable rules hold everywhere: dark-first/29pt/90×60 safe area ·
Back sacred · full reachability · **never `.buttonStyle(.plain)`** · preserve
focus by stable id, not index.

6.2 Initial-focus surfaces (hero, first landing, mode entry, player) claim focus
imperatively on appear (playbook §2.4). Every new mode/overlay declares its
default focus and its focus-restoration target on dismiss.

---

## §7 — Artwork (binding)

7.1 **Real art first.** Posters resolve through the enrichment cascade
(Decision 008). Where none exists, generate a cover from frames + faces (#13,
Phase 4) before falling back to the procedural poster. Never ship a modern poster
on a vintage title — image, synopsis, and title must agree (the #20 rule; metadata
quality program).

7.2 Decode to displayed size via the custom `ImageLoader` (playbook §7), never
raw `AsyncImage` in grids.

---

## §8 — Player surfaces (binding; governs #5, #8, #9, #10, #16)

**§8.0 A film that will not play (every platform; owner, 2026-12-16; Decision 194).** The
viewer asked for the film, not the file. A copy that does not start in 25 seconds, fails,
or cannot be decoded is answered with another copy of the same film at the same place, up
to four, with nothing said. Only when none plays does the screen say so, with Try Again
and Back. A film that stops in the middle gets its own copy once more first.

8.1 **The native player owns transport.** We add only overlays/sheets, never a
parallel transport. All remote video flows through `ResilientStreamLoader`
(Decision 021); buffering per `tunePlaybackBuffering`.

8.2 **In-player settings are one sheet (§3.5), not nav.** Subtitles, audio track,
playback speed, and the per-video autoplay override live in a single transport
sheet. Surface a control only when it has ≥2 real options (hide a single audio
track / single quality) — honest affordances (§1.2).

8.2a **Audio Sync is a power-user item in that menu, never a button.** Some
uploads carry sound that drifts from the picture (a viewer's 1971 *Hee Haw*;
the owner approved an unobtrusive power-user setting, 2026-11-21). The movie
and episode transport menus carry **Audio Sync**: a submenu from "2.0 s
earlier" through "Original" to "2.0 s later" in 0.1 s steps (`AudioSync` in
`TVAssetChooser.swift`, shared by both players), showing the chosen value as
its subtitle only when it is not Original. Rules:

- **It moves the sound, never the picture.** The remux (Decision 106) rewrites
  only the sound track's `tfdt`, so the playlist, the scrubber, the duration,
  seeking and file subtitles stay on the picture's timeline exactly as at
  Original. A later sound stops at the picture's end; an earlier one loses its
  first moments. Original is byte-for-byte the remux that existed before
  (`tools/test_fragmenter_audio_offset.swift`).
- **A choice rebuilds the player at the same moment** (the Version switch's
  shape), and any value but Original plays through the remux on every tvOS,
  27 or not, because the remux is the only place the sound can move without
  re-encoding.
- **It lasts for the film on screen.** The next film in a lineup or the next
  episode starts at Original; nothing is stored. Drift is a property of one
  upload, so a remembered value would be wrong for the next one.
- **Hidden while a broadcast is live** (the rebuild would pull the film from
  under the Studio's engine) and **hidden for a film known to have no sound
  track**.
- Automatic captions are transcribed from the source's own sound, so they keep
  the source's timing, not the moved sound's.

8.3 **Info overlay** shows title/synopsis/cast + next/prev episode; dismissible;
does not pause unless the user does (#9).

8.4 **Skip intro/credits (#8)** is a transient, focusable, auto-appearing/-fading
affordance anchored to per-title timestamps; pairs with autoplay-next (§9.5).

8.5 **Autoplay (#10)** has a global default (Settings) and a per-video override
(8.2 sheet): same show / same category / same year / off. Runs on the §9.5 engine.

8.6 **Sharing (#16)** is an action surfaced on Detail and in the player sheet.
tvOS has no share sheet → hand-off via QR + deep link (`archivewatch://item/{id}`)
and archive.org URL; AirPlay is native.

8.7 Suppress the asset's bogus embedded year and publish Now Playing artwork via
`commonIdentifierArtwork` (prior work, playbook §8.6).

8.8 **Watch Together Studio is the PLAYER plus overlays (§3.7 + §8.1), never a
§3.6 mode.** The Apple TV is the box the owner watches on, so it is also where
a watch-along is produced: the film on the television, an iPhone on the table
as the camera and microphone through Continuity Camera. The Studio adds a
health readout, a layout/faders/cards sheet (§8.2's one-sheet rule) and go-live
as overlays over the same `AVPlayerViewController` and the same resilient
asset. Its frames reach the encoder through an `AVPlayerItemVideoOutput` and
its audio through an `MTAudioProcessingTap` — both OUTPUTS on the item the
player already has, so §8.1 and §11.4 hold. Specifics:

- **The Continuity Camera picker is a §3.5 sheet presented FULL-SCREEN**, which
  is Apple's own requirement for `AVContinuityDevicePickerViewController`. It
  is a **one-time** step: a paired phone is found by a discovery session
  afterwards, so the Studio must never demand the picker per show.
- **The microphone is an `AVAudioSession` port, not a capture device**, and
  `.playAndRecord` is only legitimate once such a port exists — raising it
  earlier fails and a failed activation stops `AVPlayer` dead
  (docs/WATCH-TOGETHER.md §9).
- **No camera is not an error.** A paired phone may be absent, asleep or
  carried away mid-show; the program continues film-only and says so.
- Only films `StudioRights.canGoLive` clears are offered (WATCH-TOGETHER §3.4).
- **A ONE-TIME CONFIRMATION carries the §3.4a warning, because a television
  has no informed moment.** On iOS and macOS a host reads
  `StudioRights.hostWarning` on the surface where they then press Go Live, so
  pressing it IS an informed action. tvOS starts the Studio straight from the
  transport menu — there is no sheet to read and nowhere to put a paragraph —
  so the first broadcast on a device asks for the risk to be accepted
  explicitly: the warning, **Start the broadcast** and **Not now**. It is
  asked ONCE per device and never again, because a dialog a host has already
  answered is chrome, and chrome in front of a broadcast is worse than
  nothing. Stored in `UserDefaults` — there are no accounts on this platform
  (§10.2) and this is a device fact, not an identity one.
  An ineligible film still shows the entry point, disabled WITH its reason —
  §2.5's "no empty state without a focusable element" applies to explanations
  too.

---

## §9 — Modes: lean-back takeovers (binding; governs #1, #2, #3, #14)

9.0 **Definition.** A mode replaces the navigation shell with a full-screen
experience driven by the **continuous-playback engine** (one shared service:
queue → autoplay-next → transition; roadmap F4). Every mode: (a) has a visible
exit + honors Back (§1.5); (b) declares default focus (§6.2); (c) includes one
lean-in affordance (§1.1) — a press reveals "now playing / what is this / more
like this"; (d) never degrades quality (§1.6).

9.1 **Channels (#1)** — a tab (§2.2). A channel = a saved query (era / genre /
collection / user-built from full-DB filters) realized as a continuous now/next
lineup with a guide. The lean-in affordance is the guide + "jump to this title's
detail."

9.1b **The guide names what is focused, above the grid** (2026-12-16; Apple TV, Google TV, Fire TV). One line of title and one of facts (channel, times, year) stand over the ruler and follow focus, so a five-minute cartoon is named in full and **no block changes size**: the block used to widen to 460pt under focus, which pushed its row along. Guides solve short programs one of those two ways; only this one keeps the time axis true. A block carries its title and nothing else, two lines, one when it is narrow, none when it is a sliver. The line and the ruler stay while the rows scroll. Blocks are neutral on every platform: the program on now is the lighter fill with a thin bar of its channel's color; the color is not a fill (§5.3, the quiet cinematheque).

9.1d **A channel with nothing to play stays in the guide** as "Nothing to play", and selecting it asks whether to delete it (TV-DESIGN §4.6i; every app).

9.1c **Up and down change channel** (owner, 2026-09-29: *"Yes on up and down for Apple TV and Mac channels players."*). In a channel's player, an up or down CLICK on the clickpad (`UIPress.PressType.upArrow` / `.downArrow`, `ChannelSurfPresses`) moves one channel and joins its program where it is now; a banner names the channel and the program for four seconds, inside the overscan band. Presses, not swipes: a swipe down still opens the player's info panel, and left/right keep scrubbing. The rule for which program and where is one function for every platform (`GuideChannel.surf`). Party Play and Cartoons are not channels and do not surf. **AVKit's own recognizers must wait for ours** (`shouldBeRequiredToFailBy`, only for recognizers taking the same press): without it AVKit never offers the press; recognizing simultaneously, one press changed channel AND opened AVKit's info panel, which swallowed the next press — every other press was lost (measured on Fireplace, 2026-09-29).

9.1a **One clock.** Owner, 2026-09-27: *"Move forward with a single clock. If you need a time zone to organize around, you can choose UTC, but all times should show as their local times when they look at channels. This should only be to sync all titles to the same time."* Preset channels play the ONE UTC timeline the
pipeline publishes (`channel-schedule.json`, `tools/build_channel_schedule.py`),
read through `Services/ChannelSchedule.swift` and cached in Caches; a program
this device's DB lacks airs from the file's own title and address, so no slot is
dropped and no time moves. Times are drawn in the viewer's zone and locale. No
file and no cache is an error state with Retry — never a locally computed
schedule. User channels are personal and keep the local `ChannelScheduler`.

9.2 **Cartoon mode (#2)** — a mode scoping the catalog to animation with a
simplified, large-target, kid-safe shell (adult filter forced on) and autoplay.
Launched from Home/Settings. Lean-in: big "what's this?" reveal.

9.3 **Party / background play (#3)** — a mode: video-only, **muted by default**
with an audio toggle, autoplaying a curated high-contrast / visually-interesting
queue. Lean-in: a press reveals title + "play with sound / open."

9.3a **Every ephemeral lineup owes the viewer three verbs** (2026-09-14). A
lineup the viewer did not choose — Party Play, a channel, a marathon — raises
exactly three questions, and each is a transport-bar action on `PlayerScreen`:
**Play with Sound / Mute** (the audio toggle 9.3 promised), **Open Title**
(leave the lineup for the film's own Detail — favorite, playlist, read about
it; Back returns to the lineup's landing page), and **Remember** (write the
watch-history record NOW, without the 60 s gate the automatic write keeps so
a channel-surf is not "watched"). The owner sat through a Party Play film they
could not identify, could not hear, and could not keep: 9.3's lean-in was
written but only the toggle was built. Android TV and Roku carry the same
three in their player options (TV-DESIGN §5.6, ROKU-DESIGN §6.9).

9.4 **Cover-art screensaver (#14)** — the system idle surface; an iTunes-style
animated cover wall over catalog art. Adapt BOBA-Playbook's **Showcase**
(`BOBAPlaybook/Views/Collection/CollectionShowcaseView.swift` — an
AlbumArtwork-style tile grid with flip/drop/roll/spin animation variants + a
`ShowcaseSession` orchestrator). Not navigable; any remote press exits to where
the user was.

9.5 **The engine is shared.** Channels, Party, Cartoon autoplay, and in-player
autoplay (#10) all use the F4 engine. Do not write a second queue/transition
system — extend F4 (the "fix the document, then the feature" reflex).

---

## §10 — Personalization & data (binding; governs #11, #12, #17)

10.1 **Library** (tab, §2.2) is the home for all saved state: Favorites,
Playlists/custom collections (#12), and Watched. One tab, sections — not three
tabs (§1.4).

10.1a **Remove from History** is a held Select on a History poster (owner, 2026-09-29: *"You should be able to remove items from history if you want."*), the same
long-press idiom as a playlist's Delete. It writes the `wp:` tombstone, so the
removal reaches every device.

10.2 **Account & sync (#11, Decision 022 pending Phase 3).** Sign in with Apple
(`AuthenticationServices`) for identity + CloudKit private DB for cross-Apple-TV
sync of favorites, progress, and playlists. No external auth **for identity**.
Sign-in is optional for browsing/playback — it gates only sync (no funnel;
§1.1, Decision 009 spirit).

10.2a **The one external sign-in, and why it does not break 10.2.** Watch
Together Studio (§8.8) publishes to the viewer's **own** YouTube or Twitch
channel, which those platforms will only permit an authorised app to do. That
is not identity for Archive Watch and it is not a funnel: nothing about
browsing, playback, favorites or sync changes if a viewer never signs in, the
consent screen appears only after the viewer has chosen to broadcast a
specific film, and the scopes requested are exactly the three the feature uses
(create a broadcast, read the stream key, read chat). The rule 10.2 exists to
protect — **the app never asks who you are in order to show you a film** —
holds unchanged. `ASWebAuthenticationSession` is available on tvOS 16+ and is
the path (checked in the tvOS 27 SDK, 2026-09-17). A stream key is fetched by
API and never typed or displayed.

**PROPOSED Rule 8.8a — going live on a television requires NO TYPING, and the
host chooses a PLATFORM, not a form. NOT YET APPROVED; nothing is built against
it.**

*Why this is proposed*: `docs/WATCH-TOGETHER.md` §9.ccc found that tvOS cannot
broadcast at all, and §9.lll found why it is not merely a missing call: after
the rights gate, the configuration check and §3.4a's confirmation, the menu
simply sets `studioFilm = film`. **There is no way for a host to say WHERE the
broadcast goes or what it is called.** iOS collects platform, title, privacy or
category and layout in its §8.9 sheet; macOS now mirrors that sheet under
§B13g. A television cannot mirror it, because that sheet's centre is a text
field.

*The rule proposed*: the "with the world" menu item opens a FOCUS-DRIVEN
confirmation, not a form. It states the film, the destination platform, and
§3.4a's warning, and its default action goes live. Specifically:

- **The title is not typed.** It comes pre-filled from the catalog's own
  audited record — the same `suggestedTitle` iOS pre-fills — because that
  record is already checked (Decision 124) and a remote keyboard is the worst
  text-entry surface in the house. §2's agency test is satisfied by the title
  being SHOWN and the broadcast being refusable, not by making someone spell it
  out with a d-pad.
- **The platform is a CHOICE, and the only one.** Where a host is signed in to
  both, "with the world" expands to one item per platform, which is the same
  device tvOS already uses for "with friends / with the world".
- **Privacy and category take documented defaults** — the iOS default of
  `unlisted` for YouTube, and no category for Twitch — because both are
  changeable afterwards on the platform itself, and neither is worth a
  d-pad form.

*What is NOT decided here, and is the reason this is a proposal*:
1. whether a host may EDIT the title on a television at all (a remote keyboard
   is hostile, but never offering it is a decision, not an oversight);
2. whether `unlisted` is the right tvOS default when the whole point of the
   feature is that the world can watch — iOS chose it for a phone, and a
   television audience may not be the same audience;
3. what happens when a host is signed in to NEITHER platform, which today
   refuses with §10.2b's sentence and would, under this rule, be the moment to
   offer sign-in instead.

**ANSWERED by the owner 2026-09-18, and the rule is now binding rather than
proposed:**

1. **The title IS editable on the television.** The owner chose editable over
   the pre-filled-only reading this document recommended. So the confirmation
   carries a focusable text field, pre-filled from the audited catalog record
   (Decision 124) — the default still costs no typing, and a host who wants to
   name the show can. The recommendation against it was about d-pad ergonomics;
   the owner's answer is that never offering it is the worse cost.
2. **`unlisted` stays the tvOS default**, matching iPhone. Consistent across
   platforms, and the safer failure: an accidental broadcast is not indexed,
   and it is one click to change on YouTube afterwards. This one matched the
   recommendation.
3. **Sign-in happens ON the television.** The owner: *"Figure out the sign in
   path on the tv and implement it."* So tvOS no longer refuses and points at
   another device.

   *The path, read from the tvOS 27 SDK rather than assumed* — and it is
   narrower than §10.2a's earlier note implied, in a good way:

       ASWebAuthenticationSession            tvos(16.0)      available
       initWithURL:callback:completion:      tvos(17.4)      available
       - (BOOL)start                         no annotation   available
       presentationContextProvider           API_UNAVAILABLE(tvos)
       prefersEphemeralWebBrowserSession     API_UNAVAILABLE(tvos)
       - (void)cancel                        API_UNAVAILABLE(tvos)
       canStart                              absent from the availability list

   The television creates the session and calls `start()`; the system presents
   it, which is precisely WHY there is no context provider to supply — the
   absence is the design, not a gap. Two real costs follow and neither is
   fatal: a started session cannot be cancelled programmatically, so the
   surface must not promise a Cancel it cannot honour; and `canStart` cannot be
   consulted first, so failure is reported by the completion handler rather
   than pre-empted.

   **Twitch needs none of this.** Its device flow shows a code to enter on a
   phone, which is the better fit for a television anyway, and it is already
   implemented and measured against the live endpoint (WATCH-TOGETHER §9.ppp).

   Google's device flow remains the fallback if the television's own screen
   turns out to be unusable in practice — it supports the `…/auth/youtube`
   scope, but requires a client SECRET, which is a real cost and why it is not
   first.

**Correction to the line above, same day.** This rule originally added "it
hands off to a nearby device rather than demanding typing on a remote". That
was an assumption, not a reading, and it is withdrawn — what the tvOS 27
header actually proves is narrower and is worth having exactly:
`ASWebAuthenticationSession` is `tvos(16.0)`, while
`presentationContextProvider`, `prefersEphemeralWebBrowserSession` and even
`cancel` are `API_UNAVAILABLE(tvos)`. So the television presents the flow
ITSELF and there is no anchor to hand it — which is consistent with a hand-off
but does not establish one. **The screen cannot be seen until a client id
exists** (Decision 128), so nobody has looked at it. Marked rather than
rewritten, because a confident sentence that was read and believed is worth
seeing (Decision 121).

**AMENDMENT 2026-09-18, and it reverses the ordering above.** The owner, after
the surface was first built: *"The sign in can make use of QR codes and signing
in with a phone, but you are logging in on the TV using that other device."*

So the television's sign-in is a **DEVICE FLOW WITH A QR CODE**, and the web
sheet is the fallback rather than the path. Everything §9.uuu established about
`ASWebAuthenticationSession` on tvOS stays true — the annotations really are
the design — and stops being the answer, because what a working web sheet buys
is a host typing a Google password with a d-pad.

The rule, binding:

- **The television shows a QR code and a code, never a password field.** The
  phone authorises; the TOKEN lands on the television. That is what a device
  flow is, and it is why one suits this screen.
- **Both are shown, always.** A QR is useless to a host whose phone is in
  another room, and eight characters read aloud is the fallback that always
  works. Neither replaces the other.
- **The QR carries the most complete URI the platform gives us.** Twitch's
  `verification_uri` already embeds the user code (measured 2026-09-18:
  `https://www.twitch.tv/activate?device-code=XXXXXXXX`), so its QR lands on a
  pre-filled page. Google publishes no `verification_uri_complete`, so its QR
  carries `verification_url` and the code is typed. Read what the platform
  actually returns; do not assume RFC 8628's optional field is present, and do
  not assume its absence means the URI is bare.
- **YouTube on tvOS needs a SECOND OAuth client** — type "TVs and Limited Input
  devices", with a client secret — because the iOS client we hold cannot do
  this flow. iOS and macOS keep PKCE. Two platforms, two flows, and now two
  clients on one of them: the shape follows what each platform offers a client
  of our type, which is Decision 128's rule applied one level deeper.

**CORRECTION to the amendment above, same day, and it is the good kind.** The
amendment said the television's sign-in "is a DEVICE FLOW WITH A QR CODE, and
the web sheet is the fallback", and that "YouTube on tvOS needs a SECOND OAuth
client … with a client secret". **That is wrong for YouTube**, and it was
reasoning from Google's documentation rather than from the television.

What `ASWebAuthenticationSession` actually puts on an Apple TV — measured on
Ben Bedroom, 2026-09-18 — is not a web page and not a password field. It is
Apple's own sheet:

    Sign in to ArchiveWatch
    [ Sign in with Apple Device ]
    You will get a notification on a nearby iPhone or iPad.

**The television hands the session to a phone.** The host signs in to Google and
approves the channel on the phone, and the token lands on the TELEVISION. The
owner did exactly that and the go-live surface went to "Signed in to YouTube";
a read-only `channels.list` then returned their own channel from the TV.

This is what §9.uuu's SDK reading was actually telling us. `presentationContextProvider`
and `cancel` are `API_UNAVAILABLE(tvos)` because the session is not ours to
present or dismiss — it is not on this device at all. The annotations were read
correctly and the conclusion drawn from them ("so the television presents it
itself, and that means typing a password with a d-pad") was wrong.

**The rule, corrected:**

- **YouTube on tvOS uses the SAME client id as the iPhone**, through
  `ASWebAuthenticationSession`, and Apple's hand-off makes the phone the
  keyboard. No second client, no client secret, no device flow.
- **Twitch on tvOS remains a device flow with a QR**, because Twitch has no such
  hand-off and its own flow is already exactly this shape. Everything the
  amendment says about QR codes stands for Twitch.
- **`GoogleDeviceAuth` is kept as a fallback**, selected only when a TV client
  is configured — for a platform with no equivalent hand-off (Android TV, when
  it comes). It is not the Apple path.
- **The general lesson, which is the reason this is written out rather than
  edited away**: when a platform API's capability is in question, the cheapest
  honest answer is usually to put it on the device and look. Two ticks were
  spent designing around a limitation that did not exist, and the owner had to
  say *"That isn't good enough"* before it was checked.

**A REAL constraint this exposed, which the design must carry**: the Google
OAuth consent screen is in **Testing**, so the host sees "Google hasn't verified
this app" and — per Google's own documentation — is "issued a refresh token
expiring in 7 days". Weekly re-authorisation is not a shippable sign-in, so
publishing and verifying the consent screen is a prerequisite for the YouTube
half, not a polish item. Twitch has no equivalent gate.

**Rule 8.8b — the confirmation's PRIMARY ACTION is on screen without
scrolling.** The first build of `GoLiveTV` was a single scrolling column, and
the capture from Ben Bedroom showed "Go live" below the fold. A television has
no scrollbar and no thumb: a viewer eight feet away cannot tell there is more
to reach. So the surface is two columns — reading matter (film, §3.4a warning)
left, everything focusable right — and the action is visible in the first
frame. This also keeps focus in one column, because there is nothing focusable
in the other to get lost in.

**Rule 8.8c — the live mixer is two channels, a rotation, and nothing else.**
**The entry point is the Watch Together control itself.** While a broadcast is
on air, the same transport-menu item that opens the go-live sheet opens the
MIXER instead — one control whose meaning follows the state, rather than a
second surface competing for focus. Owner, 2026-09-20: *"I think you should be
able to launch the controls via the same watch together button that you would
press to launch a stream. When you are actually live streaming, that button
should house controls."* This also keeps §8's rule that everything about the
show hangs off the player's transport menu and nothing else.

The mixer carries exactly two channels, **Film** and **Microphone**. Rolling the clickpad adjusts the focused
channel continuously; **up/down** moves between the channels; **left/right**
nudges half a level for a host who does not want to roll; **play/pause**
pauses the film WITHOUT ending the broadcast. Each channel shows its level
meter and its level, because §4's "never hide health numbers" applies to
the mix a host is setting by ear as much as to the bitrate.

**THE LEVEL IS 0-10, NEVER DECIBELS, AND IT IS DRAWN AS A TRACK.** Owner,
2026-09-20, having used the first build: *"the visual is not right. It should
look like a level you are adjusting from right to left (or top to bottom) on a
scale of 0 to 10 rather than on a scale of decibles that most people won't
understand. Please use Apple TV design patterns to get this right rather than
trying to make one up yourself."*

There is no tvOS control to borrow: `SwiftUI.Slider` is
`@available(tvOS, unavailable)` and Apple's own Sliders guidance says plainly
**"Not supported in tvOS."** So the LOOK comes from that guidance and the INPUT
is the remote's, and three of its rules bind here:

- *"As a slider's value changes, the portion of track between the minimum value
  and the thumb fills with color."*
- *"People expect the minimum and maximum sides of sliders to be consistent in
  all apps, with minimum values on the leading side and maximum values on the
  trailing side."* **This is why 0 is on the left and 10 on the right** — the
  owner's "adjusting from right to left" is turning it DOWN, which is the same
  arrangement, and where the two readings could differ Apple's rule decides.
- *"Sliders ... can also include tick marks, making it easier for people to
  pinpoint a specific value within the range."* One tick per whole level.

Three further rules are ours, each from a measurement:

- **8 is unity** — the source's own level, and the default for both channels,
  so a host who never opens this screen is already there. 0-8 cuts at 5 dB a
  step to silence; 8-10 boosts at 3 dB a step to the mixer's existing +6 dB
  ceiling. The boost is not decoration: the microphone measures RMS
  0.007-0.023 with a host speaking beside the phone, so there has to be
  somewhere to go. **The unity tick is drawn TALLER THAN THE KNOB**, because
  both channels rest on it and a shorter one is invisible exactly when a host
  is looking for where it was before they touched it.
- **The meter is drawn on the fader's own 0-10 scale**, not linearly, so the
  two can be read against each other. A linear 0-1 meter draws 2% for speech
  at RMS 0.02 and reads as dead.
- **The selected channel is never marked by SCALING the row.** tvOS focus
  "gently highlight[s] and expand[s]", and a `scaleEffect` does that — but
  anchored leading it pulls the unselected row's right edge inward, so the two
  channels' numbers stop lining up (photographed on Ben Bedroom, 2026-09-20).
  A column of numbers that does not align is harder to read at eight feet than
  one that does not move. The panel, the accent fill and the size of the
  number carry the selection instead.

**Rule 8.8e — where the host sits in the picture is chosen on the GO-LIVE
screen, not in the mixer.** The five placements (`StudioLayout`: film, corner,
theatre, side, host) are offered as a focusable column in the right-hand
control column of `GoLiveTV`, under the heading **"Where you go"** and in the
SHARED words `StudioLayout.label` supplies — the same five sentences iOS,
macOS and Android show, because a host who picks "Side by side" on a phone and
on a television is picking the same picture
(`cross-platform-parity-discipline`).

**Why here and not in the mixer**: Rule 8.8c settles what the live mixer is —
"two channels, a rotation, and nothing else" — and that constraint came from
the owner and a rebuild. A five-way choice does not belong on a surface whose
whole point is that rolling the clickpad adjusts the thing under focus. The
go-live screen is already where the television makes its other pre-flight
choices (platform, title, privacy, camera), so this joins them.

**Why it needed a rule at all**: `GoLiveTV` built its `GoLiveRequest` with
`layout: .corner` HARDCODED, so a television could only ever broadcast one of
the five, and the other four existed in the shared engine with no way to reach
them from the ten-foot screen. Found 2026-09-20 while answering the owner's
question about whether the camera-position settings work; the same question
found that Android had two of five, and that `theatre` was `corner` moved 64
pixels down on every Apple platform.

**Changing it mid-broadcast is deliberately NOT offered on tvOS.** iOS and
macOS allow it from their control panels; the television does not, because the
only surface it has while live is the mixer and 8.8c forbids it. If that turns
out to matter, it is an amendment to 8.8c and an owner decision, not a quiet
addition.

**Rule 8.8f — ANSWERED: the television gets cards, in its own idiom.** Owner,
2026-09-21: *"well-designed cards that are based upon our own design language
on each platform should be implemented for all live streaming surfaces."* The
proposal offered four options and the answer is none of them exactly — cards
everywhere, and each platform chooses one the way that platform chooses things.

**Rule 8.8g — the card chooser is a SUBMENU of the transport menu, not a
control in the mixer.** "Show a card" sits beside the live mixer and Pause,
with a checkmark on the one currently on air — the same idiom the caption and
version choosers already use, rather than a control invented for this.

**Why not in the mixer**: 8.8c's auto-duck toggle is *"the one focusable
control on the screen, deliberately"*, because the tvOS focus engine consumes
the arrow keys the moment it has two places to send them — and those arrows
are how the mixer switches channel and nudges a level. A second button there
would break the faders. A menu has no such problem, and §8 already says
everything about the show hangs off the transport menu.

**The card OUTLIVES the provenance line.** The lower third is rebuilt when the
twenty-second provenance rule fires (Rule 8.8's §4), and the first version of
this took the host's card off the air with it. The rebuild now carries the
card forward.

**Rule 8.8h — a television can END its own broadcast.** "End the broadcast" is
the last item in the live transport menu, destructive-styled, and the FILM
KEEPS PLAYING: ending a broadcast is not ending the evening.

**Why this is a rule and not a bugfix**: a television could START a broadcast
and had no way to stop one. The only thing that set `studioFilm` to nil from
anything resembling a host action was a DEBUG door's timeout. Owner,
2026-09-21: *"The stream should only end when the person streaming it decides
that it should end, and not the second that the movie ends. There should be an
easy way to end a stream from every platform that can start one."*

**Rule 8.8i — Menu does not end a live show by accident.** While a show is
live the player cannot be dismissed; Menu asks **"End the broadcast?"**
(End Broadcast / Keep Streaming), and ending keeps the film playing, as 8.8h
does. Launch audit A12: Menu closed the cover, the teardown cancelled the
Studio task and the broadcast ended with nothing asked — the same accident
macOS §D37 closes for ⌘W and ⌘Q. `interactiveDismissDisabled` +
`onExitCommand`, both only while `studioFilm != nil`, so ordinary playback's
Menu is untouched. NOT YET PRESSED on a real remote (2026-09-23).

**Rule 8.8d - the camera tile is LANDSCAPE, and the host is told so.** A
Continuity camera always delivers its sensor's landscape frame, and
`AVCaptureDevice.RotationCoordinator` — the API for exactly this question —
cannot answer for it. `AVCaptureDevice.h` says so twice, once for preview and
once for capture:

> *"External cameras return 0 degrees of rotation even if they physically
> rotate when their position in physical space is unknown."*

Measured on Ben Bedroom 2026-09-20 with a phone connected at 31 fps:
`AWCAM rotation 0 applied`. So the go-live sheet says *"Hold it on its side —
the tile is landscape"*, which is the whole of the feature.

**A HOST-STATED Landscape / Portrait CHOICE WAS BUILT AND WITHDRAWN THE SAME
DAY**, and it is recorded rather than deleted because the second half of why
is a rule about layouts. It went to air: the sheet carried the choice, the
capture connection rotated, and `AWCAM frame shape 1080x1920 (portrait)` for
134 seconds. Owner: *"The video is not in the right orientation and it is too
big on the screen. Let's stop messing around with this and only use landscape
orientation on the continuity camera."*

Both halves were true. 90 degrees was the wrong direction — and with no signal
from the device there is nothing to pick the right one WITH, so the host would
have had to discover it on a live stream. And the size was structural:
`StudioLayout.corner` computes `let w = size.width * 0.26; let h = w /
cameraAspect`, so a 9:16 tile comes out **1.78x as tall as it is wide — about
82% of the program's height**, a floor-to-ceiling strip in the corner.
**Sizing a tile from ONE axis is correct only while every camera is
landscape**, and all five layouts do it. A portrait tile would need every one
of them bounded on both axes, for a shape the platform will not even tell us
about.

**What stays, because it earned its place**: `StudioEngine` derives
`cameraAspect` from the buffer's own dimensions rather than assuming 16:9, and
the camera tap logs `AWCAM frame shape WxH` whenever the shape changes. The
attach's own `rotation N applied` is a log of what was ASKED for and said
"applied" on every landscape run; the buffer's shape is the only reading that
can contradict us.

10.2b **Where the tvOS sign-in appears.** Inside the existing Watch Together
flow off the player's transport menu (§8.8) — never a Settings row, never a
§3.6 player mode, and never a pre-flight the viewer must clear before they
have chosen to broadcast anything. A host who is not signed in is told so
where they asked to go live, in the same alert that already carries a rights
refusal, with the platform's own flow the only thing behind it. **Built and verified
on an Apple TV, 2026-09-17**: choosing "With the world…" applies the rights
gate first and then `StudioPlatformAuth.anyConfigurationProblem`, and a build
with no client ids shows *"Streaming is not set up yet"* with the sentence
naming what is missing. The alert's TITLE changes with the reason — a build
with no credential is not a film that cannot be streamed, and putting "This
film cannot be streamed" over it would tell the viewer something false about
the film and about the public domain, which is the one thing that alert exists
to teach (§2.1). The message names BOTH platforms: a surface with no platform
picker must not pick one arbitrarily, because a host told only about YouTube
reasonably asks what about Twitch.

**Correction, 2026-09-18 — the predicate was a proxy, and it came apart.** The
gate above read `StudioPlatformAuth.anyConfigurationProblem`, which answers
"can this BUILD sign in". The question this rule actually asks is "can this
TELEVISION reach an audience", and the two were the same thing only while
NEITHER platform was configured. Registering the YouTube client id (§9.nnn)
made that predicate nil — so a change in a gitignored config file, nowhere
near tvOS, opened the menu onto exactly what this rule exists to prevent: a
production mode that can never reach an audience. tvOS has no platform picker
and `DetailView.runStudio` starts the engine with `destination: nil`, so the
Studio would have encoded at 6 Mbps to nobody with nothing on the glass saying
so. The gate now asks the right question (`studioTVBroadcastProblem`) and says
the true thing — going live from Apple TV is not built yet, start it from
iPhone, iPad or Mac — while keeping the credential sentence for the case it
still describes, a build with no ids at all. **A guard written against a proxy
expires the day the proxy stops tracking the thing it stood for**, and nothing
about registering a client id looks like it touches a television.

10.3 **Watched state (#17).** Completed titles (`WatchProgress.isComplete`) are
hidden from Home shelves by default (Settings toggle to show), but remain in
Search/Browse and a Library → Watched section. Hiding ≠ deleting.

10.4 Continue Watching uses timecode, not percent (playbook); it is exempt from
the §10.3 hide (it shows in-progress, not completed).

---

## §11 — Anti-patterns (never)

11.1 A new tab to avoid nesting (§2.1). 11.2 A third nav push (§1.4) — make it a
scope/sheet/mode. 11.3 `.buttonStyle(.plain)` (kills focus). 11.4 A parallel
transport or second autoplay/queue engine (§8.1, §9.5). 11.5 A control shown with
only one real option (§8.2). 11.6 A mode/overlay with no exit or no default focus
(§9.0). 11.7 Degrading video quality for convenience (§1.6). 11.8 A modern poster
on a vintage title (§7.1). 11.9 A seventh type level (§4.1). 11.10 An empty state
with no focusable element (§2.5).

---

## §12 — The three tests (run before any surface ships)

12.1 **Competent-designer test** — could a peer rebuild this screen from a
one-paragraph description? If no, you added decoration; strip.
12.2 **Verb test** — what verb does this own? Colliding with a sibling? Structural
bug; resolve first.
12.3 **Depth test** — count pushes from the tab root. >2 → scope/sheet/tab, not
another push.

---

## §13 — Out of scope (intentional gaps for v1)

On-device upscaling (#6 dropped, Decision D-B; Apple TV 4K upscales natively).
Third-party/external auth (Apple-native only, §10.2). Multiple user profiles per
device. A consumer web/iOS client (the web stays the editorial dashboard,
Decision 006). Live/linear broadcast **received** beyond the §9.1 channel
simulation — we do not become a TV tuner. **Producing** a live broadcast is a
different thing and is IN scope as of Decision 127 (§8.8): the Apple TV
encodes a watch-along and sends it to the viewer's own YouTube or Twitch. The
gap this line names is inbound, not outbound.

---

## §14 — Per-feature IA decision table (the backlog, bound)

| # | Feature | Surface (§3) | Placement | Key rule |
|---|---|---|---|---|
| 1 | 24-hr channels | Mode + Tab | Channels tab | §9.1, §2.2 |
| 2 | Cartoon mode | Mode | launched Home/Settings | §9.2 |
| 3 | Party play | Mode | launched Home/Settings | §9.3 |
| 4 | Cast/crew/characters | Detail variant | in-stack from Detail | §2.3 |
| 5 | Subs/audio/quality/speed | Sheet | player transport sheet | §8.2 |
| 7 | Documentary | Grid + Shelf | Movies facet + Home shelf | §2.3 |
| 8 | Skip intro/credits | Overlay | player affordance | §8.4 |
| 9 | Info overlay + ep nav | Overlay | player | §8.3 |
| 10 | Autoplay options | Sheet + Settings | per-video + global | §8.5 |
| 11 | Accounts + sync | (data) | Library + Settings | §10.2 |
| 12 | Playlists | Grid/Detail | Library sections | §10.1 |
| 13 | Cover generation | (pipeline) | build-time → artwork | §7.1 |
| 14 | Screensaver | Mode | system idle | §9.4 |
| 15 | Public Domain Day | Shelf + Grid | Home section + Browse-by-year | §2.3 |
| 16 | Share | Action | Detail + player sheet | §8.6 |
| 17 | Hide watched | (data) | Home filter + Library/Watched | §10.3 |
| 18 | Episode reclassification | (pipeline) | canonical TV | Decision 016 |
| 19 | No-entry play bug | (bug) | player failure state | §2.5, §8.1 |
| 20 | Wrong poster/desc | (pipeline) | metadata matching | §7.1 |
| 22 | **Watch Together (with friends)** | Action | Detail menu | Decision 098, `docs/SHAREPLAY.md` |
| 23 | **Watch Together Studio (with the world)** | Player + overlays | Detail menu → player | §8.8, §10.2a, `docs/WATCH-TOGETHER.md` |

| 21 | Top Shelf | System surface | tvOS Home top row | §15 |

---

## §15 — Top Shelf: the system surface (binding; governs #21)

The Top Shelf is not a §3 surface — it lives on the tvOS Home screen, outside our
navigation — so §2's tab ceiling and §12.3's depth test do not apply. These rules
do.

15.1 **Shape is `TVTopShelfSectionedContent`, poster tiles.** Named rows of 2:3
posters, never the carousel as the permanent default: a single rotating hero is
the most passive shape we could pick, and rows are doorways (§1.1). Reserve the
carousel for a genuine moment (a Public Domain Day, a retrospective).

15.2 **A row is named by its REASON, never "For You".** "Silent Era", "Film
Noir", "Watching Now on the Archive", "Public Domain Day" — the row title teaches
the catalog's organizing concepts, the same vocabulary Home and Browse use
(§1.2). An opaque personalized row is an anti-pattern here for the same reason
it is on Home: the user learns nothing from it.

15.3 **It must CHANGE.** A deterministic `ORDER BY … LIMIT n` renders the same
titles forever and reads as broken (measured: the shipped feed was byte-identical
for three weeks). Both which rows appear and which titles fill them rotate on a
fixed time window — stable while someone is looking at it, different by the next
sitting. Rotation is a time bucket over a published pool, not a model: predictable
and debuggable (§1.2, clarity over cleverness).

15.4 **Continue Watching leads when it exists**, carries `playbackProgress`, and
drops a title the moment it completes (§10.3/§10.4 — same in-progress semantics as
the Home row). It is the one personal row; it comes from the app's App Group
snapshot, which must be rebuilt whenever a POSITION changes, not merely when the
set of watched titles changes.

15.5 **Two actions, two verbs.** `displayAction` (Select) opens Detail — a look, a
choice, never autoplay. `playAction` (the Play button) plays, resuming where the
viewer left off. Every route either action emits must be handled by
`IntentInbox`; an unrouted deep link is a dead tile, indistinguishable from a
broken app.

15.6 **Editorial content comes from the published feed, personal content from the
snapshot, and the two MERGE.** Never either/or — a snapshot that exists must not
suppress the fresher feed. The feed is cached on device so a network blip degrades
to yesterday's rows, not to the static app image.

15.7 **A tile must be playable and have designed art** (§7.1, Decision 023/044
gates: `playable = 1`, real artwork, rights-gated). A poster-less or dead tile on
the system Home screen is the most visible quality failure the app can have.

15.8 **Budget: ≤5 rows, ≤8 tiles each** (WWDC guidance). The extension is a
separate ~16 MB process — hand the system image URLs, never decode or resize
art there, and never block first paint on the network.

## §16 — Coming back (binding; owner, 2026-12-16)

*"I continue to see issues with trying to open the app after a long time away from it
(multiple hours to multiple days) ... I have to force quit it on the apple tv and load it
again to get it working again."* A resumed app is checked, never assumed. On every return
(`AppStore.returned()`; iPhone, iPad and Mac do the same):

1. **The catalog is read**, from both ends of the file. One that does not read is opened
   again; failing that the app shows its bundled catalog while a whole one downloads.
2. **The local media server is asked**, not looked up. The system takes a suspended app's
   listening socket without saying so: measured on an Apple TV 4K, eight minutes away was
   enough, no failure was reported, and every film failed from then on. No answer, and it
   restarts on the SAME port, so a paused film keeps its address.
3. **The refresh is asked until it is answered** (0, 5, 15, 60, 180 s). The television wakes
   before its network does. A poster that fails for want of a network is asked again too.
4. **After three hours it is a new visit**: Home is chosen afresh, unless a film is playing.

A new long-lived resource (a socket, an open file, a schedule) joins this list in the change
that adds it. `AW_FAULT=server|db`, `AW_AWAY_HOURS` and `AW_NO_REVIVE` (the control) reproduce it.
