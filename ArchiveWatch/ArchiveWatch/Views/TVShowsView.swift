#if os(tvOS)
import SwiftUI

// Dedicated TV Shows browser — one grid cell per series card, tap
// pushes SeriesDetailView. Separate tab from Browse (which is
// film-focused) so TV content doesn't get lost among 25k films.
//
// Series are fronted by their TMDb poster when we have one and
// Archive's thumbnail otherwise, same art cascade as films. Filter
// chips let the user narrow to a decade or genre.
//
// Backed by AppStore.seriesCards — the precomputed list of items
// with contentType == "tv-series". That list is built once on
// catalog assignment and is O(1) to read here.

struct TVShowsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    @State private var facets = CatalogFacets()
    @State private var filtersShown = false
    @FocusState private var filterButtonFocused: Bool
    @State private var sort = BrowseSort.remembered(for: SortMemory.tv)
    @State private var shuffleSeed = 0
    @State private var items: [Catalog.Item] = []
    @State private var specialsCount = 0
    @FocusState private var focusedArchiveID: String?

    /// §5.6: the grid fills the width between the margins.
    private var cols: [GridItem] {
        filtersShown ? Array(repeating: GridItem(.fixed(240), spacing: 66), count: 4)
                     : Array(repeating: GridItem(.fixed(240), spacing: 32), count: 6)
    }

    private func shows(_ f: CatalogFacets) -> [Catalog.Item] {
        store.dbSeriesCards().filter { it in
            if let d = f.decade, it.decade != d { return false }
            if let g = f.genre, !it.genres.contains(g) { return false }
            return true
        }
    }

    /// The few hundred series cards are already in memory, so their filter
    /// lists are counted here, by the same rule as `CatalogDB.facetOptions`.
    private func options(_ facet: CatalogFacet) -> [FacetOption] {
        var rest = facets
        rest[facet] = nil
        var counts: [String: Int] = [:]
        for show in shows(rest) {
            let values = facet == .genre ? Array(Set(show.genres)) : show.decade.map { [String($0)] } ?? []
            for value in values { counts[value, default: 0] += 1 }
        }
        let all = counts.map { FacetOption(value: $0.key, count: $0.value) }
        return facet == .decade ? all.sorted { $0.value < $1.value }
                                : all.sorted { ($1.count, $0.value) < ($0.count, $1.value) }
    }

    private func computeItems() -> [Catalog.Item] {
        let pool = shows(facets)
        switch sort {
        case .popular:
            // The query's own order: demoted shows last, designed art first,
            // then episode depth. Re-sorting here dropped the first two terms.
            return pool
        case .rating:
            // Rated shows lead by the pipeline's rank (Decision 171); the rest
            // keep their episode-depth order behind them.
            return pool.sorted { a, b in
                Catalog.Item.ratedBefore(a, b) ?? ((a.episodesCount ?? 0) > (b.episodesCount ?? 0))
            }
        case .alphabetical:
            return pool.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .reverseAlphabetical:
            return pool.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedDescending }
        case .newest:
            return pool.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        case .oldest:
            return pool.sorted { ($0.year ?? 9999) < ($1.year ?? 9999) }
        case .random:
            var rng = SplitMix(seed: UInt64(shuffleSeed))
            var copy = pool
            copy.shuffle(using: &rng)
            return copy
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            if filtersShown {
                FilterPanel(facets: [.genre, .decade], options: options,
                            selection: $facets, close: closeFilters)
                    .padding(.top, 24)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            grid
        }
        .padding(.horizontal, 80)
        .background(Color.black.ignoresSafeArea())
        // The films, not the header, are where the remote lands (§6.2). Asked
        // of the system rather than claimed on a timer: the sidebar hands focus
        // over after this view has appeared, and took back every early claim.
        .defaultFocus($focusedArchiveID, items.first?.archiveID, priority: .userInitiated)
    }

    private func closeFilters() {
        withAnimation(Motion.chrome) { filtersShown = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            filterButtonFocused = true
        }
    }

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 36) {
                header
                    .padding(.top, 24)
                    // Reach Sort by pressing Up from any grid cell, not just the
                    // rightmost column (tvOS focus section).
                    .focusSection()

                if items.isEmpty {
                    EmptyState(offersFilters: !facets.isEmpty)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                } else {
                    LazyVGrid(columns: cols, alignment: .leading, spacing: 44) {
                        ForEach(items) { item in
                            SeriesCardTile(item: item) {
                                router.push(item)
                            }
                            .focused($focusedArchiveID, equals: item.archiveID)
                        }
                    }
                    .padding(.bottom, 80)
                }
            }
        }
        .scrollClipDisabled()
        .task {
            items = computeItems()
            specialsCount = store.dbTVSpecialsCount()
        }
        .onChange(of: facets) { _, _ in items = computeItems() }
        .onChange(of: sort) { _, _ in sort.remember(for: SortMemory.tv); items = computeItems() }
        .onChange(of: shuffleSeed) { _, _ in items = computeItems() }
        .onChange(of: store.dbGeneration) { _, _ in
            items = computeItems()
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TV Shows")
                    .scaledFont(54, weight: .heavy, design: .serif)  // #6: match every other page
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text((["\(items.count) series"] + facets.summary).joined(separator: " · "))
                    .scaledFont(TVType.meta)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 20)
            FilterButton(count: facets.summary.count, isOpen: filtersShown) {
                if filtersShown { closeFilters() }
                else { withAnimation(Motion.chrome) { filtersShown = true } }
            }
            .focused($filterButtonFocused)
            // Standalone TV specials/episodes not folded into a series live here,
            // OUT of Movies (owner directive 2026-06-18). Shown only when present.
            // A push to another grid, so it gives way to the open panel.
            if specialsCount > 0, !filtersShown {
                Button {
                    router.tvShowsPath.append(BrowseFilter(category: "tv-special"))
                } label: {
                    Label("TV Specials", systemImage: "tv")
                }
                .buttonStyle(BarButtonStyle())
                .focusEffectDisabled()
            }
            SortPicker(sort: $sort, shuffle: { shuffleSeed &+= 1 })
        }
    }
}

// MARK: - SeriesCardTile

struct SeriesCardTile: View {
    let item: Catalog.Item
    let action: () -> Void

    @FocusState private var isFocused: Bool

    private let cardWidth: CGFloat  = 240
    private let cardHeight: CGFloat = 360   // 2:3 poster

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: action) {
                posterArt
            }
            .buttonStyle(.card)
            .focused($isFocused)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .scaledFont(20, weight: .semibold)
                    .foregroundStyle(.white)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 8) {
                    if let yearLabel = seriesYearLabel {
                        Text(yearLabel)
                    }
                    if let n = item.episodesCount, n > 0 {
                        Text("·")
                        Text("\(n) episode\(n == 1 ? "" : "s")")
                    }
                }
                .scaledFont(17, weight: .regular)
                .foregroundStyle(.white.opacity(0.55))
            }
            .frame(width: cardWidth, alignment: .leading)
            .opacity(isFocused ? 1.0 : 0.85)
            .animation(Motion.focus, value: isFocused)
        }
    }

    private var seriesYearLabel: String? {
        switch (item.year, item.yearEnd) {
        case let (s?, e?) where s == e: return String(s)
        case let (s?, e?): return "\(s)–\(e)"
        case let (s?, _): return String(s)
        default: return nil
        }
    }

    @ViewBuilder
    private var posterArt: some View {
        if let url = item.posterURLParsed {
            RemoteImage(
                url: url,
                targetSize: CGSize(width: cardWidth * 2, height: cardHeight * 2),
                contentMode: .fill,
                placeholder: Color(white: 0.08),
            )
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(white: 0.08))
                .frame(width: cardWidth, height: cardHeight)
                .overlay(
                    Image(systemName: "tv")
                        .font(.system(size: 54))
                        .foregroundStyle(.white.opacity(0.25))
                )
        }
    }
}

#endif
