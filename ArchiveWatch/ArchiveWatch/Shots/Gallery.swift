#if DEBUG && SHOTS
import SwiftUI
import AVKit
import SwiftData

// The screens no launch door reaches, each drawn alone, in the capture build only
// (tools/shots.json). APP_SHOW names one. Sample data is public-domain films from
// the bundled catalog; nothing here reads an account.

private let film = "Impact_1949"
private let sample = ["Impact_1949", "his_girl_friday", "white.zombie.1932"]
private let listName = "Saturday matinee"
private let show = "the-addams-family-1964"

extension View {
    @ViewBuilder func shotsGallery() -> some View {
        if let name = ProcessInfo.processInfo.environment["APP_SHOW"], !name.isEmpty {
            ShotsGallery(name: name)
        } else {
            self
        }
    }
}

#if os(iOS)
extension View {
    /// The iOS window hands its router to what it draws, so the Gallery gets a router of its own.
    func shotsGalleryWindow() -> some View {
        shotsGalleryContent().task { await turnSideways() }
    }

    @ViewBuilder private func shotsGalleryContent() -> some View {
        if let name = ProcessInfo.processInfo.environment["APP_SHOW"], !name.isEmpty {
            // The shell's tint (RootView, iOS-DESIGN §7.1a): without it every sheet was drawn in the system's blue.
            SceneRouterHost { ShotsGallery(name: name) }
                .tint(Color.primary)
                .toggleStyle(SwitchToggleStyle(tint: Brand.primary))
        } else {
            self
        }
    }
}

/// The sideways pictures ask for it with APP_LANDSCAPE: a simulator cannot be turned from outside.
@MainActor private func turnSideways() async {
    guard ProcessInfo.processInfo.environment["APP_LANDSCAPE"] == "1" else { return }
    try? await Task.sleep(for: .milliseconds(300))
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
    }
}
#endif

/// What the screens need that takes a moment to load.
private struct Sample {
    let item: Catalog.Item
    let items: [Catalog.Item]
    let card: Catalog.Item?
    let series: Series?
    let episode: Episode?
    let guide: [GuideChannel]
}

struct ShotsGallery: View {
    let name: String
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var context
    @State private var loaded: Sample?

    var body: some View {
        Group {
            if let loaded {
                screen(loaded)
            } else {
                ProgressView()
            }
        }
        .task(id: store.isReady) { await load() }
    }

    private func load() async {
        #if os(tvOS)
        if !store.isReady { await store.loadBundledData() }
        #else
        if !store.isReady { await store.load() }
        #endif
        guard loaded == nil, store.isReady, let item = store.db?.item(film) else { return }
        addPlaylist()
        let card = store.db?.seriesCard(slug: show)
        let series = await SeriesStore.shared.load(seriesID: show)
        _ = await ChannelSchedule.load()
        let guide = ChannelSchedule.current.map {
            ChannelSchedule.guide($0, store: store, firstNumber: 2, now: .now)
        } ?? []
        loaded = Sample(item: item, items: sample.compactMap { store.db?.item($0) }, card: card,
                        series: series, episode: series?.seasons.first?.episodes.first, guide: guide)
    }

    private func addPlaylist() {
        let id = "sample"
        let have = (try? context.fetch(FetchDescriptor<Playlist>(predicate: #Predicate { $0.id == id }))) ?? []
        guard have.isEmpty else { return }
        context.insert(Playlist(id: id, name: listName, archiveIDs: sample))
        try? context.save()
    }

    private func playlist() -> Playlist? {
        let id = "sample"
        return (try? context.fetch(FetchDescriptor<Playlist>(predicate: #Predicate { $0.id == id })))?.first
    }

    // MARK: - How a screen is shown

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack {
            content()
            #if os(iOS)
                .withItemDestination()
            #endif
        }
    }

    private func sheet(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        Color.black.ignoresSafeArea()
            .sheet(isPresented: .constant(true)) { content() }
    }

    private func cover(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        #if os(macOS)
        return sheet(content)
        #else
        return Color.black.ignoresSafeArea()
            .fullScreenCover(isPresented: .constant(true)) { content() }
        #endif
    }

    private func missing() -> some View { Text("NO SUCH SCREEN: \(name)") }

    // MARK: - iPhone and iPad

    #if os(iOS)
    @ViewBuilder private func screen(_ s: Sample) -> some View {
        switch name {
        case "ActivitySheet": sheet { shotsActivity(URL(string: "https://archivewatch.org/item/\(film)")!) }
        case "AddToPlaylistSheet": sheet { AddToPlaylistSheet(archiveID: film) }
        case "ArrangeChannelsSheet": sheet { shotsArrangeChannels(s.guide) }
        case "CaptionDiagnosticsView": page { CaptionDiagnosticsView() }
        case "CartoonView": page { CartoonView() }
        case "CastSheet": sheet { CastSheet(item: s.item) }
        case "ClipStudioView":
            cover {
                ClipStudioView(source: ClipSource(sourceURL: s.item.videoURLParsed, archiveID: film, title: s.item.title,
                                                  sourceDetailsURL: "https://archive.org/details/\(film)",
                                                  creditLine: s.item.title))
            }
        case "CollectionGridView": page { CollectionGridView(ref: CollectionRef(id: "Film_Noir", title: "Film Noir", blurb: "")) }
        case "CreateChannelSheet": sheet { shotsCreateChannel() }
        case "DownloadSheet": sheet { DownloadSheet(item: s.item) }
        case "EpisodePlayerContainer":
            if let episode = s.episode { cover { EpisodePlayerContainer(start: episode, in: s.series) } } else { missing() }
        case "FilterList":
            sheet {
                shotsFilterList({ store.facetOptions($0, given: CatalogFacets()) })
            }
        case "FilteredGridView": page { FilteredGridView(route: BrowseFilterRoute(title: "1940s", decade: 1940)) }
        case "GetSubtitlesView": sheet { GetSubtitlesView(item: s.item) }
        case "GoLiveSheet": sheet { GoLiveSheet(film: s.item) { _ in } }
        case "JoinRoomSheet_iOS": sheet { JoinRoomSheet_iOS() }
        case "PlayerView": cover { PlayerView(item: s.item).ignoresSafeArea() }
        case "PlaylistDetailView":
            if let list = playlist() { page { PlaylistDetailView(playlist: list) } } else { missing() }
        case "PlaylistPlayerContainer": cover { PlaylistPlayerContainer(run: PlaylistRun(items: s.items, start: 0)) }
        case "PublicDomainView": page { PublicDomainView() }
        case "SharedListView": page { SharedListView(shared: PlaylistShare.Shared(name: listName, archiveIDs: sample)) }
        case "StudioControlsSheet": sheet { ShotsStudioControls() }
        case "SurfPlayer":
            if let channel = s.guide.first {
                cover {
                    shotsSurfPlayer(s.guide, channel.id, s.items)
                }
            } else { missing() }
        case "SurpriseView": page { SurpriseView() }
        default: missing()
        }
    }

    // MARK: - Apple TV

    #elseif os(tvOS)
    @ViewBuilder private func screen(_ s: Sample) -> some View {
        switch name {
        case "AddToPlaylistSheet": sheet { AddToPlaylistSheet(archiveID: film) }
        case "CreateChannelSheet": cover { shotsCreateChannelTV() }
        case "EpisodePlayerScreen":
            if let series = s.series, let episode = s.episode {
                cover { EpisodePlayerScreen(series: series, initialEpisode: episode) }
            } else { missing() }
        case "FilterPanel":
            page {
                FilterPanel(facets: CatalogFacet.allCases,
                            options: { store.dbFacetOptions($0, given: CatalogFacets()) },
                            selection: .constant(CatalogFacets()), close: {})
            }
        case "FullTextReader": cover { FullTextReader(title: s.item.title, text: s.item.synopsis ?? s.item.title) }
        case "GetSubtitlesView": cover { GetSubtitlesView(item: s.item) }
        case "GoLiveTV": cover { GoLiveTV(film: s.item, onGoLive: { _ in }, onCancel: {}) }
        case "JoinRoomTV": page { JoinRoomTV() }
        case "KidsGroupView": page { shotsKidsGroup(KidsGroup(title: "Popeye", items: s.items)) }
        case "LoadErrorView": shotsLoadError("The catalog could not be read.")
        case "PlayerScreen":
            if let url = s.item.videoURLParsed { cover { PlayerScreen(url: url, archiveID: film, catalogItem: s.item) } } else { missing() }
        case "PlaylistDetailView": page { PlaylistDetailView(playlistID: "sample") }
        case "PosterZoomView": cover { shotsPosterZoom(s.item) }
        case "PublicDomainView": page { PublicDomainView() }
        case "ShareSheet": cover { ShareSheet(item: s.item) }
        case "ScreensaverHomeView": page { ScreensaverHomeView() }
        case "SharedListView": page { SharedListView(shared: PlaylistShare.Shared(name: listName, archiveIDs: sample)) }
        case "StudioMixerTV":
            cover {
                StudioMixerTV(health: StudioHealth(), filmGain: 1, micGain: 1, duckEnabled: true, filmPaused: false,
                              onFilmGain: { _ in }, onMicGain: { _ in }, onDuck: { _ in }, onTogglePause: {}, onDone: {})
            }
        case "VersionPickerView":
            cover {
                VersionPickerView(archiveID: film, versions: [], isLoading: false, pipelineChoiceName: nil, onChoose: { _ in })
            }
        default: missing()
        }
    }

    // MARK: - Mac

    #elseif os(macOS)
    @ViewBuilder private func screen(_ s: Sample) -> some View {
        switch name {
        case "AddToPlaylistSheet": sheet { AddToPlaylistSheet(archiveID: film) }
        case "ArrangeChannelsSheet": sheet { shotsArrangeChannelsMac(s.guide) }
        case "CaptionDiagnosticsView": page { CaptionDiagnosticsView() }
        case "CartoonView": page { CartoonView() }
        case "ChannelPlayer": ChannelPlayer(lineup: s.items, startOffset: 0, muted: true)
        case "ChannelWindowPlayer":
            if !s.guide.isEmpty {
                ChannelWindowPlayer(tune: ChannelTuneIn(channels: s.guide, index: 0,
                                                       lineup: ChannelLineup(items: s.items), weave: { $0 }))
            } else { missing() }
        case "ClipBrowserSheet": sheet { ClipBrowserSheet(onAdd: { _ in }) }
        case "CreateChannelSheet": sheet { shotsCreateChannelMac() }
        case "EpisodePlayer":
            if let series = s.series, let episode = s.episode {
                EpisodePlayer(context: EpisodeContext(series: series, episode: episode))
            } else { missing() }
        case "ExportSettingsSheet": sheet { shotsExportSettings() }
        case "FilteredGridView": page { FilteredGridView(route: BrowseFilterRoute(title: "1940s", decade: 1940)) }
        case "GetSubtitlesView": sheet { GetSubtitlesView(item: s.item) }
        case "GridView": page { GridView(title: listName, items: s.items) }
        case "JoinRoomSheet": sheet { shotsJoinRoom() }
        case "MarkClipView": sheet { MarkClipView(item: s.item, onAdd: { _ in }) }
        case "PartyPlayView": page { PartyPlayView() }
        case "PlayerWindow": PlayerWindow(item: s.item)
        case "ProjectEditorView": ProjectEditorView(document: ClipProjectDocument())
        case "PublicDomainView": page { PublicDomainView() }
        case "PublishSheet":
            sheet { PublishSheet(project: ClipProject(), publisher: PublishService(), exporter: ExportService()) }
        case "PublishingSettingsView": page { shotsPublishingSettings() }
        case "ScreensaverView": ScreensaverView()
        case "SettingsView": SettingsView()
        case "SharedListView": page { SharedListView(shared: PlaylistShare.Shared(name: listName, archiveIDs: sample)) }
        case "StudioRescheduleSheet":
            sheet {
                StudioRescheduleSheet(show: StudioScheduledShow(
                    broadcastID: "sample", streamID: "sample", archiveID: film, copy: nil, title: s.item.title,
                    description: "", start: Date().addingTimeInterval(86400), privacy: YouTubePrivacy.unlisted.rawValue))
            }
        case "StudioSaveSetupSheet": sheet { StudioSaveSetupSheet(suggested: "Movie night") }
        case "StudioScheduleSheet": sheet { StudioScheduleSheet(film: s.item, copy: nil, privacy: .unlisted) }
        case "StudioWindowView": StudioWindowView()
        case "SupercutSheet": sheet { SupercutSheet(model: EditorModel(document: ClipProjectDocument())) }
        case "VoiceoverPanel": page { Form { shotsVoiceover(EditorModel(document: ClipProjectDocument())) } }
        default: missing()
        }
    }
    #endif
}

#if os(iOS)
/// The controls read a running show; these are the values of a quiet one.
private struct ShotsStudioControls: View {
    @State private var layout: StudioLayout = .corner
    @State private var filmGain = 1.0
    @State private var micGain = 1.0
    @State private var filmMuted = false
    @State private var micMuted = false
    @State private var duck = true
    @State private var card: StudioOverlay.Card?
    @State private var lowerThird = false

    var body: some View {
        StudioControlsSheet(layout: $layout, filmGain: $filmGain, micGain: $micGain, filmMuted: $filmMuted,
                            micMuted: $micMuted, duckEnabled: $duck, card: $card, showLowerThird: $lowerThird,
                            audio: StudioAudioHealth(), health: StudioHealth(), filmFramesPerSecond: 24,
                            cameraFramesPerSecond: 30, onEnd: {})
    }
}
#endif
#endif
