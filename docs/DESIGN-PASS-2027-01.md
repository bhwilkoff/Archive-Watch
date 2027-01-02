# Design pass, January 2027

A plan for a builder, written January 1, 2027 from the code at `0356e80714` and 182 screen pictures taken December 30
to January 1. It covers what people would expect and cannot do, what looks wrong, and what one platform has and another
lacks. Nothing here was built, installed, or run on a device.

**Coverage.** The code has 213 screens, which make 552 pairs of a screen and a device. None has passed, so 552 are open.
The table at the end has a row for every screen. The Mac has no pictures: its capture build used a wrong scheme, which
PR #119 corrects in `tools/shots.json`. The Apple TV has none of Detail, Movies, TV Shows, Channels, Collections, Library,
or Go Live.

**Already done elsewhere, not repeated here.** PR #119 (open): the iPad and sideways series page, the Detail hero's
height, the shared playlist's grid, the count under a filtered grid's title, blue row text, "Wi-Fi", version names, TV web
Settings and menu widths. PR #120 (merged): Android's status bar, sheet focus, the web plus sign. **Merge #119 first;**
steps 2, 3, and 11 touch the same files.

**What each screen is for** is in `docs/SCREENS.md`, changed with this plan. Each step names its section.

## Order of work

Each step is one pull request. Steps 1 to 6 are the ones a person would notice most.

| Step | What a person gets | Platforms | Size |
| --- | --- | --- | --- |
| 1 | Nine things that are broken now, first a Nazi rally film on a collection's card | all | small |
| 2 | Search offers a way in before anyone types, and remembers | all | medium |
| 3 | A collection, category, or person opens like Browse: everything in it, counted, sorted, filtered | iPhone, iPad, Mac, Android | medium |
| 4 | Surprise Me shows films, not colored tiles | iPhone, iPad, Apple TV, Mac, Roku | medium |
| 5 | Channels always says what is on | all | medium |
| 6 | Library opens on the film left unfinished, and an empty Library leads somewhere | all | medium |
| 7 | Versions say which upload is which, and leave out clips | all | medium |
| 8 | Downloads and background sound on Android | Android phone and tablet | large |
| 9 | The Mac plays on, floats, and has the same settings | Mac | medium |
| 10 | The website's film, show, and Browse pages do what the apps do | web, TV web | medium |
| 11 | Apple TV's look and player | Apple TV | medium |
| 12 | Plain words everywhere | all | small |
| 13 | Smaller things | as named | small |

---

## Step 1. Broken now

Section: Film; Choose Version; One collection; Subtitles; Watch Together; Catalog did not load.
Skills: `app-platforms:web-platform-patterns`, `app-tv:smarttv-web-app`, `app-platforms:android-production-gotchas`,
`app-tv:tvos-platform-patterns`, `app-method:universal-feature-states`, `app-method:mobile-first-density-design`.

**Do 1i first.** It breaks a rule in the owner's own words, and it is a few lines on each platform.

**1a. The web film page slides sideways when a menu opens.** On a phone the page moves 15 px; on a TV it moves 65 px and
cuts the left of the poster, "Arthur Lubin", and "DIRECTOR" (pictures: `dialog-versionMenu-in-watch-js.tv-web`,
`dialog-shareMenu-in-watch-js.tv-web`, `dialog-playlistmenu.web-375-wide`).
- Cause, read from the code: `watch.css:1046` has `#view-item { overflow: hidden }` around `.detail-ambient`, which is
  scaled 1.08. Hidden overflow still scrolls when code asks it to, and `tv.js:792` asks with `inline: 'center'`. Four
  percent of 1,620 is 65, and of 375 is 15, which are the two shifts measured. `tv.css:604` already records this trap.
- Do: `#view-item { overflow: hidden; overflow: clip }`. Then look at every other `overflow: hidden` page wrapper.
- Check: a browser test at 375 and at 1920 with `?tv=1` opens Share, Playlist, and Version on `#/item/Impact_1949` and
  asserts `#view-item`'s `scrollLeft` is 0 and the poster's left edge has not moved. It fails on today's code.

**1b. Android TV states a page size as the number of titles.** Film Noir says "120 titles" because
`ExploreScreens.kt:114` has `COLLECTION_PAGE = 120` and the header counts the rows loaded. The number grows as a person
scrolls. Rule (ten-foot-detail-design §5): "A count states matches, not the render cap."
- Do: the header's count is `db.collectionCount(id)`, which `CatalogDatabase.kt:647` already has and the collection cards
  already use (they say 322 for Film Noir), with a thousands comma.
  Step 3 replaces the screen, but this line can ship today.
- Check: a Kotlin unit test with 130 seeded rows in one collection expects "130 titles" after the first page.

**1c. Apple TV's failure screen has no button.** `ContentView.swift:69` shows "Catalog not loaded" with nothing to focus.
Rules: tvOS-DESIGN §2.5 "Empty states must contain a focusable element"; NAMES: "Ask again after a failure: **Try Again**".
- Do: a Try Again button, focused, that clears `store.loadError` and calls `loadBundledData()` again. While it works the
  screen shows the loading view.
- Check: a test sets `loadError`, presses the button's action, and expects `loadError == nil` and one more load call.

**1d. Subtitles sheets that lead nowhere, on Android and Apple.** Android: `DetailScreen.kt:872` says "Connect your free OpenSubtitles account in
Settings first" and offers no way there. `PlayerScreen.kt:1484` says "Use Get Subtitles on the title page."
- Do: the sheet's text becomes "Get Subtitles uses your free OpenSubtitles account." with a button, Open Settings, that
  closes the sheet and pushes `Route.Settings`. The player's line becomes "This version has no subtitles." with a Get
  Subtitles button that opens the same sheet over the paused film. On television both buttons take focus first.
- Apple (`Views/GetSubtitlesView.swift`): with no account connected, the sheet is a paragraph of five lines. The iPhone has
  no button at all, and the Apple TV only Done (`GetSubtitlesView.iphone`, `GetSubtitlesView.apple-tv`). Put the Captions
  choice first (Subtitle File, Automatic, Off), which the film page already passes in on the iPhone and Mac, and give it to
  the Apple TV. When `SubtitleAccount.isAvailable` and nothing is connected, a Connect OpenSubtitles button opens Settings
  there; when connected, Search OpenSubtitles. Remove the paragraphs about how captions are made. Keep the one refusal: "This device
  can't caption films by itself." Done is on every platform. The iPhone sheet opens at half height.
- Check: a Compose test with no account finds a clickable Open Settings and expects the Settings route on the stack. A
  Swift test of the sheet's state expects a button in each of its states: not connected, connected, failed, and ready.

**1e. The website's 404 page shows Home and says nothing.** Someone with a wrong address sees a page they did not ask for.
- Do: when `404.html` cannot match an address to a route, show "There is no page at this address." with Search (primary)
  and Home. Known old addresses still forward (`web-platform-patterns`: "forwarder entries, not breakage").
- Check: a node test passes `/nope/` and expects the message; `/item/Impact_1949` still forwards.

**1f. Apple TV's Join a Room keypad runs off the screen.** `JoinRoomTV.swift` scrolls a title, a paragraph, 4 slots
(96 by 120), and 4 rows of 8 keys (84 by 74); the last row and Delete start below the edge.
- Do: remove the paragraph, as #119 did on the iPhone. Put the title and the code on the left and the keys on the right,
  with Delete and Cancel under the keys, all inside 1,080 lines with no scroll view. Focus starts on the first key.
- Check: at 1920 by 1080 every key's frame, and Delete's, is inside the safe area. Picture: `JoinRoomTV.apple-tv`.

**1g. Apple TV's Create Channel button is cut off and its name field cannot be seen.** `Views/ChannelsView.swift:692`.
- Do: the same fields as the web dialog (Plays, Type, Decade, Name), a visible field shape, and Create inside the safe
  area. Create stays off until a playlist or one filter is chosen.
- Check: as 1f, for `CreateChannelSheet.apple-tv`.

**1h. Android's Clip Studio hides its own controls.** The picture is as tall as 9:16 at full width, so on a phone the
timeline is cut off at the bottom edge, and Set Start, Set End, and the button that makes the clip are below it
(`ClipStudioScreen.android-phone`). Section: Clip Studio. Rule: ANDROID-DESIGN §4.8, "Clip Studio is the Create surface".
- Do: in `CaptionedPreview` (`ClipStudioScreen.kt`, about line 648) cap the height at 45 percent of the window and center
  the preview, keeping its shape, so the caption still sits where it will be burned in. The create button leaves the
  scrolling column and stays at the bottom, above the system bar.
- Check: a Compose test at 411 by 891 dp, with 9:16 chosen, asserts that the timeline, Set Start, and the create button
  are all fully inside the window before any scroll. It fails on today's code.

**1i. Collections put a Nazi rally film on a card.** The website's Collections page draws "Der Sieg des Glaubens", Leni
Riefenstahl's film of the 1933 party rally, as a face of Mid-20th-Century German Film
(`view-collections.web-1440-wide`). Section: Collections.
- Rule, Decision 149: a film flagged `noRecommend` "is never CHOSEN for the viewer". The owner, September 28, 2026: "All true
  propaganda should be hidden from recommendations, but avaialble [sic] via search." And: "A new surface that picks films for the
  viewer must skip `noRecommend`." A card's three faces are picked. They came later and skip nothing.
- Measured in `catalog-index.json` with the website's own picking rule: 19 faces in 11 of 55 collections are flagged. All
  three of that German collection are. The rest are mostly Decision 156's foreign films.
- Do: add the check every other picker has. `CatalogDB.swift:1335` `collectionPosters`: `\(noRecAnd)`.
  `CatalogDatabase.kt:658`: `$noRecAnd`. `watch.js` in the collections renderer, beside `Data.isPro(r)`: `!r[18]`.
  `CatalogService.brs` `buildCollectionCards`: `not noRec(r)` before either `Push`. The film stays in the collection's grid
  and in Search. A card with no face left shows its title and accent color and no empty squares.
- Check: extend `tools/test_propaganda_no_recommend.py` to read those four functions and fail when one lacks the check, and
  to run the website's rule over the index and expect no flagged face. Today it would find 19.

## Step 2. Search offers a way in before anyone types

Section: Find a title. Skills: `app-data:catalog-experience-design`, `app-tv:ten-foot-detail-design`,
`app-tv:tvos-platform-patterns`, `app-tv:androidtv-compose-focus`, `app-tv:roku-brightscript-app`,
`app-platforms:cross-platform-parity-discipline`.

**Why.** The website, Android TV, and Roku offer kinds and decades on an empty Search. The iPhone, iPad, Android phone and
tablet, Apple TV, and Mac show one gray glass on a blank page. No platform remembers a search.

**Rule, and the change it needs.** tvOS-DESIGN §3.3b says "Before a query the surface shows only a quiet glyph." That line
is ours, not the owner's, and it disagrees with TV-DESIGN §3.6: "every *browse* path must be complete without typing."
Replace the sentence in §3.3b, and add it to iOS-DESIGN §4.2b, macOS, ANDROID, and WEB §4.3:

> Before a query, Search shows Recent Searches, when there are any, then the catalog's own kinds and decades, then
> Surprise Me (2027-01). Each door opens Browse with that filter set. No door opens an empty page.

**Behavior.**
- *Recent Searches*: up to eight, newest first, each on one line. A search is kept when a person opens a result from it or
  presses Return, never on each letter. The same words in another case replace the old entry. Tapping one runs it. Clear
  sits beside the heading. With none, the heading is not drawn. They stay on the device and are not synced.
- *Or browse*: Browse's own Type labels in Browse's order, without the kinds a person hid in Settings, then 1900s to
  1990s, only those with titles, then Surprise Me. Chips wrap; they do not scroll sideways. Targets are at least 44 pt.
- Type two letters and the doors give way to results, as today. Clear the field and they return.
- On television the field keeps first focus, and Down (Apple TV) or Right (Android TV, Roku) reaches the first door.
- On Roku, readers started with the Feature Films button and not the keyboard. Draw the doors as quiet pills below the
  prompt "Title, cast, or director", and add the decades, which Roku lacks.

**Files.** `iOS/SearchView_iOS.swift` (the `query.count < 2` branch), `Views/SearchView.swift`,
`macOS/SearchView_macOS.swift`; one shared `RecentSearches` type inside a file that is already compiled, such as
`Store/CatalogDB.swift`, because new files do not always join the target (ios-production-gotchas).
`SearchScreen.kt`, `tv/TvSearchScreen.kt` (heading "Or browse without typing" becomes "Or browse"); `watch.js` `doors()`
around line 2306; `roku/components/SearchScreen.brs`, with recents in the registry (eight short strings).

**Checks.**
- A rule test on each platform: nine searches keep eight; "Keaton" after "keaton" keeps one; typing without opening a
  result keeps none.
- `tools/test_search_doors.py` reads the kinds and decades each platform offers and runs each against
  `catalog-index.json`. It fails if any door finds nothing, or if two platforms' lists differ.
- It also fails while the text `ContentUnavailableView("Search the archive"` is in `SearchView_iOS.swift`.
- Read the new pictures with `purpose.py` as "Find a title, iPhone" and "Find a title, Roku".

## Step 3. A collection, category, or person opens like Browse

Section: One collection. Skills: `app-platforms:ios-production-gotchas`, `app-platforms:android-production-gotchas`
(its contradictory-WHERE class), `app-platforms:macos-platform-patterns`, `app-method:mobile-first-density-design`.

**Why.** On the iPhone, iPad, and Mac a collection stops at 2,000 titles and says nothing
(`CatalogDB.byCollection(_, limit: 2000)`; `macOS/RootView_macOS.swift:596`). Feature Films holds 10,632 and Silent Films
2,396. Sort there orders only the 2,000 that were loaded, so Oldest is not the oldest in the collection. There is no count
and there are no filters. An Android phone pages through everything, with no count, sort, or filters. The website has all
of them.

**Rules.** WEB-DESIGN §4.2c: a collection opens "with the filters and sorts, holding every kind of title the collection
holds." iOS-DESIGN §4.2a: "Filters combine, and what is set is on screen." tvOS already opens a collection through Browse.

**Behavior.**
- The page is Browse's page with the collection as a fixed condition: title, "10,632 titles", the filter bar, the Sort
  menu (the collection's own order first, then Browse's), and the same poster grid, paged.
- Television and commercials, which Browse leaves out by default, are in when the collection holds them. Setting a Type
  that the collection has none of is not offered, because the filter lists count inside the collection.
- A category (`FilteredGridView`, `FilteredGridScreen`) gets the filter bar too, with its own kind already set and not
  removable. A person's page gets the count and Sort; filters only when there are more than 60 titles.
- Empty after filters: "Nothing matches these filters" and Clear Filters, as in Search.

**Files.** `Store/CatalogDB.swift`: add `var collection: String?` to `CatalogFacets` (line 42) and to `browseFilter`
(line 663): `i.archiveID IN (SELECT archiveID FROM item_collections WHERE collection = ?)`, and skip the default kind
exclusions when it is set. `iOS/CollectionsView_iOS.swift` and `iOS/DiscoverSections_iOS.swift` use `FilterBar` and
`filterInspector`; `macOS/RootView_macOS.swift:596`. Android: the same field in `data/CatalogFacets.kt:38` and
`CatalogDatabase.kt` `browseWhere` (line 540); `ExploreScreens.kt` `GridScaffold`; `DiscoverScreens.kt:210`; the Android
TV header and filter panel use the same total. `isEmpty` must ignore `collection`, or Clear Filters would empty the page.

**Checks.**
- `tools/test_facets.swift` and its Kotlin twin: a collection of 2,500 seeded rows counts 2,500 and its last page is not
  empty; one holding television returns television; collection plus decade is the same set on both platforms.
- Searching the sources for `byCollection(` with a fixed `limit: 2000` finds nothing.

## Step 4. Surprise Me shows films

Section: Surprise. Skills: `app-data:catalog-experience-design`, `app-tv:tvos-platform-patterns`,
`app-tv:roku-brightscript-app`, `app-platforms:macos-platform-patterns`.

**Why.** The section says "be handed something to watch", and its main thing is the posters. On the iPhone, iPad, Apple TV,
Mac, and Roku there are none: 11 or 12 colored tiles, each of which opens a title unseen. The iPad's page is two-thirds
empty. On Roku, newcomers would tap Random Film and could not find a way to "get a different few". The website and Android
deal posters with Re-roll, and that works.

**Rules, and the changes they need.** WEB-DESIGN §4.9: "a re-rollable grid, one random designed-art pick per content type
plus popular extras." This becomes every platform's rule. Amend iOS-DESIGN §7.1 and §7.3, where surprise tiles may carry
their own colors, and ROKU-DESIGN §14.4a, "the nine random picks are cards", to:

> Surprise deals posters (2027-01): one from each kind, each labeled with its kind, and Re-roll deals again. Cartoon Mode,
> Party Play, and Cover Art Wall are pills above them, and Public Domain Day is a pill below.

ROKU-DESIGN §14.6 already says random picks "require professional art". tvOS-DESIGN §2.2a (owner) keeps the modes here.

**Behavior.**
- The posters come first on the page. One row of neutral pills stands above them, for the places people use some evenings:
  Cartoon Mode, and, where the platform has them, Party Play and Cover Art Wall. Public Domain Day is used rarely, so its
  pill goes under the posters. The Mac's Screensaver tile becomes a pill too. Readers of the Roku and iPhone pages found it above the main thing, which is a finding.
- Nine to twelve posters in the app's own grid. Under each, its title, then "Animation · 1936". Random TV Series gives a
  show. A kind hidden in Settings is not dealt. Nothing on the no-recommend list is dealt.
- Re-roll is the page's one orange button. It deals all of them again; none repeats from the deal before. On television
  the first poster takes focus, and Re-roll is one press Up.
- Selecting a poster opens its page; Back returns to the same deal.
- The iPhone's Channels tile goes: Channels is a tab. Random Decade goes: Search has the decades.
- iPad: as many columns as the page holds, so the page is full.

**What may be dealt.** Today's queries (`CatalogDB.swift:1346`, `1365`, `1388`, `1398`; `CatalogDatabase.kt:896`) ask for
neither art nor a year, so untitled scans with drawn covers are dealt. Counts from `catalog-index.json` today, of titles
that may be recommended and play:

| Kind | All | With a year | With art and a year | Rule |
| --- | --- | --- | --- | --- |
| Feature films | 4,171 | | 2,772 | art and year |
| Silent films | 4,606 | | 2,686 | art and year |
| Animation | 1,948 | | 1,052 | art and year |
| Shorts | 12,457 | | 763 | art and year |
| Ephemera | 8,472 | 4,590 | 557 | art and year |
| Newsreels | 2,822 | 2,340 | 46 | a year; art first |
| Commercials | 400 | 237 | 9 | a year; art first |

"Art" is the test used elsewhere: `hasRealArtwork = 1 AND COALESCE(artworkSource,'') <> 'generated'`.

**Files.** `Views/SurpriseView.swift`, `iOS/SurpriseView_iOS.swift`, `macOS/Discover_macOS.swift:126`, `CatalogDB.swift`,
`CatalogDatabase.kt`, `DiscoverScreens.kt:390` (drop the second title on a drawn cover), `tv/TvSurpriseScreen.kt`,
`roku/components/SurpriseScreen.brs` and `ActionTile.brs`.

**Checks.** `tools/test_surprise_pools.py` takes each platform's query from its source and fails if a pool lacks its rule
above or holds fewer than 40 titles. A test deals twice and fails on a repeat or on two posters alike. Read
`SurpriseScreen.roku` and `SurpriseView.iphone` again with `purpose.py`.

## Step 5. Channels always says what is on

Section: Channels. Skills: `app-tv:ten-foot-detail-design`, `app-tv:androidtv-compose-focus`,
`app-platforms:web-platform-patterns`, `app-tv:roku-brightscript-app`.

**Why.** Programs too short for their words are drawn as blank blocks. At a phone's scale that is 91 percent of Cartoon
Classics, 73 of Documentary, 40 of Silent Cinema, 32 of Newsreel Desk, and 25 of Horror (`channel-schedule.json`, under
17.6 minutes). On an Android phone, Roku, and the website the blank block is often the one on now, so the page cannot
answer its first question. The Android phone also opens on the grid, which shows a phone little.

**Rules.** iOS-DESIGN §2.5c has On Now and Guide on a phone, and "a block narrower than 44pt draws no text". tvOS §9.1b:
"no block changes size". ANDROID-DESIGN §4.6: "Never regress the guide to a list", which On Now beside Guide does not.

**Behavior.**
- *Every guide*: a run of two or more neighbors that are each too narrow for words is drawn as one block as wide as the
  run. It says "6 short films" and the time it begins. The block holding now says the film that is on, then "and 5 more".
  Choosing it plays what is on now, or opens the day's schedule at that time. Wide blocks do not change size or place.
- *The rail*: when the program on now has no words in the grid, the channel's second line names it, cut to one line.
- *Android phone*: On Now and Guide at the top, as on the iPhone, opening on On Now. A tablet keeps the guide.
- *Web*: the now line goes behind the words, not through them. The emoji icons become the apps' own channel symbols in
  one color on the channel's tile.
- *iPhone*: an On Now row gets the film's picture at its left, and a schedule row a small one. The Western Trail symbol is
  a hare; use a horse or a hat, and keep each symbol inside its tile (`ArrangeChannelsSheet.iphone`).
- On television the focused block is still named above the grid.

**Files.** `Models/Channels.swift` (`GuideChannel.blocks`; the day schedule's folding at `iOS/ChannelsView_iOS.swift:770`
moves here and both use it), `Views/ChannelsView.swift`, `macOS/ChannelsView_macOS.swift`, `screens/ChannelsScreen.kt`,
`watch.js` and `watch.css` `.epg-*`, `roku/components/ChannelsScreen.brs`. Write the rule into tvOS §9.1b, ROKU §14.8,
TV §4.6h, WEB §4.13, ANDROID §4.6, and iOS §2.5c.

**Checks.** `tools/test_guide_blocks.py` and its web and Kotlin twins run the real day of every channel at each platform's
scale. They fail if a block without words holds now, if two wordless blocks touch, or if a wide block moved.

## Step 6. Library opens on the film left unfinished

Section: Library; Playlist. Skills: `app-method:universal-feature-states`, `app-method:mobile-first-density-design`,
`app-tv:androidtv-compose-focus`.

**Why.** "Finish that film" is what people come for on most visits. Android phones, tablets, and TVs open Library on
Favorites. The iPhone's Library does not list Continue Watching at all. A new person sees five rows that say None, or on
the web four dashed boxes, and no way to a film.

**Rules.** iOS-DESIGN §2.7 (owner): "Library is a list of places". WEB-DESIGN §4.5 puts Continue Watching first, and says
"Empty states are explicit sentences, not blank space." universal-feature-states: an empty state is "an invitation".

**Behavior.**
- *Android phone and tablet* (`LibraryScreen.kt:165`): tabs become Continue Watching, Favorites, Playlists, History,
  Clips. It opens on the first tab that has something in it, and on Continue Watching when none has.
- *Android TV* (`TvLibraryScreen.kt:79`): the same order, with Watch Together last, and the same opening rule.
- *iPhone and iPad*: Continue Watching is the first place in the list, with its count, and Downloads goes below History;
  newcomers started with Downloads because it is first today. Places with nothing in them show no
  word at all, not None. When every place is empty the page shows one sentence, "Films you save or start appear here.",
  and a Browse button. The iPad's Library page does not repeat the sidebar's own list: it opens on Continue Watching.
- *Web* (`index.html:127` to `141`): sections with nothing are not drawn. When all are empty, the sentence and Browse.
- *Everywhere*: an empty place has one plain sentence and a button to Browse. On a television the words are the remote's:
  "Favorite a film on its page to keep it here.", never "Tap the heart" or "on this browser". My Order is not offered on
  an empty list (`view-library.tv-web`).
- *Playlist, web phone*: Edit is cut off at the right, and Delete stands beside Share. Keep Play and Shuffle, and put
  Edit, Share, and Delete in one More menu, Delete last, asking first. Show the count and total length: "3 titles, 4 hr
  50 min" (also iPhone, where neither is shown). Rename goes in the same menu; the order control stays by the posters.
- *Android phone*: the people icon at the top has no name. Put Join a Room in the menu by its name.
- *Roku*: newcomers could not find Favorites or Join a Room. Name the places in a row at the top: Continue Watching,
  Favorites, Playlists, History, and Join a Room last.

**Checks.** A rule test on each platform: with one favorite and nothing started, Library opens on Favorites; with one film
started, on Continue Watching; with nothing, a Browse button is on screen and has focus on a TV. Read
`LibraryScreen.roku` and `LibraryView.iphone` again with `purpose.py`.

## Step 7. Versions say which upload is which

Section: Choose Version. Skills: `app-method:mobile-first-density-design`, `app-platforms:cross-platform-parity-discipline`,
`app-data:internet-archive-source`.

**Why.** The list reads "480p · H.264 · 575 MB — Archive derivative", "uploader original". For Impact it offers a 13 MB
opening clip and a closing clip as if they were the film.

**Rules.** The list stays literal: "'Best'/'Auto' labels hide what is actually being chosen" (`ArchiveVersions.swift`).
Our own CopyPlan already refuses pieces: "A reel, a part or another episode is never offered: it would look as if it had
worked." NAMES: **Choose Version**, **Default Version**.

**Behavior.**
- Leave out a file whose length is known and is under a quarter of the longest known length. Files of equal length all
  stay, since a film can be in eight reels. The default is never left out. Files of unknown length stay.
- Two lines. First: "1080p · 2.1 GB", and the length, "94 min", only when it differs from the default's by more than
  `max(20 s, 3%)`, which is CopyPlan's tolerance. Second, smaller: "H.264 · From the uploader · impact_1949.mp4", or "Made
  by the Internet Archive".
- The version playing has the check mark and comes first. Default Version is a row of its own, above the rest.
- With nothing else to choose: "This is the only version." and Done.
- Android TV uses the TV panel (`TvPlayerOptionsPanel`'s), not the phone's bottom sheet (`VersionSheet.android-tv`).
- The download list on the iPhone uses the same rows and the same rule.

**Files.** `Services/ArchiveVersions.swift`, `data/ArchiveVersions.kt`, `watch.js` `versionMenu` (4503),
`roku/components/VersionsTask.brs:51`, `Views/VersionPickerView.swift`, `DetailScreen.kt:767`, `PlayerScreen.kt:1386`,
`iOS/DownloadSheet_iOS.swift`.

**Checks.** Add cases beside `tools/test_copy_plan.py`, `test_web_copy_plan.mjs`, `test_copy_plan_roku.py`, and
`CopyPlanTest.kt`, from one shared fixture: Impact's file list leaves out the two clips; eight equal reels all stay; an
unknown length stays; the same rows come out on all four.

## Step 8. Downloads and background sound on Android

Section: add "Keep on this device" for Android to #119's section. Skills: `app-platforms:android-production-gotchas`,
`app-platforms:resilient-media-streaming`, `app-method:universal-feature-states`.

**Why.** It is the largest thing an iPhone owner has and an Android owner does not. PARITY rows 476 to 482 and 493 are
"⏳ Media3 `DownloadManager`", and row 133 has no playback service, so sound may stop when the screen goes off.

**Behavior, copied from the iPhone's rules (iOS-DESIGN §8.7 and §9.7).**
- Download on a film's page opens the versions of step 7 with their sizes and the free space. The default is chosen.
- Progress is on the film's page and in Library > Downloads, with Pause, Resume, and Remove. A notification shows it too.
- Cellular is off at first. A download that waits says "Waiting for Wi-Fi" and offers Download Over Cellular, which
  restarts that one. ios-production-gotchas records why: a waiting task otherwise sits at 0 KB with no error.
- Offline, a banner says "Offline. Your downloads still play." and opens Downloads. A downloaded film plays from the file,
  with its saved subtitles and its place kept.
- Settings shows the space used and Remove All, which asks first. Downloads never sync, and are not offered on a TV.
- Background sound: a `MediaSessionService` with `foregroundServiceType="mediaPlayback"`, on phones and tablets only.
  TV-DESIGN forbids it on television (TV-NP).

**Files.** `AndroidManifest.xml`; a download service and its store in `data/`; `DetailScreen.kt`, `LibraryScreen.kt`,
`SettingsScreen.kt`, `PlayerScreen.kt`; `libs.versions.toml` already has Media3 1.11.1.

**Checks.** A unit test of the state list, including waiting, failed, and no room. On a leased Android phone: download a
short film, turn off the network, and play it to the end; then play with the screen off for ten minutes. Flip the PARITY
cells only after that run.

## Step 9. The Mac plays on, floats, and has the same settings

Section: Settings. Skills: `app-platforms:macos-platform-patterns`, `app-method:native-platform-first`.

**Why.** PARITY has the Mac at ⏳ for continuous play (131), picture in picture (132), commercial breaks (447), lineup
verbs (450), removing a film from a playlist where it is shown (462), and the category and playback settings (491, 492).

**Behavior.** `AVPlayerView.allowsPictureInPicturePlayback = true`. At the end of a film with Autoplay next on, the Up Next
card of the other apps, 8 seconds, with Play Now and Cancel; off, nothing starts. Episodes go on to the next one.
Settings has Autoplay next, Commercial breaks, Hide watched, and Show categories, stored under the keys the iPhone uses. A
playlist's poster has Remove from Playlist in its context menu, and Delete removes the selected one. Every new command is
in the menu bar: "Every command is in the menu bar" (macos-platform-patterns rule 12).

**Files.** `macOS/PlayerWindow_macOS.swift`, `SettingsView_macOS.swift`, `LibraryView_macOS.swift`,
`MenuCommands_macOS.swift`, `ChannelsView_macOS.swift`.

**Checks.** A test turns each setting off and expects the query or the queue to change; one that is stored and read by
nothing fails (this happened on Android until September 29). Take the Mac's first pictures after #119, then grade them.

## Step 10. The website's film, show, and Browse pages

Section: Home; Film; Series; Browse. Skills: `app-platforms:web-platform-patterns`, `app-tv:smarttv-web-app`,
`app-tv:ten-foot-detail-design`.

- **Home's lead film** has one button, Details (`watch.js:1845`). Make it Play, which starts the film (or Resume), with
  Details beside it in the neutral style. On a TV, Play takes first focus. Rule: one orange button to a page, and
  TV-DESIGN's focus on the hero's action.
- **A shelf poster is never an empty dark box.** A poster that is loading or failed shows the drawn title card from the
  first paint (`placeholderArt`). Found on "The Big Show" by the newcomer reading. Check: with images blocked, every tile
  on Home holds its title as text.
- **Play on a film's page** says its length, "Play · 1 hr 51 min". Resume already says what is left.
- **The facts** are the text color of the page, not gray, and each genre opens Browse for that genre, on every platform.
  On the website and on the Android phone, newcomers who wanted to know what kind of film it is could not find it. The cast gets a heading, Cast and Crew. "★ 4.3 ▶ 57.1K views ♥ 38
  favorites" becomes "4.3 from archive.org viewers · 57,100 views".
- **A show** gets Favorite beside Play and Share (the apps store `series:<slug>`; use the same key so it syncs), and each
  episode row shows how much of it was watched.
- **Browse** on a wide window has six selects and Sort alone on a second line; on a phone the selects run off the side.
  Use the apps' pattern: one Filters button with a count, chips for what is set, and Sort at the right. Chips are neutral
  and inverted when on, not orange: WEB-DESIGN §6.1 keeps `--color-primary` "for CTA/chrome only". Add the rating order
  (PARITY 73).
- **Checkboxes and radio buttons** are browser blue. Put `accent-color: var(--color-primary)` in `watch.css` and
  `css/legal.css`; `tv.css:972` has it.
- **The player's bar** (`index.html:597`): title at the left, then speed, picture in picture, Cast, and Close together at
  the right. The picture in picture character is an empty box in the picture; use a drawn icon with a name for readers.
- **TV web**: the top bar takes 15 percent of the height; use 10. Put row headings on the posters' left edge (they stand
  26 px in). Let the wide picture reach the edges of the glass: TV-DESIGN §4.2, "Full-bleed artwork may, and must be
  designed to be cropped". Browse's two rows of pills run off the right; use the filter sheet, and name Sort and Year. A
  show's page shows one episode before the fold; show three. The film page's cast names stop at the bottom edge.
- **The share menu** has no title. Give it the film's. "Add to playlist" and "New playlist…" follow NAMES. The Playlist
  button's symbol is an empty box in the pictures, as the player's is: use a drawn icon.

**Checks.** `tools/test_search_facets.mjs` style tests read `watch.js`: the hero has a button that plays; a show can be
a favorite and the key is `series:`; Browse's rating order equals the apps' (`votes >= 1000`). Screens again at 375, 1440,
and `?tv=1`, each read with `purpose.py`.

## Step 11. Apple TV's look and player

Section: Home; Film; Cartoons. Skills: `app-tv:tvos-platform-patterns`, `app-tv:ten-foot-detail-design`.

- **The wide picture stops at the safe area** and leaves hard black sides on Home and a show's page (`HomeView.swift:360`
  and `449`, `SeriesDetailView.swift:56`). Run the art to the glass with `.ignoresSafeArea()`; words and buttons stay
  inside. A show's page opens scrolled, so faces are off the top: open it at the top with Play focused.
- **Cartoon Mode** has a blue, purple, pink, and orange wash (`KidsModeView.swift`, `KidsBackground`) that every other
  platform has dropped. Use the app's dark ground and the large tiles. tvOS-DESIGN §9.2 asks for "simplified,
  large-target, kid-safe", not color; the owner's quiet look (December 16) decides the rest. In `KidsGroupView`, Play All
  sits tight against the title and above the first poster: put 40 pt between them.
- **The player** has eight symbols with no words, two of them alike. Keep subtitles, sound, and version as symbols with
  names for VoiceOver, put the rest in one menu with words, and make no two alike (§9.3a's verbs all stay).
- **A lifted poster** touches the line above it on a playlist, a shared playlist, and a cartoon group: leave 40 pt. The
  shared playlist's count is set larger than any count elsewhere; use the caption size.
- **Party Play** names the film when it changes, for five seconds. **Favorites** when empty uses the remote's words
  (step 6). **Settings** rows take the width of the sign-in panel. **Surprise** focus is hard to see: the system's lift.
- **Add to Playlist** puts Your Playlists above New Playlist, on every Apple platform: most visits come to add to a list
  they have. Create Playlist is not orange while it cannot be pressed.

**Checks.** At 1920 by 1080 the hero image's frame is the screen's. New pictures of Home, a show, Cartoon Mode, and the
player, and first pictures of the seven screens that have none.

## Step 12. Plain words everywhere

Section: every one. Skills: `app-method:mobile-first-density-design`. Rule: `docs/DESIGN-COPY-REVIEW.md` row 8: "no em dashes, no run of short
commands, the Oxford comma". Global rule: "Only essential information goes on screen."

- Remove the em dash from words a person reads. Lines in quotes with one today, before sorting logs from labels: 277 in
  Swift, 37 in Kotlin, 18 in BrightScript; 57 lines in `index.html`, `watch.js`, and `tv.js`. Add
  `tools/test_plain_words.py`: it fails on "—" and "e.g." inside text shown on screen, and lists the files it skips
  (self-tests, logs). Known ones: `LibraryScreen.kt:205`, `292`, `293`; `TvLibraryScreen.kt:201`; `DiscoverScreens.kt:532`,
  `677`; `Widgets.kt:120`; `DetailScreen.kt` ("Subtitles are ready — they'll appear when you play." becomes "Subtitles are
  ready."); `VersionsTask.brs:51`; `ShareCard.brs:76`, `88`; `PlayerScreen.brs:156`; `watch.js:1689`, `2962`, `5579`;
  `index.html:45`, `70`, `107`; `curate/index.html`.
- `StudioRights.swift` and `.kt` are held equal by a test. Change both: "Only films published in 1931 or earlier can be
  streamed." Drop the reasoning after it. The year stays computed.
- Oxford comma: "films, series, and live channels" and "Posters, Plots, and Series" (`index.html:440` on); "Android,
  Google TV, Fire TV, Roku, and the web" on the four policy pages; "title, cast, or director".
- "3 titles." loses its period (the shared playlist, in `watch.js` and `Views/SharedListView.swift`).
- The website's room code page is titled Watch Together, and the button that opens it says Join a Room. Title it **Join a
  Room** (NAMES, "Films with other people").
- One name each: **Surprise Me** (not Surprise) as a title, **More Like This**, **Create Channel**.
- Impact is "111 min" on the web and "110 min" in the apps: round the seconds the same way, in the pipeline.
- The Public Domain Day sentence ("The Class of 1931 — works that entered") is shared by every platform and tested.
  Change all copies and the test together, or leave it.

**Check.** The new test, with a planted em dash as its control, and `tools/test_names.py` with the names above added.

## Step 13. Smaller things

| Where | What | Do |
| --- | --- | --- |
| iPhone film page | A "·" is left at the end of a line, and the length is given twice | Keep each fact with its dot; give the length once, on Play |
| iPhone film page | Play's weight and the lesser buttons differ from a show's | One `ActionRow` for both |
| iPad film page, sideways | Lesser buttons end 53 pt short of Play; reviews are narrower than the page | Same column as the rest |
| iPhone, iPad Settings | Caption Diagnostics stands above the captions switch | Put it last, under About |
| Android Settings | Nine category switches come before how films play | Watching first, then Show categories |
| Android sideways | The bar at the bottom takes a quarter of the height (`SettingsScreen.android-phone-sideways`) | A rail at the left when the height is compact |
| Android Studio panel | Engineering numbers lead; a slider has no name | What is live and its sound first; numbers under Details |
| Android TV Home | Words are hard to read over busy art; Library and Collections have near twin symbols | Deeper shade at the left; a grid-of-cards symbol for Collections |
| Android TV film page | No director | Add "Directed by" to the facts, as on the phone |
| Android TV Join a Room, Party Play | Content starts 23 px from the top; a centered heading over rows at the left | The page header every other TV page uses |
| Android tablet film page | Seven symbols without names | Names beside them: there is room |
| Android shared playlist, sideways | Add to my library is only a plus | The words, as on TV |
| iPhone Cast sheet | Nothing found leaves nothing to do | Try Again |
| iPhone sideways Channels | Two channels to a screen | Shorter rows when the height is compact |
| Roku Browse | The page called Movies says 39,623 titles, which counts every kind | Count movies |
| Android playlist | My Order is orange text beside an orange Play, and there is no count | The order control in the neutral style; the count and length of step 6 |
| Cast receiver | The spinner touches the credit line before a film starts | The spinner in the middle of the screen |
| Website, one collection | The filters run off the side, as in Browse | Step 10's Filters button |
| Roku rail | TV and Channels look alike; eight symbols have no names until focus | Names when the rail has focus; a different symbol for Channels |
| Roku film page | No length and no director | Add both to the facts line |
| Curator pages | Curator Tools stands beside Suggest a Title for everyone | Put it in the footer |
| PARITY.md rows 98, 105 | Roku is ⏳, and looks built | Check and correct |

**Later, with the reason.** Deleting the synced copy from inside the app on the web and Android (PARITY 497, "review
requirement"): the written steps at `/delete-account.html` cover it until then; do it with step 8. Rename and sort a
playlist on Apple TV (463, 464). Spotlight and Android search (505). Public Domain reminders for January 1, 2028:
`PublicDomainReminders` names only 2027, and hides itself from today; write the next set before December.

## Questions for the owner

None stops the work. Steps 2, 4, and 5 change a rule in the design docs, each with its words above and its reason. Change
the doc first, in every platform's copy, in the same pull request, and log one decision in `DECISIONS.md` (the next number
is 218). None of the replaced lines quotes the owner. Tell the owner the three changes in one sentence each.

## Found, and left alone by rule

The iPad's centered lead picture (IPAD-DESIGN §5.6). Share inside More on the iPhone (iOS §3.5b). Roku's uneven poster
shapes: "Never reshape the art" (ROKU §4.7). Roku's facts only under focus (§5.2b). "Select a channel's name to move it."
on a TV (TV §4.6e). The website's missing Public Domain Day row comes from the pictures' set clock.

## What newcomers said

`purpose.py` read 13 pictures with newcomers. Every `Fix:` line they left is a finding here, and where each is answered:

| Picture | What they missed | Step |
| --- | --- | --- |
| `view-home.web-375-wide` | The Big Show is an empty dark box; the shelves (read again with `--further`) | 10 |
| `view-browse.web-1440-wide` | Popular says nothing of what it is | 10 |
| `view-item.web-1440-wide` | What kind of film it is; the studio's link | 10 |
| `view-search.web-375-wide` | Nothing missed; Surprise Me and Get the App needed rows | 2 |
| `view-playlist.web-375-wide` | Edit is cut off; Share and Delete stand above Play | 6 |
| `SearchScreen.roku` | They began with Feature Films, not the keyboard | 2 |
| `SurpriseScreen.roku` | The posters, Re-roll, and Party Play; nine tiles nobody can place | 4 |
| `LibraryScreen.roku` | Favorites and Join a Room | 6 |
| `SearchView.iphone` | Any way in without a name; recent searches; Surprise Me | 2 |
| `LibraryView.iphone` | Favorites; they began with Downloads | 6 |
| `SurpriseView.iphone` | Re-roll and Cartoon Mode; Public Domain Day and Channels stand above the main thing | 4 |
| `DetailScreen.android-phone` | What kind of film it is, and the studio. Share and Version are behind the three dots, where they looked: read again with `--then` | 10 |
| `JoinRoomTV.apple-tv` | Nothing. Its faults are the layout's | 1f |

Two more, Library and Channels on the web, could not be read until their sections were corrected, which this plan did.
Goals that gave the answer away are reworded. Goals that readers failed are unchanged, as the template asks.

## Every screen

213 rows. 39 pass my eye, 110 have a finding, and 64 wait, mostly for a first picture. My eye is not the
fleet's pass: all 552 pairs are still open. A number in parentheses is the step. Paths leave out
`ArchiveWatch/ArchiveWatch/` and Android's package folders. Where a screen was seen on some devices only, the verdict is
for those.

| Screen | Files | Picture | Verdict |
| --- | --- | --- | --- |
| ActivitySheet, iPhone | iOS/ShareSheet_iOS.swift | ActivitySheet.iphone.jpg | Pass: the system sheet |
| AddToPlaylistSheet, Apple TV | Views/DetailView.swift | AddToPlaylistSheet.apple-tv.jpg | Finding: new list stands above the lists they have; orange while off (11) |
| AddToPlaylistSheet, iPhone | iOS/DetailView_iOS.swift | AddToPlaylistSheet.iphone.jpg | Finding: new list stands above the lists they have (11) |
| AddToPlaylistSheet, Mac | macOS/DetailView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| AppRoot, Android | ui/AppRoot.kt | AppRoot.android-phone.jpg | Pass: upright; its bottom bar sideways is under SettingsScreen |
| AppSheet, Android | ui/Sheet.kt | AppSheet.android-phone.jpg | Pass |
| ArrangeChannelsSheet, iPhone | iOS/ChannelsView_iOS.swift | ArrangeChannelsSheet.iphone.jpg | Finding: a hare for Western Trail; symbols overflow tiles (5) |
| ArrangeChannelsSheet, Mac | macOS/ChannelsView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| BrowseScreen, Android | ui/screens/BrowseScreen.kt | not seen | Later: no picture was taken |
| BrowseScreen, Roku | roku/components/BrowseScreen.xml | BrowseScreen.roku.jpg | Finding: Movies counts every kind (13) |
| BrowseView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| BrowseView, iPhone | iOS/BrowseView_iOS.swift | BrowseView.iphone.jpg, BrowseView.ipad.jpg, BrowseView.duo-open.jpg | Pass |
| BrowseView, Mac | macOS/BrowseView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| CaptionDiagnosticsView, iPhone | Views/SubtitleAccountSection.swift | CaptionDiagnosticsView.iphone.jpg | Finding: stands above the captions switch in Settings (13) |
| CartoonScreen, Android | ui/screens/ExploreScreens.kt | CartoonScreen.android-phone.jpg | Pass |
| CartoonView, iPhone | iOS/RootView_iOS.swift | CartoonView.iphone.jpg, CartoonView.ipad-sideways.jpg | Pass |
| CartoonView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| CastSheet, iPhone | iOS/DetailView_iOS.swift | CastSheet.iphone.jpg | Finding: nothing to do when no TV is found (13) |
| ChannelPlayer, Mac | macOS/Modes_macOS.swift | not seen | Later: no Mac pictures until #119 |
| ChannelScheduleView, iPhone | iOS/RootView_iOS.swift | ChannelScheduleView.iphone.jpg | Finding: no pictures on the rows (5) |
| ChannelWindowPlayer, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| ChannelWindowPlayer, popover, Mac | macOS/ChannelsView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| ChannelsScreen, Android | ui/screens/ChannelsScreen.kt | ChannelsScreen.android-phone.jpg, ChannelsScreen.android-tv.jpg | Finding: blank blocks, also for what is on now (5) |
| ChannelsScreen, Roku | roku/components/ChannelsScreen.xml | ChannelsScreen.roku.jpg | Finding: blank blocks, also for what is on now (5) |
| ChannelsView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| ChannelsView, iPhone | iOS/RootView_iOS.swift | ChannelsView.iphone.jpg, ChannelsView.iphone-sideways.jpg | Finding: no pictures; two channels to a sideways screen (5, 13) |
| ChannelsView, Mac | macOS/ChannelsView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| ClipBrowserSheet, Mac | macOS/CreationStudio/EditorScene_macOS.swift | not seen | Later: no Mac pictures until #119 |
| ClipStudioScreen, Android | ui/screens/ClipStudioScreen.kt | ClipStudioScreen.android-phone.jpg | Finding: timeline cut off, its buttons below the screen (1h) |
| ClipStudioView, iPhone | iOS/DetailView_iOS.swift | ClipStudioView.iphone.jpg | Pass |
| CollectionCardsScreen, Roku | roku/components/CollectionCardsScreen.xml | CollectionCardsScreen.roku.jpg | Finding: from the code, cards pick films that may not be recommended (1i) |
| CollectionGridScreen, Android | ui/screens/ExploreScreens.kt | CollectionGridScreen.android-phone.jpg, CollectionGridScreen.android-tv.jpg | Finding: TV states its page size, 120, as the count; phone has no count, sort, or filters (1b, 3) |
| CollectionGridView, iPhone | iOS/RootView_iOS.swift | CollectionGridView.iphone.jpg, CollectionGridView.ipad.jpg | Finding: stops at 2,000, and Sort orders only those; no count or filters (3) |
| CollectionsScreen, Android | ui/screens/ExploreScreens.kt | CollectionsScreen.android-phone.jpg | Finding: from the code, cards pick films that may not be recommended (1i) |
| CollectionsScreen, Roku | roku/components/CollectionsScreen.xml | CollectionsScreen.roku.jpg | Pass |
| CollectionsView, Apple TV | Views/RootView.swift | not seen | Finding: from the code, cards pick films that may not be recommended (1i); no picture was taken |
| ContentProvider, Apple TV | ArchiveWatchTopShelf/ContentProvider.swift | not seen | Later: no picture was taken |
| ContinueWatchingWidget, Apple widgets | ArchiveWatchWidgets/ArchiveWatchWidgets.swift | not seen | Later: the capture tool does not draw widgets |
| ContinueWatchingWidget, Android | widgets/Widgets.kt | not seen | Later: the capture tool does not draw widgets |
| CreateChannelSheet, Apple TV | Views/ChannelsView.swift | CreateChannelSheet.apple-tv.jpg | Finding: button cut off; name field cannot be seen (1g) |
| CreateChannelSheet, iPhone | iOS/ChannelsView_iOS.swift | CreateChannelSheet.iphone.jpg | Pass |
| CreateChannelSheet, Mac | macOS/ChannelsView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| DetailScreen, Android | ui/screens/DetailScreen.kt | DetailScreen.android-phone.jpg, DetailScreen.android-tablet.jpg | Finding: kind of film not findable; tablet symbols have no names (10, 13) |
| DetailScreen, Roku | roku/components/DetailScreen.xml | DetailScreen.roku.jpg | Finding: no length or director (13) |
| DetailView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| DetailView, iPhone | iOS/RootView_iOS.swift | DetailView.iphone.jpg, DetailView.ipad-sideways.jpg, DetailView.duo-open.jpg, DetailView.duo-closed.jpg | Finding: stray dot, length twice, buttons out of line (13) |
| DetailView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| DownloadSheet, iPhone | iOS/DetailView_iOS.swift | DownloadSheet.iphone.jpg | Finding: rows in file terms; clips offered (7) |
| EpisodePlayer, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| EpisodePlayerContainer, iPhone | iOS/SeriesDetailView_iOS.swift | not seen | Later: no picture was taken |
| EpisodePlayerScreen, Apple TV | Views/DetailView.swift | not seen | Later: no picture was taken |
| ExportSettingsSheet, Mac | macOS/CreationStudio/EditorScene_macOS.swift | not seen | Later: no Mac pictures until #119 |
| FavoritesView, Apple TV | Views/RootView.swift | FavoritesView.apple-tv.jpg | Finding: says tap the heart on a TV; no way to a film (6) |
| FavoritesWidget, Apple widgets | ArchiveWatchWidgets/ArchiveWatchWidgets.swift | not seen | Later: the capture tool does not draw widgets |
| FilterList, iPhone | iOS/BrowseFilters_iOS.swift | FilterList.iphone.jpg | Pass |
| FilterPanel, Apple TV | Views/FilterPanel.swift | FilterPanel.apple-tv.jpg | Pass |
| FilterSheet, Android | ui/FilterSheet.kt | FilterSheet.android-phone-sideways.jpg | Pass |
| FilteredGridScreen, Android | ui/screens/DiscoverScreens.kt | FilteredGridScreen.android-tv.jpg | Finding: sort and count, no filters (3) |
| FilteredGridView, iPhone | iOS/RootView_iOS.swift | FilteredGridView.iphone.jpg | Finding: sort only, no filters (3) |
| FilteredGridView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| FullTextReader, Apple TV | Views/DetailView.swift | not seen | Later: no picture was taken |
| GetSubtitlesSheet, Android | ui/screens/DetailScreen.kt | GetSubtitlesSheet.android-phone.jpg | Finding: sends to Settings with no button (1d) |
| GetSubtitlesView, Apple TV | Views/DetailView.swift | GetSubtitlesView.apple-tv.jpg | Finding: a paragraph, and only Done (1d) |
| GetSubtitlesView, iPhone | iOS/DetailView_iOS.swift | GetSubtitlesView.iphone.jpg | Finding: a paragraph and no button (1d) |
| GetSubtitlesView, Mac | macOS/DetailView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| GoLiveSheet, iPhone | iOS/DetailView_iOS.swift | GoLiveSheet.iphone.jpg, GoLiveSheet.iphone-sideways.jpg | Finding: argues its rule and says it twice (12) |
| GoLiveTV, Apple TV | Views/DetailView.swift | not seen | Later: no picture was taken |
| GridView, Mac | macOS/RootView_macOS.swift | not seen | Finding: from the code, a collection stops at 2,000 (3); no Mac pictures until #119 |
| HomeScreen, Android | ui/screens/HomeScreen.kt | HomeScreen.android-phone.jpg, HomeScreen.android-tablet.jpg | Pass |
| HomeScreen, Roku | roku/components/HomeScreen.xml | HomeScreen.roku.jpg | Finding: rail symbols alike, and without names (13) |
| HomeView, Apple TV | Views/RootView.swift | HomeView.apple-tv.jpg | Finding: wide picture stops short with black sides (11) |
| HomeView, iPhone | iOS/HomeView_iOS.swift | HomeView.iphone.jpg, HomeView.ipad-sideways.jpg | Pass |
| HomeView, Mac | macOS/HomeView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| JoinRoomSheet, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| JoinRoomSheet_iOS, iPhone | iOS/JoinRoomSheet_iOS.swift | JoinRoomSheet-iOS.iphone.jpg | Pass: #119 removes the extra sentence |
| JoinRoomTV, Apple TV | Views/RootView.swift | JoinRoomTV.apple-tv.jpg | Finding: last keys and Delete below the edge (1f) |
| KidsGroupView, Apple TV | Views/KidsModeView.swift | KidsGroupView.apple-tv.jpg | Finding: Play All crowds the title and the posters (11) |
| KidsModeView, Apple TV | Views/RootView.swift | KidsModeView.apple-tv.jpg | Finding: loud wash no other platform has (11) |
| LibraryScreen, Android | ui/screens/LibraryScreen.kt | LibraryScreen.android-phone.jpg | Finding: opens on Favorites; empty page leads nowhere (6) |
| LibraryScreen, Roku | roku/components/LibraryScreen.xml | LibraryScreen.roku.jpg | Finding: Favorites and Join a Room not found (6) |
| LibraryView, iPhone | iOS/RootView_iOS.swift | LibraryView.iphone.jpg, LibraryView.iphone-sideways.jpg, LibraryView.ipad-sideways.jpg | Finding: no Continue Watching; five rows of None (6) |
| LibraryView, Mac | macOS/LibraryView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| LoadErrorView, Apple TV | ContentView.swift | LoadErrorView.apple-tv.jpg | Finding: no button at all (1c) |
| MainScene, Roku | roku/components/MainScene.xml | MainScene.roku.jpg | Later: picture is of an older build; take it again |
| MarkClipView, Mac | macOS/CreationStudio/ClipBrowser_macOS.swift | not seen | Later: no Mac pictures until #119 |
| PartyPlayView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| PartyView, Apple TV | Views/RootView.swift | PartyView.apple-tv.jpg | Finding: films have no names (11) |
| PersonScreen, Android | ui/screens/ExploreScreens.kt | PersonScreen.android-phone.jpg | Finding: no count or sort (3) |
| PhonePlayerOptionsSheet, Android | ui/screens/PlayerScreen.kt | PhonePlayerOptionsSheet.android-phone.jpg | Finding: clips as versions; subtitles text with no button (1d, 7) |
| PickOfDayWidget, Apple widgets | ArchiveWatchWidgets/ArchiveWatchWidgets.swift | not seen | Later: the capture tool does not draw widgets |
| PickOfDayWidget, Android | widgets/Widgets.kt | not seen | Later: the capture tool does not draw widgets |
| PlayerScreen, Apple TV | Views/ChannelsView.swift | PlayerScreen.apple-tv.jpg | Finding: eight symbols without words, two alike (11) |
| PlayerScreen, Android | ui/screens/PlayerScreen.kt | PlayerScreen.android-phone.jpg | Pass |
| PlayerScreen, Roku | roku/components/PlayerScreen.xml | PlayerScreen.roku.jpg | Later: a picture cannot show video; see it on a device |
| PlayerView, iPhone | iOS/CartoonView_iOS.swift | PlayerView.iphone.jpg | Pass |
| PlayerWindow, Mac | macOS/RootView_macOS.swift | not seen | Finding: from PARITY, no picture in picture or play-on (9); no Mac pictures until #119 |
| PlaylistDetailView, Apple TV | Views/RootView.swift | PlaylistDetailView.apple-tv.jpg | Finding: lifted poster meets the heading (11) |
| PlaylistDetailView, iPhone | iOS/LibraryView_iOS.swift | PlaylistDetailView.iphone.jpg | Finding: no count or total length (6) |
| PlaylistPlayerContainer, iPhone | iOS/PlaylistDetailView_iOS.swift | PlaylistPlayerContainer.duo-open.jpg | Pass |
| PlaylistScreen, Android | ui/screens/DiscoverScreens.kt | PlaylistScreen.android-tv.jpg, PlaylistScreen.android-phone-sideways.jpg | Finding: orange order control beside Play; no count (13) |
| PosterZoomView, Apple TV | Views/ImmersiveModePages.swift | PosterZoomView.apple-tv.jpg | Pass |
| ProjectEditorView, Mac | macOS/ArchiveWatchApp_macOS.swift | not seen | Later: no Mac pictures until #119 |
| PublicDomainView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| PublicDomainView, iPhone | iOS/RootView_iOS.swift | PublicDomainView.iphone.jpg | Pass |
| PublicDomainView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| PublishSheet, Mac | macOS/CreationStudio/EditorScene_macOS.swift | not seen | Later: no Mac pictures until #119 |
| PublishingSettingsView, Mac | macOS/SettingsView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| RootView, iPhone | iOS/RootView_iOS.swift | RootView.ipad-sideways.jpg | Pass |
| RootView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| ScreensaverHomeView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| ScreensaverView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| ScreensaverView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| SearchScreen, Android | ui/screens/SearchScreen.kt | SearchScreen.android-phone.jpg | Finding: blank before typing (2) |
| SearchScreen, Roku | roku/components/SearchScreen.xml | SearchScreen.roku.jpg | Finding: doors outweigh the field; no decades (2) |
| SearchView, Apple TV | Views/RootView.swift | SearchView.apple-tv.jpg | Finding: no way in without typing (2) |
| SearchView, iPhone | iOS/SearchView_iOS.swift | SearchView.iphone.jpg, SearchView.iphone-sideways.jpg, SearchView.ipad.jpg | Finding: blank before typing (2) |
| SearchView, Mac | macOS/SearchView_macOS.swift | not seen | Finding: from the code, blank before typing (2); no Mac pictures until #119 |
| SeriesDetailScreen, Android | ui/screens/SeriesDetailScreen.kt | SeriesDetailScreen.android-tablet.jpg | Pass |
| SeriesDetailView, Apple TV | Views/RootView.swift | SeriesDetailView.apple-tv.jpg | Finding: opens scrolled, faces off the top; black sides (11) |
| SeriesDetailView, iPhone | iOS/RootView_iOS.swift | SeriesDetailView.iphone.jpg, SeriesDetailView.iphone-sideways.jpg, SeriesDetailView.ipad.jpg | Finding: sideways banner hides Play; #119 fixes it, see it again |
| SeriesDetailView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| SeriesScreen, Roku | roku/components/SeriesScreen.xml | SeriesScreen.roku.jpg | Pass |
| SettingsScreen, Android | ui/screens/SettingsScreen.kt | SettingsScreen.android-phone.jpg, SettingsScreen.android-phone-sideways.jpg, SettingsScreen.android-tv.jpg | Finding: nine category switches first; the TV picture shows only Loading (13) |
| SettingsView, Apple TV | Views/RootView.swift | SettingsView.apple-tv.jpg | Finding: rows wider than the sign-in panel (11) |
| SettingsView, iPhone | iOS/HomeView_iOS.swift | SettingsView.iphone.jpg | Finding: Caption Diagnostics above the captions switch (13) |
| SettingsView, Mac | macOS/ArchiveWatchApp_macOS.swift | not seen | Finding: from PARITY, playback and category settings missing (9); no Mac pictures until #119 |
| SharePlayStarter, iPhone | iOS/DetailView_iOS.swift | not seen | Later: no picture was taken |
| ShareSheet, Apple TV | Views/DetailView.swift | ShareSheet.apple-tv.jpg | Pass |
| SharedListScreen, Android | ui/screens/SharedListScreen.kt | SharedListScreen.android-phone-sideways.jpg | Finding: Add to my library is only a plus (13) |
| SharedListView, Apple TV | Views/RootView.swift | SharedListView.apple-tv.jpg | Finding: lifted poster meets the count; a period after it (11, 12) |
| SharedListView, iPhone | iOS/RootView_iOS.swift | SharedListView.duo-open.jpg | Finding: grid 7 px out of line; #119 changes this grid, see it again |
| SharedListView, Mac | macOS/RootView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| StudioControlsSheet, iPhone | iOS/RootView_iOS.swift | StudioControlsSheet.iphone.jpg | Pass |
| StudioMixerTV, Apple TV | Views/DetailView.swift | not seen | Later: no picture was taken |
| StudioPanel, Android | ui/StudioSurfaces.kt | StudioPanel.android-phone.jpg | Finding: engineering numbers first; a slider with no name (13) |
| StudioPlayerContainer, iPhone | iOS/DetailView_iOS.swift | not seen | Later: no picture was taken |
| StudioRescheduleSheet, Mac | macOS/StudioSchedule_macOS.swift | not seen | Later: no Mac pictures until #119 |
| StudioSaveSetupSheet, Mac | macOS/StudioSchedule_macOS.swift | not seen | Later: no Mac pictures until #119 |
| StudioSceneBar, popover, Mac | macOS/StudioScenes_macOS.swift | not seen | Later: no Mac pictures until #119 |
| StudioScheduleSheet, Mac | macOS/StudioWindow_macOS.swift | not seen | Later: no Mac pictures until #119 |
| StudioScreenSource, Window, Mac | macOS/StudioScreenSource_macOS.swift | not seen | Later: no Mac pictures until #119 |
| StudioWindowView, Mac | macOS/ArchiveWatchApp_macOS.swift | not seen | Later: no Mac pictures until #119 |
| SupercutSheet, Mac | macOS/CreationStudio/EditorScene_macOS.swift | not seen | Later: no Mac pictures until #119 |
| SurfPlayer, iPhone | iOS/ChannelsView_iOS.swift | SurfPlayer.iphone.jpg | Pass |
| SurpriseControl, Apple widgets | ArchiveWatchWidgets/ArchiveWatchWidgets.swift | not seen | Later: the capture tool does not draw widgets |
| SurpriseScreen, Android | ui/screens/DiscoverScreens.kt | SurpriseScreen.android-tablet.jpg | Finding: drawn covers with the title twice; undated scans (4) |
| SurpriseScreen, Roku | roku/components/SurpriseScreen.xml | SurpriseScreen.roku.jpg | Finding: no posters, no Re-roll (4) |
| SurpriseView, Apple TV | Views/RootView.swift | SurpriseView.apple-tv.jpg | Finding: colored tiles open films unseen (4) |
| SurpriseView, iPhone | iOS/RootView_iOS.swift | SurpriseView.iphone.jpg, SurpriseView.ipad-sideways.jpg | Finding: colored tiles; iPad two-thirds empty (4) |
| SurpriseView, Mac | macOS/Discover_macOS.swift | not seen | Finding: from the code, tiles and not posters (4); no Mac pictures until #119 |
| SurpriseWidget, Apple widgets | ArchiveWatchWidgets/ArchiveWatchWidgets.swift | not seen | Later: the capture tool does not draw widgets |
| SurpriseWidget, Android | widgets/Widgets.kt | not seen | Later: the capture tool does not draw widgets |
| TVBrowseView, Mac | macOS/BrowseView_macOS.swift | not seen | Later: no Mac pictures until #119 |
| TVShowsView, Apple TV | Views/RootView.swift | not seen | Later: no picture was taken |
| TvBrowseScreen, Android | ui/tv/TvBrowseScreen.kt | TvBrowseScreen.android-tv.jpg | Pass |
| TvCartoonScreen, Android | ui/tv/TvCartoonScreen.kt | TvCartoonScreen.android-tv.jpg | Pass |
| TvCollectionsScreen, Android | ui/tv/TvCollectionsScreen.kt | TvCollectionsScreen.android-tv.jpg | Pass |
| TvDetailScreen, Android | ui/tv/TvDetailScreen.kt | TvDetailScreen.android-tv.jpg | Finding: no director (13) |
| TvFilterPanel, Android | ui/tv/TvFilterPanel.kt | TvFilterPanel.android-tv.jpg | Pass |
| TvHomeScreen, Android | ui/tv/TvHomeScreen.kt | TvHomeScreen.android-tv.jpg | Finding: words hard to read over busy art (13) |
| TvJoinRoomScreen, Android | ui/tv/TvJoinRoom.kt | TvJoinRoomScreen.android-tv.jpg | Finding: starts 23 px from the top edge (13) |
| TvLibraryScreen, Android | ui/tv/TvLibraryScreen.kt | TvLibraryScreen.android-tv.jpg | Finding: opens on Favorites; empty page leads nowhere (6) |
| TvPartyScreen, Android | ui/tv/TvPartyScreen.kt | TvPartyScreen.android-tv.jpg | Finding: centered heading over left rows (13) |
| TvPlayerOptionsPanel, Android | ui/screens/PlayerScreen.kt | TvPlayerOptionsPanel.android-tv.jpg | Finding: versions in file terms (7) |
| TvRailButton, Android | ui/tv/TvAppRoot.kt | TvRailButton.android-tv.jpg | Finding: Library and Collections symbols nearly the same (13) |
| TvSearchScreen, Android | ui/tv/TvSearchScreen.kt | TvSearchScreen.android-tv.jpg | Finding: heading explains; no recent searches (2) |
| TvSeriesScreen, Android | ui/tv/TvSeriesScreen.kt | TvSeriesScreen.android-tv.jpg | Pass |
| TvSharedListScreen, Android | ui/tv/TvSharedListScreen.kt | TvSharedListScreen.android-tv.jpg | Pass |
| TvSurpriseScreen, Android | ui/tv/TvSurpriseScreen.kt | TvSurpriseScreen.android-tv.jpg | Finding: deals undated scans (4) |
| VersionPickerView, Apple TV | Views/DetailView.swift | not seen | Finding: from the code, file terms and clips (7); no picture was taken |
| VersionSheet, Android | ui/screens/DetailScreen.kt | VersionSheet.android-tv.jpg | Finding: a phone sheet on a TV; file terms (7) |
| VoiceoverPanel, Mac | macOS/CreationStudio/EditorScene_macOS.swift | not seen | Later: no Mac pictures until #119 |
| WallScreen, Roku | roku/components/WallScreen.xml | WallScreen.roku.jpg | Pass |
| dialog arrangeDialog in watch.js, web | watch.js | dialog-arrangeDialog-in-watch-js.web-1440-wide.jpg | Pass |
| dialog channelnew, web | index.html | dialog-channelnew.web-375-wide.jpg | Pass |
| dialog channelorder, web | index.html | dialog-channelorder.tv-web.jpg | Pass |
| dialog createDialog in watch.js, web | watch.js | dialog-createDialog-in-watch-js.tv-web.jpg | Pass |
| dialog player, web | index.html | dialog-player.web-1440-wide.jpg, dialog-player.tv-web.jpg | Finding: bar spread out; a missing symbol (10) |
| dialog playlistMenu in watch.js, web | watch.js | dialog-playlistMenu-in-watch-js.web-1440-wide.jpg | Finding: names differ from NAMES; a missing symbol behind it (10) |
| dialog playlistmenu, web | index.html | dialog-playlistmenu.web-375-wide.jpg | Finding: page slides 15 px behind it (1a) |
| dialog shareMenu in watch.js, web | watch.js | dialog-shareMenu-in-watch-js.tv-web.jpg | Finding: page slides 65 px and cuts the poster (1a) |
| dialog sharemenu, web | index.html | dialog-sharemenu.web-375-wide.jpg | Finding: no title (10) |
| dialog start in watch.js, web | watch.js | dialog-start-in-watch-js.web-1440-wide.jpg | Finding: bar spread out; a missing symbol (10) |
| dialog versionMenu in watch.js, web | watch.js | dialog-versionMenu-in-watch-js.tv-web.jpg | Finding: page slides 65 px and cuts the poster (1a) |
| dialog versionmenu, web | index.html | dialog-versionmenu.web-375-wide.jpg | Finding: file terms; page slides 15 px (1a, 7) |
| page 404.html, web | 404.html | page-404-html.web-1440-wide.jpg | Finding: shows Home and says nothing (1e) |
| page cast, web | cast/index.html | page-cast.web-1440-wide.jpg | Finding: spinner touches the credit line (13) |
| page curate, web | curate/index.html | page-curate.web-375-wide.jpg | Finding: Curator Tools for everyone; em dashes (12, 13) |
| page curate/whats-new.html, web | curate/whats-new.html | page-curate-whats-new-html.web-1440-wide.jpg | Later: curators only; an orange button on every card |
| page delete-account.html, web | delete-account.html | page-delete-account-html.web-375-wide.jpg | Finding: Oxford comma (12) |
| page privacy.html, web | privacy.html | page-privacy-html.web-375-wide.jpg | Finding: Oxford comma (12) |
| page report.html, web | report.html | page-report-html.web-1440-wide.jpg | Finding: em dash in the footer (12) |
| page roku-legacy, web | roku-legacy/index.html | page-roku-legacy.web-375-wide.jpg | Finding: em dashes (12) |
| page support.html, web | support.html | page-support-html.web-375-wide.jpg | Finding: Oxford comma (12) |
| page takedown.html, web | takedown.html | page-takedown-html.web-375-wide.jpg | Finding: blue radio buttons; Oxford comma (10, 12) |
| page terms.html, web | terms.html | page-terms-html.web-1440-wide.jpg | Finding: em dashes; Oxford comma (12) |
| view about, web | index.html | view-about.web-1440-wide.jpg | Finding: em dashes; blue checkboxes (10, 12) |
| view browse, web | index.html | view-browse.web-1440-wide.jpg, view-browse.web-375-wide.jpg, view-browse.tv-web.jpg | Finding: filters wrap or run off; orange chips (10) |
| view cartoons, web | index.html | view-cartoons.web-375-wide.jpg, view-cartoons.tv-web.jpg | Finding: on a TV, headings stand 26 px right of the posters (10) |
| view channels, web | index.html | view-channels.web-1440-wide.jpg, view-channels.web-375-wide.jpg, view-channels.tv-web.jpg | Finding: blank blocks; now line through the words (5) |
| view collection, web | index.html | view-collection.web-375-wide.jpg | Finding: filters run off the side (10) |
| view collections, web | index.html | view-collections.web-1440-wide.jpg | Finding: a Nazi rally film on a card (1i) |
| view details, web | index.html | view-details.web-375-wide.jpg | Pass |
| view feeds, web | index.html | view-feeds.web-375-wide.jpg | Finding: Oxford comma (12) |
| view home, web | index.html | view-home.web-375-wide.jpg, view-home.web-1440-wide.jpg, view-home.tv-web.jpg | Finding: lead film cannot be played; an empty dark poster (10) |
| view item, web | index.html | view-item.web-375-wide.jpg, view-item.web-1440-wide.jpg, view-item.tv-web.jpg | Finding: kind of film not findable; no length on Play (10) |
| view library, web | index.html | view-library.web-1440-wide.jpg, view-library.tv-web.jpg | Finding: four empty boxes, no way to a film (6) |
| view list, web | index.html | view-list.web-375-wide.jpg | Finding: a period after the count (12) |
| view playlist, web | index.html | view-playlist.web-375-wide.jpg | Finding: Edit cut off; Delete beside Share above Play (6) |
| view search, web | index.html | view-search.web-375-wide.jpg, view-search.tv-web.jpg | Finding: no recent searches; example text (2, 12) |
| view series, web | index.html | view-series.web-1440-wide.jpg, view-series.tv-web.jpg | Finding: no Favorite, no progress; one episode shown on a TV (10) |
| view surprise, web | index.html | view-surprise.web-1440-wide.jpg | Pass |
| view together, web | index.html | view-together.web-375-wide.jpg | Finding: titled Watch Together, opened by Join a Room (12) |
