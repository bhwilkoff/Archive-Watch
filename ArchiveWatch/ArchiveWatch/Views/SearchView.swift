#if os(tvOS)
import SwiftUI

struct SearchView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query: String = ""
    @State private var results: [Catalog.Item] = []
    /// The same filters as Movies (§5.5), applied by the search itself.
    @State private var facets = CatalogFacets()
    @State private var filtersShown = false
    @FocusState private var filterButtonFocused: Bool
    @State private var total = 0
    /// What `results` answers, so a screen never says "nothing" before it has looked.
    @State private var answered: String?
    @State private var allEpisodes = false
    @State private var searchTask: Task<Void, Never>?

    /// FTS5 search over the on-disk catalog (Decision 017) — title, cast, crew,
    /// genre, series, country, and synopsis (the broadened FTS `extra` column).
    /// Individual TV episodes are first-class items now (Decision 045), so they
    /// come back in `results` and are simply grouped into their own section.
    ///
    /// Debounced so each keystroke does not run a query, and the rows are
    /// decoded off the main thread; a newer query cancels an older one.
    private func runSearch(debounce: Bool = true) {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, let db = store.db else { results = []; total = 0; answered = nil; return }
        let facets = facets
        searchTask = Task { @MainActor in
            if debounce { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            if ArchiveLink.id(from: q) != nil {
                results = db.search(q); total = results.count; answered = q
                return
            }
            total = db.searchCount(q, facets)
            let jsons = db.searchJSON(q, facets: facets)
            let decoded = await Task.detached { CatalogDB.decodeItems(jsons) }.value
            guard !Task.isCancelled else { return }
            results = decoded
            answered = q
        }
    }

    private var episodeResults: [Catalog.Item] { results.filter(\.isEpisode) }
    private var filmResults: [Catalog.Item] { results.filter { !$0.isEpisode } }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var cols: [GridItem] {
        filtersShown ? Array(repeating: GridItem(.fixed(200), spacing: 40), count: 5)
                     : Array(repeating: GridItem(.fixed(200), spacing: 33), count: 7)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            if filtersShown {
                FilterPanel(facets: CatalogFacet.allCases,
                            options: { store.db?.facetOptions($0, given: facets, matching: trimmed) ?? [] },
                            selection: $facets, close: closeFilters)
            }
            resultsColumn
        }
        .padding(.horizontal, 80)
        .searchable(text: $query, placement: .automatic,
                    prompt: "Search by title, director, actor, or genre")
        // Pad the whole search surface (field + keyboard + content) down from the
        // top so it clears the floating sidebar's area, like every other tab.
        .padding(.top, 60)
        // Black must be the OUTERMOST layer so it fills behind the top padding
        // too — otherwise that 60pt strip shows the system's grey nav material.
        .background(Color.black.ignoresSafeArea())
        .onChange(of: query) { _, _ in
            allEpisodes = false
            // Filters hold while a search is typed, and go with it.
            if trimmed.count < 2 { facets = CatalogFacets(); filtersShown = false }
            runSearch()
        }
        .onChange(of: facets) { _, _ in runSearch(debounce: false) }
        #if DEBUG
        // Harness door: AW_SEARCH=<query> types it, for the device sweep (the
        // iOS twin). Unset in production (no-op).
        .onAppear {
            if query.isEmpty, let q = ProcessInfo.processInfo.environment["AW_SEARCH"] { query = q }
        }
        #endif
        .onChange(of: store.dbGeneration) { _, _ in runSearch(debounce: false) }
    }

    private func closeFilters() {
        withAnimation(Motion.chrome) { filtersShown = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            filterButtonFocused = true
        }
    }

    private var resultsColumn: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                if trimmed.count < 2 {
                    placeholder
                } else if results.isEmpty && facets.isEmpty {
                    if answered == trimmed {
                        EmptyState(offersFilters: false).frame(maxWidth: .infinity).padding(.top, 60)
                    }
                } else {
                    HStack {
                        Text((["\(total.formatted()) title\(total == 1 ? "" : "s")"] + facets.summary)
                            .joined(separator: " · "))
                            .scaledFont(TVType.meta).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        Spacer()
                        FilterButton(count: facets.summary.count, isOpen: filtersShown) {
                            if filtersShown { closeFilters() }
                            else { withAnimation(Motion.chrome) { filtersShown = true } }
                        }
                        .focused($filterButtonFocused)
                    }
                    .focusSection()
                    if results.isEmpty, answered == trimmed {
                        EmptyState().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    // Films and shows first, episodes after (iOS-DESIGN §4.2b,
                    // tvOS-DESIGN §3.3b): "keaton" led with four episode cards,
                    // one a Saturday Night Live sketch, and pushed the films
                    // below the first screen of the television.
                    if !filmResults.isEmpty {
                        if !episodeResults.isEmpty {
                            Text("Films & Shows").font(.title3.bold()).foregroundStyle(.white)
                        }
                        resultGrid
                    }
                    if !episodeResults.isEmpty {
                        Text("Episodes").font(.title3.bold()).foregroundStyle(.white)
                            .padding(.top, filmResults.isEmpty ? 0 : 12)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 30) {
                                ForEach(allEpisodes ? episodeResults : Array(episodeResults.prefix(5))) { item in
                                    EpisodeItemCard(item: item) { router.push(item) }
                                }
                                if episodeResults.count > 5 && !allEpisodes {
                                    Button("Show all \(episodeResults.count) episodes") { allEpisodes = true }
                                        .secondaryButton()
                                        .padding(.top, 60)
                                }
                            }.padding(.vertical, 24)
                        }
                        .scrollClipDisabled()
                    }
                }
            }
            .padding(.bottom, 80)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
    }

    // Before a query, only a quiet glyph: the field's prompt already names what
    // can be searched, and a sentence restating it is the explanation copy the
    // owner's essential-information rule removes (2026-09-28).
    private var placeholder: some View {
        Image(systemName: "magnifyingglass")
            .font(.system(size: 52))
            .foregroundStyle(.white.opacity(0.18))
            .frame(maxWidth: .infinity)
            .padding(.top, 120)
            .accessibilityHidden(true)
    }

    private var resultGrid: some View {
        LazyVGrid(columns: cols, alignment: .leading, spacing: 44) {
            ForEach(filmResults) { item in
                CompactTile(item: item) {
                    router.push(item)
                }
            }
        }
    }
}

// A focusable episode search result: 16:9 still + episode title + "Series · S1·E2".
// Tapping opens the episode's own Detail (play/favorite/share/clip), Decision 045.
private struct EpisodeItemCard: View {
    let item: Catalog.Item
    let action: () -> Void
    private let w: CGFloat = 360

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: action) {
                RemoteImage(url: item.posterURLParsed,
                            targetSize: CGSize(width: w, height: w * 9 / 16), contentMode: .fill)
                    .frame(width: w, height: w * 9 / 16)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.card)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline).foregroundStyle(.white)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text([item.seriesTitle, item.episodeNumberLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            .frame(width: w, alignment: .leading)
        }
    }
}

#endif
