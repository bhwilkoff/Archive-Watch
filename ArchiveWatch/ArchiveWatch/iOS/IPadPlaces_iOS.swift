#if os(iOS)
import SwiftUI
import SwiftData
import CoreTransferable

// iPad places, pointer and drag and drop (IPAD-DESIGN §10–§12).

extension View {
    /// Poster tiles at regular width: they lift under the pointer (§11.1) and
    /// can be picked up (§12.1). Compact width is left exactly as it was.
    func iPadFilmTile(_ archiveID: String) -> some View {
        modifier(IPadFilmTile(archiveID: archiveID))
    }
}

private struct IPadFilmTile: ViewModifier {
    let archiveID: String
    @Environment(\.horizontalSizeClass) private var hSize

    func body(content: Content) -> some View {
        if hSize == .regular {
            content
                .hoverEffect(.lift)
                .draggable(FilmTransfer(archiveID: archiveID))
        } else {
            content
        }
    }
}

extension View {
    /// Long-press (touch) or right-click (pointer) on a poster: the film's
    /// quick actions without opening its page — the Mac card's menu
    /// (macOS/Cards_macOS.swift), IPAD-DESIGN §11.2.
    func filmContextMenu(_ archiveID: String) -> some View {
        modifier(FilmContextMenu(archiveID: archiveID))
    }
}

private struct FilmContextMenu: ViewModifier {
    let archiveID: String
    @Environment(\.modelContext) private var ctx
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.removeFromPlaylist) private var removeFromPlaylist
    @Environment(\.share) private var share
    @Environment(AppStore.self) private var store

    /// Read when the menu opens, so a grid of tiles does not each observe
    /// every favorite. By every id the film may be SAVED under: a favorite
    /// stored under a merged-away id is this film's favorite (Decision 040).
    private var savedFavorites: [Favorite] {
        let ids = Array(store.storedIDs(for: archiveID))
        let d = FetchDescriptor<Favorite>(predicate: #Predicate { ids.contains($0.archiveID) })
        return (try? ctx.fetch(d)) ?? []
    }

    func body(content: Content) -> some View {
        content.contextMenu {
            if supportsMultipleWindows {
                Button { openWindow(id: FilmWindow.id, value: archiveID) } label: {
                    Label("Open in New Window", systemImage: "macwindow.badge.plus")
                }
            }
            let saved = savedFavorites
            if !saved.isEmpty {
                Button {
                    let keys = Set(saved.map(\.archiveID))
                    saved.forEach { ctx.delete($0) }
                    for key in keys { SyncNudge.recordDeletion("fav:\(key)", in: ctx) }
                } label: { Label("Remove from Favorites", systemImage: "heart.slash") }
            } else {
                Button {
                    ctx.insert(Favorite(archiveID: archiveID)); try? ctx.save()
                    SyncNudge.nudge(ctx)
                } label: { Label("Add to Favorites", systemImage: "heart") }
            }
            if let url = URL(string: "https://archivewatch.org/item/\(archiveID)") {
                Button { share(url) } label: { Label("Share…", systemImage: "square.and.arrow.up") }
            }
            if let removeFromPlaylist {
                Divider()
                Button(role: .destructive) { removeFromPlaylist(archiveID) } label: {
                    Label("Remove from Playlist", systemImage: "minus.circle")
                }
            }
        }
    }
}

/// The sidebar's Watch Together place (§10.2): what this device can do, in one
/// sentence (Decision 131), and the way into a room.
struct WatchTogetherLanding: View {
    @State private var joining = false

    var body: some View {
        ContentUnavailableView {
            Label("Watch Together", systemImage: "person.2.wave.2")
        } description: {
            Text(WatchTogetherHere.summary)
        } actions: {
            Button("Join a Room") { joining = true }
                .buttonStyle(.borderedProminent)
        }
        .navigationTitle("Watch Together")
        .sheet(isPresented: $joining) { JoinRoomSheet_iOS() }
    }
}
#endif
