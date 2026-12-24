# Design audit and overhaul, December 2026

Owner, 2026-12-16: *"a full design audit of the surfaces on the Apple TV, iPhone/iPad,
and Android app versions ... filtering doesn't work correctly, buttons are malformed,
and overall there needs to be significant updates to our overall design language ... one
last final major update for our apps before [Public Domain Day]."*

This is the loop's working file: what was found, the rules proposed, the units of work
and the tick log. Rules move into the binding design docs once the owner has answered.

**How it was found**: every UI file on the three app families read in full (2026-12-16),
the live catalog queried, and the Apple TV app captured on a 4K 3rd gen. "Seen" means on
a real screen; "code" means certain from the source and still to be seen.

## Why it drifted

No design doc on any platform has a rule for chips, button hierarchy, corner radii, card
sizes or opacity steps. Each screen therefore made its own:

| | Apple TV | iPhone/iPad | Android phone | Android TV |
|---|---|---|---|---|
| Ways to draw the main button | 3 | 3 | 2 | 2 + copies |
| Ways to pick a filter value | 4 | 4 | 4 | 7 copies of one chip |
| Corner radii | 9 | 9 | 8 | 11 |
| Text sizes | ~35 | 12 styles + 6 fixed | 10 + 7 fixed | 18 |

## Shared rules (owner chose the quiet cinematheque, 2026-12-16)

1. **One primary button per page**, brand orange, same shape everywhere. Play is Play on
   Detail, Playlist, Cartoons and Party. Category color never fills a button.
2. **Three button levels**: primary (filled), secondary (neutral fill), icon (one fixed
   diameter). Nothing else. A label never draws a background inside a styled button.
3. **One filter control.** It names its value, shows when it is set, and opens a list.
   Set, focused, and set-and-focused look different from each other.
4. **Filters combine, always.** Every facet narrows every other. A list offers only
   choices that give results, with the count. Clear appears when anything is set.
5. **The same facets everywhere**: Type, Genre, Decade, Length, Theme, Studio, Sort.
6. **Three radii** (art, card, capsule), one poster size per context, and a grid that
   fills the width between the margins.
7. **Category color marks meaning only**: tags and category tiles.
8. **Type tokens only.** No literal sizes; the floor in each platform doc holds.

## Defects to fix

### A. Filters that lie
- [x] A1 tvOS Movies: Keyword or Studio silently drops Type, Decade, Length and Genre, which stay lit (`BrowseView.computeItems`). code
- [x] A2 All apps: Documentary + a genre drops Documentary (`genre ?? "Documentary"`, `docCategory`). code
- [x] A3 (live: one Science Fiction, 473 titles) Pipeline: "Science Fiction" 229 / "Sci-Fi" 218 / "Science-Fiction" 28 are one genre in three; 136 genres include forms and spelling variants. measured
- [x] A4 tvOS: pressing a focused chip changes nothing visible (`ChipButtonStyle`). code
- [x] A5 tvOS TV Shows: era and genre filtering is written and has no control. code
- [x] A6 iOS: Keyword/Studio open a grid without the current filters; no Genre; no count; no empty state. code
- [x] A7 iOS: on keyword/studio/person grids, returning to Popular does nothing. code
- [x] A8 Android TV Search: every "By theme" chip opens the whole catalog under the theme's name. code
- [x] A9 Android TV Browse: no Genre, Theme or Studio; eras hardcoded; no Clear. code
- [x] A10 Search, all: filters act on the first 200 hits; Documentary matches type, not genre; Decade skips episodes; TV drops specials. code
- [x] A11 Android Search: a filter can be active with no chip to clear it; "Méliès" searches "li". code
- [x] A12 Create Channel, all: a combination with no films saves and never appears. code
- [x] A13 Settings categories, all: Documentary off hides almost nothing; collections ignore the toggles; Classic TV off leaves episodes. code
- [x] A14 Android: era tile counts include TV, the grid does not. code
- [x] A15 Android phone Public Domain Day: year chips vanish on every tap. code
- [x] A16 Android Person: the TMDb id filter never runs, so namesakes mix. code
- [x] A17 (live, verified) Pipeline: 371 NASA titles open with a file code ("jsc2023m000160 NASAs SpaceX Crew-6..."), and lead Newest. measured
- [x] A18 (live, verified) Pipeline: Theme lists "Silent film", "Short film" and "Black and white", which are not themes. seen
- [x] A19 (live, verified: none left unreadable) 141 TV episodes with no artwork are missing from every Apple app: the record could not be read. App fixed; the catalog's fix reaches installed apps at the next publish (verify there). measured
- [x] A21 Whole series wearing a same-named old film or a typed date: see tick 13. Most episodes dated before 1940 are right: serials and theatrical cartoons.
- [x] A22 After the next rights audit and publish: Drifters, Getter Robo, Snow White, Retribution and the "99" lectures are gone from every app, and 29 renewed cartoons with them.
- [x] A20 A channel whose playlist was deleted or emptied still saves and shows nowhere, so it cannot be removed. code

### B. Malformed controls
- [x] B1 tvOS: Sort is a capsule inside a capsule; Filters is a rounded rectangle beside it. seen
- [x] B2 tvOS Detail: Play's icon touches the edge; five icon circles of five sizes; no gap beside a focused Play. seen
- [x] B3 tvOS: Movies and TV Shows grids stop short of the right margin; three other grids overlap by 6pt. seen / code
- [x] B4 tvOS TV Shows: the header wraps the count under the title. seen
- [x] B5 tvOS: primary buttons blue on Playlist and sheets, category-colored on Detail. code
- [x] B6 tvOS Channels: unlabeled blocks; 14-19pt text. seen
- [x] B7 tvOS Continue Watching: cards of two heights. seen
- [x] B8 iOS: poster grid minimum 110 under a 120 tile (2 columns at 375pt, 4pt gaps at 390pt). code
- [x] B9 iOS: Detail shelves clipped at the margin; targets under 44pt; three icon buttons with no label. code
- [x] B10 Android phone: selected chips use Material's default purple-grey; facet menus are bare text; Play has no gap after its icon. code
- [x] B11 Android TV: secondary buttons have no outline; Play takes the category color (grey on newsreels); era tiles clip their focus ring. code
- [x] B12 Android TV Channels: phone controls, content 8dp from the edge, delete without asking. code
- [x] B13 Android TV Search: SPACE and DEL are squashed flat; "No titles match" on the first letter. seen
- [x] B14 Android TV posters: captions of one and two lines stagger the year line. seen
- [x] B15 All apps: a series opened on "Play S0, E0" (season 0 is TVmaze's specials; 898 of 10,044 episodes). seen
- [x] B16 tvOS Library: "Favorites" is set larger than the page title "Library". seen
- [x] B17 tvOS: the category chip covers the title on many posters (Library, Movies, Public Domain Day). seen

- [x] B18 Android TV: Version wraps to a second row of one; page titles are 14sp on Library. seen
- [x] B19 Android phone Library: "Clips" is cut off at the edge of the tab row. seen

- [x] B20 Channels guide, all: a program too short for its title is a blank block; on Android the current one loses its title. seen

- [x] B21 Android TV Home: the category row starts left of every other row, and the next heading touches its tiles. seen
- [x] B22 Android: Public Domain Day opens only from a row far down Home; Apple has it in Surprise. seen
- [x] B23 Android phone: the Home hero was black just after a launch. Not a defect: the log has the picture up 1.4 s after the app starts loading Home.
- [x] B26 Apple TV, iPhone, Mac: a channel made while the guide is arranged joins its end, off the page; go to it, as Android now does. code
- [x] B24 All platforms: Continue Watching says "0m left" on a film with under a minute to go. seen on Google TV
- [x] B29 **Public Domain Day is two different pages** (Apple's chips are the year a class was freed, Android's the year it was made) with no word on Android of what the day is. One page for every app, with Remind Me (A wording) on it. Next. seen
- [x] B33 **Owner, 2026-12-16: "I like your plan of highlighting the row for public domain day during the new year time period"**: the Home row stands near the top from December 26 to January 8, on every app.
- [x] B32 (owner, 2026-12-16: "Yes. You can tap remind me") Remind Me on an iPhone: press it, allow it, tap a reminder. Needs the owner's yes to the permission prompt on their phone.
- [x] B30 Search, every app: a show stands behind its own episodes ("ozzie" gives no Ozzie and Harriet in the first row), and an Android phone's Search is blank until something is typed. seen
- [x] B31 "Cartoons", "Cartoon Mode" and "Cartoons!" are one place (C6). seen
- [x] B27 Apple TV Settings: the rows run wider than the page title's margin. seen
- [x] B28 Cast who play themselves read twice ("Ozzie Nelson / Ozzie Nelson"). seen
- [x] B35 Android: Home is worked out from nothing at every launch, and a Google TV shows "Loading the archive…" for about four of its 8.5 seconds. Draw the last Home at once (saved to disk, Continue Watching read live), work out the next one behind it for the NEXT launch, and never swap it in front of the viewer. `rememberHomePayload`, HomeScreen.kt. measured
- [x] B36 One picture stands for every episode: 103 shows, 1,193 episodes (Lock-Up 73, Loretta
  Young 57). An episode with a picture of its own file should show that; the show's own picture
  repeated says nothing. An episode with none sits 18 px lower than its neighbors (Flash Gordon).
- [x] B37 One episode filed twice in a season: 60 numbers used twice ("Failure" and "The Failure",
  "Angry Men" and "The Angry Men" in Lock-Up; Annie Oakley E2 to E4; The Cisco Kid).
- [x] B25 Android TV: Home took 16 to 30 s to appear on the Google TV and Channels as long (debug build; 6.3 s of it opening the catalog). Measure the release build before judging it. seen
  The rule is in (tools/fold_episodes.py: 39 rows fold on evidence, 24 lose a number that is another
  episode's, every old id still opens). Applied 2026-12-16: 40 rows folded, one number still used twice.
- [x] B38 Google TV, Fire TV and Android phone: a show's page had no Play button.
- [x] B39 Google TV's and the phone's Collections were text cards; the Apple TV's show their films.
- [x] B41 A to Z began with 613 titles in quotation marks, and filed 5,500 under The, A and An.
- [x] B43 Google TV, Fire TV: with more than one row of seasons, only the last row's could be opened.
- [x] B42 A modern home video dated 1929 is offered among the 1920s ("Abandoned", billspraguefilm):
  the date is its uploader's. Look for others whose own footage contradicts an early date.
- [x] B40 Android: a viewer who left during a catalog download kept the old catalog for another day,
  every day. The Google TV held one 25 days old.
- [x] B44 iPhone and iPad: Favorites was a blank page for anyone with favorites (1.47.2 to 1.52.13).
- [x] B45 iPad: Debug builds closed as they opened; the sidebar's fifteen screens overran the stack.
- [x] B46 iPhone's, iPad's and the Mac's Collections are text rows; the televisions' and Android's show
  their films (TV-DESIGN §4.9a).
- [x] B47 Google TV, Fire TV: the player had no time and no bar; a viewer paused and skipped blind.
- [x] B48 Two channels aired one film at the same time (10 times in five days).
- [x] B49 Panels: Google TV's room keypad had a squeezed last column; the Apple TV's version rows a square
  focus inside a round row, and its share link in large orange typewriter text.
- [x] B50 Android phone: rows stood in a black box inside a gray sheet, Back shrank a sheet instead of
  closing it, and two menu items without icons stood out of line.
- [x] B51 The iPhone 12, the Mac, and Go Live and the mixer (Ticks 42 to 44).
- [x] B52 Mac: Play was blue on a film and on Home, orange on a show.

### C. States and honesty
- **D. Resilience (owner, 2026-12-16, ahead of the rest)**: *"add to this audit the resiliency of
  the player (particularly on Apple TV) for initial playback, resuming playback, and choosing a
  working version of a title if the default version fails to play. Additionally, I continue to see
  issues with trying to open the app after a long time away from it (multiple hours to multiple
  days) and having the app not refresh the database or load the content correctly so that I have to
  force quit it on the apple tv and load it again."*
- [x] D1 Back after hours or days: the app reopens working, with the current catalog, with no force quit. All apps, Apple TV first. reported
- [x] D2 First play: every start reaches a picture or says why, within Decision 077's 30 seconds. reported
- [x] B34 Apple TV series page: the synopsis starts a little right of the title's margin. seen
- [x] D3 Resume: at the saved place, after the app was away, and after the film's network went. reported
- [x] D4 (code read: one other copy is tried, none for a picture the box cannot decode, never another upload, nothing remembered) A copy that fails: the next working copy plays by itself, at the same place, and is remembered. reported
- [x] C1 iOS Clip Studio says "Saved" when saving failed; Android never shows its save error. code
- [x] C2 Missing loading, empty or retry states: Collections, Cartoon Mode, schedules, series errors, first search. code
- [x] C3 iOS Cartoon and channel error covers have no close button. code
- [x] C4 Android TV player: every subtitle track shows a check. code
- [x] C5 tvOS idle screensaver can start while someone is browsing (off by default). code
- [x] C6 One name per thing across entry, page and platform. code
- [x] C7 Subtitle files that are not what they say: in the 58 tracks of films with two or more, 16 marked English do not read as English and 28 are not UTF-8 (Moulin Rouge's "English" is Russian and its "Spanish" is another film's). 2,441 English tracks come from archive.org and have not been read this way. Some of the 16 are near-empty or silent-film files, so each needs its words looked at. Fix in the pipeline. measured

### D. Before any release build
- [x] D1 (run `tools/seed_from_live.py` again just before the build) The catalog bundled in every app still holds titles removed on copyright claims
  (The Pink Panther, Yojimbo). A new install shows them until its first download. Rebuild
  `seed.sqlite` from the live catalog and check it against the live one's hidden titles. seen

### E. After this release is in the stores (owner, 2026-12-16)
*"After you have finished the improvement of the other platforms and shipped their new versions,
let's make sure all of these design, interface, and database updates are making an impact on the
Roku app as well (doing a full design audit there as well). But, only after the current scope of
work is complete, please. After the Roku audit should come a full web app audit as well."*
- [ ] E1 Roku. Read and photographed 2026-12-17 on the Streaming Stick 4K (Roku OS 16). "seen" = on the
  screen, "code" = certain from the source. The shared data (names, pictures, hidden titles, the one-clock
  guide) already arrives there.
  - [x] R1 A to Z opens TV on titles in quotation marks and files 5,600 under The, A and An. seen
  - [x] R2 Genre is a typed list of 15 with no Science Fiction; Documentary and Animation repeat Type. Offer
    the genres the results hold, with counts (shared rule 4). seen
  - [x] R3 No Theme and no Studio, which the index publishes (60 and 40). code
  - [x] R4 A set filter looks like an unset one, and nothing clears them all (shared rule 3). seen
  - [x] R4b While a list is worked out (2.4 s on the Stick for A to Z, 37 s on the 2 XD) the chip names the
    new choice over the old films, and nothing says it is working. seen
  - [x] R5 Decade stops at the 1970s and offers decades with nothing in them. code
  - [x] R6 A film that will not play says so and stops; another copy is never tried (Decision 194). code
  - [x] R5b A grid ends at 300 films under a count of 39,716. code
  - [x] R5c TV holds 145 loose episodes beside its 428 shows, and A to Z opens on blank cards. seen
  - [x] R7 After hours away Roku resumes the channel as it was: is the catalog asked for again? (D1) code
  - [x] R8 Names (docs/NAMES.md): "Choose a different copy", "Cartoons", "Keep the current copy", "Watched",
    "Create a channel", "Join a Watch Together room"; put Roku under `test_names.py`. code
  - [x] R9 Counts typed by hand: Search says 26,965 titles and Surprise 26,000 beside Movies' 40,368. seen
  - [x] R10 Public Domain Day: no page and no door in Surprise; the Home row from December 26 to January 8. code
  - [x] R11 Collections: "120+ titles", and 120 on the page, where Film Noir has 384; the blurb is cut
    mid-sentence on a wide card; the page leaves an empty band where the filters would be. seen
  - [x] R12 Guide: short programs are blank blocks, on-now ones too, and some read "The ...". seen
  - [x] R13 Library says "5 in progress" over two tiles. seen
  - [x] R14 Captions: a focused still drops its own title below its row's, and the year line wraps to two. seen
  - [x] R15 Movies, TV and collection grids stop short of the right margin. seen
  - [x] R16 Surprise: categories and features share one card, and the lines under them are written copy. seen
  - [x] R17 Detail: one orange button, button names, cast who play themselves, stills. to look at
  - [x] R18 Series: Play remembers the episode, season 0, episode pictures, the season list. to look at
  - [x] R19 Search: a show stands before its own episodes (B30); one Filters pill counting the search's own matches. seen
  - [x] R20 Panels: More, versions, playlist, settings, share and report codes, join a room. seen
  - [x] R21 Cartoon Mode, Cover Art Wall, Party Play, the player's own lines. seen
  - [x] R22 Empty, loading and unreachable states on every page. seen
  - [x] R22b Leaving a film redraws all of Home behind the film's page, and the marquee keeps turning there:
    6 to 9 s on the 2 XD, where it sometimes ends the app (the build before R6 does it too). measured
  - [x] R25 Data, all apps: matches dated 1931 and later that do not explain their upload's name.
  - [x] R26 Data, all apps: 583 uploads under a third as long as the film they are matched to: pieces of it, or another film.
  - [x] R23 The Roku 2 XD still opens, browses and plays after all of it. seen
  - [x] R24 Release: 1.0.83 uploaded 2026-12-17; analyses pass; the Schedule dialog waits for the owner's Submit.
        Earliest publish January 5, 2027 (Roku's holiday blackout). shipped to the Dashboard, not submitted
- **E2 The web** (archivewatch.org; docs/WEB-DESIGN.md; Chrome at 1440 and at phone width). First look 2026-12-17:
  - [x] W1 Home: the marquee's title ran off the edge only after the window changed width (my own resize); the
        carousel now keeps its slide. Category tiles keep their color: the look's rule allows it there. seen
  - [x] W2 Names and buttons (NAMES.md): Play All, Create Channel, Surprise Me, Default Version, Choose Version; About
        has one orange button; `test_names.py` now reads the site and its TV layer. seen
  - [x] W3 Browse: Genre, counts beside every choice, themes and studios from the index's columns, TV Shows as shows,
        the shared A to Z, and a line with Clear Filters when nothing matches (WEB-DESIGN §4.2b). seen
  - [x] W4 Collections: cards show three films and the true count; a collection opens as Browse under its own name
        with the filters (WEB-DESIGN §4.2c). seen
  - [x] W5 A show's page: Play first (Resume, or the next, or the first), Season 1 leads, Specials after. seen
  - [x] W6 Search: the show leads; episodes follow the films and shows, five at a time. seen
  - [x] W7 A film's page: a director who acts stands once; another copy when one fails (WEB-DESIGN §5.9). seen
  - [x] W8 Cartoon Mode: 21 rows, every tile a picture, the children's rule, Play All. seen
  - [x] W9 Surprise leads with its places: Public Domain Day, Party Play, Cartoon Mode. seen
  - [x] W10 Public Domain Day: Home's row has See All and leads in season; a page by year, 1930 back to 1923. seen
  - [x] W11 Channels, the guide, Arrange Channels, Create a Channel: looked at; only names changed. seen
  - [x] W12 Library, a playlist's page and a shared list's link: looked at with a list made for the look and
        removed. Sync needs the owner's accounts and a live room a host: neither was exercised. seen
  - [x] W13 States: an unknown film, show, collection, playlist and an ended room each say so; an empty Browse offers
        Clear Filters. seen
  - [x] W14 Phone width (390), nine pages: the filters are one row that scrolls; a card's words no longer show a
        third line's top. seen, in a frame
  - [x] W15 The static pages load and read cleanly. support.html speaks only of Apple TV and the Siri Remote, and is
        every store's support link: the owner's words, asked 2026-12-17. seen
  - [x] W16 A link to an episode opens and can play on the web, listed or inside its show. On Roku one that lives
        only inside its show still opens nothing: for the build after 1.0.83. seen
  - [x] W17 The TV layer: its focus, accessibility, QR, user-agent and Chromium 85 checks pass after every change
        (110 cases). Not looked at on a television.
  - [x] W18 Release: the site's tests run in `web-tests.yml` (20 checks; nine browser-driven ones are not in it);
        every change is live (seen on archivewatch.org); PARITY.md's web cells are written.
- [ ] E2 Web: the same, after E1 is shipped. Its Keyword and Studio lists match text; the index now says
  exactly which titles carry each (columns 20 and 21), and its lists no longer name forms as themes.

## Surfaces

Each is re-captured on a real device after its family's component work, and ticked only
when a person could use every control on it.

- **Apple TV**: [ ] Home [ ] Movies [ ] TV Shows [ ] Channels [ ] Collections [ ] Search
  [ ] Library [ ] Surprise [ ] Watch Together [ ] Settings [ ] Detail [ ] Series
  [ ] Public Domain Day [ ] Cartoon Mode [ ] Party Play [ ] Screensaver [ ] Playlist
  [ ] Shared list [ ] Add to Playlist [ ] Create Channel [ ] Versions [ ] Subtitles
  [ ] Share code [ ] Full text [ ] Go Live [ ] Mixer [ ] Player
- **iPhone and iPad** (both widths): [ ] Home [ ] Browse films [ ] Browse TV
  [ ] Collections [ ] Filtered grid [ ] Channels [ ] Schedule [ ] Create Channel
  [ ] Arrange [ ] Channel player [ ] Search [ ] Library and its places [ ] Playlist
  [ ] Shared list [ ] Detail [ ] Series [ ] Surprise [ ] Public Domain Day
  [ ] Cartoon Mode [ ] Download [ ] Cast [ ] Subtitles [ ] Clip Studio [ ] Go Live
  [ ] Join Room [ ] Settings [ ] Player
- **Android phone**: [ ] Home [ ] Browse [ ] Channels [ ] Search [ ] Library [ ] Detail
  [ ] Series [ ] Filtered [ ] Surprise [ ] Playlist [ ] Collections [ ] Person
  [ ] Cartoons [ ] Shared list [ ] Clip Studio [ ] Settings [ ] Player [ ] Go Live
  [ ] Widgets
- **Google TV and Fire TV**: [ ] Home [ ] Browse [ ] Channels [ ] Search [ ] Library
  [ ] Collections [ ] Surprise [ ] Cartoons [ ] Party [ ] Detail [ ] Series
  [ ] Playlist [ ] Shared list [ ] Join Room [ ] Settings [ ] Player

## Order of work

1. Filters (A), query layer first, one shared test table across Swift and Kotlin.
2. The components (primary, secondary, icon, filter control, grid) on each platform.
3. Every surface moved onto them, most-used first, then B and C.
4. Full device pass, release builds, submission.

## Owner's answers, 2026-12-16

- **Release**: *"whenever we are done working on it. We don't need to set a date"*.
- **Look**: quiet cinematheque. One orange main button, everything else neutral,
  category color only on tags and category tiles.
- **Filters**: *"If you have researched the best design interactions for filters on each
  platform, then implement that."*
- **Remind Me**: yes, with the A wording in docs/PUBLIC-DOMAIN-DAY-COPY.md.

## What the filter research says

- **TV: a panel beside the films.** Apple: pop-up and pull-down buttons are "not supported
  in tvOS", and "a split view can work well to help people filter content". Presses on our
  own lists, Genre + Decade: chip rows 25.7, panel 21.7, menu row 20.7; only the panel keeps
  the films in view. Google's TV guide has no filter guidance; same panel there.
- **Phone: a sheet, with the set filters shown as removable chips.** Baymard: filters need
  their own layer on a phone, set filters stay visible, and a bare "Filter (3)" hides them.
- **iPad: the panel.** Baymard: sidebars are "proven and familiar"; toolbars get troublesome
  past 6-8 filter types, and we have seven.
- **Results change at once**, no Apply: NN/g's advice when people are exploring.
- No study measured filter layouts on a television; that part rests on Apple's guidance and
  our press counts.

## Tick log

### Tick 0, 2026-12-16: audit
- Inventories, live-catalog measurement and Apple TV captures done. Nothing fixed yet.
- Not seen yet: Apple TV Library and Settings (the app was not in front when captured),
  the opened filter rows, and every iPhone, iPad and Android screen.

### Tick 1, 2026-12-16: filters, shared query and Apple TV (1.49.3)
- One query for every facet combination; list counts come from the same WHERE as the grid.
  `tools/test_facets.swift`: 217 of 217 against plain set arithmetic on the live catalog;
  26 fail when the old Documentary rule is put back.
- `FilterPanel` on Movies and TV Shows. **Verified** on the bedroom 4K with the remote:
  Drama 4,225, Drama + Pre-code 156, Clear all, Back closes to the Filters button. TV
  Shows: Action 64, Action + 1940s 4, as its list said.
- **Fixed only**: a series poster no longer rides high beside a two-line title.
- First focus is now `defaultFocus(priority: .userInitiated)`; every timed claim lost to the
  sidebar. Other tab roots still use timed claims: check each one.
- Genre names unified in the pipeline (`tools/genre_names.py`); "Sci-Fi" was ours.
- Seen for later: themes list "Silent film" and "Short film", which Type already answers;
  the category chip covers the title on some posters.

### Tick 2, 2026-12-16: filters on Google TV and Fire TV (1.49.4)
- `CatalogFacets` is Kotlin's one WHERE; 5 unit tests over SQLite, 8 sort tests still pass.
- `TvFilterPanel` replaces two rows of chips on Browse. **Verified** on the Google TV with
  the remote: Drama 4,194, Drama + Pre-code 155, Back closes to "Filters (2)".
- Found by pressing: `requestFocus()` never reports failure, so every TV page's first-focus
  retry stopped at once (`FocusRequester.claim()`); Up from a left column went to the rail.
- Theme doors on TV Search open their theme (the route had no field for it). **Fixed only.**
- Fire TV Stick 4K: **verified** too (Type to TV Shows, its Genre list).
- Android phone Browse has the corrected query and still its old controls: next.

### Tick 3, 2026-12-16: filters on the Android phone (1.49.5)
- `FilterBar` + `FilterSheet` replace nine scope chips and five bare-text menus.
  **Verified** on the Pixel 8a by tapping: Drama 4,194, + Pre-code 155, removing Drama by
  its chip 274, Newest reorders from the top.
- Selected chips and the tab pill are neutral, not Material's purple-gray; the selected tab
  label is white, not blue on black.

### Tick 4, 2026-12-16: filters on iPhone and iPad (1.49.6)
- `FilterBar` + `filterInspector`: a sheet on the phone, the system panel on iPad.
  **Verified** on the iPhone 12 by touch (`AuditUITests/test_49`): the grid holds what the
  list promised (156), chips remove filters, everything returns when cleared; `test_42` too.
- iPad Pro: the panel and combined filters **seen**, not tapped: UI automation timed out
  ("enabling automation mode"), which needs the iPad unlocked once.
- The first version passed its test with the panel's bar drawn over Browse. Only the
  screenshot showed it; the test now asserts it.
- One poster grid for every iOS screen, and the year sits under its title.
- Browse filters are done on Apple TV, Google TV, Fire TV, Android phone, iPhone and iPad.
  Open: the same on Mac, web and Roku is outside this audit's scope.

### Tick 5, 2026-12-16: Apple TV's buttons (1.49.7)
- Three buttons, `.primaryButton()` / `.secondaryButton()` / `.iconButton(isOn:)`; every call
  site converted, about 95 lines of per-site styling gone. iPhone and Mac have the first two.
- **Verified** on the bedroom 4K: Detail, Series, Playlist, Party Play, Cartoons, Channels,
  Share, Public Domain Day. Library and Search grids: **fixed only** (compiled).
- A series starts at its first numbered episode, and a special reads "Special". Apple TV
  **seen** (Play S1, E1); Android **fixed only**.
- A script pressed keys on the tvOS Home screen and opened the owner's Photos. Captures
  deleted; presses now require our own text on screen (DEVICE-TESTING §8b).

### Tick 6, 2026-12-16: buttons on iPhone, iPad and Android (1.49.8)
- iPhone: one orange button per page, neutral tabs, toolbar, links and list icons; Cartoon
  Marathon is no longer teal; chips on Search and Public Domain Day; 44pt players' Previous
  and Next and guide arrows; names for the mute and Studio buttons; Detail's rows reach the
  edge. **Seen** on the iPhone 12 (Home, Detail, Channels, Library, Settings).
- iPad: the first version hid the selected sidebar row (white on white). **Fixed only**: the
  iPad kept leaving the app, so someone was probably using it.
- Android: two TV buttons and seven chip copies became `TvActionPill` and `TvRefineChip`;
  Play is orange, not the category's color. **Seen** on the Google TV (Browse, Detail,
  Library) and the Pixel (Browse, Detail, Channels, Library). Season chips and era tiles:
  **fixed only**.

### Tick 7, 2026-12-16: search filters everywhere (1.49.9)
- The six filters are part of the search query on every app, with Browse's own controls.
  `test_facets.swift` grew to 285 checks, including that every record can be read.
- **Verified**: iPhone 12 (`test_21`, the count its list promised), bedroom Apple TV
  ("keaton" 85, TV Shows 11), Pixel (the same two numbers), Google TV ("KEA" 144, TV Shows 14).
- Found by the test: 141 episodes no Apple app could read (A19).
- The TV keyboard's SPACE and DEL are whole keys again; no "No titles match" on one letter.
- **Fixed only**: the first row's clipped ring on TV Search, and the phone's keyboard
  returning when the sheet closes.

### Tick 8, 2026-12-16: channels and category switches (1.49.10)
- Create Channel uses the filter lists with live counts. **Seen** on the Apple TV and the
  Pixel (Drama takes 1890s from 170 to 7). iPhone's form: **fixed only**.
- Documentary off hides documentaries: **verified** on the Pixel, 39,790 to 37,872, and the
  Type goes. `test_facets.swift` 294 checks, Kotlin 6. Apple's switch: tested, not seen.
- Android gains the Classic TV switch, and its other settings leave "Show categories".
- Cartoon Mode says so when Animation is hidden, instead of loading for ever (C2 in part).
- tvOS: the Name field was a box in a box; chip rows no longer clip.

### Tick 9, 2026-12-16: the last filters, the catalog, and the bundled file (1.49.11)
- Android Public Domain Day keeps its years while loading: **verified** on the Pixel.
- A person's page is that person: the name is matched whole, and a film where it is credited
  only to a namesake is left out (133 shared names). Apple and Android; **seen** on the Pixel.
- Live now for installed apps: one Science Fiction. Next publish: 369 NASA titles without
  tape numbers (`tools/nasa_titles.py`), themes without forms, the 141 episodes (A19).
- The bundled catalog held 261 removed titles. `tools/seed_from_live.py` cuts it from the
  live one and checks it. **Seen** on a clean first launch on the Fire TV.
- Tick 7 broke `test_search_rank_parity` (it reads CatalogDB's SQL), which gates the catalog
  publish; found and fixed before one ran. **Every tick that touches tools/ or a query runs
  `tools/run_pipeline_tests.sh` in a venv with requests and pillow before pushing.**

### Tick 10, 2026-12-16: one type scale and one left edge on Android TV (1.49.12)
- Eighteen type sizes became six, `TvType` (TV-DESIGN §4.3), held by
  `tools/test_tv_type_scale.py`; line height follows the size. Library's title was 14sp.
- Home's category and era rows start where every other row does, with the same gap below.
- Detail's six buttons fit one row ("Playlist", and tighter pills). Poster years align.
- **Seen** on Google TV (Home, Library, Detail, Channels, Surprise, Collections, Search) and
  Fire TV (Home, Collections, Browse, Detail). **Not seen**: Series, Party Play, Share, a
  shared list, Join a room, the filter panel and the era row at the new sizes.
- The suite is a fixed list: `nasa_titles` and `genre_names` were not in it and now are
  (86/86 in a clean checkout). App checks now run with
  `bash tools/run_all_tests.sh py`.

### Tick 11, 2026-12-16: the Channels guide (1.49.13)
- TVs: the focused program is named over the grid with its channel, times and year
  (tvOS-DESIGN §9.1b, TV-DESIGN §4.6h). Research: guides either widen the focused cell or
  show its details above; widening moved the row, so the line. **Pressed** on Apple TV,
  Google TV and Fire TV.
- All: blocks are neutral with a bar of the channel's color; a narrow one keeps one line.
- Apple TV, iPhone, iPad, Mac: **blocks stand at their times.** They were stacked end to end
  and the schedule leaves 90 s after each program, so cartoons drifted about 20 minutes over
  the page (`tools/test_guide_blocks.py`). iPhone **seen** (`test_50`, view restored); iPad
  and Mac **built, not seen**.
- Android TV: on the overscan line, Earlier / Now / Later are page buttons, Up from the top
  row reaches them, the ruler is on the clock's half hours (phone too), deleting asks.
- Apple TV: nothing under 23pt; the ruler no longer scrolls away; channel numbers are gone.

### Tick 12, 2026-12-16: making and removing a channel (1.49.14)
- Android TV creates a channel on a page of chips, named from the choices, no keyboard; the
  guide then goes to it (phone too). A held Select's menu and the delete question are TV
  buttons, Cancel first; after a delete the focus stays in the guide. **Pressed** end to end
  on the Google TV: made, moved through, deleted.
- Every app: a channel with nothing to play stays in the guide as "Nothing to play", and
  selecting it asks whether to delete it (TV-DESIGN §4.6i). **Pressed** on Google TV, Apple
  TV and iPhone (`AW_EMPTY_CHANNEL`, `test_50`); Mac **built**, deleted by its context menu.
- iPhone's guide now asks before deleting, as the televisions and Android do.
- The Android TV side menu keeps its labels on one line while it opens.
- Not re-run on the Fire TV: the same code as the Google TV.

### Tick 13, 2026-12-16: modern shows filed as old films (pipeline only, no version)
- Found through B20's new line above the guide. *Drifters* (a modern anime) was Grierson's
  1929 documentary: its poster, synopsis and, by its year, the public domain. So were 29
  episodes of a modern Snow White (1916), 75 videos by a living creator (1921) and 27
  university lectures ("99", 1918); Getter Robo Armageddon (1998) had a typed 1925.
- `bundle_contradicts_match`: an upload of a whole series whose files run far past the film
  it is matched to loses that identity and the year with it. Hidden by Decisions 140/159.
- A compilation's files take the dates its description lists (100 cartoons had all read
  1907). 29 have a printed renewal and are down until each expires (Decision 179).
- `tools/test_bundle_match.py`; pipeline tests 87/87.

### Tick 14, 2026-12-16: one type ramp on Apple TV (1.49.15)
- Thirty text sizes became the five of tvOS-DESIGN §4.1; `test_tv_type_scale.py` now guards
  both televisions. Poster titles went from 19pt to 23, section headings from 57 to 38,
  under the page title instead of over it; no dot before one, no title shrunk to fit.
- Nothing over a poster but the watched mark (§6.0a). Continue Watching cards are one size,
  the time left under the title, rounded up on every app ("1m left", never "0m").
- Collections' names stand on a dark ground; era tiles are neutral; a series' years and
  episode count keep one line; season 0 is "Specials" and comes last, on every app.
- **Seen** on the Apple TV: Home, Movies, TV Shows, Collections, Library, Search, Surprise,
  Settings, Detail, reviews, Series, Cartoons, Party Play, a playlist. Google TV: the time
  left. **Not seen**: Full text, Subtitles, Versions, Share, Go Live and Mixer at the new
  sizes; era tiles; "Specials" on a phone.

### Tick 15, 2026-12-16: the Android phone's remaining pages (1.49.16)
- Library's five tabs fit; Season is the menu every other choice uses; page titles are one
  weight; Public Domain Day and Cartoons open from Surprise, on the television too, where
  the years are the chips and the sort is a button. **Pressed** on the Pixel and Google TV.
- Every app: a person who plays themselves reads "Self", once. Built, not seen.
- A show we hold more of than its run counts says "451 episodes", not "451 of 435".
- Android's Public Domain Day leaves out what is never recommended (Decision 149), as Apple
  did; three Nazi party films join that list, each with its source.
- Live: tick 13's takedowns are in the published catalog (A22).

### Tick 16, 2026-12-16: one Public Domain Day page, and Remind Me (1.50.0)
- Every app: the chips are the years the films were made, from the newest class to 1923,
  over "The Class of 1930 — works that entered ... on January 1, 2026." Apple had offered
  entry years back to 2006, which was false: nothing entered by age from 1998 to 2019.
- iPhone, iPad, Mac and Android phone: Remind Me, the owner's A wording, three reminders
  kept on the device at 10 a.m., 10 a.m. and 6 p.m. local; offered until January 1; a
  refusal says so and opens Settings. A tap opens the page (`archivewatch://publicdomain`).
  Televisions show no notifications and have no button.
- **Pressed** on the Pixel: the prompt, three alarms at the right times, the words, Turn
  Off (0 left). **Seen** on iPhone, Apple TV and Google TV. **Not done**: allowing it on an
  iPhone (B32), the Mac, a real restart of the phone.
- `tools/test_public_domain_day.py` holds both platforms to the document.

### Tick 16, continued: uploader leftovers in titles (owner, same day; pipeline only)
- Owner on the Public Domain Day screenshot; then: fix it in the pipelines, not the entry.
- `tools/uploader_titles.py` at every publish, `clean_series_titles.py` for shows' files,
  `audit_served_titles.py` on the built database (Decision 192).
- 17 sermon recordings wore old films' names, years and casts: cleared, undated, hidden.

### Tick 17, 2026-12-16: search finds the show, and the person (1.50.1)
- Apple and Android, one text: a director's name leads with their films, a television show
  leads titles that merely start with the word, an upload never stands ahead of its show
  (tvOS-DESIGN §3.3b). "ozzie", "buster keaton" **seen** on Apple TV; "ozzie" on the Pixel.
- `audit_search_quality` (publish-db) had mirrored an old order; it reads the shipped one.
- The Android phone's empty Search shows the quiet glyph, not a black page.

### Tick 17, continued: the launch on Home, and Remind Me on an iPhone (1.50.2)
- Home's Public Domain Day row stands under the hero December 26 to January 8, on every
  app, and opens the page all year. **Seen and pressed** on the iPhone, Pixel and Google TV,
  **seen** on Apple TV; the Mac **built**. The dates are tested on both platforms.
- **A tapped reminder crashed the iPhone app**: the notification callbacks returned off the
  main thread. Fixed; `test_52` runs the launch end to end (row, page, permission, the
  reminder, its tap, off again) and passes.
- The cleaned titles are live: 204 suspects of 52,616, from 2,049.

### Tick 18: what a screen says is true (1.50.3)
- C1 Clip Studio: a save that fails says why and offers Settings. iPhone **verified**
  (`test_53`, a refused save, the test clip deleted after); Android **built**.
- C3 A full-screen cover with nothing to play has Close. **Built**, not seen.
- C4 Android: one subtitle track is checked, the one on screen, and a file fetched with Get
  Subtitles is in the list. Google TV **verified**: English, then Portuguese chosen and its
  lines drawn. Phone list **built**.
- C5 Apple TV's idle screensaver had never come: its loop read a `scenePhase` frozen at
  "inactive" when the app started. It reads the app's state now, and any press or swipe on
  the remote starts the count again. **Verified** both ways at 60 s (`AW_IDLE`): still, the
  wall came; a press every 11 s for 110 s, it did not. Two of my own explanations were
  wrong before the app was made to print what it saw.
- Found on the way: C7, subtitle files in the wrong language.

### Tick 19: renewed films the checker missed, and the failing Mac jobs
- *Operation: Rabbit* (1952) has no renewal on record in either source, so it stays (Decision
  151). Asking found three gaps in the match: "&" for "and", a "Motion picture." sentence,
  and a film registered the year before its release. *Zoom & Bored*, *The Young Land* and
  *Santa Fe & the Trail* were renewed and are hidden after the next rights audits, which
  ask about 15,000 titles again. **Measured**: 3 of 867 sampled, 0 of 20 public-domain films.
- C7, cause found: Android plays archive.org's raw subtitle file where a checked copy exists,
  and 1,461 raw files were never checked. Next.
- Verify playback and cover generation compiled ffmpeg for 80 minutes and failed from
  December 11; Decision 193. **Verified**: the jobs pass in 6 minutes.

### Tick 20: a new channel, one name, Settings (1.50.5), and subtitles read before they are offered
- B26 A channel just made is gone to: iPhone (both views, `test_54`) and Apple TV **pressed**; Mac **built**.
- B27 Settings' rows line up under the title, focus ring whole. Apple TV **seen**, scrolled too.
- B31 "Cartoon Mode" and "Play All" everywhere. Apple TV **seen**; the others **built**.
- C7: 1,459 unread subtitle files were read: 1,148 published, 302 dropped (no lines, not English,
  another film's), 9 to ask again. Weekly from now on.
- 1.50.3 did not build for iPhone or Mac; fixed in 1.50.4 with `test_platform_guard`.

### Tick 21: back after hours (D1, 1.51.0; tvOS-DESIGN §16)
- **Cause, measured** on an Apple TV 4K: eight minutes away and the local media server no
  longer answered, with no failure reported. Every film on tvOS 27 plays through it, so a
  resumed film sat on a black screen and a spinner until the app was quit (photographed).
- Now it is asked on every return and restarted on the same port. **Verified** with the socket
  killed while away: the same film played on. The same eight minutes with the fix: to re-run.
- A catalog that cannot be read is replaced at once, not at the next launch. **Verified**: the
  file cut short while away, back on a whole catalog in 3 s.
- The refresh asks again (5, 15, 60, 180 s) where one try at waking had been all, on Apple and
  Android; posters too on Apple TV. After three hours Home and the guide are chosen afresh. **Built**.
- iPhone, iPad, Mac and Android **built**, not yet run through a long absence.

### Tick 22: a copy that fails (D4, 1.52.0; tvOS-DESIGN §8.0, Decision 194), and C7 finished
- Every player works through up to four copies of the same film, keeps the place, and
  remembers what played. **Verified** with the first copy made to fail: Apple TV (missing, and
  two that could not be decoded), iPhone (`test_55`), Google TV. Apple TV's episode player,
  which gave up at the first failure, and the Mac: **built**.
- Found by looking at the picture: the catalog's own backup for His Girl Friday was another
  film. 765 of 2,509 were the wrong length; cleared at the next publish, for installed apps too.
- iPhone: a film that never answered spun forever; it is answered after 25 s. **Built**.
- C7: the catalog now names only subtitle files that have been read.
- Open for D2: on Apple TV a missing file takes 20 s to be called missing.

### Tick 23: first play (D2, 1.52.1), D1 confirmed, and my own subtitle mistake
- D1 **verified** without a planted fault: eight minutes away, the server dead on return,
  restarted on its port in 40 ms, the film playing two seconds later.
- D2 timed on the Apple TV, twelve varied titles: eleven ready in 1.4 to 6.8 s, no stalls.
  The twelfth never played: our HLS remux carried its chapter track, which AVFoundation
  refuses. One picture and one sound are carried now; ready in 2.2 s. Two of 160 features
  sampled have such extra tracks. `test_fragmenter_tracks`.
- A file the player will not take as HLS is played as it is before another copy is tried, and
  the screen no longer blames the Internet Archive for a file it did send. **Built**.
- A file the Archive refuses is called missing in 9 s, from 20 (two nodes without it: at once).
- C7 again: times written without hours read as no subtitles at all, so some of the 302 dropped
  earlier today were good; they are asked for again. Files an older builder published are
  judged too: 267 of 3,506 are bad ("you" every 30 s for silent films, unreadable text).

### Tick 24: resuming without a network (D3, 1.52.2), and C2
- A film that fails with no network now waits for it and plays the SAME copy at the same
  place; it used to spend every other copy and remember a worse one. **Verified** with the
  network withheld at the start: Apple TV, Google TV, iPhone (`test_57`); Mac **built**.
- iPhone and Mac lost the place when a film failed before its first frame, and started over.
  Fixed; iPhone **verified**. The iPhone shows a spinner while it looks, not the struck-out play symbol.
- C2: Apple TV's series page has Try Again when its episodes do not load (**pressed**); Android
  TV's Library no longer says "No favorites yet" before it has looked (Google TV **seen**). The
  other pages read the catalog on the device or already say what they are doing.
- D3 stays open for the iPhone's eight minutes away (`test_56`, running).

### Tick 25: one name for each thing (C6, 1.52.3), and D3 closed
- D3: eight minutes away on the iPhone with the film paused, then Play: it goes on. **Verified**
  (`test_56`). Every D unit is closed; a long absence is not yet run on Android or the Mac.
- `docs/NAMES.md` gives one name to each thing, on every platform, and `test_names.py` refuses the
  retired ones. A "copy" is a **version**, "Recently Watched" and "Watch History" are **History**,
  "Retry" is **Try Again**. Google TV and Pixel **seen**; Apple **built**.
- Android's Play says "Resume · 58 min" for a film left part way, as Apple's does; it always
  resumed and never said so. Google TV and Pixel **seen**.
- B34: on Apple TV a synopsis stands under its title (**seen**). Android's community counts use
  drawn icons, not a red emoji.

### Tick 26: how long Android TV takes to open (B25)
- Measured with release optimization on the Google TV, launch to Home: 1.49.0 took 8.7 to
  10.4 s, 1.52.3 takes 8.1 to 9.3 s. The 16 to 30 s seen before was the debug build.
- `./gradlew assembleGoogleTiming` builds what a viewer installs beside the real app, signed
  with the debug key, for this and for an R8 smoke test. Never uploaded.
- B35 is the fix for what is left. Not started.

### Tick 27: Home is there when Android opens (B35, 1.52.4; ANDROID-DESIGN §4.1d)
- The last Home is drawn at once and the next is prepared behind it. Google TV, release build:
  Home by 5.4 to 6.3 s, from 8.1 to 9.3, no "Loading the archive…", and the same page 12 s later.
  Pixel **seen** too, Continue Watching in its place from the first frame. **Verified**.
- C7 live: 181 of the good subtitle tracks dropped on 2026-12-16 are back, 243 bad ones published
  long ago are gone, 3,444 in all; Moulin Rouge no longer offers another film's.

### Tick 28: the Apple TV, looked at again (1.52.5)
- Seventeen screens photographed with the current build. Changed, and **seen** on the Apple TV:
  rating stars and the watched mark are white or gray, no longer gold, pink and orange (§3.4a1
  amended); review text stands under its heading; Party Play lost its pink rule; History no longer
  says "0%". **Built, not photographed**: the series page's star, and the iPhone and Mac, which
  share the review section.
- Shows: an uploader's season or list number leaves a show's name ("Thriller S01", "5. Microbes &
  Men") in tv-canonical, kept where two seasons are two shows. Seven Flash Gordon (1954) episodes
  wore the 2007 series' poster; the picture is refused by name. **Fixed only** until the next publish.
- Twelve titles my earlier playback tests left in the Apple TV's history were removed by id.

### Tick 29: an episode wears its own picture (B36, 1.52.6 and 1.52.7; tvOS-DESIGN §3.4a2)
- 1,447 episodes that shared a picture or had none now show a frame of themselves; live, and
  **seen** on the Apple TV, Google TV, Pixel and iPhone (Lock-Up, Flash Gordon, Four Star Playhouse).
- 2,102 more are files in season folders inside one archive.org item, where the search for frames
  never looked. The rule is fixed and tested; tv-canonical run 49953983397 fills them. **Fixed only**.
- Apple TV: the play badge was cut off by 4:3 pictures, and cards stood at different heights. **Verified**.
- An iPhone command with no test named ran the first five tests of the suite. The favorite it
  pressed was put back, seen; each settings switch is pressed twice, so ends where it began, but the
  test does not check that. The script now refuses to run without a name.

### Tick 30: Play on every show, and the Google TV looked at again (1.52.8; TV-DESIGN §4.9)
- A show leads with one orange Play that names its episode on Google TV, Fire TV and the Android
  phone, as on Apple TV and iPhone. Pressed on the Google TV (the episode opened and its progress was
  kept) and on the Pixel (picture seen); each then said "Resume S1, E1". **Verified**; Fire TV **built**.
- Google TV: orange headers that repeated the title, orange section names, gold review stars and
  "12 doors" are gone; Collections cards share one height. **Verified**.
- B37's rule is tested and in the rebuild; not yet applied to the files.

### Tick 31: the catalog a short visit never got (B40, 1.52.9; CATALOG-CONTRACT §9)
- Android counted a check as done when the download STARTED, waited 45 s before starting it, and on a
  television did not ask again for 24 hours. A visit under about a minute never updated. Now only a
  finished check counts. Google TV: stopped at 53 s mid-download, opened again, new catalog 66 s
  later, in place after leaving. **Verified**. Fire TV and phone share the code, **built**.
- Apple counted before unpacking, and counted a server's error. Same rule; Apple TV launched, fetched
  this evening's catalog and recorded it. **Verified**; iPhone, iPad and Mac **built**.

### Tick 32: collections show their films (B39, 1.52.10; TV-DESIGN §4.9a)
- One card for Google TV, Fire TV and the Android phone, after the Apple TV's, with the same choice of
  posters. Opened a collection on the Google TV and the Pixel. **Verified**; Fire TV **built**.
- Every poster grid on Google TV cut the top off a focused first row. **Verified** on three pages.
- Four members' lists were private labels ("new", "nasa", "space1", "10mnts docs"). The harvest's
  name rule refuses them now; gone from the apps at the next publish. **Fixed only**.

### Tick 33: A to Z is an index (B41, 1.52.11; iOS-DESIGN §4.2d)
- A title is filed at its first word, past quotation marks and past The, A and An; numbers and other
  alphabets follow Z, both ways. The same SQL in Swift and Kotlin, and the same list in memory for shows,
  search and playlists; `test_title_order` runs all of it. **Verified** on the Apple TV (Movies and
  TV Shows) and the Google TV (A to Z, Z to A); phones, iPad, Mac and Fire TV **built**.
- For E1 and E2: Roku and the web still sort by the plain string.
- Eight titles began with what a cut left ("/ 67th Annual ..."); cleaned at the next publish.

### Tick 34: every episode, its own picture, once (B36 and B37 finished; pipeline, no version)
- The rebuild did NOT bring the 2,102 pictures Tick 29 promised: its scan reads 1,500 items a run and
  spent them on films due a 60-day look before it came to the shows. Shows come first now, and the
  finishing step fills a picture from the scan's own list. 1,979 episodes gained one (36 sampled, all
  right); 149 of 9,850 have none.
- 40 doubled episodes folded, 24 borrowed numbers taken off; every old id still opens.

### Tick 34, continued: every season within reach (B43, 1.52.12; TV-DESIGN §4.9)
- Ozzie and Harriet has three rows of seasons that opened as focus crossed them, so Seasons 1 to 13
  could not be reached by remote on Google TV. Past six seasons a press chooses, and focus arrives on
  the open one. Walked with the remote: Season 1's episodes, Season 8's, and Lock-Up's two. **Verified**;
  Fire TV shares the code, **built**. The Apple TV's one scrolling row was right already, **seen**.

### Tick 35: modern videos wearing early dates (B42, 1.52.13; Decision 195)
- 1,483 open uploads dated before 1965 with no outside identity looked at, by picture and record: 51 are
  modern and come down (Disney pilots "1900", the film *1917*, Nickelback, The World at War, Scooby-Doo
  "1928", Dark Passage under another name); two free ones take their true year. Each has its reason.
- New ones are listed in every publish summary. **Fixed only** until that publish is live.

### Tick 36: the iPad, looked at again (B44, B45; 1.52.14)
- Twenty places photographed. Favorites was blank: the page drew nothing until its films were loaded,
  and the load hangs on what the page draws. **Verified** on the iPad (12 films) and by `test_58` on the
  iPhone, which saves a film, finds it on the page and takes it off again.
- The app closed on opening (stack overflow in the sidebar; 1.49.7 as well). Each tab now makes its
  screen when it is drawn. **Verified** on the iPad, twenty launches. Only Debug builds were seen to do it;
  a Release build is to be run on the iPad before shipping.
- My first captures there were of the owner's own home screen, because the app had closed; deleted. The
  script now asks whether the app is running before it captures.

### Tick 37: collections show their films on iPhone, iPad and Mac (B46, 1.52.15; iOS-DESIGN §3.4a)
- One card for the three, after the Apple TV's, with its ten-title minimum. **Verified** on the iPad,
  a collection opened too. Mac: layout **seen**, pictures not: LuLu on the owner's Mac holds the test
  copy's connections, and that is the owner's to allow. iPhone **built**: the iPhone 12 reached its Screen
  Time limit for the app at 9 PM, which is not to be worked around; tests there wait for tomorrow.
- `test_16` passed while looking at the limit screen. A UI test that does not find its page must fail.
- Waiting on the owner: LuLu on the Mac (every Mac check needs the network), and the playlist "Phone
  Glass Test" in their account, which may be a leftover of ours.

### Tick 38: coming back, and knowing where you are (B47, B48; 1.52.16; TV-DESIGN §5.1a)
- Google TV left for twenty minutes mid-film: held at 566 s, played on from there at one press.
  **Verified** by the app's own record. It now shows the overlay on return.
- Its player and the Fire TV's had no time readout at all. Paused or playing, time, bar, length; films,
  episodes and channels. Captions rise over it and keep out of the cut edge. **Verified** on both.
- Apple TV episodes whose first copy fails play the next one (Lock-Up, Leave It to Beaver). **Verified**.
- Fire TV: eight pages looked at with this build: Play, seasons, collections, A to Z. **Verified**.
- Channels keep one film three hours from itself; phases in with the next days published. **Fixed only**.

### Tick 39: the panels (B49, 1.52.17; tvOS-DESIGN §3.4a3)
- Eight panels opened on each television. Fixed and **verified**: Join a Room's keys are one size; the
  Apple TV's rows in Choose Version and Add to Playlist have one rounded shape (`PanelRowStyle`); its
  share link is plain white; Google TV's empty Add to Playlist starts at the top; orange values and
  checks in Player Options and the pickers are white; a sentence explaining versions is gone.
- Looked at and right: filters, sort menu, Player Options, Create a Channel, search keys, Settings.
- Not opened yet: subtitles on Apple TV, Go Live and the mixer, the phone's sheets.

### Tick 40: the Android phone's sheets, and the iPad's Release build (B50, 1.52.18; ANDROID-DESIGN §6.2a)
- One `AppSheet`: rows take the sheet's own color and Back closes it. **Verified** on the Pixel (Choose
  Version, Subtitles); filters, player options and the Studio's sheet use it, **built**.
- The film menu says Choose Version, Subtitles and Mark as Watched, as Apple does, every item with an icon.
- iPad, Release configuration: four launches, no crash, Favorites filled. **Verified** (closes B45).
- Apple TV's Subtitles panel opened and right.

### Tick 41: ready for a release (1.52.20; no store touched)
- The film list inside the Apple apps rebuilt from tonight's live catalog: 2,651 titles, every one live.
- Live now, read from the stores: App Store 1.49.1 on all three platforms, nothing pending; Play 1.49.0
  in production; Amazon versionCode 74. So the store's iPhone app still has the blank Favorites page.
- `docs/store/RELEASE-NOTES-next.md` written; PARITY.md has five new rows, with what Roku and web owe.
- Before the builds: Android `versionCode` 75; iPhone and Mac looks (B51); the owner's word on submitting.
- A brand-new install on the Fire TV: Home by 9 s, the full catalog by about 10 s. **Verified**.

### Tick 42, 2026-12-17: the Mac, allowed through LuLu by the owner (B52, 1.52.21)
- Home, Library, Channels, Collections, a film and a show looked at with the network. The page's main
  button is orange everywhere; Play on a Downloads row and the guide's Now are quiet. **Verified**.
- A film whose file is missing was retried and played; with the retry failing too, another upload was
  found and played (`AW_FAIL_COPIES=1` and `=2`). Nine minutes idle: intact. **Verified**.
- **Correction to Tick 36**: `test_58` can pass with Screen Time's limit over the app (it did, this
  morning), and last night's passing run was not looked at. Favorites is verified by eye on the iPad,
  which runs the same code, and not on an iPhone. Tests fail under that limit now, and `test_58` checks
  each press.

### Tick 43, 2026-12-17: Go Live and the mixer on the Apple TV, with the owner's say (1.52.22)
- The whole Go Live screen walked with the remote, and the live mixer opened on an encode with no
  destination. Nothing was broadcast and no permission prompt appeared. Go Live stays off until the host
  has signed in. **Verified**. Not exercised: a signed-in host, a paired iPhone.
- Titles match the app's pages; the chosen layout's dot is white like the others; the readout no longer
  shows through the mixer's title.

### Tick 44, 2026-12-17: the iPhone, its limit lifted (no version)
- Ten tests on the iPhone 12 and 36 pictures looked at: every tab, Home, a film and its menu, filters and
  sort together, a show, Collections, Public Domain Day, and a film whose first copy fails. Favorites shows
  the film saved to it, and the test takes it off again. **Verified**.
- Every surface in A to D has been looked at on a device. What is left is the owner's word to submit; then
  E1 (Roku) and E2 (web).

### Tick 45, 2026-12-17: submitted (1.52.23)
- Owner: "Yes, submit all apps that are ready and delete the test playlist." **Shipped to review**: App Store
  (iPhone/iPad, Apple TV, Mac) build 2250, Google Play production versionCode 75, Amazon versionCode 75.
- The built-in catalog was rebuilt from live first; it had held titles since removed.
- A Play build installed by hand on the Google TV is closed by Play's protection. Not tried there as 75; that TV
  has Play's own copy again and updates from Play.
- E1 (Roku) is open.

### Tick 46, 2026-12-17: the Roku read and listed; A to Z (R1)
- Every Roku component, ROKU-DESIGN and the live index read; twelve pages photographed on the Stick. R1 to
  R24 are the list.
- R1, iOS-DESIGN §4.2d on Roku: a title is filed at its first word. Both directions match an order worked
  out apart from the app, on TV and Movies. **Verified** on the Stick (2.4 s for 40,368 films) and the 2 XD
  (37 s, against 31 before; it takes no store updates). **Not shipped.**
- A slip: a direct link to a film PLAYS it on Roku, so His Girl Friday was heard for a few seconds in the
  bedroom. Open a film from a grid. Roku OS 16 also wants the link encoded and given a media type.

### Tick 47, 2026-12-17: another copy when one will not play (R6)
- Decision 194 on Roku, in the one player every path uses (`CopyPlan.brs`, the shared cases; `rescue` in
  PlayerScreen). An error, 25 s without a picture, or a second stall goes to the next copy at the same place,
  four at most; a film that stops gets its own file back once first; what played is remembered two weeks.
- **Verified** on the Stick, muted: one copy failing (picture again in about 4 s), three failing, all failing (the
  message seen), a freeze partway, and the remembered copy first the next time. On the 2 XD: the cases, and
  one copy failing. Not run: an episode, a channel, a room. **Not shipped.**
- Also fixed: choosing a version whose file name has an accent asked for the wrong address, and choosing one
  for an episode of a one-item series used an object the drawing thread does not have.
- Test doors: `selftest:mute` (every Roku test is silent from here on), `failcopies=N`, `freeze=N`,
  `forget=ID`, `copyplan`; an id with media type `season` opens its page without playing it.

### Tick 48, 2026-12-17: one Filters panel on Movies and TV (R2 to R5)
- TV-DESIGN 4.6g on Roku. Five pills became two, Filters and Sort; the panel stands beside the films and
  holds Type, Genre, Decade, Length, Theme and Studio, each list offering only what gives titles, with the
  count. Clear all appears once one is set, and the page says what is set beside its count.
- One rule now decides the films and every count (`matching`, `countFacet`). Commercials leave Movies unless
  asked for, as in the other apps: 40,368 is 39,716.
- The public index first (schema 17): Science Fiction had been three genres there, "silent film" a theme, and
  "love" found Bessie Love. Live, and for the web too (E2).
- **Verified** on the Stick (a filter 0.4 to 0.6 s, a list 0.2 to 0.4 s; five counts equal to ones worked out
  apart from the app) and the 2 XD (8 s, was 15; "Looking…" while it works). **Not shipped.**

### Tick 49, 2026-12-17: the whole grid, TV's shows, names (R5b, R5c, R8, R9)
- A grid loads its next 280 films as the viewer nears them; it had stopped at 300 of 39,716. **Verified** on
  the Stick past 280, a film opened there and Back to it. The 2 XD scrolled 150 in; its next load not reached.
- TV opens on its 428 shows (Decision 036). Specials are a Type; the 145 loose episodes are found by Search.
- docs/NAMES.md holds on Roku, and `test_names.py` reads its components. Save is Favorite, as on every app.
- The two totals typed in by hand are gone. **Not shipped.**

### Tick 50, 2026-12-17: Public Domain Day and Surprise (R10, R16)
- The page every app has: one class at a time, by the year made, newest to 1923, with the counts. It opens from
  Surprise and from See All at the end of Home's row, which stands first from December 26 to January 8. The
  year now turns at the viewer's midnight, not Greenwich's.
- Surprise: the four places are buttons, the nine random picks cards in their category's color, and the
  written line under each is gone. **Verified** on the Stick (the season forced) and the 2 XD. **Not shipped.**

### Tick 51, 2026-12-17: collections, the guide, captions and margins (R11 to R15)
- The public index says every collection a title is in (schema 18, column 20). A card shows the true count
  (Film Noir 384, not "120+") and its description whole; its page holds all of them, with Filters and Sort.
- The guide follows tvOS-DESIGN 9.1b: the focused program is named above the grid with its channel, times and
  year; blocks are neutral, keep their size, and the one on now is lighter with a bar of its channel's color.
- Every page starts at the safe line, 54 px higher, so a second row shows its titles; seven posters fill the
  width; a row's titles stand on one line; the year line keeps to one genre; Library lost its count line.
- R7: reopening the channel always starts it afresh (measured). One left open over six hours refreshes as
  someone returns: 17 idle minutes, then a key, and Home, the catalog and the guide were new.
- **Verified** on the Stick and the 2 XD (R7 on the Stick only; the 2 XD has no room for it). **Not shipped.**

### Tick 52, 2026-12-17: the show page, the film page, and leaving a film (R17, R18, R22b)
- A show leads with Play (tvOS-DESIGN 3.4b): the episode left part way, the one after the last finished, or
  the first; Favorite and More beside it. The copy starts at the top, so four episodes show; seasons are
  pills at their own size; a row draws its own ring; one season needs no list of seasons.
- A film opened by a link had no synopsis, no length and nothing behind Play: its record arrived before its
  title and was then cleared. A link to nothing says so, with no buttons.
- Leaving a film no longer redraws Home behind the film's page; Home is drawn again when it is next shown.
  The 2 XD is back on the page in under 3 s (6 to 9 before, and it could end the app).
- On the legacy tier, which draws no focus rings, a focused episode lights and the other collection cards dim.
- **Verified** on the Stick (an episode and a film played, muted) and the 2 XD. **Not shipped.**
- A slip: before the script muted every launch, an episode of The Addams Family was heard for a few seconds in
  the bedroom. It now mutes by itself and refuses a link that would play at launch.
- Found in the shared data: His Girl Friday's cast is eight extras, without Cary Grant. Next.

### Tick 53, 2026-12-17: the shared data behind a film page
- **The stars**: 350 of 9,649 films lacked one of TMDb's top two names (His Girl Friday had eight extras, no Cary
  Grant; three John Wayne westerns no John Wayne). `tools/cast_billing.py` in the weekly cast job takes TMDb's
  billing when three names, or half, prove the film; what it holds back is listed in the summary.
- **False matches**: 85 modern uploads had taken an old film's name and, with its date, its public domain: a
  Garfield DVD as "The Sanitarium" (1910), a Happy Days episode as a 1926 film, one pornographic clip as a
  1913 film, visible in every app. Hidden through `false_dates.json`; explicit words in a title now count as
  mature; `early_date_watch.py` lists any match before 1931 that does not explain its upload's name.
- Still open: the same question for matches dated 1931 and later (`R25`).

### Tick 54, 2026-12-17: Search, the panels, and wrong matches after 1931 (R19, R20, R25)
- **Live**: the 85 hidden uploads are gone from the web list and the apps' database; His Girl Friday's cast starts
  with Cary Grant and Rosalind Russell. 4,069 casts rewritten, 823 of them had lacked a top-two star; 198 held back.
- **Search**: one Filters pill on the panel Movies has (`Filters.brs`), counting the search's own matches; "ozzie"
  leads with The Adventures of Ozzie and Harriet. **Seen** on the Stick and the 2 XD (5.0 s to 3.4 s there).
- **Panels**: Settings on the same rows as the rest; Choose Version marks the copy Play uses and nothing is cut off;
  playlists show their size. **Seen** on both, the playlist panel on the Stick only. The codes and Join a Room were
  looked at and left alone.
- **Startup**: the catalog service answered a question nobody had asked at every launch: 10 s on the 2 XD.
- **R25**: from 1931 on, names fit; lengths did not. 33 uploads cleared of a namesake film's poster, cast and plot,
  3 modern clips hidden (fixed; live at the next publish). R26 is the other 583.

### Tick 55, 2026-12-17: Cartoon Mode, the Wall, and a crash on the old Roku (R21)
- **Cartoon Mode**: every app's characters and themes, one orange Play All (a lineup like Party Play, with sound),
  and the shared children's rule, which the Roku did not have: a menstruation film qualified for the page. **Seen** on both.
- **The Wall**: centered, film posters only, a cell takes only a loaded poster, any press leaves. **Seen** on both.
- **Crash on the 2 XD**: Back from a cartoon ended the channel (Execution timeout). Every tile made nine Font nodes;
  `Theme()` is now made once and shared, and Home is not switched on and off as each page closes. Back worked in
  two runs after it.
- Still slow: Cartoon Mode takes 9.7 s to fill on the 2 XD (0.5 s on the Stick); most of it is making ~300 tiles' records.
- **Data**: the 33 wrong matches are cleared in the live database; 17 still wore that film's year (fixed, not published).

### Tick 56, 2026-12-17: what every Roku page says when there is nothing to show (R22)
- **Stores**: Apple approved 1.52.23 on iPhone, iPad and Apple TV (live); the Mac is waiting for review.
- **No network**: Home failed once and stopped; the other pages were never told and stood on "Looking…". Home asks
  again by itself, every page says the same line, and each fills when the catalog answers. **Seen** on both Rokus
  with `selftest:offline`, then `online`. A show's page was changed and not opened offline.
- Library said "Nothing here yet" to a viewer with a playlist; a film said it "may have been removed" when only the
  network was down; Movies opened offline stayed empty after it. Fixed, **seen**.
- Collections and Cartoon Mode say they are loading. Movies' line moved 21 px lower after its last look.
- The 17 borrowed years are gone from the live database.

### Tick 57, 2026-12-17: the old Roku in one long session, and what the short uploads were (R23, R26)
- **The 2 XD**, one session: Home, a film played, back, Movies past 300 titles, TV, a show, Channels, Public Domain
  Day, a collection, Library, Home. No crash. Three faults, fixed and **seen** on both: no channel looked selected
  (it draws no ring), Back to Home left Channels lit in the menu, and OK on a channel did nothing in the two minutes
  between films. That last one now starts the next film; the press was seen outside a break, not in one.
- **R26**: of the 583, 322 are in the live database and 250 already stood as pieces. Looked at all 322: 54 were modern
  clips (two of them Nazi propaganda), hidden; 29 were another film, cleared; the rest are pieces of their film.
- **Reviews**: thirty from archive.org were Holocaust denial or antisemitic conspiracy, on film pages in every app.
  `comment_fit._HATE` refuses them at harvest and at every publish, with kind mentions as controls.

### Tick 58, 2026-12-17: the Roku package (R24, waiting on the owner)
- 1.0.83 signed on the Stick with the existing key: `build/roku/P7b565b8021c91d19901a56f6bdd8e3a4.pkg`, 1,793 KB.
  Certification walk on the Stick, silent: times in docs/roku-store-listing.md; series and season links open their
  pages without playing. Nothing uploaded. Release notes are written there.
- An episode that lives only inside its show has no record on the web, so a link to one opens nothing on Roku.
  145 episodes are listed and open; the store's test link is a film. Left as it is, noted for E2.

### Tick 59, 2026-12-17: the web, first look (E2 listed)
- Fifteen pages photographed in Chrome at 1440 wide; the list is W1 to W18 above. Nothing changed yet.

### Tick 60, 2026-12-17: the web's names (W1, W2)
- The site was never read by the names check: "Marathon", "New channel", "Surprise me", "Default copy" stood.
  Renamed in index.html, watch.js and tv.js; Cartoon Mode's written line removed; About's four store links are
  quiet, leaving Donate the one orange button. **Seen** in Chrome from a local copy; the TV layer's two were not.
- The marquee keeps its slide when the window changes width. **Seen** in a frame resized twice.
- `test_web_ephemeral.mjs` had been failing on main: it did not know a restart that carries its own setting.
  The web's own tests are not in any workflow. Left for W18.
- The Chrome tool cannot resize its window: phone width is looked at through a framed copy (`_frame.html`, untracked).

### Tick 61, 2026-12-17: the web's Browse (W3), and Roku's upload stopped at sign-in
- Owner, 4:45 PM: "Yes. Please submit the new build for Roku via chrome." Both connected Chrome profiles were
  signed out of Roku ("For security reasons, you have been signed out"). The sign-in page is open in Browser 1;
  the upload goes on when the owner has signed in. Publish date: on approval, unless they say January 1.
- Browse: see W3. **Seen** in Chrome from a local copy: 71 pre-code comedies of the 1930s, A to Z from "Ambassador
  Bill"; 428 shows; an empty result. A chosen filter that finds nothing stays listed (fixed after the look).
- The site's script is held by its service worker across reloads: a new local port is the clean way to look.

### Tick 62, 2026-12-17: the web's Collections (W4)
- Cards counted the index's sample ("120 titles" for most); they count every member now (Film Noir 384, Feature
  Films 10,928) and show three posters. A collection is the Browse grid under its name: 37 mysteries in Film Noir.
  An unknown id says Not in Archive Watch. **Seen** in Chrome from a local copy. The written line under
  "Collections" is gone. Posters-before-stills was changed after the look.
- `[hidden]` on the chips did nothing: a class with `display:flex` overrides it. Fixed for chips and selects.
- Roku: still signed out in both Chrome profiles at 4:55 PM.

### Tick 63, 2026-12-17: the web's show page and Search (W5, W6)
- A show had no Play and opened on "Season 0". Now Play S1 · E1 (or Resume), from the spine's file; **seen**: the
  player opened on The Rivals, muted. The picture itself was not seen moving: a tab driven by the tool is hidden
  and Chrome defers its video. Resume and "the one after" are in code, not pressed.
- Search for "ozzie" opens with The Adventures of Ozzie and Harriet; the episode list moved under the grid. **Seen**.
- Roku: still signed out at 5:05 PM.

### Tick 64, 2026-12-17: the web answers a copy that fails (W7)
- The site reloaded a film that would not start and then gave up; for a picture it could not decode it took any
  H.264 file, the same film or not. `CopyPlan` is ported with the apps' cases (7/7). **Seen** in Chrome: Cops given
  a missing file failed (error 4), moved to another upload's cops_512kb.mp4 of the same length, drew a 320-wide
  picture, said nothing, and was remembered. The no-picture path and the four-copy limit were not exercised.
- Cops listed Buster Keaton as director and again in the cast; once now. **Seen**.
- PARITY: the web's row for Decision 194 is to be written with W18.
- Roku: still signed out at 5:15 PM.

### Tick 65, 2026-12-17: the web's Cartoon Mode (W8, fixed only)
- `CartoonRules` in watch.js: every app's characters, themes and decades, nothing frightening and no health or
  sex-education film, professional art only (the tiles with no picture), Play All from the same pool. 7/7 in
  `test_web_cartoons.mjs`. Stopped at the usage limit before a look in Chrome: W8 stays open for that.
- Roku: still signed out at 5:25 PM. `_frame.html` (untracked) and a local server on port 8777 are mine.

### Tick 66, 2026-12-17: the web's Cartoon Mode seen, Surprise and Public Domain Day (W8, W9, W10)
- Cartoon Mode, pushed unseen at tick 65, is right: 21 rows, 301 tiles each with a picture, Play All started The
  Karnival Kid muted and left Continue Watching empty. **Seen** in Chrome from a local copy.
- Surprise's places stood under twelve posters; they lead now, with Public Domain Day added. **Seen**, and pressed.
- Public Domain Day: `#/browse?pd=1930`, 947 titles, a Year list to 1923 with counts; Home's row has See All and
  leads with `?pdseason`. **Seen**. The year turning on January 1 is the clock's, not pressed.
- Stores, 8:40 PM: iPhone, iPad and Apple TV live at 1.52.23; the Mac waiting for review. Roku still signed out.

### Tick 67, 2026-12-17: the web on a phone, and Channels (W11, W14)
- At 390 wide, in a framed copy: Home, Browse, a film, a show, Collections, Public Domain Day, Search, Library,
  Cartoon Mode, Surprise, Channels, About, Feeds. Browse's five lists stacked and pushed the films to mid-screen;
  they are one row that scrolls sideways under 760 px. **Seen**. "Create Channel" wrapped in the header (fixed
  after the look). A real phone has not been used: the frame is Chrome's engine at a phone's width.
- Channels on a desktop: the guide, Create a Channel and Arrange Channels open and read right. **Seen**.
- The loop's last three ticks could not check store reviews or Roku more than once: Roku is still signed out.

### Tick 68, 2026-12-17: the web's missing things, episode links and static pages (W13, W15, W16)
- Opened in Chrome: an episode listed on the web and one that lives only in its show (both have Play), a film
  that does not exist ("Not in Archive Watch", with the way to archive.org, which stood against the left edge
  and has a margin now), a playlist that does not exist (Library), a room that has ended. All say what happened.
- support, report, takedown, privacy and terms load and read cleanly at desktop width.
- Open: W12 (sync, playlists, a shared list, a room), W17 (the TV layer), W18 (tests in a workflow, what is live).

### Tick 69, 2026-12-17: the web's Library, and its tests in a workflow (W12, W17, W18 begun)
- A playlist's page (one orange Play, Shuffle, sort, Edit) and a shared list opened from its own link read
  right. **Seen** in Chrome with a list written straight into the local copy's storage, then removed.
- A web runner script (since replaced by `tools/run_all_tests.sh`) ran the 17 checks that need no browser plus names, US English and the TV floor;
  `tests.yml` runs its successor on every push. Run in a clean checkout it found one more check
  my copy-plan change had left pointing at the wrong function (the behavior was intact).
- The site names a playlist with the browser's own prompt() and confirms a delete with confirm(): plain, native,
  left as they are.

### Tick 70, 2026-12-17: the web audit closes (W18)
- archivewatch.org serves today's work: the Public Domain Day page and the collection cards **seen** on the live
  site at 9:05 PM, and its script carries the copy plan, the cartoon rules and the A to Z rule.
- PARITY.md: the web's four cells waiting on E2 are written, and Public Domain Day's.
- **Open, all the owner's**: R24, Roku 1.0.83's upload (both Chrome profiles signed out of Roku, the owner said yes
  at 4:45 PM); support.html, which speaks only of Apple TV (A, B or C asked). For a later build: a link to an
  episode that lives only inside its show opens nothing on Roku; Cartoon Mode takes 10 s to fill on a Roku 2 XD;
  the web's nine browser-driven tests are not in a workflow and two of them fail or hang.
- The loop's schedule is removed: nothing is left that a tick can do without the owner.

### After the loop, 2026-12-17: the Support page, and Roku still signed out
- Owner: "I logged in on chrome. Add all platforms for support pages." support.html now covers Apple TV, iPhone,
  iPad, Mac, Android, Google TV, Fire TV, Roku and the web: getting started, what to do when a film will not
  play, where sync lives on each and how to remove it, and each device's own keys. Every statement is from the
  apps' code or docs; one I could not check (a long press on Apple TV) was left out. **Seen** locally.
- Roku: both connected Chrome profiles still landed on Roku's sign-in page after that message. Not uploaded.
- 9:10 PM: the owner had signed in on the SECOND connected Chrome profile ("Browser 2"); the first still showed
  sign-in. Uploaded `P7b565b8021c91d19901a56f6bdd8e3a4.pkg` (minimum firmware already v15.1.0 b1). Static
  analysis: 11 deprecation warnings (InitClientCertificates) and the AppDialog beacon warning, no errors. App
  Behavior Analysis on a Roku Ultra 4660RW, 16.0.4: launch, deep linking, content play and screensaver all Pass.
- Schedule publishing: every day of December 2026 and January 1 to 4 is blocked; the earliest is Tuesday,
  January 5, 2027, 5:00 PM PT. Taken. Release notes typed (646 characters). The three checkboxes are unticked
  and Submit is disabled: the owner's. The live version is 1.0.82 since December 12.

