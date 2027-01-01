#if os(iOS)
import SwiftUI
import SwiftData

// A series card pushed from Browse → TV. The full episode list is lazy-loaded
// from /series/{slug}.json via the shared SeriesStore (the card's archiveID IS
// the series slug). Tapping an episode plays it via the episode initializer on
// PlayerView, so each episode keeps its own resume position.
struct SeriesRef: Hashable {
    let card: Catalog.Item
}

struct SeriesDetailView: View {
    let card: Catalog.Item
    @Environment(\.share) private var share
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Query private var favorites: [Favorite]
    @State private var upNext: SeriesUpNext?

    @State private var series: Series?
    @State private var loading = true
    @State private var selectedSeason: Int? = nil
    @State private var playingEpisode: Episode?
    @State private var clippingEpisode: Episode?   // Clip Studio on an individual episode (Decision 033)
    /// iOS-DESIGN §3.5b: a long overview opens at four lines, so the episodes
    /// are on the first screen.
    @State private var overviewExpanded = false

    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @State private var overviewTruncated = false

    private var artURL: URL? {
        series?.backdropURLParsed ?? card.backdropURLParsed
            ?? series?.posterURLParsed ?? card.posterURLParsed
    }

    /// Title, meta, Play + Favorite and the overview: one column, so the
    /// overview shares Play's edge (IPAD-DESIGN §3.1a).
    @ViewBuilder private var identityColumn: some View {
        Text(series?.title ?? card.title).font(.title.bold())
        if let meta = metaLine {
            Text(meta).font(.subheadline).foregroundStyle(.secondary)
        }
        // One primary action that names the episode it plays, and
        // Favorite beside it — the tvOS series page's pair
        // (tvOS-DESIGN §3.4b; iOS-DESIGN §3.5d).
        if let upNext {
            HStack(spacing: 10) {
                Button { playingEpisode = upNext.episode } label: {
                    Label(upNext.label, systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .primaryButton()
                Button(action: toggleFavorite) {
                    Label(isFavorited ? "Favorited" : "Favorite",
                          systemImage: isFavorited ? "heart.fill" : "heart")
                        .padding(.vertical, 6)
                }
                .secondaryButton()
            }
            .frame(maxWidth: 480, alignment: .leading)
        }
        if let o = series?.overview ?? card.synopsis, !o.isEmpty {
            // Four lines, then More — measured, as on Detail (§3.5b).
            Text(o).font(.body).foregroundStyle(.primary.opacity(0.9))
                .lineLimit(overviewExpanded ? nil : 4)
                .readsTruncation(of: Text(o).font(.body), into: $overviewTruncated)
            if overviewExpanded || overviewTruncated {
                Button(overviewExpanded ? "Less" : "More") {
                    withAnimation(.easeInOut(duration: 0.2)) { overviewExpanded.toggle() }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder private var stackedHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            // The art is a BACKGROUND of a sized clear frame: a fill-mode
            // image inside frame(maxWidth: .infinity) reports its cover size
            // and drags the column off both edges (DetailHero's trap).
            Color.clear
                .frame(maxWidth: .infinity).frame(height: hSize == .regular ? 380 : 220)
                .background { PosterImage(url: artURL) }
                .clipped()
            VStack(alignment: .leading, spacing: 12) { identityColumn }
                .frame(maxWidth: hSize == .regular ? 700 : .infinity, alignment: .leading)
                .padding(.horizontal)
        }
    }

    private func besideHeader(art: CGSize) -> some View {
        HStack(alignment: .top, spacing: 28) {
            Color.clear
                .frame(width: art.width, height: art.height)
                .background { PosterImage(url: artURL) }
                .clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 12) { identityColumn }
                .frame(minWidth: 340, idealWidth: 360, maxWidth: 520, alignment: .leading)   // ideal: what ViewThatFits measures
            Spacer(minLength: 0)
        }
        .padding([.horizontal, .top])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // IPAD-DESIGN §3.1: artwork leading, identity beside it, as on
                // Detail — the full-width 220pt strip cropped a 16:9 backdrop
                // to ~4.75:1 on a 12.9-inch screen.
                if hSize == .regular {
                    ViewThatFits(in: .horizontal) {
                        besideHeader(art: CGSize(width: 460, height: 259))
                        stackedHeader
                    }
                } else if vSize == .compact {
                    // iOS-DESIGN §2.8: a phone on its side has no room for
                    // the art above Play.
                    besideHeader(art: CGSize(width: 300, height: 169))
                } else {
                    stackedHeader
                }

                VStack(alignment: .leading, spacing: 12) {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
                    } else if series == nil {
                        // Nothing came back, from the network or the cache:
                        // a failed fetch, not a show without episodes.
                        ContentUnavailableView {
                            Label("Couldn't load episodes", systemImage: "wifi.exclamationmark")
                        } actions: {
                            Button("Try Again") { Task { await load() } }
                                .secondaryButton()
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                    } else if shownEpisodes.isEmpty {
                        ContentUnavailableView("No episodes yet", systemImage: "tv",
                            description: Text("This series is in the catalog, but no playable episodes have been matched yet."))
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                    } else {
                        seasonPicker
                        episodeList
                    }
                }
                // Ends at the identity column's edge: artwork 460 + 28 + 520.
                .frame(maxWidth: hSize == .regular ? 1008 : .infinity, alignment: .leading)
                .padding(.horizontal)
            }
        }
        .navigationTitle(series?.title ?? card.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { Callsheet.open(Callsheet.url(for: card)) } label: {
                        Label(Callsheet.actionTitle, systemImage: Callsheet.actionIcon)
                    }
                    Button { share(shareURL) } label: {
                        Label("Share link…", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Label("Share and more", systemImage: "square.and.arrow.up")
                }
            }
        }
        .fullScreenCover(item: $playingEpisode) { ep in
            EpisodePlayerContainer(start: ep, in: series)
        }
        .onChange(of: playingEpisode) { _, now in
            if now == nil { upNext = SeriesUpNext.compute(for: series, in: modelContext) }
        }
        .sheet(item: $clippingEpisode) { ep in
            ClipStudioView(source: ep.clipSource)
        }
        .task { await load() }
        .onAppear { router.pageAppeared() }
    }

    private func load() async {
        loading = true
        // Series cards use "series:<slug>" as their archiveID, but the per-series
        // JSON lives at /series/<slug>.json. Use the clean seriesID; strip the
        // "series:" prefix as a fallback (matches the tvOS SeriesDetailView).
        let slug = card.seriesID ?? card.archiveID.replacingOccurrences(of: "series:", with: "")
        series = await SeriesStore.shared.load(seriesID: slug)
        loading = false
        upNext = SeriesUpNext.compute(for: series, in: modelContext)
        if selectedSeason == nil { selectedSeason = series?.seasons.first?.seasonNumber }
    }

    private var isFavorited: Bool { favorites.contains { $0.archiveID == card.archiveID } }
    private func toggleFavorite() {
        if let f = favorites.first(where: { $0.archiveID == card.archiveID }) {
            modelContext.delete(f)
            // A tombstone, or the next pull brings the favorite back.
            SyncNudge.recordDeletion("fav:\(card.archiveID)", in: modelContext)
        } else {
            modelContext.insert(Favorite(archiveID: card.archiveID))
            try? modelContext.save()
            SyncNudge.nudge(modelContext)
        }
    }

    /// The series page on archivewatch.org (slugs can be non-ASCII — encode).
    private var shareURL: URL {
        let slug = card.seriesID ?? card.archiveID.replacingOccurrences(of: "series:", with: "")
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return URL(string: "https://archivewatch.org/series/\(encoded)")
            ?? URL(string: "https://archivewatch.org")!
    }

    private var seasons: [Season] { series?.seasons ?? [] }

    private var shownEpisodes: [Episode] {
        if seasons.count <= 1 { return series?.flatEpisodes ?? [] }
        return seasons.first(where: { $0.seasonNumber == selectedSeason })?.episodes
            ?? series?.flatEpisodes ?? []
    }

    @ViewBuilder private var seasonPicker: some View {
        if seasons.count > 1 {
            Menu {
                ForEach(seasons, id: \.displayTitle) { s in
                    Button(s.displayTitle) { selectedSeason = s.seasonNumber }
                }
            } label: {
                Label(currentSeasonTitle, systemImage: "chevron.down").font(.headline)
            }
            .padding(.top, 4)
        }
    }

    private var currentSeasonTitle: String {
        seasons.first(where: { $0.seasonNumber == selectedSeason })?.displayTitle
            ?? seasons.first?.displayTitle ?? "Episodes"
    }

    @ViewBuilder private var episodeList: some View {
        LazyVStack(spacing: 12) {
            ForEach(shownEpisodes) { ep in
                // Open the episode's OWN Detail (favorite / playlist / share / Clip Studio,
                // Decision 045) — like any film. Falls back to inline play if the episode item
                // isn't in the catalog DB yet.
                Button {
                    if let it = store.item(ep.archiveID) { router.push(it) }
                    else { playingEpisode = ep }
                } label: { EpisodeRow(episode: ep) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        // Create a clip/GIF from THIS episode (rights-gated: episode has video).
                        if ep.isClippable {
                            Button { clippingEpisode = ep } label: {
                                Label("Create a Clip", systemImage: "scissors")
                            }
                        }
                        Button {
                            Callsheet.open(Callsheet.episodeURL(
                                seriesTitle: series?.title ?? card.title,
                                season: ep.seasonNumber, episode: ep.episodeNumber))
                        } label: {
                            Label(Callsheet.actionTitle, systemImage: Callsheet.actionIcon)
                        }
                    }
            }
        }
    }

    private var metaLine: String? {
        let yr: String? = {
            guard let s = series?.yearStart ?? card.year else { return nil }
            if let e = series?.yearEnd { return "\(s)–\(e)" }
            return String(s)
        }()
        let eps = (series?.episodesCount ?? card.episodesCount).map { "\($0) episodes" }
        let line = [yr, eps, card.ratingLine].compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
}

// Hosts the player with manual prev/next episode controls (PARITY §3 "prev/next
// episode in player"). AVPlayerViewController on iOS has no custom-transport API,
// so the chevrons live in a small overlay capsule; switching recreates the player
// via .id, and each episode keeps its own resume position. Auto-advance (binge)
// reports back through onAdvance so the chevrons stay anchored to what's playing.
struct EpisodePlayerContainer: View {
    let series: Series?
    /// Where the FIRST episode starts (a scene from its Detail), and the
    /// caption type chosen there; a chevron or a binge advance starts fresh.
    var startAt: TimeInterval? = nil
    var captionChoice: CaptionPlaybackChoice? = nil
    var onUnplayable: ((String) -> Void)? = nil
    @State private var episode: Episode
    @State private var firstID: String
    @State private var handle = PlayerHandle()
    @State private var chrome = PlayerChromeTimer()

    init(start: Episode, in series: Series?, startAt: TimeInterval? = nil,
         captionChoice: CaptionPlaybackChoice? = nil,
         onUnplayable: ((String) -> Void)? = nil) {
        self.series = series
        self.startAt = startAt
        self.captionChoice = captionChoice
        self.onUnplayable = onUnplayable
        _episode = State(initialValue: start)
        _firstID = State(initialValue: start.archiveID)
    }

    private var prev: Episode? { series?.episode(before: episode) }
    private var next: Episode? { series?.episode(after: episode) }

    var body: some View {
        let isFirst = episode.archiveID == firstID
        // The film reaches the edges; its controls stay inside the safe area,
        // or the notch cuts them in half (§8.5).
        ZStack(alignment: .topTrailing) {
            PlayerView(episode: episode, in: series,
                       startAt: isFirst ? startAt : nil,
                       captionChoice: isFirst ? captionChoice : nil,
                       onUnplayable: onUnplayable) { advancedID in
                if let e = series?.flatEpisodes.first(where: { $0.archiveID == advancedID }) {
                    firstID = ""
                    episode = e
                }
            }
            .controlled(by: handle)
            .onTapVideo { chrome.toggle() }
            .id(episode.archiveID)
            .ignoresSafeArea()
            PlayerChrome(timer: chrome) {
                HStack(spacing: 10) {
                    CaptionChoiceCapsule(handle: handle)
                    if series != nil, prev != nil || next != nil {
                        HStack(spacing: 4) {
                            Button { step(to: prev) } label: {
                                Image(systemName: "backward.end.fill").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                            }
                            .disabled(prev == nil)
                            .accessibilityLabel("Previous")
                            if let n = episode.numberLabel {
                                Text(n).font(.caption.weight(.semibold)).foregroundStyle(.white)
                            }
                            Button { step(to: next) } label: {
                                Image(systemName: "forward.end.fill").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                            }
                            .disabled(next == nil)
                            .accessibilityLabel("Next")
                        }
                        .font(.body)
                        .tint(.white)
                        .padding(.horizontal, 6)
                        .background(.black.opacity(0.45), in: .capsule)
                    }
                }
            }
        }
    }

    private func step(to target: Episode?) {
        guard let target else { return }
        firstID = ""
        episode = target
        chrome.show()
    }
}

private struct EpisodeRow: View {
    let episode: Episode
    var body: some View {
        HStack(spacing: 12) {
            PosterImage(url: episode.stillURLParsed)
                .frame(width: 124, height: 70).clipShape(.rect(cornerRadius: 8))
                .overlay(Image(systemName: "play.circle.fill")
                    .font(.title2).foregroundStyle(.white.opacity(0.9)))
            VStack(alignment: .leading, spacing: 2) {
                if let n = episode.numberLabel {
                    Text(n).font(.caption).foregroundStyle(.secondary)
                }
                Text(episode.title).font(.subheadline).fontWeight(.medium).lineLimit(2)
                if let o = episode.overview, !o.isEmpty {
                    Text(o).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

#endif
