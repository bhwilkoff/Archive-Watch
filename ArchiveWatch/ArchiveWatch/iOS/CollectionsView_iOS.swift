#if os(iOS)
import SwiftUI

// Curated Archive collections (CollectionMetadata.all). Shown as cards inside
// the Browse "Collections" scope; tapping pushes a grid of that collection's
// items (db.byCollection).
struct CollectionRef: Hashable {
    let id: String
    let title: String
    let blurb: String
}

struct CollectionsList: View {
    @Environment(Router.self) private var router
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var shown: [(entry: CollectionMetadata.Entry, count: Int)] = []
    private var cols: [GridItem] {
        hSize == .regular ? [GridItem(.adaptive(minimum: 320), spacing: 16, alignment: .top)]
                          : [GridItem(.flexible())]
    }

    var body: some View {
        LazyVGrid(columns: cols, spacing: hSize == .regular ? 16 : 12) {
            ForEach(shown, id: \.entry.id) { e, n in
                Button {
                    router.push(CollectionRef(id: e.id, title: e.title, blurb: e.blurb))
                } label: { FilmCollectionCard(entry: e, count: n) }
                .buttonStyle(.plain)
                .hoverEffect(.lift)
            }
        }
        .padding(.horizontal)
        .padding(.bottom)
        .task(id: store.dbVersion) { shown = FilmCollectionCard.shown(store.db) }
    }
}

// A single collection's items as a poster grid.
struct CollectionGridView: View {
    let ref: CollectionRef
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var loaded: [Catalog.Item] = []
    @State private var didLoad = false
    @State private var sort = SortMemory.sort(for: SortMemory.collection)
    @Environment(\.horizontalSizeClass) private var hSize
    private var cols: [GridItem] { .posterGrid(hSize) }

    /// iOS-DESIGN 5.1c: Browse's sort, on the collection's own grid.
    private var items: [Catalog.Item] { CatalogDB.ordered(loaded, by: sort) }

    var body: some View {
        ScrollView {
            ContentTitle(text: ref.title).padding([.horizontal, .top])
            if !ref.blurb.isEmpty {
                Text(ref.blurb).font(.subheadline).foregroundStyle(.secondary)
                    // IPAD-DESIGN §2.1's measure; archive.org's descriptions run long.
                    .frame(maxWidth: hSize == .regular ? 700 : .infinity, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal).padding(.top, 4)
            }
            LazyVGrid(columns: cols, spacing: 18) {
                ForEach(items) { item in
                    Button { router.openDetail(item) } label: { PosterTile(item: item, width: nil) }
                        .buttonStyle(.plain)
                }
            }.padding()
        }
        .titleInContent(ref.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(CatalogDB.Sort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .overlay {
            if didLoad, loaded.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "square.stack.3d.up")
            }
        }
        .task(id: store.dbVersion) {
            loaded = store.byCollection(ref.id)
            didLoad = true
        }
        .onChange(of: sort) { SortMemory.remember(sort, for: SortMemory.collection) }
    }
}

#endif
