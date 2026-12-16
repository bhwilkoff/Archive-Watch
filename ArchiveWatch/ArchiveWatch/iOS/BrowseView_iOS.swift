#if os(iOS)
import SwiftUI

// Browse: a segmented scope (Films / TV / Collections) over the catalog.
//  • Films: poster grid, filters that combine (BrowseFilters_iOS), infinite scroll.
//  • TV: series-card grid → SeriesDetailView (episodes).
//  • Collections: curated collection list → CollectionGridView.
// The touch idiom for the tvOS focus-chip facets + separate TV/Collections tabs.
struct BrowseView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    enum Scope: String, CaseIterable, Identifiable {
        case films = "Films", tv = "TV", collections = "Collections"
        var id: String { rawValue }
    }
    @State private var scope: Scope = .films
    /// Set when the iPad sidebar opens one scope directly (IPAD-DESIGN §10.2):
    /// the sidebar is the scope control, so no segmented control is drawn.
    var fixedScope: Scope? = nil

    init(fixedScope: Scope? = nil) {
        self.fixedScope = fixedScope
        _scope = State(initialValue: fixedScope ?? .films)
    }

    // Films
    @State private var facets = CatalogFacets()
    @State private var sort = SortMemory.sort(for: SortMemory.browse)
    @State private var items: [Catalog.Item] = []
    @State private var total = 0
    private let pageSize = 60

    // TV
    @State private var allSeries: [Catalog.Item] = []
    @State private var tvFacets = CatalogFacets()
    @State private var tvSort = SortMemory.sort(for: SortMemory.tv)
    @State private var specialsCount = 0

    @State private var showsFilters = false
    /// The catalog version this screen last loaded from. This view's own
    /// state outlives `.id(store.dbVersion)` (that resets only its content),
    /// so an is-empty guard kept the seed catalog's results after the full
    /// catalog arrived.
    @State private var loadedVersion: Int?

    // IPAD-DESIGN §1.2: size class, never a device check.
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        VStack(spacing: 0) {
            if fixedScope == nil {
            Picker("Scope", selection: $scope) {
                ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            // IPAD-DESIGN §2.2a: a scope selector is capped at 560pt on a
            // regular-width screen. Stretched across 1046pt it gave a
            // one-word label a 260pt segment.
            .frame(maxWidth: hSize == .regular ? 560 : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal).padding(.bottom, 8)
            }

            if scope != .collections {
                FilterBar(facets: scope == .tv ? $tvFacets : $facets,
                          sort: scope == .tv ? $tvSort : $sort, showsFilters: $showsFilters)
            }

            switch scope {
            case .films: filmsGrid
            case .tv: tvGrid
            case .collections: ScrollView { CollectionsList() }
            }
        }
        .navigationTitle(fixedScope?.rawValue ?? "Browse")
        .filterInspector(isPresented: $showsFilters,
                         facets: scope == .tv ? SeriesFacets.facets : CatalogFacet.allCases,
                         selection: scope == .tv ? $tvFacets : $facets,
                         total: scope == .tv ? series.count : total,
                         noun: scope == .tv ? "series" : total == 1 ? "title" : "titles") { facet in
            scope == .tv ? SeriesFacets.options(facet, in: allSeries, given: tvFacets)
                         : store.facetOptions(facet, given: facets)
        }
        .onChange(of: scope) { if scope == .collections { showsFilters = false } }
        .task(id: store.dbVersion) {
            #if DEBUG
            // Harness door: AW_BROWSE_FILTER="type=silent-film,decade=1920"
            // (any CatalogFacet) sets filters so the sweep can photograph a filtered grid.
            // AW_BROWSE_SCOPE=tv|collections opens that scope.
            if let sc = ProcessInfo.processInfo.environment["AW_BROWSE_SCOPE"] {
                scope = sc == "tv" ? .tv : sc == "collections" ? .collections : .films
            }
            if let f = ProcessInfo.processInfo.environment["AW_BROWSE_FILTER"] {
                for pair in f.split(separator: ",") {
                    let kv = pair.split(separator: "=").map(String.init)
                    guard kv.count == 2 else { continue }
                    if let facet = CatalogFacet(rawValue: kv[0]) { facets[facet] = kv[1] }
                    if kv[0] == "open" { showsFilters = true }
                }
            }
            #endif
            guard loadedVersion != store.dbVersion else { return }
            reload()
            allSeries = store.seriesCards()
            specialsCount = store.tvSpecialsCount()
            loadedVersion = store.dbVersion
        }
        .id(store.dbVersion)
    }

    // MARK: Films

    private var filmsGrid: some View {
        ScrollView {
            countLine("\(total.formatted()) \(total == 1 ? "title" : "titles")")
            if facets.contentType == "animation" { CartoonModeRow() }
            LazyVGrid(columns: .posterGrid(hSize), spacing: 18) {
                ForEach(items) { item in
                    Button { router.openDetail(item) } label: { PosterTile(item: item, width: nil) }
                        .buttonStyle(.plain)
                        .onAppear { if item.id == items.last?.id { loadMore() } }
                }
            }.padding([.horizontal, .bottom])
        }
        .overlay {
            if items.isEmpty, loadedVersion != nil { emptyState { facets = CatalogFacets() } }
        }
        .onChange(of: facets) { reload() }
        .onChange(of: sort) { SortMemory.remember(sort, for: SortMemory.browse); reload() }
    }

    private func countLine(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }

    private func emptyState(clear: @escaping () -> Void) -> some View {
        ContentUnavailableView {
            Label("Nothing matches these filters", systemImage: "film")
        } actions: {
            Button("Clear Filters", action: clear)
        }
    }

    private func reload() {
        total = store.browseCount(facets)
        items = Showcase.isOn ? Showcase.ranked(store.browse(facets, sort: sort, limit: 2000))
                              : store.browse(facets, sort: sort, limit: pageSize)
    }
    private func loadMore() {
        guard !Showcase.isOn, items.count < total else { return }
        items += store.browse(facets, sort: sort, limit: pageSize, offset: items.count)
    }

    // MARK: TV

    /// A–Z until the viewer chooses otherwise (iOS-DESIGN §4.3).
    private var series: [Catalog.Item] {
        CatalogDB.ordered(SeriesFacets.shows(allSeries, matching: tvFacets), by: tvSort)
    }

    private var tvGrid: some View {
        let series = series
        return ScrollView {
            countLine("\(series.count) series")
            // Standalone TV specials/episodes not folded into a series live here,
            // OUT of the Films grid (owner directive 2026-06-18). Shown only when present.
            if specialsCount > 0 {
                Button {
                    router.push(BrowseFilterRoute(title: "TV Specials", contentType: "tv-special"))
                } label: {
                    HStack {
                        Label("TV Specials", systemImage: "tv")
                        Spacer()
                        Text("\(specialsCount)").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal).padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading)
            }
            LazyVGrid(columns: .posterGrid(hSize), spacing: 18) {
                ForEach(series) { card in
                    Button { router.push(SeriesRef(card: card)) } label: {
                        PosterTile(item: card, width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }.padding()
        }
        .overlay {
            if series.isEmpty, loadedVersion != nil { emptyState { tvFacets = CatalogFacets() } }
        }
        .onChange(of: tvSort) { SortMemory.remember(tvSort, for: SortMemory.tv) }
    }
}

#endif
