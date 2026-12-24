# Archive Watch — Web Viewer Binding Design Doc

**Binding.** Quote the rule number before proposing any new view, modal, route,
or data path in the viewer (`/watch/`). If no rule fits, propose a NEW rule
first. Companion to `PARITY.md`, `docs/CATALOG-CONTRACT.md`, and
`docs/MULTIPLATFORM-PLAN.md` §4.2. The editorial dashboard (`/index.html`) is a
separate tool with its own conventions (CLAUDE.md) — these rules govern the
**consumer viewer** only.

## §1 Principles

- **§1.1 The web feels like the web.** URL-driven state, shareable everything,
  zero install, works on a phone first. Never port iOS/tvOS chrome.
- **§1.2 No framework, no build step.** Vanilla HTML/CSS/JS served raw by
  GitHub Pages. Revisit only if the viewer passes ~20 components.
- **§1.3 Zero backend.** Static hosting + public CORS APIs only
  (Decision 028). Personalization stays in this browser (IndexedDB).
- **§1.4 Mobile-first.** Every media query is `min-width`. Test 375px before
  1280px.

## §2 Data plane (verified 2026-06-09)

- **§2.1 Browse/search read `catalog-index.json`** (GitHub Pages, CORS ✓,
  popularity-sorted tuples `[id, title, year, contentType, poster, pro, search]`
  — schema 6 (Decision 046); columns are additive, so handle shorter schema-1…5
  rows by treating absent trailing columns as null). Never fetch Release assets
  from the browser (no CORS — verified 206-but-no-ACAO).
- **§2.2 Detail + playback resolve at view time** via `archive.org/metadata`
  (CORS ✓) through `js/api.js` — never `fetch` archive.org endpoints directly
  from view code, and never fetch `archive.org/download/*` with `fetch()`
  (no CORS; verified). `<img>`/`<video>` elements are exempt (no CORS needed).
- **§2.3 Shelves resolve through the index's editorial `shelves` map**
  (schema 3) — the same curated `item_shelves` assignments the apps query.
  Curated shelves may also resolve their explicit `featured.json` items by id.
  **Never compose consumer surfaces from the live Archive scrape API**: a
  2026-06-10 audit showed scrape results bypass the rights audit (Decision
  027) and adult filter (Decision 012) — copyrighted and adult titles surfaced
  on Home — and every `-downloads` shelf returned one identical list. An
  empty/missing shelf renders nothing (never an error card on Home).
- **§2.4 Detail + playback come from the catalog's own detail shards**
  (`details/{00..ff}.json` on Pages, built by `tools/build_web_details.py`,
  FNV-1a low-byte sharding — keep the JS `Details.shardOf` and the Python
  hash in sync). Each record carries the build-time picked `downloadURL`,
  curated synopsis, director, cast, genres, runtime, backdrop. The
  archive.org metadata API is the FALLBACK only (new items not yet sharded),
  always bounded by `AbortSignal.timeout` — measured 2026-06-10: that
  endpoint can hang 30s+ on items we play fine (the baked downloadURL is
  the truth; never make it a runtime dependency).
- **§2.6 Rich metadata rides the existing two files (Decision 046, schema 6).**
  The flat index has no FTS5/join tables, so the web's analog of the apps'
  FTS + keyword/studio join tables is a 7th index column `search` — a
  lowercased space-joined blob of keywords + AKA/original titles + writer +
  studios, null on unmatched films — that the client-side Search box and the
  Browse keyword/studio filters match as a substring (no per-row id map keeps
  the committed index lean; long-tail values stay reachable via free-text
  search). A top-level `facets` object (`{keywords[], studios[]}` — most-common
  names) drives the Browse filter dropdowns. Detail-only fields (writer,
  studios, franchise, tagline, awards, composer, cinematographer, releaseDate,
  originalTitle, cast `tmdbPersonID`) ride the detail shard record at a new
  index-9 `extras` object (present keys only, omitted when empty) + a 3rd cast
  slot. Both are additive — older readers ignore column 6, `facets`, and
  `extras`.
- **§2.5 The upgrade path is chunked SQLite over Pages.** GitHub Pages serves
  `206 + Access-Control-Allow-Origin: *` on GET (verified 2026-06-09 — the
  2026-06-02 "no 206" measurement was a HEAD artifact). When FTS5-grade search
  or enriched detail is needed, deploy a slim chunked `catalog.sqlite` via an
  Actions-based Pages deploy (no git commit — Decision 018) and query with
  `sql.js-httpvfs`. Until then the index + detail shards are the only catalog the browser loads.

## §3 Routing + URL state

- **§3.0 Navigation is a top bar on a wide screen and a bottom tab bar on a
  phone** (below 700px; owner audit 2026-09-25). The six destinations —
  Home, Browse, Channels, Surprise, Search, Library — did not fit a phone's
  top bar: from Channels on they sat off-screen in an unmarked horizontal
  scroll, so half the app was invisible. On a phone the SAME `<nav>` is laid
  out as a tab bar under `<main>`, each item an icon over its word, the
  current one in the brand color; the top bar keeps only the brand. It is a
  flex child of `body` (the Safari rule forbids `position: fixed`): the header
  is `display: contents` and the nav takes `order` after `<main>`. The TV
  layer (`html.tv`) keeps the top bar.
- **§3.1 Hash routes**: `#/`, `#/browse`, `#/search`, `#/library`,
  `#/item/{id}`, `#/about`. Filters live in the hash query
  (`#/browse?type=animation&decade=1930&sort=az`) so every filtered view is a
  shareable URL. **Back returns to the place left**: each history entry keeps its
  scroll, how many cards were drawn and the card opened (`Place`); a new visit
  starts at the top. **The player has one entry of its own**, so Back closes it
  and stays on the page; closing it any other way takes the entry with it.
- **§3.2 Canonical share URLs are paths**, `/item/{id}` — the
  exact URLs the iOS/tvOS Share buttons emit. `404.html` forwards them into
  the hash router. Never change this shape; shipped apps depend on it.
- **§3.2a Every film's share URL is a real page Google can index** (owner,
  2026-09-25: *"I'd love the full set of movies to be searchable with all of
  the info on each page being a part of the search index ... without creating
  overhead or slowdown for our current infrastructure or making it so we have
  to modify our privacy stance"*; chose "Film page + Watch now"). The page at
  `/item/{id}/` (and `/series/{slug}/`) is generated at deploy by
  `tools/build_share_pages.py` from `catalog-index.json` + `details/`, and
  carries EVERYTHING the viewer's Detail shows as HTML — title, also-known-as,
  year, kind, runtime, tagline, full synopsis with its source, genres,
  director, writer, cast, composer, cinematographer, studio, release date,
  awards, archive.org reviews and More Like This as links to their own pages —
  plus `schema.org/Movie` (`TVSeries`) JSON-LD and a primary **Watch now**
  into `/#/item/{id}`. Rules:
  - **No script, and no forward.** A page that forwards is read by Google as a
    redirect to the site root (the hash is not a URL to a crawler), which is
    why none of ~27,000 pages was indexed. Showing people a forward and
    crawlers a page would be cloaking. No script also means no counter: the
    privacy stance is unchanged, and plays are still counted only in the
    viewer.
  - **Canonical is the URL Pages actually serves**, with the trailing slash
    (`/item/{id}/`); `/item/{id}` 301s there. The Smart App Banner's
    `app-argument` keeps the no-slash form the apps parse.
  - **Discoverable**: `sitemap.xml` (an index of ≤10,000-URL files) is written
    by the same tool and named in `robots.txt`. No server, no build service —
    it is files in the artifact the deploy already uploads.
  - **One stylesheet** (`/share.css`), mobile-first, brand chrome only; no
    inline styles; posters lazy, sized, never a layout shift.
  - **The page looks like the Detail it stands for** (owner, 2026-09-25:
    *"Where are the cast images and the other movie posters that typically
    show on an individual detail page? Also, reviews from Archive.org, etc?"*):
    cast & crew with TMDb w185 photos (an initial where there is none,
    director first), More Like This as poster tiles, and EVERY archive.org
    review the catalog keeps (at most six). TMDb sizes are asked for at the
    width drawn (w185 people and tiles, w342 the poster), below-the-fold images
    are `loading="lazy"`. The same TMDb images the viewer already loads, so
    privacy is unchanged.
  - **`/films/` is the A-Z directory** of every page (letter pages; any title
    whose key has no a-z letter joins 0-9), linked from the viewer's footer
    and every page's footer, so each film is two plain links from the home
    page. It is in the sitemap too.
  - **A merged-away id keeps its URL** (Search Console, 2026-10-05: 128
    crawled pages had become 404 when their uploads merged): `/item/{old}/`
    is a zero-second meta refresh with a canonical to the survivor's page,
    built from `aliases.json` (Decision 085). An alias to a series forwards
    directly to `/series/{slug}/`. TV episodes converted to series
    episodes (Decision 167) forward their archiveID to `/series/{slug}/`.
    These are not in the sitemap. A title the catalog HIDES still 404s;
    `404.html` carries `noindex, nofollow` so crawlers never treat a 404 as a
    duplicate of `/`.
  - **Two pages never share a title**: when uploads share a title and year,
    each page's `<title>` and Details name its archive.org item, so
    Dark Shadows' nine discs are nine pages rather than one page and eight
    duplicates. Year-only uploader titles are mapped to real film names in
    `title_corrections.json`.
  - **A page says what archive.org says about the item** (owner, 2026-11-09:
    *"fix the site map and database to the extent that we can without making
    it worse for our users"*, after Search Console listed ~13,000 film pages
    with no synopsis, cast or reviews). The page carries the uploader's full
    description (to 1,500 characters; the viewer's shard keeps 500), its
    archive.org subjects, the named collections it belongs to and its
    language. Subjects that are search keywords ("old movies online", "free
    classic movie") are dropped, never shown. These live in `page-extras/`,
    which only this generator reads: the viewer's `details/` shard, fetched on
    every Detail, does not grow.
  - **`<lastmod>` is the day a page last changed**, never the deploy date.
    Each deploy publishes `page-state.json` (a hash and a date per sitemap
    URL) and the next deploy reads it back from the live site; an unchanged
    page keeps its date. If the live file cannot be read, the deploy fails
    rather than redate every page.
  - **What Search Console will always list, by design**: hidden titles 404
    (Decision 027, 175); merged ids forward (Decision 085); `/index.html`
    points to `/`. Those rows are the site working. Validation is started only
    on a row a change has actually fixed.

- **§3.2b Public Domain Day has a page of its own, `/1931/`** (owner,
  2026-12-24: *"make an archive Watch Page on the site that highlights all of
  the incoming movies and lets you click through them to see their details with
  messaging that the movies will come available on the first"*). `/<class>/`
  lists every film that enters the US public domain next January 1 and
  `/<class>/<slug>/` is each one's page, built at deploy by
  `tools/build_arriving_pages.py` from `shared/editorial/arriving.json`
  (Decision 200). A film copyrighted that year and released the next is on it,
  and shows its release year. They follow §3.2a, with these differences:
  - **Nothing plays before the day.** No Watch now, no link to archive.org, no
    upload's address anywhere in the page or in `arriving.json`, even when the
    catalog holds a copy. Only a build on or after January 1, in US time
    (`tools/us_date.py`), adds **Watch now**, and only for a film the catalog
    shows at that film's length.
  - **Two promises, never one.** "Plays here January 1, 2027" is said only of a
    film with a copy that both playback checks have passed. Every other film
    says that we do not have a good copy yet.
  - **One script** (`/arriving.js`), the exception to §3.2a: it searches,
    narrows, and sorts the list (`?q=`, `?kind=`, `?sort=`), and on January 1
    on the reader's calendar it swaps each date sentence for its `data-after`.
    It never adds a way to play. Without it the whole list is still there.
  - **`arriving.css` is on top of `share.css`**, for these pages only. Films
    with a copy in hand lead, as stills; the full list is posters with the
    director as the second line, since every year on the page is the same.
  - **The TMDb notice (§8.1) is in the footer of every one.**
  - **Search finds them (§4.3)** under their own heading, "Arriving January 1":
    above the results when the search names the film, below them otherwise.
    Home's Public Domain Day row and `#/browse?pd=` link to the page until the
    day.

- **§3.3 One router.** `route()` reads the hash, `showView(name)` toggles
  `<section hidden>`. Per-view `IntersectionObserver`s are disconnected on
  every view switch.

## §4 Surfaces

- **§4.1a** **New to Archive Watch** (`new-arrivals`, owner 2026-09-25: "Yes, all platforms"): the films the catalog GAINED in the last 45 days, from each item's `addedAt` stamp. Membership is computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050) and gated by the MARQUEE's evidence bar rather than the shelf rule (`new_arrival_rights_ok` = `hero_safe`; owner 2026-10-14, *"often items that are not fully vetted"*: the newest titles have had the least time in the audits, and studio features on `presumed_pd` and wrong-match years were reaching the row), plus professional art and plays. Only the stamp counts: an item with no `addedAt` is not new. It is the SECOND featured shelf in the canonical order, after `popular-features`, and it obeys this platform's shelf floor: a quiet month has no row, never an apology. Web: `HOME_SHELF_PRIORITY` in watch.js.
- **§4.1b** **An Hour or Less** (`hour-or-less`, 2026-09-26, from the Orphaned Films research, adapted): feature films (not documentaries, which have their own shelf) whose upload runs 40–60 minutes — the B-westerns, second features and programmers this catalog is rich in (about 1,200 titles). A plain rule over `runtimeSeconds` and `contentType`, computed ONCE in the pipeline (`build_sqlite._shelf_ids_for`, Decision 050), gated like every shelf; no model picks it and no copy is written for it (CLAUDE.md). "Under 90 minutes" was measured and refused: 8,093 of 11,006 features already run under 90, so it would describe the catalog rather than help someone choose. It sits after `wikidata-pd` in the canonical order.
- **§4.1c** **Tonight** (2026-09-26, ORPHANED-FILMS #11): the hero's FIRST slide is the day's film, the same for everyone on that local date, eyebrow "Tonight" in place of the era line; the other five slides stay per-visit. The film is chosen by rule in the pipeline (`build_catalog_index.tonight_schedule`, index key `tonight`, {date: id} from yesterday through 13 days ahead): the marquee's own bar (heroSafe, byte-verified playable, designed poster, a wide backdrop, archival), a feature or silent feature of an hour or more with 1,000+ IMDb votes (172 films), then a hash of the date; no repeat within 90 days; a published day never changes on a rebuild. No words are written for it — its Detail carries its own synopsis and source. A shared film is something to talk about and a natural film for a room.
- **§4.1 Home** = the Marquee hero + Browse-by-Category accent tiles
  (count-gated ≥30, featured.json accents) + featured shelves + Hidden Gems
  (designed art from the popularity tail) + Public Domain Day (year =
  currentYear−96, Decision 137) + Browse-by-Era tiles LAST (the apps' Home order,
  2026-06-11 parity wave)
  (horizontal scroll-snap rails). Order follows `featured.json`; items are
  **cross-shelf deduped** (first shelf claims the item — the apps' Home rule),
  shelves under 4 items are dropped, and the hero pool (top-300) and every
  shelf are **shuffled fresh per visit** — Home is never the same twice
  (owner direction 2026-06-10; deliberately fresher than the apps' daily
  rotation). **Home admits PROFESSIONAL artwork only** (the index's `pro`
  flag — designed posters, never generated frame covers or archive thumbs);
  **TV shelves surface SERIES cards** (TVDB/TVmaze posters, decade parsed
  from the shelf id, tap → episodes) instead of frame-grab tv-specials.
  Shelves that can't field 4 professional posters fall off Home (their
  titles remain in Browse/Search) — Editor's Picks included, until its
  picks carry designed art. **Home shows designed artwork ONLY** — the front
  door is curated visuals; archive-thumb items remain fully reachable in
  Browse/Search (owner direction, 2026-06-10).
- **§4.2 Browse** = type chips + decade/keyword/studio/sort selects +
  infinite-scroll grid (IntersectionObserver sentinel, 60/page). The full count
  is always shown. Keyword + studio filters (Decision 046) are `kw`/`studio`
  hash params matched against the index `search` column (§2.6); their dropdowns
  come from the index `facets`.
- **§4.2b** (2026-12-17, the apps' Filters) Browse filters by **genre, decade, length, theme and studio**; each list shows only choices that find something among the films the OTHER filters leave, with how many, and what is chosen is always listed. A theme or a studio is the index's own column (21, 22), never text that mentions it. Nothing found says so and offers Clear Filters. TV Shows is its shows, counted as shows. **A to Z files a title at its first word** (iOS-DESIGN §4.2d, `SortRules.fileAt`): past an opening mark, past The, A and An; numbers after the letters.
- **§4.2c** (2026-12-17) **A collection's card shows its films** (TV-DESIGN §4.9a): three of its posters, each whole, the count of EVERY member (index column 20, not the 120 the index samples), the name and two lines of its words; ten titles or no card. A card opens the Browse grid under the collection's name (`#/browse?collection=<id>`; `#/collection/<id>` forwards), with the filters and sorts, holding every kind of title the collection holds; the type chips stand down there. An id the catalog does not have says Not in Archive Watch.
- **§4.2d** (2026-12-17) **A show's page leads with Play** (tvOS-DESIGN §3.4b): the episode left part way (Resume), else the one after the last finished, else the first; it plays from the spine's own file and on into the season. Numbered seasons first, then Specials (season 0), then More; the season shown is the one Play is in. **Search** puts films and shows first and a show before the clips named after it (tvOS-DESIGN §3.3b, `searchRank`); episodes follow, five, with the rest behind Show all N episodes.
- **§4.2e** (2026-12-17) **Public Domain Day** (iOS-DESIGN's page, every app; `PublicDomainDay` in watch.js is Taxonomy.swift's rule): `#/browse?pd=<year>` is Browse narrowed to one class, a Year list from this year's class back to 1923 with counts in the decade's place, the line under the heading `PublicDomainDay.sentence`, and only titles that may be recommended. Home's row ends in See All and leads the page from December 26 to January 8 (`?pdseason` shows that on any day). **Surprise** leads with its places, Public Domain Day, Party Play and Cartoon Mode, above the picks. **Cartoon Mode** (§4.2f) is `CartoonRules`: every app's characters, themes and decades, the children's rule, professional art only, and Play All from the page's own pool as a lineup that writes no bookmark.
- **§4.2a** **Length** (2026-09-26, from the Orphaned Films research): Browse filters by how long the upload runs — *Any length · Under 60 minutes · 60 to 90 minutes · Over 90 minutes* — the same bands on every platform (Apple/Android `RuntimeBand`, web `LENGTHS`, index column 17 `minutes`). Bands were chosen from the catalog (~12% / ~60% / ~28% of features); an unknown runtime never matches. Words, never abbreviations.
- **§4.3 Search** is client-side over the index (all terms must match the
  title OR the `search` column — keywords/AKA/writer/studio per Decision 046,
  §2.6), debounced 180ms, query and filters mirrored to the URL
  (`#/search?q=war&decade=1940`). Every match is kept and ranked, the filters
  work over all of them, the count is shown, and sixty are drawn at a time with
  Browse's sentinel (never capped: a filter over a cut list missed films).
  Titles and directors draw at once; cast matches join at the end when
  `people.json` lands, under **Searching cast…**.
- **§4.4 Detail** renders instantly from the index row, then hydrates
  synopsis/cast/runtime/playability from its detail shard (§2.4; metadata
  API fallback). When present it also surfaces the tagline (under the title)
  and a facts list — writer / composer / cinematography / studio / series /
  original title / awards (Decision 046, §2.6); studio + series link back into
  Browse/Search so a fact is a door to more. Errors are visible inline
  (never console-only), and the archive.org source link is always present.
  On iOS/Android user agents an **Open in app** action appears: the
  `archivewatch://` scheme on Apple, an `intent://` URL with this page as
  the fallback on Android. Universal Links take over on iOS once the
  Associated Domains capability lands (Decision 030).
- **§4.4b Version** (2026-09-26, parity with every app): Detail gains a
  **Version** button only when the title has more than one playable copy — the
  apps' rule; a button that opens a list of one is noise. The copies are read
  AFTER the page is up (`Versions.list`, through `API.fetchMetadata`), so
  archive.org can never hold Detail back. They include every upload the catalog
  merged into the title (inverted from `aliases.json`), marked **another
  upload** — owner, 2026-09-22: *"folded together as different versions that
  can be pulled in the versions picker."* Only mp4/m4v/webm are listed: those
  play in every engine this site supports, and a row that fails in one browser
  is worse than no row. The picker is a `<dialog>` like Share (§4.6); the
  choice is per title in localStorage and honored by Play and by lineups. A
  ROOM plays the HOST's copy (`Together.copyURL(state.copy)`, SHAREPLAY
  §11.14), never this viewer's choice — host and guests must share one
  timeline. On a phone, four secondary verbs sit in two rows of two, designed,
  rather than three and one stranded beneath them.
- **§4.4e Scenes** (2026-09-26, ORPHANED-FILMS #7): between the community line
  and More Like This, a row headed **Scenes** of up to 12 evenly spaced frames
  from archive.org's own per-minute thumbnails (`<file>.thumbs/<name>_SSSSSS.jpg`,
  the suffix is the second), each labeled with its time; pressing one plays the
  film from that second. Only the frames of the copy that will PLAY
  (`Versions.preferred`) — uploads of one film differ in length, so another
  copy's frame starts at the wrong moment. Hidden under four frames. Read after
  the page is up. Orphaned Films puts frames on a custom scrub bar; this site
  keeps the browser's own controls (§4.5), so the frames live on Detail, where
  they also let a viewer look through a film before choosing it.
  `tools/test_web_scenes.mjs`.
- **§4.4d No picture** (2026-09-26, from ORPHANED-FILMS #11): a copy whose
  video this browser cannot decode — MPEG-4 Part 2, which Chrome and Firefox
  do not play; 1 in 24 sampled "MPEG4" uploads, *The Silver Fleet* among them —
  loads, plays its sound and reports a picture 0 pixels wide. At
  `loadedmetadata` the player checks `videoWidth`: outside a room it moves to
  another H.264 copy of the film (`Versions.list`, merged uploads included) at
  the same position, trying each copy once; in a room, or with no other copy,
  the player's error line says "This copy's picture doesn't play in this
  browser. Safari or the Archive Watch app may play it." — a warning the viewer
  could not otherwise read from a black screen. `tools/test_web_no_picture.mjs`
  (control: an H.264 film, and the live site before the fix). The move to
  another copy is not yet exercised by a real film.
- **§4.4a Reading width** (2026-09-25): Detail and Series sit in a column no
  wider than 1200px, centered, and running text (synopsis, reviews,
  descriptions) keeps a ~72-character measure. At 1440px the synopsis and the
  archive.org reviews ran past the right edge of the window.
- **§4.3c Removal requests** (2026-09-26): `takedown.html`, linked from the
  footer, says the file is the Internet Archive's to remove and how to ask for a
  title to come off Archive Watch. Owner, 2026-11-04: *"I don't want the takedown
  to be highlighted on our site, but I do still want it to be easy for people to
  submit a request."* So the page keeps that one footer link, stays out of every
  app's main surfaces, and carries the form itself (`docs/TAKEDOWNS.md`). A request
  is honored through `shared/editorial/takedowns.json`; every publish hides it on
  every surface (`remediate_catalog.exclude_takedowns`, `tools/test_takedowns.py`).
- **§4.3a Search ranking** (2026-09-28, the apps' rule, tvOS-DESIGN §3.3b):
  every match is ranked before the 200 cap by `searchRank` — exact title, title
  prefix (or "the " + it), title or director containing the query, then `pro`
  art — with the index's popularity order breaking ties. It stopped at the first
  200 matches in index order, so "metro" led with a park film.
- **§4.3b archive.org addresses open here** (2026-09-26, from the Orphaned Films
  research): `archivewatch.org/details/<id>` (404.html forwards it) and an
  archive.org link pasted into search (`/details/`, `/download/`, `/embed/`)
  resolve to a film we keep, or to the film a merged upload became
  (`aliases.json`). Anything else shows **Not in Archive Watch** and a link to it
  on archive.org — nothing more, since the page cannot say which of several
  reasons applies. An archive.org COLLECTION address cannot become a Browse yet:
  the index carries no item's archive.org collections. Locked by
  `tools/test_web_archive_address.mjs` (its control: the site without this fails
  all five).
- **§4.3a Search sits on the page grid** (2026-09-25): its filter chips are two
  horizontal chip rows (types, decades) in the Browse chip style and gutter,
  and the Episodes block keeps the page gutter; both had been flush with the
  screen edge. No hint under the field: the placeholder already says what it
  searches.
- **§4.5 Library** = Continue Watching (progress 10s–95%) + Favorites, both
  IndexedDB. Empty states are explicit sentences, not blank space.
  **Amended 2026-09-25** (owner: *"extremely poorly designed. There is plain
  text written on the screen. There are many different kinds of buttons for
  syncing to google and apple. The Join Room is completely undesigned and
  shows up after all of the rest"*). The page is built from Home's own parts,
  in this order and no other:
  1. **Header**: `Library` with **Join a room** as the header's action — a
     pill button with the two-person glyph, the web's equivalent of the iOS
     Library toolbar item and the Android Library app bar. Never a link in
     the body, never below the viewer's own films.
  2. **Continue Watching** and **History** are Home shelves (`.shelf` +
     `.shelf-row` rails, 116px cards); **Favorites** is a grid (a collection
     you add to, not a queue); **Playlists** keep `.playlist-card`. Each
     History card carries a × that asks, then removes the title (owner, 2026-09-29: *"You should be able to remove items from history if you want."*)
     — a button beside the card's link, never inside it.
  3. An empty section is ONE compact `.lib-empty` panel directly under its
     heading — no empty grid above it, so no dead gap.
  4. **Preferences** sit above Sync (a television keeps them under Settings).
     A switch carries its label and no caption.
  5. **Sync** closes the page, in one `.lib-card`: the Google and Apple
     buttons side by side at 40px, BOTH in their providers' light theme
     (Google's light spec #FFFFFF / #747775 / #1F1F1F, Apple's CloudKit
     `white`), so two brands read as one row. No caption under a button:
     the status line appears only once signed in, and an error always shows.
- **§4.5a Join a room** (`#/together`, SHAREPLAY §11.10): a centered
  `.join-card` — the label **Room code**, one wide code field (four
  characters, uppercase, spaced like the code a host reads aloud) and a
  primary **Join**. A refusal is one sentence under the field. The card hides
  once the room answers, and the room's own line takes its place.
- **§4.6 Modals use `<dialog showModal>`** — the player and the Detail
  share menu (Open in app / Share link / archive.org — keeps the action row
  to Play · ♡ · Share) are the only modals.
  No `position: fixed` overlays (Safari compositor rule).
- **§4.7 The Marquee hero** is a native scroll-snap carousel whose every
  dimension is a `clamp()` in container-query units (`cqi`) — it scales
  CONTINUOUSLY with its container, no breakpoint jumps. Composition per
  slide: ambient blurred-poster layer (key art is never hard-cropped into a
  banner) + sharp 2:3 poster + eyebrow/serif-title/meta/CTA copy block. The
  display serif is a SYSTEM serif stack (§6.2 still binds — no webfonts).
  Auto-advance pauses on hover/touch + hidden tabs and is disabled under
  `prefers-reduced-motion` (which also stops the ambient drift). Dots are
  real buttons with tab semantics, synced from scroll position.
- **§4.8 TV series** route is `#/series/{slug}` (strip the `series:` id
  prefix; `encodeURIComponent` the slug — non-ASCII slugs exist). The spine
  loads from Pages `series/{slug}.json`; episode rows render synchronously
  (never gated on storage) and play their `downloadURL` directly; resume
  badges hydrate from IndexedDB afterward. Old `#/item/series:*` links
  redirect here.

**"Something wrong with this film?"** (2026-09-26, from the Orphaned Films research): a quiet way to report a wrong match, synopsis, a film that will not play, or a rights question. It opens a pre-filled GitHub issue form (`.github/ISSUE_TEMPLATE/film-problem.yml`) carrying only the film id and where it was seen — nothing is sent until the viewer submits it, and it needs no server. Phones, tablets, Mac and web open the form; a television shows it as a QR code for the phone. Never a primary control: a menu item or a closing link.


- **§4.9 Surprise** (`#/surprise`, topnav): a re-rollable grid — one random
  designed-art pick per content type plus popular extras, fresh per visit
  (2026-06-11 parity wave).
- **§4.10 Playlists** live in IndexedDB (`playlists` store, schema v2):
  Detail "＋ Playlist" opens the add/create dialog; Library lists playlists →
  `#/playlist/{id}` grid with delete. Same verb as the apps; Drive sync joins
  later (Decision 028 §6).
  **Edited where seen, in My Order** (2026-10-27, Decision 170, iOS-DESIGN
  §4.3a): the Library lists playlists in My Order (`sortIndex`; a list with
  none first, newest first) with a Sort select (My Order · A–Z · Z–A · Newest ·
  Oldest, `playlistSort.lists`) and Edit; a playlist page has Rename, Sort
  (`playlistSort.<id>`) and Edit, where each film has Remove and Move up / Move
  down (drag too; buttons because drag fails on touch and remotes). Delete is
  confirmed: "It is removed from your other devices too." **Both sync writers
  (CloudKit and Drive) carry `sortIndex`**: a writer that drops it erases the
  order on every other device.
  **A playlist plays** (2026-11-04, iOS-DESIGN §4.3b): **Play** (primary; Share
  is a ghost beside it, because a television arrives on the page's one
  `.btn-primary`) and **Shuffle** lead the Sort row. They read `ListPlay`, which
  builds the same `Player` queue Channels and Party Play use; a queue entry has
  no URL until `Player.goTo` reaches it, so a long list costs nothing to start.
  A title with no file, or whose file a server refuses before a frame arrives
  (`API.fileAnswers` tells that from a dropped connection), leaves the queue and
  playing goes on the way it was going; one nobody could answer for stays and is
  asked again when next reached. The player draws Previous, the position and
  Next in a row of its own, under its head, only in a playlist of two or more. A
  list ends by closing the player: the end card's autoplay would carry on past
  it. If the list could not go on, the page says so. A shared list (`/list/#`)
  has the same two buttons, its order the link's and what is watched the
  viewer's own; Add to my library is a ghost beside them for the same reason
  Share is.
- **§4.10a Sort is remembered** per kind of grid (`browseSort.tv|browse|
  category`, localStorage, try/catch); a `?sort=` in the URL wins; TV grids
  start A–Z; Z–A everywhere; Top Rated sorts on the index's `ratingRank100`
  (column 19, Decision 171) and breaks ties by votes, then title. **A rating
  names its crowd**: Detail's and the series page's meta line show "IMDb 7.8",
  or "TVmaze 8.9" for a series IMDb does not rate (read from its spine);
  archive.org's reviewers keep the community stats.
- **§4.11 Episode binge**: playing an episode passes the season's playable
  queue; `ended` auto-advances to the next episode (the apps' auto-advance).
- **§4.12 More Like This** on Detail: same type, ±15 years, designed art,
  shuffled 12 (index approximation of the apps' related query).

- **§4.13 Channels** (`#/channels`, topnav): a true TV listing — the scroll
  container pins BOTH axes with CSS sticky (rail `left:0`, ruler `top:0`;
  rows/ruler are `width: max-content` so the sticky containing box spans the
  full strip). **One clock** (owner, 2026-09-27: *"Move forward with a
  single clock. If you need a time zone to organize around, you can choose
  UTC, but all times should show as their local times when they look at
  channels. This should only be to sync all titles to the same time."*): the
  preset channels' programs AND their times come from `channel-schedule.json`
  (`tools/build_channel_schedule.py`, publish-db), one UTC timeline per
  channel shared by every platform, so everyone is on the same film at the
  same moment. The guide still opens on the viewer's local 6 AM and labels
  every time in the viewer's zone; a program already running at that hour is
  drawn from it. `channel-pools.json` now carries only the commercials. User
  channels are personal and keep the browser `Scheduler` (FNV-1a +
  SplitMix64). No schedule file: the guide's error line, never a guessed
  local schedule. Tuning builds the
  binge queue from the tapped slot with commercials woven between programs,
  joins live slots in progress (`startAt`), and never persists resume
  progress (`persist:false` — the apps' channel rule).
- **§4.13a Arranging channels and a channel from a playlist** (2026-11-21,
  a viewer's requests, owner-approved; Apple 1.48.0). **Arrange** beside
  New channel opens a dialog of every channel with Move up / Move down (a
  keyboard, a touch screen) and drag where a pointer offers it; each move
  stores the whole guide as the viewer left it (`ChannelOrder.toStore`).
  The guide puts the channels the order names first, in its order, and
  every other channel after in the default order (`ChannelOrder.arrange`,
  Apple's `GuideChannel.arranged`). Ids are the apps' (`drama`,
  `user-<id>`), stored in IndexedDB `channelOrder` (schema v5) and synced:
  Drive `channelOrder: {ids, at}` (epoch ms), CloudKit record
  `channelOrder` `[{ids, at}]` (seconds), newest `at` wins. **New channel**
  is a dialog: *Plays* (Titles that match / one of the viewer's playlists),
  Kind and Era (hidden when a playlist is chosen), Name (defaults to the
  playlist's or the filters'); Create is disabled with "Choose a playlist
  or at least one filter." A playlist channel (`playlistID`) plays the
  playlist's playable titles in its order with no recommendation filter,
  on `Scheduler.loop` — Apple's `ChannelScheduler.loop`, one clock from
  2026-01-01 UTC packed from the broadcast-day anchor, each title at its
  detail-shard runtime. Every sync writer carries `playlistID`.
  `tools/test_web_channel_order.mjs`.

## §5 Playback

- **§5.1 Native `<video controls playsinline>`** in the player dialog. The
  browser's ranged GETs handle seeking; PiP/AirPlay come free from the UA.
- **§5.0 Web behaviour is locked by `tools/test_*.mjs`** (`tools/run_all_tests.sh
  node`, run by the Tests workflow). Where one tests a
  function, it reads it out of the SHIPPED `watch.js`, so it cannot drift from
  what runs; the workflow also parses every script and counts the braces in
  `watch.css`. Each suite exists because a real defect got
  through: a Fire visitor sent to Google Play, doubled PiP and speed controls,
  a search chip that led to an empty grid, a poster fetched at w780 for a 230px
  box, and a search box that could not find an actor. Every one of those is
  invisible in a screenshot.
- **§5.1a Our chrome never repeats a native control.** Because §5.1 hands the
  browser its own control bar, a control we draw beside it is a SECOND copy —
  the owner reported exactly this on iPad and Mac ("picture-in-picture and
  speed controls... it can get confusing with doubled up controls"). The bar's
  contents differ per engine and are MEASURED, never assumed: Chrome's overflow
  menu carries Captions and Playback speed but has no PiP button (right-click
  only); Safari's bar carries a PiP button and a settings menu with speed;
  Firefox has neither as a bar control. `nativeControlSet()` is the single
  place that decides, it is pure so engines this machine cannot run are still
  testable, and `tools/test_native_controls.mjs` locks the matrix. Our bar
  keeps only what no engine provides: title, close, Cast, and the film-level
  actions. A control that has no native counterpart must not IMITATE one
  either — the Cast button is the word "Cast" because the glyph it used is the
  fullscreen glyph, which read as a second fullscreen button.
- **§5.1b A preference the viewer sets natively is still a preference.** Speed
  persists via a `ratechange` listener rather than via our own control, so
  hiding that control does not silently force the stored rate back on the next
  film.
- **§5.2 Reconnect wrapper** (the Decision 021 analog): on `error`, persist
  position, reload `src`, re-seek, replay immediately. On a `waiting` STALL,
  recovery is two-stage and buffer-preserving (`onStall()`): if bytes are still
  arriving (networkState LOADING + buffered end advancing) wait; else try a
  cheap nudge (`currentTime += 0.1` + play) that un-sticks a transient underrun
  WITHOUT dropping the buffer or paying a fresh 302; only if still stalled after
  ~4s fall through to the full `src`-reset. A full reset discards the whole
  buffer, so never do it on every 12s stall. Surface a visible retry message
  only if the re-play fails.
- **§5.3 Progress persists every 10s** and on close/end to IndexedDB; resume
  seeks when 10s < position < 95%.
- **§5.4 Video is never cached** by the service worker.

**§5.9 A copy that fails is answered with another copy of the same film** (Decision 194, 2026-12-17). `CopyPlan` in watch.js is Swift's and Kotlin's rule on the same cases (`tools/test_web_copy_plan.mjs`): a lighter file of the same original, then another upload that runs as long (3%, 20 s at least), then the rest; four at most; never in a room or on a channel, never a reel or a trailer. It answers a film that would not start (the server answered, the file did not) and a picture this browser cannot decode (H.264 copies only). A film that stopped in the middle gets its own copy back first. What worked is kept two weeks (`aw.copyWorked`) and is what Play uses, after the viewer's own choice.

**§5.10 The player's title overlay names the synopsis's source** (Decision 124), channels included: it is how the web answers "what is on". On a television the same two lines sit in the transport while paused.

## §6 Look

- **§6.1 Dark theater canvas** (`#0A0A0A`), brand chrome per the shared
  system: `--color-primary #FF5C35` for CTA/chrome only, with
  `--on-primary #0A0A0A` text (white on it is 3.07:1); `--color-accent #0047FF`
  for fills only; `--color-link #7AA2FF` for links and focus rings (the accent
  is 3.15:1 as text; `tools/test_web_contrast.py`). Semantic category accents are reserved for content
  meaning (Decision 013) — don't repurpose them as chrome.
- **§6.2 Density from removing chrome**: cards are poster + two text lines,
  nothing else. System font stack; no webfonts (no build step, no FOUT).
- **§6.3 Posters are 2:3** `object-fit: cover`, falling back
  index-poster → `services/img/{id}` on error, with the whole chain retried
  up to twice on jittered backoff (`wireArt`) — archive.org throttles image
  bursts with transient 503s, so a one-shot fallback left tiles broken until
  a manual refresh. When nothing fetchable remains, render the local
  typographic placeholder card (`card-ph`, serif title + Decision-013 accent
  bar), never the Archive's generic gray placeholder. `series:` ids are NOT
  archive.org items — never request `services/img/series:*` (it returns that
  generic placeholder); a poster-less series card goes straight to the
  typographic card.

- **§6.4 A button answers the pointer and the press**: pointer cursor, a lighter
  fill on hover (only where a pointer hovers), a darker fill and 0.97 scale when
  pressed (no scale under reduced motion). The television keeps its focus states.
- **§6.5 A failure offers Try Again** (`showFailure`): one plain sentence and the
  button; the technical message goes to the console.

## §7 PWA + offline

- **§7.1 Installable** from `/watch/manifest.json` (scope `/ (site root)`).
- **§7.2 Service worker**: shell cache-first; `catalog-index.json` +
  `featured.json` network-first with last-good fallback; archive.org requests
  pass through untouched.
- **§7.3 Offline = open + browse cached catalog.** Playback offline is out of
  scope (streams only).

## §8 Attribution + values

- **§8.1 The TMDb verbatim notice** ("This product uses the TMDB API but is
  not endorsed or certified by TMDB.") lives on `#/about`, reachable from the
  persistent footer (Decision 007). Donate-to-Archive link rides with it
  (Decision 010).
- **§8.1a One app banner, and only where the platform has none.** iOS gets
  Safari's native Smart App Banner from the `apple-itunes-app` meta (retargeted
  per route so "Open" deep-links to the film). Android and Fire have no
  equivalent, so `showAppBanner()` renders the counterpart — and ONLY there:
  never on iOS (it would double Safari's) and never on desktop. It links to the
  STORE, because a page cannot detect an installed app and Play/Amazon already
  say "Open" when it is. Fire is tested BEFORE Android — a Fire UA contains
  "Android", so the naive order sends every Fire visitor to Play where the app
  cannot be installed (`tools/test_app_banner.mjs` locks this). Dismissal is
  permanent: an install offer that returns is a nag, which the CLAUDE.md
  four-question test rules out.
- **§8.2 No tracking, no analytics, no third-party scripts.** State never
  leaves the browser.
- **§8.3 Mature filtering is upstream, by ONE predicate** — every artifact
  the viewer reads (`catalog-index.json`, `details/` shards,
  `episodes-index.json`, `aliases.json`) is built with `build_sqlite._is_adult`,
  the same function the apps' default-off setting uses (Decision 105). The
  viewer adds no mature toggle. A builder that re-implements the rule drifts:
  on 2026-09-10 the shards carried their own looser copy, the episode index had
  no gate, and the alias map forwarded saved ids to mature survivors —
  `tools/test_web_adult_gate.py` locks the shared rule.
- **§8.4 Sign-in controls are the providers' own.** Google: a custom button
  built to Google's branding guidelines (the four-colour G at 20px, "Sign in
  with Google", Roboto Medium 14px, 40px tall, the LIGHT theme since
  2026-09-25 so it pairs with Apple's white button in §4.5's Sync card — it
  was the dark theme before; the logo inline so §8.2 holds). Apple: CloudKit JS draws Apple's own
  button, asked for the white theme Apple's HIG prescribes on a dark
  background, never restyled. Both rows align at 40px with the sync status
  beside, and keep the page gutter (`margin: … var(--pad)`).
- **§8.5 The persistent footer is one line on a phone.** `body` is a
  fixed-height column (the Safari rule), so the footer is always on screen;
  below 640px only the "Get the app" label remains, linking to About where
  every store is listed, and the row is `nowrap` with overflow hidden so it
  can never grow. The device links return at width. Measured 2026-09-10: four
  device links wrapped to five rows and took a third of an iPhone screen.
  **SUPERSEDED 2026-09-25** by §8.5a.
- **§8.5a The footer ends the page; it is not chrome.** Owner, 2026-09-25:
  *"the footer is quite large on mobile phone size screens."* A strip pinned
  under every screen spends height on every page to repeat links nobody needs
  mid-browse, and on a phone it shared the bottom edge with the tab bar
  (§3.0). The footer now sits at the END of `<main>`'s scroll content on every
  width: the brand mark, the four store links, About & attribution and Support
  the Archive, wrapping and centered on a phone because it no longer has to
  fit one line. §8.1's "reachable from the footer" still holds, and About
  stays one tap from every page through it.
- **§8.6 Side doors are findable, never featured.** Owner, 2026-09-26: feeds
  for other apps and assistant access *"must not distract"* from finding and
  playing films; 2026-09-27: make them *"more prominent ... without making
  them tentpole features,"* then *"change it to Feeds and Integrations and
  make it feel a part of the rest of the web app."* So **Feeds &
  Integrations** is a view of the web app (`#/feeds`, the About view's header
  and cards; `/feeds/` forwards to it), reached from ONE footer link on every
  page (film pages included) and ONE About card, and from nowhere else: no
  navigation tab, no Home row, no Detail button, nothing in the native apps.
  An address is COPIED, never opened (*"the open playlist button doesn't make
  a lot of sense, given that most people don't have apps installed"*), and a
  "Get a player" row names players to install.

- **§8.7 A page's name is Title Case, and a link says the name of the page it
  opens.** Owner, 2026-09-27: *"It seems like you aren't using capital case in
  the footer. Shouldn't integrations be capitalized? Please check it for
  consistency and accuracy."* Page titles, the links to them (footer, About's
  link row, legal-page footers, film-page footers) and section headings are
  Title Case: "About & Attribution", "Feeds & Integrations", "All Films A–Z",
  "How Titles Are Vetted", "Privacy Policy", "Terms of Use", "Removal
  Requests", "Suggest & Curate", "Get the App". A link reads exactly as its
  page's own title ("Privacy" became "Privacy Policy"; the A–Z page, titled
  "Every film, A to Z", became "All Films A–Z" to match its links). Sentences,
  captions and button verbs ("Copy", "Add to playlist") stay sentence case.

## §9 Parity discipline

- **§9.1** Update `PARITY.md` in the same change set as any user-facing
  feature; quote these rule numbers in proposals.
- **§9.2 Out of scope on web v1**: Channels EPG (needs runtime+type for the
  whole pool — arrives with §2.4), Cartoon Mode, Surprise grid (needs genre
  facets), Google Drive sync (Sign in with Google — planned island per
  Decision 028 §6), autoplay/continuous play.

## §10 Traps this codebase has already paid for

Each of these produced a real defect on 2026-09-07. None of them fails
loudly, and none is visible in a screenshot — which is why they are written
down rather than left to be re-learned.

- **§10.1 Bump `SHELL` in `sw.js` on EVERY web change.** The service worker
  re-registers on load and serves its cached shell, so an unbumped deploy
  reaches nobody. Verifying a change locally needed the cache cleared three
  times before new markup appeared, and `fetch(url, {cache:'no-store'})` does
  NOT bypass a service worker — a fetch that looks like it proves the server
  is wrong may be the worker answering.

- **§10.2 An author `display` beats the UA's `[hidden] { display: none }`.**
  `.thing { display: flex }` on an element you toggle with `hidden` leaves it
  on screen: the app banner shipped a 19px empty bordered strip on every
  desktop page this way. State the display on `.thing:not([hidden])` rather
  than reaching for `!important`.

- **§10.3 Turning an element into `<a>` inherits the bare `a` rule.** Cast
  bubbles became links and every name went accent-blue and underlined on a
  dark page. A link that is not shaped like a link needs `color: inherit;
  text-decoration: none`, with the affordance moved to `:hover`/`:focus-visible`.

- **§10.4 A one-shot render must replace before it appends.** `Home.render()`
  was guarded by a `rendered` flag and only ever appended. The first thing
  that re-rendered it stacked the page — 28 sections to 81, 360 cards to 1021
  — with the stale copy still showing what the new filter had removed.

- **§10.5 A facet must be computed against the other facet's selection.**
  Search chips built from the whole result set promise combinations that do
  not exist; five decade chips emptied the grid once a type was chosen. The
  property to assert is "no offered chip yields zero rows", not "the chips
  look right" (`tools/test_search_facets.mjs`).

- **§10.6 One rule, one function.** Where two callers implement the same rule
  they drift: the category tile row counted documentary specially and the
  preferences list did not, so Documentary had a tile that could not be
  switched off. `categoryCounts()`, `relatedRows()`, `nativeControlSet()` and
  `searchFacets()` all exist because of this.

- **§10.7 Check what exists before building it.** Web `<track>` subtitles were
  fully shipped — blob fetch, WEBVTT validation, SRT conversion, Cast
  carry-over, 5,027 items — while PARITY said they were pending. Read the code
  before believing a status column, in either direction.

- **§10.8 Read `PARITY.md` columns from the HEADER.** A markdown row's
  `split("|")` has a LEADING EMPTY element, so `parts[4]` is macOS and
  `parts[5]` is Web. Four edits silently overwrote the macOS column. Nothing
  fails — the table still renders and the wrong cell reads as fact.

- **§10.9 Trust the instrument only while it is sane.** A Chrome window
  collapsed to zero width reported a banner as 26x282 and a page header as
  32px; `resize_window` returned success twice without changing anything.
  Layout numbers from a zero-width viewport are meaningless, while DOM
  structure queries (counts, classes, attributes) stay valid — prefer those
  when the window is suspect, and never "fix" CSS to satisfy a broken
  instrument.

## §11 What GitHub Pages can still do, and what we deliberately did not take

A research pass on 2026-09-07, prompted by "push the limits of what is
possible with GitHub Pages web apps". Pages serves static files with gzip and
Range support and nothing else, so every item here is a browser capability,
not a server one.

**Taken:**

- **View Transitions** (`document.startViewTransition`) on route changes —
  most of what makes a hash-routed page feel like an app rather than a
  document, at ~15 lines and zero build. Skipped entirely under
  `prefers-reduced-motion`, in JS as well as CSS, because a media query
  cannot cancel a snapshot that has already been taken.

**Already shipped, and checked before rebuilding** (each of these was assumed
missing at some point today and was not): the Web Share API with a clipboard
fallback, `<track>` subtitles from same-origin blobs, MediaSession, PiP,
IndexedDB persistence, container queries on the Marquee hero, and the
service-worker offline shell.

**Deliberately NOT taken, with reasons:**

- **`content-visibility: auto` on shelves.** Home is 28 sections and ~10,400px,
  so skipping off-screen layout is the textbook win. Not applied because the
  shelves carry IntersectionObserver-driven paging and scroll anchoring, and
  the browser window available at the time reported a zero-width viewport —
  applying a rendering optimisation that cannot be MEASURED is how you ship a
  regression that looks like a speed-up. Revisit with real timings.
- **Speculation Rules (prerender).** They pay off across documents; this
  viewer is one document with hash routes, so the only candidates are the
  ~27,000 generated share pages, which already redirect immediately.
- **Background Sync / Periodic Sync.** Support is one engine deep, and the
  work they would do (refreshing a catalog index) is what the service worker's
  stale-while-revalidate already does on the next visit.

## §12 Cold-load weight — measured, with the next moves ranked

Measured against the LIVE site on 2026-09-07, because this is what a visitor
arriving from a social post on a phone actually pays.

A first paint downloads **2.38 MB**, and 98% of it is one file:

| file | over the wire |
|---|---|
| `catalog-index.json` | 2.33 MB (gzip; 7.16 MB raw) |
| `watch.js` | 31 KB |
| `watch.css` | 7 KB |
| `index.html` + `api.js` + manifest | 8 KB |

Two facts settled by measurement, so nobody re-tests them:

- **GitHub Pages does not serve brotli.** `Accept-Encoding: br` alone returns
  the file UNCOMPRESSED at 7.16 MB; only gzip is negotiated. Client-side
  brotli is not a way out either — `DecompressionStream` supports gzip and
  deflate, not brotli.
- **Repeat visits are already cheap.** `cache-control: max-age=600` plus an
  ETag, and a conditional request answers **304 with 0 bytes**. The cost is
  the FIRST visit only; do not spend effort on repeat-visit caching.

Where the index's 2.30 MB of gzip actually goes:

| field | gzip | share |
|---|---|---|
| poster | 0.61 MB | 26.4% |
| search | 0.47 MB | 20.3% |
| id | 0.37 MB | 16.1% |
| title | 0.34 MB | 14.8% |
| backdrop | 0.10 MB | 4.5% |
| director | 0.08 MB | 3.4% |
| everything else | 0.33 MB | 14.5% |

**Ranked next moves, none taken yet — each needs a live browser to verify and
the only one available reported a zero-width viewport:**

1. **Move the `search` blob to a lazily-fetched sidecar** (the `aliases.json` /
   `people.json` pattern, Decision 085). It is used only by Search and by
   Browse's keyword/studio chips, so most visitors never need it: −0.47 MB,
   a 20% cut to first paint. Key it by archiveID rather than by row position —
   positional coupling between two separately-cached files is a silent
   corruption waiting for a partial cache.
2. **Template the poster URLs.** They are overwhelmingly
   `https://image.tmdb.org/t/p/w500/<hash>.jpg`; storing a one-character source
   code plus the hash would take a large bite out of 0.61 MB. Pure encoding,
   round-trippable, testable in node.
3. **`content-visibility: auto` on shelves** — see §11 for why it was refused
   without measurement.

Do not chase 3 before 1: the render cost of a 28-shelf page is invisible next
to 2.3 MB on a phone connection.

