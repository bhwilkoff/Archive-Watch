# Promotion: Archive Watch

Follows the fleet's promotion strategy (December 17, 2026). This file holds the
owner's words, dated and quoted with their source, and facts agents may gather.
Agents never write or regenerate the first three sections. Drafts, if any, live
in `promo/drafts/`, with "DRAFT, not the owner's words" on the first line.

## Who it is for

Quoted from `README.md` (the line was last changed 2026-06-05, by `git log`):

> It is built for the curious viewer who would rather wander a well-stocked
> repertory cinema than doomscroll a recommendation feed.

Whether this is still how the owner would say it: for the owner to confirm or rewrite.

## One line

Quoted from `README.md` (tagline, last changed 2026-09-10):

> A cinematheque for the living room — the Internet Archive's public-domain
> moving-image collection, presented with the care of a great repertory house.

Other lines the owner wrote, kept for reference and not chosen: the App Store
subtitle `A public-domain cinematheque` (`docs/app-store-listing.md`, iOS
section, 2026-09-16), and the Roku store's `Thousands of public-domain films,
free and without an account` (`docs/roku-store-listing.md`, 2026-09-04).

**For the owner to write:** which one line stands for the app everywhere.

## Paragraph

Quoted from `README.md` (last changed 2026-06-05):

> **Archive Watch** turns the Internet Archive's vast public-domain library —
> feature films, classic TV, silent cinema, animation, newsreels, and vintage
> commercials — into a browsing and viewing experience with the dignity of a
> modern streaming service and none of its machinery. Around 32,000 titles,
> each enriched with posters, cast, synopses and genres from TMDb, Wikidata,
> Wikimedia Commons, TVmaze and the Library of Congress, so a 1920s silent
> looks as considered as anything released this year.
>
> It is **free**, with **no ads, no subscriptions, no account, and no tracking**.

Two facts in it are out of date: the title count (the Roku listing says about
27,000 and the README says about 32,000) and "no account", since sign-in for
sync now exists and is optional. **For the owner to write:** the paragraph as he
wants it told today.

## Channels and their rules

From the fleet strategy; none of these has been used yet unless it says so.

- **Search and store pages.** Search brought 10,677 clicks from 339,759
  impressions in 28 days (Pulse). Keep the `/item/` share pages growing.
  `docs/app-store-listing.md` was last updated September 16 and is stale.
  Apple featuring: [nominate](https://developer.apple.com/help/app-store-connect/manage-featuring-nominations/nominate-your-app-for-featuring/),
  two to three weeks ahead at least. Google Play: [featuring request](https://support.google.com/googleplay/android-developer/answer/12932541),
  14 days.
- **r/classicfilms.** One owner-written post on September 10 drew 44 comments
  and lifted Play listing clicks to 158 against 25 to 50 on a normal day. Read
  the sidebar rules first (Reddit could not be read in research; the rules are
  not recorded here). The owner writes and replies himself.
- **Public Domain Day, January 1, 2027.** Works from 1931 enter the US public
  domain ([Duke CSPD](https://cspd.law.duke.edu/publicdomainday/2027/),
  [Public Domain Review](https://publicdomainreview.org/features/entering-the-public-domain/2027/)).
  Name only what the Internet Archive holds and the vetting accepts. A draft
  exists, marked as one, in `docs/PUBLIC-DOMAIN-DAY-COPY.md`; it waits for the
  owner's words.
- **Bluesky and Mastodon**, from the owner's own accounts, by hand. The
  automated marquee posts to these two only (pull request "Pause automated
  Instagram, Threads, and YouTube posting", Decision 196).
- **Internet Archive community and classic-film people** on Bluesky and
  Mastodon; no rules researched.
- **Press, unverified as current:** Cord Cutters News takes tips through its
  [contact page](https://cordcuttersnews.com/contact-us/).
- Not used: no paid promotion, no asking for reviews or votes.

## Announced

| Date | Version | Where | Link |
|---|---|---|---|
| (none recorded yet) | | | |

Newest live versions at the time of writing (Pulse, December 17, 2026): Apple TV,
iPhone, and iPad 1.52.23; Mac 1.49.1 live with 1.52.23 waiting for review;
Google Play 1.52.23; Fire TV 1.42.6 live with a newer build in review; Roku
1.0.82. For the owner: each of these is either announced or "not announced, on
purpose".

## Launch kit: what exists and what is missing

| Piece | State |
|---|---|
| The owner's one line and paragraph | Quoted above; the owner has not yet chosen or refreshed them |
| Press page at `/press/` | Missing. A GitHub release, `brand-assets` (transparent icons and banners, September 12), is the only press material |
| Real screenshots in the repository | Missing. The Play assets live on the owner's Desktop (`docs/play-store-listing.md`); the repository holds only `assets/app-store/` (a 21:9 header, a search image, and a Méliès frame). `docs/store/tv_screenshots.sh` and `mac-screenshots.sh` regenerate some |
| Short video, 15 to 30 seconds of the app working | Missing. Only review demo recordings exist |
| Store listing text in the owner's words | App Store doc stale (September 16); Play and Roku docs exist |
| Support, privacy, and removal pages | In pull request "Public pages: support for every platform, privacy as the code behaves, one address"; waits on support@archivewatch.org receiving mail |
