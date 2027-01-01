# What each screen is for

One section for each screen, written before the screen is built or changed: who uses each thing, what they came to
do, and how often. The columns are explained in the template's `docs/templates/SCREENS-template.md`. Started
2026-12-30 with the first design audit of the web pictures; a screen with no section has not been reviewed.

## Home

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/HomeScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs
Views: view home, HomeScreen
From: open
For: find a film for tonight

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The lead film | someone with an evening free | be shown one good film | most visits | |
| The shelves | someone who likes to look around | see what else is here | most visits | |
| Browse by Category | someone in a mood | see films of one kind | many visits | |

## Film

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/DetailScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs
Views: view item, DetailScreen
From: Home > an item
For: decide on a film and watch it

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play | someone who chose it | watch it | most visits | |
| The facts and synopsis | someone unsure | know what kind of film it is | most visits | |
| Favorite, and Playlist | someone without time now | keep it for another evening | many visits | |
| Share | someone who thought of a friend | send it to them | some visits | |
| Version | someone whose copy looks bad | watch a better copy | rarely | |

## Find a title

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/SearchScreen.brs, roku/components/GridTile.brs, roku/components/Theme.brs
Views: view search, SearchScreen
From: Search
For: find a film they have in mind

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The field | someone with a name in mind | find that film or actor | most visits | |
| Or browse | someone with only a kind or a decade in mind | see films like that | many visits | |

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

Files: index.html, watch.js, watch.css, tv.css, tv.js, ArchiveWatch/ArchiveWatch/iOS/ChannelsView_iOS.swift
Views: view channels, dialog arrangeDialog, ChannelsView
From: Channels
For: put something on without choosing, like television

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| What is on now | someone who wants company | watch whatever is playing | most visits | |
| Later today | someone planning | see what comes after | some visits | |
| Create Channel | someone with a taste | have a station of only what they like | rarely | |
| Try Again | someone whose guide is old | get today instead of last week | rarely | |

## Watch Together

Files: index.html, watch.js, js/together.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/iOS/JoinRoomSheet_iOS.swift
Views: view together, JoinRoomSheet_iOS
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

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/BrowseScreen.brs, roku/components/GridTile.brs, roku/components/Theme.brs
Views: view browse, BrowseScreen
From: Browse
For: look through everything the app holds

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The posters | someone with no title in mind | find something that catches their eye | most visits | |
| The filters | someone with a taste in mind | see only one kind or one decade | many visits | |
| Collections | someone who wants a chosen set | see films that belong together | some visits | |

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

Files: index.html, watch.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/iOS/DiscoverSections_iOS.swift
Views: view collection, FilteredGridView
From: Browse > Collections > an item
For: watch from one set of films

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The posters | someone who chose the set | pick one film from it | most visits | |
| The filters | someone facing a long set | narrow it by kind or decade | some visits | |
| Collections | someone who chose wrong | go back to the other sets | some visits | |

## Library

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/LibraryScreen.brs, roku/components/PosterTile.brs, roku/components/Theme.brs
Views: view library, view playlist, LibraryScreen
From: Library
For: return to films they kept

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Continue Watching | someone who stopped partway | finish that film | most visits | |
| Favorites | someone who saved a film | watch it now | many visits | |
| Playlists | someone who made a list | play it | some visits | |
| Join a Room | someone invited by a friend | watch along with them | rarely | |
| Preferences | someone bothered by what plays | change how the app behaves | rarely | |

## Shared playlist

Files: index.html, watch.js, watch.css, tv.js, tv.css, ArchiveWatch/ArchiveWatch/Views/SharedListView.swift, android/app/src/main/java/app/archivewatch/android/ui/tv/TvSharedListScreen.kt
Views: view list, SharedListView, TvSharedListScreen
From: open
For: see the films a friend sent

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The message | someone whose link is broken | learn why nothing is listed | rarely | |

## Add to a playlist

Files: ArchiveWatch/ArchiveWatch/iOS/AddToPlaylistSheet_iOS.swift
Views: AddToPlaylistSheet
From: Film > Add to Playlist
For: put this film on a list of their own

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Your playlists, with a tick | someone who keeps lists | add or take off this film | most visits | |
| New playlist | someone starting a list | name it and add this film | some visits | |

## Keep on this device

Files: ArchiveWatch/ArchiveWatch/iOS/DownloadSheet_iOS.swift
Views: DownloadSheet
From: Film > Download
For: watch this film later without a connection

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The versions, with their sizes | someone about to travel | download one that fits | most visits | |
| Free space | someone short of room | see whether it fits | some visits | |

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

Files: index.html, watch.js, watch.css, tv.js, tv.css, roku/components/SurpriseScreen.brs, roku/components/ActionTile.brs, roku/components/Theme.brs
Views: view surprise, SurpriseScreen
From: Surprise
For: be handed something to watch

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The posters | someone tired of choosing | take one of a few films | most visits | |
| Re-roll | someone who likes none of them | get a different few | many visits | |
| Party Play | a host with guests | have films run without choosing | some visits | |
| Cartoon Mode | a parent filling an evening | put cartoons on | some visits | |
| Public Domain Day | someone curious about old films | see what became free this year | rarely | |

On Roku there are no posters and no Re-roll: each button, such as Random Film, opens one film.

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

Files: android/app/src/main/java/app/archivewatch/android/ui/screens/DetailScreen.kt, android/app/src/main/java/app/archivewatch/android/ui/Sheet.kt
Views: GetSubtitlesSheet
From: an item > Subtitles
For: get subtitles for a film that has none

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Search, or how to connect an account | someone who cannot follow the sound | read what is said | rarely | |

## Android TV filters

Files: android/app/src/main/java/app/archivewatch/android/ui/tv/TvFilterPanel.kt, android/app/src/main/java/app/archivewatch/android/ui/tv/TvFocus.kt
Views: TvFilterPanel
From: Browse > Filters
For: narrow the films with the remote

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The filters | someone in a mood, on the couch | see only films like that | most visits | |

## Caption Diagnostics

Files: ArchiveWatch/ArchiveWatch/Views/CaptionDiagnosticsView.swift
Views: CaptionDiagnosticsView
From: Settings > Caption Diagnostics
For: find out why a film has no subtitles on this device

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The log | someone whose captions never appear | read what this device can do | rarely | |
| Run Caption Test, and Done | the same person | try it, then leave | rarely | |
