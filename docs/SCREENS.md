# What each screen is for

One section for each screen, written before the screen is built or changed: who uses each thing, what they came to
do, and how often. The columns are explained in the template's `docs/templates/SCREENS-template.md`. Started
2026-12-30 with the first design audit of the web pictures; a screen with no section has not been reviewed.

## Home

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/HomeScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs, ArchiveWatch/ArchiveWatch/Views/HomeView.swift, ArchiveWatch/ArchiveWatch/iOS/HomeView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/HomeView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/HomeScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvHomeScreen.kt
Views: view home, HomeScreen, HomeView, TvHomeScreen
From: open
For: find a film for tonight

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The lead film | someone with an evening free | be shown one good film | most visits | |
| The shelves | someone who likes to look around | see what else is here | most visits | |
| Browse by Category | someone in a mood | get to the sort of thing they feel like | many visits | |

## Film

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/DetailScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs, ArchiveWatch/ArchiveWatch/Views/DetailView.swift, ArchiveWatch/ArchiveWatch/iOS/DetailView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/DetailView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/DetailScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvDetailScreen.kt
Views: view item, DetailScreen, DetailView, TvDetailScreen
From: Home > an item
For: decide on a film and watch it

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play | someone who chose it | watch it | most visits | |
| The facts and synopsis | someone unsure | know what kind of film it is | most visits | |
| Favorite, and Playlist | someone without time now | keep it for another evening | many visits | |
| Share | someone who thought of a friend | send it to them | some visits | |
| The cast | someone who knows a face | see what else that person was in | some visits | |
| The studio's name | someone who liked this one | see what else the same people made | rarely | |
| Version | someone whose copy looks bad | watch a better copy | rarely | |

## Find a title

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/SearchScreen.brs, roku/components/GridTile.brs, roku/components/Theme.brs, ArchiveWatch/ArchiveWatch/Views/SearchView.swift, ArchiveWatch/ArchiveWatch/iOS/SearchView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/SearchView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/SearchScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvSearchScreen.kt
Views: view search, SearchScreen, SearchView, TvSearchScreen
From: Search
For: find a film they have in mind

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The field | someone with a name in mind | find that film or actor | most visits | |
| Or browse | someone with no name in mind | see something from the years their grandparents were young | many visits | |
| Recent Searches | someone who looked for a film last week | get back to it without spelling it again | some visits | |
| Surprise Me | someone who cannot think of anything | have it picked for them | rarely | |

## Series

Files: index.html, watch.js, watch.css, tv.css, tv.js, ArchiveWatch/ArchiveWatch/iOS/SeriesDetailView_iOS.swift, roku/components/SeriesScreen.brs, roku/components/EpisodeRow.brs, roku/components/Theme.brs
Views: view series, SeriesDetailView, SeriesScreen
From: Browse > TV Shows > an item
For: pick an episode of an old show

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play | someone starting, or carrying on | watch the next one | most visits | |
| The seasons, and the episodes | someone who knows which one | find that episode | many visits | |
| Share | someone who thought of a friend | send the show to them | rarely | |

## Channels

Files: index.html, watch.js, watch.css, tv.css, tv.js, ArchiveWatch/ArchiveWatch/iOS/ChannelsView_iOS.swift, ArchiveWatch/ArchiveWatch/Views/ChannelsView.swift, ArchiveWatch/ArchiveWatch/macOS/ChannelsView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/ChannelsScreen.kt, roku/components/ChannelsScreen.brs
Views: view channels, dialog arrangeDialog in watch.js, dialog createDialog in watch.js, dialog channelorder, dialog channelnew, ChannelsView, ChannelsScreen, ArrangeChannelsSheet, CreateChannelSheet, ChannelScheduleView
From: Channels
For: put something on without choosing, like television

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| What is on now | someone who wants company | watch whatever is playing | most visits | |
| Later today | someone planning | see what comes after | some visits | |
| Arrange | someone who never watches the first ones | have their favorite stations first | rarely | |
| Create Channel | someone with a taste | have a station of only what they like | rarely | |
| Try Again | someone whose guide is old | get today instead of last week | rarely | |

## Watch Together

Files: index.html, watch.js, js/together.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/iOS/JoinRoomSheet_iOS.swift, ArchiveWatch/ArchiveWatch/Views/JoinRoomTV.swift, ArchiveWatch/ArchiveWatch/macOS/RootView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/tv/TvJoinRoom.kt
Views: view together, JoinRoomSheet_iOS, JoinRoomSheet, JoinRoomTV, TvJoinRoomScreen
From: Join a Room
For: join a friend who is already watching

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The code, and Join | someone a friend invited | watch at the same moment as their friend | most visits | |

## About and settings

Files: index.html, watch.css, tv.js, tv.css, watch.js
Views: view about
From: About & Attribution
For: change how the app behaves, or learn who made it

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Preferences | someone bothered by something on Home | stop seeing it | some visits | |
| The credits | someone who wonders where this comes from | know who provides the films | rarely | |
| Donate | someone grateful | give to the library that keeps the films | rarely | |

## Browse

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/BrowseScreen.brs, roku/components/GridTile.brs, roku/components/Theme.brs, ArchiveWatch/ArchiveWatch/Views/BrowseView.swift, ArchiveWatch/ArchiveWatch/iOS/BrowseView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/BrowseView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/BrowseScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvBrowseScreen.kt
Views: view browse, BrowseScreen, BrowseView, TvBrowseScreen
From: Browse
For: look through everything the app holds

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The posters | someone with no title in mind | find something that catches their eye | most visits | |
| The filters | someone with a taste in mind | stop seeing everything they are not in the mood for | many visits | |
| The order, such as Popular | someone facing thousands of posters | have the best ones come first | some visits | |
| Collections | someone who would rather not sift | have somebody else do the sorting | some visits | |

## Cartoons

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/CollectionsScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs
Views: view cartoons, CollectionsScreen
From: Surprise > Cartoon Mode
For: put cartoons on

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play All | a parent filling an evening | have one cartoon follow another | most visits | |
| The rows | someone after a favorite character | pick one short | many visits | |

## Collections

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/CollectionCardsScreen.brs
Views: view collections, CollectionCardsScreen
From: Browse > Collections
For: choose a set of films

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The collection cards | someone in a mood | find a set that suits it | most visits | |

## One collection

Files: index.html, watch.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/iOS/DiscoverSections_iOS.swift, ArchiveWatch/ArchiveWatch/iOS/CollectionsView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/RootView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/ExploreScreens.kt, android/app/src/main/java/app/archivewatch/android/ui/screens/DiscoverScreens.kt
Views: view collection, FilteredGridView, CollectionGridView, CollectionGridScreen, FilteredGridScreen, PersonScreen
From: Browse > Collections > an item
For: watch from one set of films

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The posters | someone who chose the set | pick one film from it | most visits | |
| The filters | someone facing a long set | cut it down to what suits tonight | some visits | |
| The order, such as Popular | someone facing a long set | have the best ones come first | some visits | |
| Collections | someone who chose wrong | go back to the other sets | some visits | |

## Library

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/LibraryScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs, ArchiveWatch/ArchiveWatch/Views/FavoritesView.swift, ArchiveWatch/ArchiveWatch/iOS/LibraryView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/LibraryView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/LibraryScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvLibraryScreen.kt
Views: view library, LibraryScreen, LibraryView, TvLibraryScreen, FavoritesView
From: Library
For: return to films they kept

| Element | Who | Came to | How often | On | Owner |
| --- | --- | --- | --- | --- | --- |
| Continue Watching | someone who stopped partway | finish that film | most visits | | |
| Favorites | someone who saved a film | watch it now | many visits | | |
| Playlists | someone who made a list | spend an evening on films they lined up | some visits | | |
| History | someone who forgot a title | find the one they saw last month | some visits | | |
| Downloads | someone on a train | watch without a connection | some visits | iPhone, iPad, Mac | |
| Clips | someone who cut a scene out | post it somewhere | rarely | iPhone, iPad, Android | |
| Join a Room | someone invited by a friend | watch along with them | rarely | | |
| Preferences | someone bothered by what plays | change how the app behaves | rarely | web | |

## Playlist

Files: index.html, watch.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/Views/PlaylistViews.swift, ArchiveWatch/ArchiveWatch/iOS/PlaylistDetailView_iOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/DiscoverScreens.kt
Views: view playlist, PlaylistDetailView, PlaylistScreen
From: Library > an item
For: watch a list they made

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play | someone settling in | have them run one after another | most visits | |
| The posters | someone who wants one of them | watch only that one | many visits | |
| Shuffle | someone who knows the list by heart | not know what comes next | some visits | |
| Edit | someone whose taste moved on | take one out, or put one first | some visits | |
| The order, such as My Order | someone with a long list | have the oldest film come first | rarely | |
| Rename | someone who misspelled it | put the right words on top | rarely | |
| Share | someone who thought of a friend | send the list to them | rarely | |
| Delete | someone done with it | be rid of it | rarely | |

## Shared playlist

Files: index.html, watch.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/Views/SharedListView.swift, android/app/src/main/java/app/archivewatch/android/ui/tv/TvSharedListScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/screens/SharedListScreen.kt
Views: view list, SharedListView, SharedListScreen, TvSharedListScreen
From: open
For: see the films a friend sent

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play | someone a friend sent this to | watch what the friend chose | most visits | |
| The posters | someone unsure | see what is on it before starting | most visits | |
| Add to my library | someone who wants it next week too | not have to find the message again | some visits | |
| The message | someone whose link is broken | learn why nothing is listed | rarely | |

## Film not found

Files: index.html, watch.js, watch.css, tv.js, tv.css
Views: view details
From: open
For: reach a film that a link named

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Open it on archive.org | someone whose link names a film the app lacks | watch it at its source | rarely | |

## Feeds and integrations

Files: index.html, watch.js, watch.css, tv.js, tv.css
Views: view feeds
From: Feeds & Integrations
For: watch in another player

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Copy | someone with a player of their own | put the address into it | most visits | |
| Get a Player | someone without one | get a player that reads it | some visits | |

## Surprise

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/SurpriseScreen.brs, roku/components/ActionTile.brs, roku/components/Theme.brs, ArchiveWatch/ArchiveWatch/Views/SurpriseView.swift, ArchiveWatch/ArchiveWatch/iOS/SurpriseView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/Discover_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/DiscoverScreens.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvSurpriseScreen.kt
Views: view surprise, SurpriseScreen, SurpriseView, TvSurpriseScreen
From: Surprise
For: be handed something to watch

| Element | Who | Came to | How often | On | Owner |
| --- | --- | --- | --- | --- | --- |
| The posters | someone tired of choosing | take one of a few films | most visits | | |
| Re-roll | someone who likes none of them | get a different few | many visits | | |
| Party Play | a host with guests | have films run without choosing | some visits | web, Mac, TV | |
| Cartoon Mode | a parent cooking dinner | keep a small child happy for an hour | some visits | | |
| Cover Art Wall | someone with friends over | have something handsome to look at while people talk | rarely | TV | |
| Public Domain Day | someone curious about old films | learn why people talk about it every January | rarely | | |

Until step 4 of docs/DESIGN-PASS-2027-01.md is built, Roku, iPhone, iPad, Apple TV, and Mac have no posters and no Re-roll
here: each tile, such as Random Film, opens one film unseen.

## Suggest and curate

Files: curate/index.html, css/styles.css
Views: page curate
From: open
For: suggest a title for the catalog

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Suggest a Title | someone who found a good film | get it added | most visits | |
| What's New | the curator | look over what was uploaded lately | some visits | |
| Curator Tools | the curator | arrange the shelves | some visits | |

## What's new to curate

Files: curate/whats-new.html, js/whats-new.js, css/whats-new.css, css/styles.css
Views: page curate/whats-new.html
From: What's New
For: pick recent uploads worth adding

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The uploads, and Send to Picks | the curator | keep the good ones | most visits | |
| The collections | the curator | look at one kind at a time | most visits | |
| The time window | the curator back after a while | see further back | some visits | |

## Policies and help

Files: css/legal.css, privacy.html, terms.html, support.html, takedown.html, report.html, delete-account.html, roku-legacy/index.html
Views: page privacy.html, page terms.html, page support.html, page takedown.html, page report.html, page delete-account.html, page roku-legacy
From: open
For: read one policy, or get help

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The words | someone with one question | find the answer | most visits | |
| Home | someone who is done reading | get to the films | some visits | |

## Cast receiver

Files: cast/index.html
Views: page cast
From: open
For: show a film on the television a phone sent it to

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The film | someone who sent it from their phone | watch it on the big screen | most visits | |
| The credit | someone waiting for it to start | know it was received | most visits | |

## Cast to a TV

Files: ArchiveWatch/ArchiveWatch/iOS/CastSheet_iOS.swift
Views: CastSheet
From: Home > an item > Cast
For: send a film to the television

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The televisions found | someone on the couch with a phone | watch it on the big screen | most visits | |
| Done | someone who found none | go back to the film | some visits | |

## Android sheets

Files: android/app/src/main/java/app/archivewatch/android/ui/Sheet.kt, android/app/src/main/java/app/archivewatch/android/ui/FilterSheet.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvFocus.kt
Views: AppSheet, FilterSheet
From: Browse > Filters
For: narrow the films to a kind they want

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The filters, with the count of titles | someone in a mood | see only films like that | most visits | |

## Subtitles

Files: android/app/src/main/java/app/archivewatch/android/ui/screens/DetailScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/Sheet.kt, ArchiveWatch/ArchiveWatch/Views/GetSubtitlesView.swift
Views: GetSubtitlesSheet, GetSubtitlesView
From: an item > Subtitles
For: get subtitles for a film that has none

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Captions, such as Automatic | someone watching beside a sleeper | read along tonight | some visits | |
| Search, or how to connect an account | someone who cannot follow the sound | read what is said | rarely | |

## Android TV filters

Files: android/app/src/main/java/app/archivewatch/android/ui/tv/TvFilterPanel.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvFocus.kt
Views: TvFilterPanel
From: Browse > Filters
For: narrow the films with the remote

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The filters | someone in a mood, on the couch | see only films like that | most visits | |

## Choose Version

Files: watch.js, index.html, watch.css, tv.css, ArchiveWatch/ArchiveWatch/Views/VersionPickerView.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/DetailScreen.kt
Views: dialog versionmenu, dialog versionMenu in watch.js, VersionPickerView, VersionSheet
From: Browse > an item > Version
For: watch a better upload of the same film

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The versions | someone whose picture is blurred, or stops | see the same film look better | most visits | |
| Default Version | someone whose choice was worse | have it as it was | some visits | |

## Clip Studio

Files: android/app/src/main/java/app/archivewatch/android/ui/screens/ClipStudioScreen.kt, ArchiveWatch/ArchiveWatch/iOS/ClipStudioView_iOS.swift
Views: ClipStudioScreen, ClipStudioView
From: Browse > an item > Clip Studio
For: cut a short piece out of a film to post

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The timeline, with Set Start and Set End | someone who loved one moment | keep only that moment | every visit | |
| Create Clip | someone with the moment marked | have it ready to post | every visit | |
| Shape, such as 9:16 | someone posting to a phone app | have it fill a phone | many visits | |
| Caption | someone with a joke to add | put their own words on it | some visits | |

## Settings

Files: ArchiveWatch/ArchiveWatch/Views/SettingsView.swift, ArchiveWatch/ArchiveWatch/iOS/SettingsView_iOS.swift, ArchiveWatch/ArchiveWatch/macOS/SettingsView_macOS.swift, android/app/src/main/java/app/archivewatch/android/ui/screens/SettingsScreen.kt
Views: SettingsView, SettingsScreen
From: Settings
For: change how the app behaves

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| How films play, such as Autoplay next | someone startled by what came on after a film | stop it doing that | some visits | |
| Sign in | someone with a second device | see the same saved films on both | some visits | |
| What is shown, such as Classic TV | someone who never watches one sort of thing | stop seeing it | rarely | |
| Caption Diagnostics | someone whose captions never appear | send the maker something useful | rarely | |

## Catalog did not load

Files: ArchiveWatch/ArchiveWatch/ContentView.swift
Views: LoadErrorView
From: open
For: get to the films after something went wrong

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Try Again | someone whose films did not appear | have it look once more | most visits | |
