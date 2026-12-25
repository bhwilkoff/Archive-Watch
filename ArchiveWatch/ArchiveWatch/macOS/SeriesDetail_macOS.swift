#if os(macOS)
import SwiftUI
import SwiftData

// TV drill-in (parity with iOS/tvOS): a series card routes here instead of the
// movie DetailView. The episode list lazy-loads from /series/{slug}.json via the
// shared SeriesStore (the card's archiveID IS the series slug). Each episode plays
// through the router's episode player, keeping its own resume position.
// docs/macOS-DESIGN.md §1 (parity face) — same verb, Mac-native idiom.

struct SeriesRef: Hashable { let card: Catalog.Item }

struct SeriesDetailView: View {
    let card: Catalog.Item
    @Environment(AppRouter.self) private var router
    @Environment(AppStore.self) private var store

    @State private var series: Series?
    @State private var loading = true
    @State private var selectedSeason: Int? = nil
    @State private var upNext: SeriesUpNext?
    @Environment(\.modelContext) private var ctx
    @Query private var favorites: [Favorite]
    /// Launch Services is asked once, not on every redraw.
    @State private var callsheetTitle = ""
    @State private var callsheetIcon = "person.text.rectangle"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
                } else if series == nil {
                    // Nothing came back, from the network or the cache:
                    // a failed fetch, not a show without episodes.
                    ContentUnavailableView {
                        Label("Couldn't load episodes", systemImage: "wifi.exclamationmark")
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                } else if shownEpisodes.isEmpty {
                    ContentUnavailableView(
                        "No episodes yet", systemImage: "tv",
                        description: Text("This series is in the catalog, but no playable episodes have been matched yet."))
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                } else {
                    if seasons.count > 1 { seasonPicker }
                    episodeList
                }
            }
            .padding(28)
        }
        .navigationTitle(series?.title ?? card.title)
        .task { await load() }
        .task {
            callsheetTitle = Callsheet.actionTitle
            callsheetIcon = Callsheet.actionIcon
        }
        .onAppear { if series != nil { upNext = SeriesUpNext.compute(for: series, in: ctx) } }
    }

    // Poster + metadata header, IDENTICAL to DetailView (movie/episode pages) so the poster shows
    // the same way everywhere: an aspect-FIT 2:3 poster in a fixed well — never a haphazard
    // wide-banner crop of a portrait poster (the old `backdrop` filled a 16:9 banner with the
    // 2:3 poster and clipped a random horizontal slice).
    private var header: some View {
        HStack(alignment: .top, spacing: 22) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                if let url = series?.posterURLParsed ?? card.posterURLParsed {
                    RemoteImage(url: url, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(width: 240, height: 360)

            VStack(alignment: .leading, spacing: 12) {
                Text(series?.title ?? card.title).font(.largeTitle.bold())
                if let meta = metaLine {
                    Text(meta).font(.title3).foregroundStyle(.secondary)
                }
                if let o = series?.overview ?? card.synopsis, !o.isEmpty {
                    Text(o).font(.body).foregroundStyle(.primary.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
                // §D13: a button never abbreviates. The full row when it
                // fits; otherwise Share and Callsheet fold into More ("Open in
                // C…" at a narrow window, measured 2026-09-28).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        primaryActions
                        shareButton
                        callsheetButton
                    }
                    HStack(spacing: 10) {
                        primaryActions
                        Menu {
                            shareButton
                            callsheetButton
                        } label: {
                            Label("More", systemImage: "ellipsis.circle")
                        }
                        .fixedSize()
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
    }

    private func load() async {
        // Series cards use "series:<slug>" as their archiveID, but the per-series
        // JSON lives at /series/<slug>.json. Prefer the clean seriesID; strip the
        // "series:" prefix as a fallback (matches the iOS/tvOS SeriesDetailView).
        let slug = card.seriesID ?? card.archiveID.replacingOccurrences(of: "series:", with: "")
        loading = true
        series = await SeriesStore.shared.load(seriesID: slug)
        loading = false
        upNext = SeriesUpNext.compute(for: series, in: ctx)
        if selectedSeason == nil { selectedSeason = series?.seasons.first?.seasonNumber }
    }

    /// One primary action that names the episode it plays, and Favorite
    /// beside it — every other platform's series page (tvOS-DESIGN §3.4b,
    /// iOS-DESIGN §3.5d; shared SeriesUpNext).
    @ViewBuilder private var primaryActions: some View {
        if let upNext, let series {
            Button { router.playEpisode(upNext.episode, in: series) } label: {
                Label(upNext.label, systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .fixedSize()
        }
        Button(action: toggleFavorite) {
            Label(isFavorite ? "Favorited" : "Favorite",
                  systemImage: isFavorite ? "heart.fill" : "heart")
        }
        .controlSize(.large)
        .fixedSize()
    }

    private var shareButton: some View {
        ShareLink(item: seriesShareURL) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .fixedSize()
    }

    @ViewBuilder private var callsheetButton: some View {
        if Callsheet.supports(card) {
            Button { Callsheet.open(Callsheet.url(for: card)) } label: {
                Label(callsheetTitle, systemImage: callsheetIcon)
            }
            .help("Cast & crew in Callsheet")
            .fixedSize()
        }
    }

    private var isFavorite: Bool { favorites.contains { $0.archiveID == card.archiveID } }
    private func toggleFavorite() {
        if let f = favorites.first(where: { $0.archiveID == card.archiveID }) {
            ctx.delete(f)
            ctx.insert(Tombstone(key: "fav:\(card.archiveID)"))
        } else {
            ctx.insert(Favorite(archiveID: card.archiveID))
        }
        try? ctx.save()
    }

    private var seriesSlug: String {
        card.seriesID ?? card.archiveID.replacingOccurrences(of: "series:", with: "")
    }
    private var seriesShareURL: URL {
        let slug = seriesSlug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? seriesSlug
        return URL(string: "https://archivewatch.org/series/\(slug)") ?? URL(string: "https://archivewatch.org")!
    }

    private var seasons: [Season] { series?.seasons ?? [] }

    private var shownEpisodes: [Episode] {
        if seasons.count <= 1 { return series?.flatEpisodes ?? [] }
        return seasons.first(where: { $0.seasonNumber == selectedSeason })?.episodes
            ?? series?.flatEpisodes ?? []
    }

    @ViewBuilder private var seasonPicker: some View {
        Menu {
            ForEach(seasons, id: \.displayTitle) { s in
                Button(s.displayTitle) { selectedSeason = s.seasonNumber }
            }
        } label: {
            // The menu draws its own indicator; a chevron in the label made two.
            Text(currentSeasonTitle).font(.headline)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.top, 4)
    }

    private var currentSeasonTitle: String {
        seasons.first(where: { $0.seasonNumber == selectedSeason })?.displayTitle
            ?? seasons.first?.displayTitle ?? "Episodes"
    }

    @ViewBuilder private var episodeList: some View {
        LazyVStack(spacing: 10) {
            ForEach(shownEpisodes) { ep in
                // Open the episode's OWN Detail (favorite / playlist / share / Creation Studio,
                // Decision 045) — like any film. Falls back to inline play if the episode item
                // isn't in the catalog DB yet.
                Button {
                    if let it = store.item(ep.archiveID) { router.openDetail(it) }
                    else { router.playEpisode(ep, in: series) }
                } label: { EpisodeRow(episode: ep) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if Callsheet.supports(card) {
                            Button {
                                Callsheet.open(Callsheet.episodeURL(
                                    seriesTitle: series?.title ?? card.title,
                                    season: ep.seasonNumber, episode: ep.episodeNumber))
                            } label: { Label(callsheetTitle, systemImage: callsheetIcon) }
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

private struct EpisodeRow: View {
    let episode: Episode
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Color.clear
                .frame(width: 124, height: 70)
                .overlay { Rectangle().fill(.quaternary) }
                .overlay { RemoteImage(url: episode.stillURLParsed, contentMode: .fill) }
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    Image(systemName: "play.circle.fill")
                        .font(.title2).foregroundStyle(.white.opacity(hovering ? 1 : 0.85))
                }
            VStack(alignment: .leading, spacing: 2) {
                if let n = episode.numberLabel {
                    Text(n).font(.caption).foregroundStyle(.secondary)
                }
                Text(episode.title).font(.headline).lineLimit(2)
                if let o = episode.overview, !o.isEmpty {
                    Text(o).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(hovering ? Color.primary.opacity(0.06) : .clear,
                    in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
#endif
