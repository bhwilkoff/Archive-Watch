#if os(tvOS)
import SwiftUI

// Browse: grid + facet chips + sort control. The density view.
// UHF's cue: dense grid with strong focus affordance. Channels' cue:
// focus reveals rich metadata in-situ (earmarked; not yet).

struct BrowseFilter: Hashable, Sendable {
    var category: String? = nil
    var decade: Int? = nil
    var runtime: RuntimeBand? = nil   // how long the film runs (Orphaned Films research)
    var genre: String? = nil
    var collection: String? = nil
    var person: String? = nil   // #4: films featuring this cast member / director
    var personID: Int? = nil    // TMDb's id, where the credit carries one: names are shared
    var keyword: String? = nil  // Decision 046: thematic keyword facet
    var studio: String? = nil   // Decision 046: production-company facet

    /// The part of the filter the catalog query and the filter panel share.
    var facets: CatalogFacets {
        get { CatalogFacets(contentType: category, genre: genre, decade: decade,
                            runtime: runtime, keyword: keyword, studio: studio) }
        set {
            (category, genre, decade) = (newValue.contentType, newValue.genre, newValue.decade)
            (runtime, keyword, studio) = (newValue.runtime, newValue.keyword, newValue.studio)
        }
    }

    var isEmpty: Bool {
        category == nil && decade == nil && runtime == nil && genre == nil && collection == nil
            && person == nil && keyword == nil && studio == nil
    }
}

enum BrowseSort: String, CaseIterable, Identifiable {
    case popular      = "Popular"
    case rating       = "Top Rated"
    case alphabetical = "A–Z"
    case reverseAlphabetical = "Z–A"
    case newest       = "Newest"
    case oldest       = "Oldest"
    case random       = "Random"
    var id: String { rawValue }

    /// The viewer's last choice for a kind of grid (SortMemory's keys; the
    /// television default is A–Z). Random is never remembered: a shuffle is
    /// a request for this visit, not a preference.
    static func remembered(for surface: String) -> BrowseSort {
        UserDefaults.standard.string(forKey: SortMemory.key(surface)).flatMap(BrowseSort.init(rawValue:))
            ?? (SortMemory.defaultSort(for: surface) == .alphabetical ? .alphabetical : .popular)
    }

    func remember(for surface: String) {
        guard self != .random else { return }
        UserDefaults.standard.set(rawValue, forKey: SortMemory.key(surface))
    }
}

extension BrowseFilter {
    /// The kind of grid this filter makes, for SortMemory.
    var sortSurface: String {
        if category == "tv-series" || category == "tv-special" { return SortMemory.tv }
        if collection != nil { return SortMemory.collection }
        return isEmpty ? SortMemory.browse : SortMemory.category
    }
}

struct BrowseView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var filter = BrowseFilter()
    @State private var sort: BrowseSort = .popular
    @State private var shuffleSeed = 0
    @State private var filtersShown = false
    // Memoized filtered/sorted items. Recomputed ONLY when filter,
    // sort, shuffleSeed, or catalog identity changes — NOT on every
    // body render. The old computed-property pattern re-filtered
    // 31,783 items on focus changes and locked the UI solid.
    @State private var items: [Catalog.Item] = []
    // Real catalog total for the current filter (shown in the header even though
    // only a page is loaded). Pagination appends pages as you scroll (#infinite).
    @State private var totalCount = 0
    @State private var loadingMore = false
    /// Bumped by every reload, so a page fetched for an older filter or sort
    /// is dropped instead of appended.
    @State private var queryGeneration = 0
    private let pageSize = 300
    @FocusState private var focusedArchiveID: String?
    @FocusState private var filterButtonFocused: Bool
    // True when the view was pushed with a specific filter (from a
    // collection tile, category tile, or decade tile). In that context
    // the user has already narrowed the catalog deliberately — showing
    // the Filters button + chip bar is redundant UI noise, so we hide
    // both entirely. They can still sort.
    private let isPreFiltered: Bool

    init(filter: BrowseFilter = BrowseFilter()) {
        _filter = State(initialValue: filter)
        _sort = State(initialValue: BrowseSort.remembered(for: filter.sortSurface))
        _filtersShown = State(initialValue: false)
        self.isPreFiltered = !filter.isEmpty
    }

    // Cap for the non-paginable cases (collection / person / random) — those are
    // post-filtered / FTS / shuffled, so they fetch a single capped set. The
    // paginable cases (All Titles / type / decade / genre) load page-by-page.
    private static let filteredGridCap = 2000

    private var dbSort: CatalogDB.Sort {
        switch sort {
        case .popular, .random: return .popular
        case .rating:           return .rating
        case .alphabetical:     return .alphabetical
        case .reverseAlphabetical: return .reverseAlphabetical
        case .newest:           return .newest
        case .oldest:           return .oldest
        }
    }

    /// Every facet is in the query, so any combination pages. A collection or
    /// a person is its own query and a shuffle has no pages: those are one
    /// capped fetch.
    private var paginable: Bool {
        filter.collection == nil && filter.person == nil && sort != .random
    }

    /// Load the first page (or the whole capped set for non-paginable filters)
    /// plus the REAL total for the header — so the page shows "36,944 titles"
    /// even though only a page is in memory.
    /// `keepPosition` (a catalog swap under the same query) refetches as many
    /// rows as are already loaded, so the focused tile is still there.
    private func reload(keepPosition: Bool = false) {
        queryGeneration &+= 1
        loadingMore = false
        if paginable {
            let limit = Showcase.isOn ? 2000 : (keepPosition ? max(pageSize, items.count) : pageSize)
            items = store.dbBrowse(filter.facets, sort: dbSort, limit: limit)
            if Showcase.isOn { items = Showcase.ranked(items) }
            totalCount = store.dbBrowseCount(filter.facets)
        } else {
            items = computeItems()
            totalCount = items.count
        }
    }

    /// Append the next page as the user scrolls toward the end (#infinite scroll).
    /// The SQLite read runs on main (fast, single-connection-safe); the heavy
    /// JSON decode runs off-main so fast scrolling doesn't hitch.
    private func loadMore() {
        guard paginable, !Showcase.isOn, !loadingMore, items.count < totalCount else { return }
        loadingMore = true
        let generation = queryGeneration
        let jsons = store.dbBrowsePageJSON(filter.facets, sort: dbSort,
                                           limit: pageSize, offset: items.count)
        Task { @MainActor in
            let decoded = await Task.detached { CatalogDB.decodeItems(jsons) }.value
            guard generation == queryGeneration else { return }
            let have = Set(items.map(\.archiveID))
            items.append(contentsOf: decoded.filter { have.contains($0.archiveID) == false })
            loadingMore = false
        }
    }

    /// Single capped fetch for the non-paginable cases (collection / person /
    /// random). Those queries come back popular-first, so
    /// the chosen sort is applied in memory (`CatalogDB.ordered`).
    private func computeItems() -> [Catalog.Item] {
        var page: [Catalog.Item]
        if let p = filter.person {            // #4: the FTS names index
            page = store.dbByPerson(p, id: filter.personID)
        } else if let c = filter.collection {
            // The collection's own membership table, not a filter over the
            // first 2,000 popular titles (which left most collections empty).
            page = store.dbByCollection(c, limit: Self.filteredGridCap)
        } else {
            page = store.dbBrowse(filter.facets, sort: dbSort, limit: Self.filteredGridCap)
        }
        if sort != .random { return CatalogDB.ordered(page, by: dbSort) }
        var rng = SplitMix(seed: UInt64(shuffleSeed))
        page.shuffle(using: &rng)
        return page
    }

    /// §5.6: the grid fills the width between the margins.
    private var cols: [GridItem] {
        filtersShown ? Array(repeating: GridItem(.fixed(200), spacing: 40), count: 5)
                     : Array(repeating: GridItem(.fixed(200), spacing: 33), count: 7)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            if filtersShown {
                FilterPanel(facets: CatalogFacet.allCases,
                            options: { store.dbFacetOptions($0, given: filter.facets) },
                            selection: $filter.facets, close: closeFilters)
                    .padding(.top, 24)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            films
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

    private var films: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 36) {
                HStack(alignment: .center, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(headline)
                            .scaledFont(54, weight: .heavy, design: .serif)  // #6: match every other page
                            .foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(subtitle)
                            .scaledFont(TVType.meta)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 20)
                    if !isPreFiltered {
                        FilterButton(count: filter.facets.summary.count, isOpen: filtersShown) {
                            if filtersShown { closeFilters() }
                            else { withAnimation(Motion.chrome) { filtersShown = true } }
                        }
                        .focused($filterButtonFocused)
                    }
                    SortPicker(sort: $sort, shuffle: { shuffleSeed &+= 1 })
                }
                .padding(.top, 24)
                // Make the Filters/Sort controls reachable by pressing Up from
                // ANY grid tile, not just the column beneath them (tvOS focus
                // sections route directional moves to the whole group).
                .focusSection()

                // A collection page leads with archive.org's own description
                // of it (the Mac and iPhone do; tvOS showed a title and a
                // count). Focusable, so the remote can reach and open it.
                if let c = filter.collection,
                   let meta = CollectionMetadata.all.first(where: { $0.id == c }),
                   !meta.blurb.isEmpty {
                    ReadableTextBlock(text: meta.blurb, collapsedLines: 3, title: headline)
                        .scaledFont(TVType.body, weight: .regular)
                        .frame(maxWidth: 1100, alignment: .leading)
                }

                if items.isEmpty {
                    EmptyState(offersFilters: !isPreFiltered)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                } else {
                    LazyVGrid(columns: cols, alignment: .leading, spacing: 48) {
                        ForEach(items) { item in
                            CompactTile(item: item) {
                                router.push(item)
                            }
                            .focused($focusedArchiveID, equals: item.archiveID)
                            .onAppear {
                                // Prefetch the next page when the last tile scrolls in.
                                if item.archiveID == items.last?.archiveID { loadMore() }
                            }
                        }
                    }
                    .padding(.bottom, 80)
                }
            }
        }
        // A focused poster lifts past the column it sits in.
        .scrollClipDisabled()
        .task {
            // Once the view has appeared, so the push animation isn't blocked.
            reload()
        }
        .onChange(of: filter) { _, _ in reload() }
        .onChange(of: sort) { _, _ in sort.remember(for: filter.sortSurface); reload() }
        .onChange(of: shuffleSeed) { _, _ in reload() }
        // Re-query when the DB swaps (seed → full) or the adult toggle flips,
        // keeping as many rows as are loaded so the viewer's place survives.
        .onChange(of: store.dbGeneration) { _, _ in reload(keepPosition: true) }
    }

    /// "214 titles · Drama · 1940s": what the grid is showing, said once.
    private var subtitle: String {
        let titles = "\(totalCount.formatted()) title\(totalCount == 1 ? "" : "s")"
        return ([titles] + (isPreFiltered ? [] : filter.facets.summary)).joined(separator: " · ")
    }

    private var headline: String {
        if !isPreFiltered { return Router.Tab.browse.title }
        if let d = filter.decade { return "The \(d)s" }
        if let c = filter.category {
            if c == "tv-special" { return "TV Specials" }
            return store.featured?.category(id: c)?.displayName ?? c.capitalized
        }
        if let g = filter.genre { return g.capitalized }
        if let k = filter.collection { return CollectionMetadata.title(for: k) }
        if let p = filter.person { return p }   // #4
        if let kw = filter.keyword { return kw.capitalized }   // Decision 046
        if let s = filter.studio { return s }                  // Decision 046
        return "Browse"
    }
}

// MARK: - Chip

struct Chip: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
        }
        .buttonStyle(ChipButtonStyle(isOn: isOn))
        .focusEffectDisabled()
    }
}

/// A labeled, single-select horizontal row of large pills — the native-feeling
/// filter pattern from Browse, reused by the channel/playlist creators so they
/// don't fall back to tiny tvOS Pickers. Tapping the active pill clears it (back
/// to "Any"). `T: Hashable` so options key off themselves.
struct PillSelectRow<T: Hashable>: View {
    let title: String
    let options: [T]
    let label: (T) -> String
    @Binding var selection: T?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .scaledFont(24, weight: .bold)
                .foregroundStyle(.white.opacity(0.85))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    Chip(label: "Any", isOn: selection == nil) { selection = nil }
                    ForEach(options, id: \.self) { opt in
                        let on = selection == opt
                        Chip(label: label(opt), isOn: on) {
                            selection = on ? nil : opt
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollClipDisabled()   // a focused chip lifts past the row's edge
        }
    }
}

// MARK: - Sort picker

struct SortPicker: View {
    @Binding var sort: BrowseSort
    let shuffle: () -> Void

    var body: some View {
        Menu {
            ForEach(BrowseSort.allCases) { s in
                Button {
                    sort = s
                    if s == .random { shuffle() }
                } label: {
                    if sort == s {
                        Label(s.rawValue, systemImage: "checkmark")
                    } else {
                        Text(s.rawValue)
                    }
                }
            }
            if sort == .random {
                Divider()
                Button("Shuffle again", systemImage: "shuffle", action: shuffle)
            }
        } label: {
            Label("Sort: \(sort.rawValue)", systemImage: "arrow.up.arrow.down")
        }
        .menuStyle(.button)
        .secondaryButton()
    }
}

// MARK: - Compact tile (Browse / Search grid)
//
// Button wraps only the poster art. The title + year sit below as
// siblings so .buttonStyle(.card) never clips them — the same
// structural fix we apply to PosterTile.

struct CompactTile: View {
    let item: Catalog.Item
    let action: () -> Void

    @Environment(AppStore.self) private var store
    @FocusState private var isFocused: Bool

    private let cardWidth: CGFloat  = 200
    private let cardHeight: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Button(action: action) {
                PosterArt(item: item, width: cardWidth, height: cardHeight)
            }
            .buttonStyle(.card)
            .focused($isFocused)

            VStack(alignment: .leading, spacing: 2) {
                // Two title lines and the year line ALWAYS laid out (see
                // PosterTile): a grid centers its cells, so Voyage to the
                // Planet rode higher and The Pink Panther (no year) lower.
                Text(item.title)
                    .scaledFont(19, weight: .semibold)
                    .foregroundStyle(.white)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.78)
                    .truncationMode(.tail)
                Text(verbatim: item.year.map(String.init) ?? " ")
                    .scaledFont(17, weight: .regular)
                    .foregroundStyle(.white.opacity(0.55))
                    .accessibilityHidden(item.year == nil)
            }
            .frame(width: cardWidth, alignment: .leading)
            .opacity(isFocused ? 1.0 : 0.85)
            .animation(Motion.focus, value: isFocused)
        }
    }
}

// MARK: - Empty state

struct EmptyState: View {
    /// Only a grid with filters to change may suggest changing them.
    var offersFilters = true

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 64))
                .foregroundStyle(.white.opacity(0.2))
            Text("Nothing here yet")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.6))
            if offersFilters {
                Text("Try a different filter combination.")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
    }
}

// Small seeded RNG for deterministic shuffle
struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

#endif
