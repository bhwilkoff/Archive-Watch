# What each screen is for

One section for each screen, written before the screen is built or changed: who uses each thing, what they came to
do, and how often. The columns are explained in the template's `docs/templates/SCREENS-template.md`. Started
2026-12-30 with the first design audit of the web pictures; a screen with no section has not been reviewed.

## Home

Files: index.html, watch.js, watch.css, tv.js, tv.css
Views: view home
From: open
For: find a film for tonight

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The lead film | someone with an evening free | be shown one good film | most visits | |
| The shelves | someone who likes to look around | see what else is here | most visits | |
| Browse by Category | someone in a mood | see films of one kind | many visits | |

## Film

Files: index.html, watch.js, watch.css, tv.js, tv.css
Views: view item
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

Files: index.html, watch.js, watch.css, tv.js, tv.css
Views: view search
From: Search
For: find a film they have in mind

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| The field | someone with a name in mind | find that film or actor | most visits | |
| Or browse | someone with only a kind or a decade in mind | see films like that | many visits | |

## Series

Files: index.html, watch.js, watch.css, tv.css, tv.js
Views: view series
From: Browse > TV Shows > an item
For: pick an episode of an old show

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| Play | someone starting, or carrying on | watch the next one | most visits | |
| The seasons, and the episodes | someone who knows which one | find that episode | many visits | |
| Share | someone who thought of a friend | send the show to them | rarely | |

## Channels

Files: index.html, watch.js, watch.css, tv.css, tv.js
Views: view channels
From: Channels
For: put something on without choosing, like television

| Element | Who | Came to | How often | Owner |
| --- | --- | --- | --- | --- |
| What is on now | someone who wants company | watch whatever is playing | most visits | |
| Later today | someone planning | see what comes after | some visits | |
| Create Channel | someone with a taste | have a station of only what they like | rarely | |
| Try Again | someone whose guide is old | get today instead of last week | rarely | |

## Watch Together

Files: index.html, watch.js, js/together.js, watch.css, tv.js, tv.css
Views: view together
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
