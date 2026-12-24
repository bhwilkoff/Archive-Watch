#if os(iOS)
import SwiftUI
import SwiftData

// One playlist, edited where it is seen (iOS-DESIGN §4.3a). A viewer,
// 2026-10-23: "I can't delete movies that I added to my lists ... And I can't
// alphabetically sort or selectively rearrange my vast number of lists, or the
// videos inside them." Before this the contents were a bare poster grid with
// no edit path, and a film left a list only by un-ticking it on its own page.
//
//  • Long-press a poster: Remove from Playlist (the tvOS verb, iOS idiom).
//  • The title menu: Rename. The toolbar menu: Sort, and Delete Playlist.
//  • Edit: the films as rows, to drag into My Order or swipe away.
struct PlaylistDetailView: View {
    @Bindable var playlist: Playlist
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(\.share) private var share
    @State private var sort: PlaylistSort
    @State private var editMode: EditMode = .inactive
    @State private var confirmDelete = false
    @State private var lastName: String
    /// The list's films, resolved once per change of the list or catalog —
    /// not on every render — each with the id it is STORED under.
    @State private var entries: [Entry] = []
    @State private var resolved = false
    @State private var unserved = 0
    @State private var run: PlaylistRun?
    @Environment(\.horizontalSizeClass) private var hSize
    private var cols: [GridItem] { .posterGrid(hSize) }

    init(playlist: Playlist) {
        self.playlist = playlist
        _sort = State(initialValue: PlaylistSort.remembered(PlaylistSort.contentsKey(playlist.id)))
        _lastName = State(initialValue: playlist.name)
    }

    struct Entry: Identifiable {
        let storedID: String
        let item: Catalog.Item
        var id: String { storedID }
    }

    /// The films this list names that the catalog still serves, in My Order.
    private var films: [Catalog.Item] { entries.map(\.item) }

    private var resolveKey: String {
        "\(store.dbVersion)|" + playlist.archiveIDs.joined(separator: "\u{1F}")
    }

    private var shown: [Catalog.Item] {
        switch sort {
        case .myOrder: films
        case .alphabetical:
            TitleOrder.sorted(films, title: \.title)
        case .reverseAlphabetical:
            TitleOrder.sorted(films, descending: true, title: \.title)
        case .newest: films.sorted { ($0.year ?? Int.min) > ($1.year ?? Int.min) }
        case .oldest: films.sorted { ($0.year ?? Int.max) < ($1.year ?? Int.max) }
        }
    }

    private var shareURL: URL? { PlaylistShare.url(name: playlist.name, archiveIDs: playlist.archiveIDs) }

    var body: some View {
        Group {
            if !resolved {
                Color.clear
            } else if films.isEmpty {
                ContentUnavailableView("Empty playlist", systemImage: "rectangle.stack",
                                       description: PlaylistCount.missingLine(unserved).map { Text($0) })
            } else if editMode.isEditing {
                arrangeList
            } else {
                ScrollView {
                    if let line = PlaylistCount.missingLine(unserved) {
                        Text(line).font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal).padding(.top, 8)
                    }
                    playControls
                    LazyVGrid(columns: cols, spacing: 18) {
                        ForEach(shown) { item in
                            Button { router.openDetail(item) } label: { PosterTile(item: item, width: nil) }
                                .buttonStyle(.plain)
                        }
                    }.padding()
                }
                .environment(\.removeFromPlaylist, PlaylistRemoval(playlistID: playlist.id, run: remove))
            }
        }
        .navigationTitle($playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarTitleMenu { RenameButton() }
        .toolbar {
            // SHARE stays a visible icon (iOS-DESIGN §3.5): swipe- or menu-only,
            // the owner could not find it (1.42.119).
            if let shareURL {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { share(shareURL) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                }
            }
            if !films.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !editMode.isEditing {
                        Picker("Sort", selection: $sort) {
                            ForEach(PlaylistSort.allCases) { Text($0.label).tag($0) }
                        }
                    }
                    RenameButton()
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Delete Playlist…", systemImage: "trash")
                    }
                } label: {
                    Label("More", systemImage: sort == .myOrder ? "ellipsis.circle" : "ellipsis.circle.fill")
                }
            }
        }
        .environment(\.editMode, $editMode)
        .fullScreenCover(item: $run) { PlaylistPlayerContainer(run: $0) }
        .confirmationDialog("Delete “\(playlist.name)”?", isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button("Delete Playlist", role: .destructive) { deletePlaylist() }
        } message: {
            Text("It is removed from your other devices too.")
        }
        // Arranging is My Order by definition: the rows show the order being made.
        .onChange(of: editMode) { if editMode.isEditing { sort = .myOrder } }
        .onChange(of: sort) { sort.remember(PlaylistSort.contentsKey(playlist.id)) }
        .onChange(of: playlist.name) { rename() }
        .task(id: resolveKey) {
            entries = store.storedItems(playlist.archiveIDs).map { Entry(storedID: $0.storedID, item: $0.item) }
            unserved = store.unservedCount(playlist.archiveIDs)
            resolved = true
        }
    }

    /// §4.3b. Play follows the order on screen, Shuffle any order.
    @ViewBuilder private var playControls: some View {
        let titles = PlaylistPlay.playable(shown)
        if !titles.isEmpty {
            HStack(spacing: 12) {
                Button { play(titles) } label: {
                    Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .primaryButton()
                if titles.count > 1 {
                    Button { run = PlaylistRun(items: titles.shuffled(), start: 0) } label: {
                        Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    .secondaryButton()
                }
            }
            .controlSize(.large)
            .padding(.horizontal).padding(.top, 8)
        }
    }

    private func play(_ titles: [Catalog.Item]) {
        let completed = store.completedArchiveIDs
        let start = PlaylistPlay.startIndex(titles) {
            completed.contains($0) || WatchProgress.isWatched(archiveID: $0, in: ctx)
        }
        run = PlaylistRun(items: titles, start: start)
    }

    private var arrangeList: some View {
        List {
            ForEach(entries) { entry in
                let item = entry.item
                HStack(spacing: 12) {
                    PosterThumb(item: item)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.headline).lineLimit(2)
                        if let y = item.year { Text(verbatim: String(y)).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .onMove(perform: move)
            .onDelete { offsets in
                let ids = offsets.map { entries[$0].storedID }
                ids.forEach(remove)
            }
        }
        .listStyle(.plain)
        .readableListWidth()
    }

    private func save() {
        playlist.touch()
        try? ctx.save()
        SyncNudge.nudge(ctx)
    }

    /// By the id the list STORES. A tile's menu passes the card's id, which
    /// for a merged upload is the survivor's — every stored id reaching that
    /// card goes.
    private func remove(_ archiveID: String) {
        let stored = Set(entries.filter { $0.storedID == archiveID || $0.item.archiveID == archiveID }
            .map(\.storedID)).union(store.storedIDs(for: archiveID))
        playlist.archiveIDs.removeAll { stored.contains($0) }
        save()
    }

    /// A move among the films shown. A film the catalog no longer serves is
    /// not shown, so it cannot be placed; it keeps its place after the rest.
    private func move(from: IndexSet, to: Int) {
        var ids = entries.map(\.storedID)
        ids.move(fromOffsets: from, toOffset: to)
        let placed = Set(ids)
        let unseen = playlist.archiveIDs.filter { !placed.contains($0) }
        playlist.archiveIDs = ids + unseen
        save()
    }

    /// A name is the viewer's own words; an empty one is not a name.
    private func rename() {
        let name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { playlist.name = lastName; return }
        guard name != lastName else { return }
        if name != playlist.name { playlist.name = name }
        lastName = name
        save()
    }

    /// Leave the page first: deleting the model while this view still
    /// renders it reads a deleted object.
    private func deletePlaylist() {
        let id = playlist.id
        let doomed = playlist
        let context = ctx
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            context.delete(doomed)
            SyncNudge.recordDeletion("pl:\(id)", in: context)
        }
    }
}

/// Equatable, so the environment does not mark every reader as changed each
/// time the grid is drawn (a bare closure is never equal to itself).
struct PlaylistRemoval: Equatable {
    let playlistID: String
    let run: (String) -> Void
    static func == (a: PlaylistRemoval, b: PlaylistRemoval) -> Bool { a.playlistID == b.playlistID }
}

extension EnvironmentValues {
    /// Set by a playlist's grid: the film context menu then offers
    /// Remove from Playlist (IPadPlaces_iOS.swift, FilmContextMenu).
    @Entry var removeFromPlaylist: PlaylistRemoval? = nil
}
#endif
