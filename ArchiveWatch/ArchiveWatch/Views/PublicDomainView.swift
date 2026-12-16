#if os(tvOS)
import SwiftUI

// #15 Public Domain Day (tvOS-DESIGN §2.3): browse the films/TV that entered the
// US public domain in a given year. A work published in year Y is protected for
// 95 years and enters the public domain on January 1 of Y+96 (PublicDomainDay).
// The chips are the years the films were made, as printed under them. Apple TV
// shows no notifications, so it has no Remind Me. Reached as a route (e.g. from Surprise).
struct PublicDomainRoute: Hashable {}

struct PublicDomainView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    @State private var year = PublicDomainDay.currentClass()
    @State private var items: [Catalog.Item] = []

    private let cols = Array(repeating: GridItem(.fixed(240), spacing: 32), count: 6)

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                header
                yearChips
                grid
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 40)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { reload() }
        .onChange(of: year) { _, _ in reload() }
        .onChange(of: store.dbGeneration) { _, _ in reload() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Public Domain Day")
                .font(.system(size: TVType.title, weight: .heavy, design: .serif))
                .foregroundStyle(.white)
            Text(PublicDomainDay.sentence(year))
                .font(.system(size: TVType.body))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var yearChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(PublicDomainDay.classes(), id: \.self) { y in
                    Chip(label: String(y), isOn: y == year) { year = y }
                }
            }
            .padding(.vertical, 6)
        }
        .focusSection()
    }

    @ViewBuilder
    private var grid: some View {
        if items.isEmpty {
            Text("No titles from \(String(year)) in the catalog yet.")
                .font(.system(size: TVType.meta))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 40)
        } else {
            LazyVGrid(columns: cols, spacing: 36) {
                ForEach(items) { item in
                    PosterTile(item: item) { router.push(item) }
                }
            }
            .padding(.top, 8)
        }
    }

    private func reload() {
        items = PublicDomainDay.titles(store.dbBrowse(year: year, sort: .popular, limit: 1500))
    }
}

// #15b: a Home shelf spotlighting the current Public Domain class (works that
// entered the public domain this year). Surfaces #15 on Home; tiles open Detail,
// and the full year-explorer lives in PublicDomainView (Surprise -> Public Domain Day).
struct PublicDomainShelf: View {
    @Environment(AppStore.self) private var store
    @State private var items: [Catalog.Item] = []

    private let pubYear = PublicDomainDay.currentClass()

    private var shelfDef: Featured.Shelf {
        Featured.Shelf(
            id: "public-domain-day",
            title: "Public Domain Day",
            subtitle: "Published in \(String(pubYear)), public domain since January 1",
            category: "feature-film",
            type: "dynamic",
            items: nil, query: nil, sort: nil, limit: nil
        )
    }

    var body: some View {
        Group {
            if items.isEmpty {
                EmptyView()
            } else {
                ShelfRow(shelf: shelfDef, items: items)
            }
        }
        .task(id: store.dbGeneration) {
            items = PublicDomainDay.titles(store.dbBrowse(year: pubYear, sort: .popular, limit: 24))
                .filter { $0.hasDesignedArtwork }
        }
    }
}

#endif
