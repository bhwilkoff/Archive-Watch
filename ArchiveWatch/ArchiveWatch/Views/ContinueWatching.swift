#if os(tvOS)
import SwiftUI
import SwiftData

// Continue Watching row. Owns its own @Query so HomeView stays free
// of SwiftData macro expansion — that was the root cause of the
// cross-file resolution cascades in the editor's index.

// #17 (tvOS-DESIGN §10.3): an invisible sync view that owns a @Query<WatchProgress>
// and pushes the set of completed archiveIDs into AppStore, so HomeView can hide
// watched titles WITHOUT importing the SwiftData macro (which cascades resolution
// errors across HomeView — see this file's header). Mounted once inside HomeView.
struct WatchedHomeSync: View {
    @Environment(AppStore.self) private var store
    @Query private var progressRecords: [WatchProgress]

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: completedIDs) { _, ids in store.completedArchiveIDs = ids }
            .onChange(of: continueIDs) { _, ids in store.continueArchiveIDs = ids }
            .onAppear {
                store.completedArchiveIDs = completedIDs
                store.continueArchiveIDs = continueIDs
            }
    }

    private var completedIDs: Set<String> {
        // isWatched, not isComplete: everCompleted is durable, so a rewatch
        // cannot un-mark a title the viewer already finished (Decision 078).
        Set(progressRecords.filter { $0.isWatched }.map { $0.archiveID })
    }

    /// In-progress titles (the Continue Watching row), so Home can keep them from
    /// repeating in the dynamic shelves below.
    private var continueIDs: Set<String> {
        Set(progressRecords.filter { !$0.isComplete && $0.positionSeconds > 2 }.map { $0.archiveID })
    }
}

struct ContinueWatchingRow: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Query(sort: \WatchProgress.lastWatchedAt, order: .reverse) private var progressRecords: [WatchProgress]

    private var entries: [(item: Catalog.Item, progress: WatchProgress)] {
        _ = store.dbGeneration
        // One tile per title: two episodes of a show both resolve to its card,
        // and a merged-away id to its survivor. The most recent record wins.
        var seen = Set<String>()
        // Resolve each in-progress record against the DB (Decision 017): TV
        // episodes via their parent series card (looked up by the raw slug
        // EpisodePlayerScreen wrote to WatchProgress.seriesID), films by id.
        return Array(
            progressRecords
                .filter { !$0.isComplete && $0.positionSeconds > 2 }
                .prefix(24)
                .compactMap { record -> (item: Catalog.Item, progress: WatchProgress)? in
                    let resolved: Catalog.Item? =
                        (record.seriesID.flatMap { store.dbSeriesCard(slug: $0) })
                        ?? store.dbItem(record.archiveID)
                    guard let item = resolved else { return nil }
                    // Honor the adult + hidden-category filters here too: these
                    // items are resolved by id (not via a filtered WHERE
                    // clause), so a previously-watched adult/hidden title would
                    // otherwise linger in Continue Watching after the filter is
                    // turned on.
                    if store.hideAdultContent, item.isAdult == true { return nil }
                    if AppStore.contentTypes(for: store.hiddenCategories).contains(item.contentType) { return nil }
                    guard seen.insert(item.archiveID).inserted else { return nil }
                    return (item, record)
                }
                .prefix(12)
        )
    }

    var body: some View {
        let entries = self.entries
        if entries.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 16) {
                Text("Continue Watching")
                    .font(.system(size: TVType.heading, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 28) {
                        ForEach(entries, id: \.item.archiveID) { entry in
                            ContinueWatchingTile(item: entry.item, progress: entry.progress) {
                                router.push(entry.item)
                            }
                        }
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled()
            }
            // One focus-traversal unit so vertical moves between this row
            // and its neighbours (hero above, shelves below) land cleanly.
            .focusSection()
        }
    }
}

struct ContinueWatchingTile: View {
    let item: Catalog.Item
    let progress: WatchProgress
    let action: () -> Void

    @Environment(AppStore.self) private var store
    @FocusState private var isFocused: Bool

    // One size for every kind (tvOS-DESIGN §6.0a): television had been shorter
    // than film, so the row's titles stood on two lines.
    private let size = CGSize(width: 320, height: 180)

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Button(action: action) {
                artwork
                    .frame(width: size.width, height: size.height)
                    .background(Color(white: 0.12))
                    .overlay(alignment: .bottom) {
                        ProgressBar(fraction: progress.fraction)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.7)],
                                                       startPoint: .top, endPoint: .bottom))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.card)
            .focused($isFocused)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .scaledFont(TVType.meta, weight: .semibold)
                    .foregroundStyle(.white)
                Text(progress.remainingLabel)   // shared wording (WatchProgress)
                    .scaledFont(TVType.meta)
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            .frame(width: size.width, alignment: .leading)
            .opacity(isFocused ? 1.0 : 0.85)
            .animation(Motion.focus, value: isFocused)
        }
    }

    /// A still fills the card; a poster is shown whole, since filled it was a
    /// slice of its own middle (Decision 097).
    @ViewBuilder
    private var artwork: some View {
        if let url = item.backdropURLParsed {
            RemoteImage(url: url, targetSize: size, contentMode: .fill)
        } else if item.hasDesignedArtwork, let url = item.posterURLParsed {
            RemoteImage(url: url, targetSize: size, contentMode: .fit)
        } else {
            ProceduralPoster(item: item, accent: store.accentColor(forCategory: categoryID),
                             aspectRatio: 16.0 / 9.0)
        }
    }

    private var categoryID: String {
        switch item.contentType {
        case "tv-series", "tv-special": return "tv-series"
        case "silent-film": return "silent-film"
        case "animation":   return "animation"
        case "newsreel":    return "newsreel"
        case "documentary": return "documentary"
        case "ephemeral":   return "ephemeral"
        case "short-film":  return "short-film"
        default:            return "feature-film"
        }
    }

}

#endif
