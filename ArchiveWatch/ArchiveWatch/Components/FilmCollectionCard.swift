#if os(iOS) || os(macOS)
import SwiftUI

/// The Apple TV's collection card on a phone, a tablet and a Mac (iOS-DESIGN §3.4a):
/// three of the collection's films, darkened under its count, name and words.
struct FilmCollectionCard: View {
    let entry: CollectionMetadata.Entry
    let count: Int
    @Environment(AppStore.self) private var store
    @State private var posters: [URL] = []

    /// The collections worth opening: ten titles, the televisions' rule.
    static func shown(_ db: CatalogDB?) -> [(entry: CollectionMetadata.Entry, count: Int)] {
        CollectionMetadata.all.compactMap { e in
            let n = db?.collectionCount(e.id) ?? 0
            return n >= 10 ? (e, n) : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Capsule().fill(Color(hex: entry.accent) ?? .accentColor).frame(width: 16, height: 3)
                Text("\(count.formatted()) titles").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
            Text(entry.title).font(.title3.weight(.bold)).foregroundStyle(.white).lineLimit(2)
            Text(entry.blurb).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
        }
        .multilineTextAlignment(.leading)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 156, alignment: .bottomLeading)
        .background {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(Array(posters.enumerated()), id: \.offset) { i, url in
                        picture(url)
                            .frame(width: geo.size.width / CGFloat(posters.count), height: geo.size.height)
                            .clipped()
                            .opacity(i == 1 ? 1 : 0.75)
                    }
                }
            }
            // Dark by the first line of words: the posters' own lettering read through them.
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.05), .init(color: .black.opacity(0.8), location: 0.45),
                                       .init(color: .black.opacity(0.97), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .background(Color(white: 0.09))
        }
        .clipShape(.rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 12))
        .task(id: store.dbVersion) { posters = store.db?.collectionPosters(entry.id) ?? [] }
        .accessibilityElement(children: .combine)
    }

    private func picture(_ url: URL) -> some View {
        #if os(macOS)
        RemoteImage(url: url, contentMode: .fill)
        #else
        PosterImage(url: url)
        #endif
    }
}
#endif
