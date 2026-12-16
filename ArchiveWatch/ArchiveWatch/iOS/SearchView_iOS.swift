#if os(iOS)
import SwiftUI

// Search: native `.searchable` (the search-role tab hosts it). FTS5 over the same
// catalog.sqlite index the tvOS app uses; results in a poster grid. Type/decade
// filters (the Browse facet vocabulary) narrow the result set — owner request
// 2026-06-10: "implement filters on the search view".
struct SearchView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var results: [Catalog.Item] = []
    /// The same filters as Browse (§4.2a), applied by the search itself.
    @State private var facets = CatalogFacets()
    @State private var showsFilters = false
    @State private var total = 0
    /// What `results` answers, so the page never says "nothing" before it has looked.
    @State private var answered: String?
    /// Episodes follow the films and open at five (iOS-DESIGN §4.2b).
    @State private var allEpisodes = false
    @Environment(\.horizontalSizeClass) private var hSize
    private var episodeColumns: [GridItem] {
        hSize == .regular ? [GridItem(.adaptive(minimum: 360), spacing: 16, alignment: .top)]
                          : [GridItem(.flexible())]
    }

    private var episodeResults: [Catalog.Item] { results.filter(\.isEpisode) }
    private var filmResults: [Catalog.Item] { results.filter { !$0.isEpisode } }

    private var cols: [GridItem] { .posterGrid(hSize) }
    var body: some View {
        Group {
            // One letter is never searched (see the task), so it has no
            // results to report as missing.
            if query.count < 2 {
                ContentUnavailableView("Search the archive", systemImage: "magnifyingglass")
            } else if results.isEmpty && facets.isEmpty {
                if answered == query { ContentUnavailableView.search(text: query) } else { Color.clear }
            } else {
                // Rendered WITH the results: on iOS 26 the search tab draws no
                // trailing bar item once the field has focus, so filters in the
                // toolbar were unreachable (measured on the device).
                ScrollView {
                    FilterBar(facets: $facets, showsFilters: $showsFilters)
                    Text("\(total.formatted()) \(total == 1 ? "title" : "titles")")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
                    if results.isEmpty, answered == query {
                        ContentUnavailableView {
                            Label("Nothing matches these filters", systemImage: "film")
                        } actions: {
                            Button("Clear Filters") { facets = CatalogFacets() }
                        }
                    }
                    // Films and shows first, episodes after (§4.2b): "keaton"
                    // led with four episode rows, one a Saturday Night Live
                    // sketch with Michael Keaton, and pushed the films below
                    // the first screen of a 390pt phone.
                    if !filmResults.isEmpty {
                        if !episodeResults.isEmpty {
                            Text("Films & Shows").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding([.horizontal, .top])
                        }
                        LazyVGrid(columns: cols, spacing: 18) {
                            ForEach(filmResults) { item in
                                Button { open(item) } label: { PosterTile(item: item, width: nil) }
                                    .buttonStyle(.plain)
                            }
                        }.padding()
                    }
                    if !episodeResults.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Episodes").font(.title3.bold()).padding(.horizontal).accessibilityAddTraits(.isHeader)
                            // Columns at regular width (IPAD-DESIGN §2.1): one
                            // row ran its chevron ~1000pt from its title.
                            LazyVGrid(columns: episodeColumns, alignment: .leading, spacing: 0) {
                                ForEach(allEpisodes ? episodeResults : Array(episodeResults.prefix(5))) { item in
                                    Button { router.openDetail(item) } label: { EpisodeItemRow(item: item) }
                                        .buttonStyle(.plain)
                                        .hoverEffect(.highlight)
                                }
                            }
                            if episodeResults.count > 5 && !allEpisodes {
                                Button("Show all \(episodeResults.count) episodes") { allEpisodes = true }
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal)
                                    .padding(.top, 4)
                            }
                        }.padding(.top, 8).padding(.bottom, 24)
                    }
                }
            }
        }
        .navigationTitle("Search")
        #if DEBUG
        // Harness door: AW_SEARCH=<query> types it, for the device sweep.
        .onAppear {
            if query.isEmpty, let q = ProcessInfo.processInfo.environment["AW_SEARCH"] { query = q }
        }
        #endif
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Films, shows, people…")
        .filterInspector(isPresented: $showsFilters, facets: CatalogFacet.allCases, selection: $facets,
                         total: total, noun: total == 1 ? "title" : "titles") {
            store.facetOptions($0, given: facets, matching: query)
        }
        .task(id: query) {
            allEpisodes = false
            guard query.count >= 2 else {
                // Filters hold while a search is typed, and go with it.
                results = []; total = 0; answered = nil; facets = CatalogFacets(); showsFilters = false
                return
            }
            try? await Task.sleep(for: .milliseconds(180))   // debounce
            if !Task.isCancelled { runSearch() }
        }
        .onChange(of: facets) { if query.count >= 2 { runSearch() } }
    }

    private func runSearch() {
        results = store.search(query, facets: facets)
        total = store.searchCount(query, facets)
        answered = query
    }

    private func open(_ item: Catalog.Item) {
        if item.contentType == "tv-series" {
            router.push(SeriesRef(card: item))
        } else {
            router.openDetail(item)   // episode items included — their Detail has all the actions
        }
    }
}

// One episode search result: still thumbnail + episode title + "Series · S1·E2".
// Tapping opens the episode's own Detail (play/favorite/share/clip), Decision 045.
private struct EpisodeItemRow: View {
    let item: Catalog.Item
    var body: some View {
        HStack(spacing: 12) {
            PosterImage(url: item.posterURLParsed, contentMode: .fill)
                .frame(width: 84, height: 47).clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).lineLimit(2)
                Text([item.seriesTitle, item.episodeNumberLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(.horizontal).padding(.vertical, 6)
        .contentShape(.rect)
    }
}

#endif
