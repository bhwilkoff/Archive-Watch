#if os(tvOS)
import SwiftUI
import AVKit
import SwiftData

// Full-screen episode player with prev/next transport.
//
// Owns its own `currentEpisode` state so the parent SeriesDetailView
// can present it once and let the user walk the entire series without
// dismiss/re-present cycles. Keeps per-episode watch progress in
// SwiftData (keyed on the episode's archiveID, same as film-side).
//
// When the user presses the up arrow on the Siri Remote, AVPlayerVC's
// own overlay surfaces — no need for us to render custom transport
// ourselves. Instead we overlay compact prev/next buttons as peer
// controls so they're reachable without pausing.

struct EpisodePlayerScreen: View {
    let series: Series
    let initialEpisode: Episode

    @Environment(AppStore.self) private var store   // #83: idle-screensaver gate
    @State private var currentEpisode: Episode
    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var promptObserver: Any?      // #1: 1s tick to gate the Next-Episode prompt
    @State private var endObserver: NSObjectProtocol?
    /// The episode the CURRENT player was built for. `currentEpisode` has
    /// already advanced when the old player is torn down, so its position is
    /// saved under this one, never the next episode's.
    @State private var playingEpisode: Episode?
    /// A resume position applied once the item is ready (a seek before then
    /// can be dropped by a resource-loader-backed item).
    @State private var pendingSeek: Double?
    /// Audio Sync (tvOS-DESIGN §8.2a) for the episode on screen, and the
    /// moment to come back to when it rebuilds the player.
    @State private var audioOffset: Double = 0
    @State private var audioSyncResume: Double?
    /// The search for a copy that plays (§8.0), and the one it found.
    @State private var rescue = CopyRescue()
    @State private var otherCopy: URL?
    @State private var playingFile: URL?
    @State private var retried = false
    @State private var watched = 0
    @State private var showNextPrompt = false
    @State private var freezeGuard = PlaybackFreezeGuard()
    @State private var nowPlaying = NowPlayingController()
    @State private var streamLoader: ResilientStreamLoader?
    @State private var statusObserver: NSKeyValueObservation?
    @State private var timeoutTask: Task<Void, Never>?
    @State private var playback: PlaybackState = .loading
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    // A genuinely broken item (bad/missing URL, decode failure, or a load
    // that never readies) must not sit on an indefinite spinner — surface a
    // clear, actionable state. (CLAUDE.md: error states must be user-visible.)
    private enum PlaybackState: Equatable {
        case loading
        case ready
        case failed(String)
    }
    // If the item hasn't reached readyToPlay within this window, treat it as
    // failed. Generous: cold Archive nodes can take 8-15s to first frame.
    private let loadTimeout: Duration = .seconds(30)

    init(series: Series, initialEpisode: Episode) {
        self.series = series
        self.initialEpisode = initialEpisode
        _currentEpisode = State(initialValue: initialEpisode)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if case .failed(let message) = playback {
                failureView(message)
            } else if let player {
                // Episode-aware native player (#9): adds Next/Previous Episode
                // (contextual end-of-episode prompt + transport-bar menu) on top
                // of the native transport. Auto-advance on end still applies.
                EpisodeAVPlayerContainer(
                    player: player,
                    hasPrev: series.episode(before: currentEpisode) != nil,
                    hasNext: series.episode(after: currentEpisode) != nil,
                    liveCaptionURL: currentEpisode.videoURLParsed,
                    showNextPrompt: showNextPrompt,
                    audioOffset: audioOffset,
                    onAudioOffset: { setAudioOffset($0) },
                    onPrev: { if let p = series.episode(before: currentEpisode) { currentEpisode = p } },
                    onNext: { if let n = series.episode(after: currentEpisode) { currentEpisode = n } }
                )
                    .ignoresSafeArea()
            } else {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .onAppear { store.isPlayingVideo = true; setupPlayer(for: currentEpisode) }
        .onDisappear { store.isPlayingVideo = false; teardownPlayer(finalPersist: true) }
        .onChange(of: currentEpisode) { _, new in
            audioOffset = 0
            rescue = CopyRescue(); otherCopy = nil; retried = false
            teardownPlayer(finalPersist: true)
            setupPlayer(for: new)
        }
    }

    // MARK: - Failure state

    @ViewBuilder
    private func failureView(_ message: String) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 64))
                .foregroundStyle(.yellow)
            Text("Can't play this episode")
                .font(.system(size: TVType.heading, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: TVType.meta))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            HStack(spacing: 20) {
                Button {
                    rescue = CopyRescue(); otherCopy = nil; retried = false
                    teardownPlayer(finalPersist: false)
                    playback = .loading
                    setupPlayer(for: currentEpisode)
                } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                }
                .primaryButton()

                Button {
                    dismiss()
                } label: {
                    Text("Back")
                }
                .secondaryButton()
            }
            .padding(.top, 12)
        }
    }

    /// The movie player's order (§8.0): another copy, then this one again, then say so.
    /// One failure used to end the episode.
    private func couldNotPlay(_ message: String) {
        let episode = currentEpisode
        let played = player?.currentTime().seconds ?? 0
        let at = played.isFinite && played > 5 ? played : pendingSeek
        let midEpisode = played.isFinite && played > 30
        if !midEpisode, TVAssetChooser.giveUpOnRemux(of: playingFile) {
            teardownPlayer(finalPersist: false)
            playback = .loading
            audioSyncResume = at
            setupPlayer(for: episode)
            return
        }
        teardownPlayer(finalPersist: midEpisode)
        playback = .loading
        Task { @MainActor in
            // No network is nobody's bad copy: wait for it, then play this one.
            if !NetworkMonitor.shared.isUp {
                let up = await NetworkMonitor.shared.comes()
                guard currentEpisode == episode, player == nil, playback == .loading else { return }
                guard up else { playback = .failed("This Apple TV isn't connected to the internet."); return }
                audioSyncResume = at
                setupPlayer(for: episode)
                return
            }
            let other = midEpisode && !retried ? nil : await rescue.next()
            guard currentEpisode == episode, player == nil, playback == .loading else { return }
            if let other { otherCopy = other }
            else if !retried { retried = true; if !midEpisode { otherCopy = nil } }
            else { playback = .failed(message); return }
            audioSyncResume = at
            awdiag("AWLIFE episode %@ COPY -> %@ at=%.0f", episode.archiveID, (other ?? otherCopy)?.absoluteString ?? "its own", at ?? 0)
            setupPlayer(for: episode)
        }
    }

    // MARK: - Player lifecycle

    private func setupPlayer(for episode: Episode) {
        guard let own = episode.videoURLParsed else {
            playback = .failed("This episode doesn't have a playable video link.")
            return
        }
        var url = otherCopy ?? ArchiveVersions.preferredURL(for: episode.archiveID, default: own)
        rescue.begin(title: episode.archiveID, playing: url, own: own, baked: nil,
                     runtime: episode.runtimeSeconds.map(Double.init))
        #if DEBUG
        if let n = ProcessInfo.processInfo.environment["AW_FAIL_COPIES"].flatMap(Int.init), rescue.tried.count < n,
           let nowhere = URL(string: "https://archive.org/download/aw-no-such-item-\(n)/none.mp4") { url = nowhere }
        #endif
        playback = .loading
        // Decision 072: ONE pipeline. The plain-URL branch (Decision 067's
        // trade for the system's generated captions) gave up every bit of
        // Decisions 021/031/034 resilience for a track that, measured on this
        // tvOS 27 beta, is offered and almost never emits — while archive.org's
        // idle resets made the plain path stall and "refresh". Our own engine
        // captions these titles (Decision 068); the loader carries them all.
        // ONE chooser for every tvOS surface -- see TVAssetChooser for why
        // tvOS 27 needs HLS and why the movie and episode players must not
        // decide this separately.
        playingFile = url
        let (item, loader) = TVAssetChooser.makeItem(for: url, audioOffset: audioOffset)
        streamLoader = loader
        // Show the episode title in the transport, and suppress the MP4's bogus
        // embedded creation year (epoch-0 -> "1969") the same way the movie
        // player does (see suppressedDateMetadata).
        item.externalMetadata =
            [metaEntry(.commonIdentifierTitle, episode.title),
             episode.overview.flatMap { $0.isEmpty ? nil : metaEntry(.commonIdentifierDescription, $0) }]
                .compactMap { $0 }
            + suppressedDateMetadata()
        let p = AVPlayer(playerItem: item)
        if LaunchDiag.enabled { p.isMuted = true }
        tunePlaybackBuffering(item: item, player: p)
        player = p
        freezeGuard.attach(to: p, item: item)
        nowPlaying.begin(posterURL: episode.stillURLParsed ?? series.posterURLParsed,
                         item: item)

        playingEpisode = episode

        // Resume position for this particular episode, applied once ready.
        let archiveID = episode.archiveID
        let descriptor = FetchDescriptor<WatchProgress>(
            predicate: #Predicate<WatchProgress> { $0.archiveID == archiveID }
        )
        pendingSeek = nil
        if let existing = try? modelContext.fetch(descriptor).first,
           existing.positionSeconds > 10,
           !existing.isComplete {
            pendingSeek = existing.positionSeconds
        }
        if let carried = audioSyncResume {
            audioSyncResume = nil
            pendingSeek = carried
        }

        // Watch the item reach readyToPlay or fail, so a broken stream becomes
        // a visible error instead of a forever-spinner. KVO can fire off-main;
        // hop back to the main actor before touching view state.
        statusObserver = item.observe(\.status, options: [.new]) { observed, _ in
            Task { @MainActor in
                guard player === p else { return }
                switch observed.status {
                case .readyToPlay:
                    playback = .ready
                    timeoutTask?.cancel()
                    if let at = pendingSeek {
                        _ = await p.seek(to: CMTime(seconds: at, preferredTimescale: 600))
                        guard player === p else { return }
                        pendingSeek = nil
                    }
                    p.play()   // start on ready — robust across Next/Prev episode
                               // swaps where .onAppear { play() } won't re-fire
                case .failed:
                    let detail = observed.error?.localizedDescription
                        ?? "The video couldn't be loaded."
                    timeoutTask?.cancel()
                    couldNotPlay(detail)
                default:
                    break
                }
            }
        }

        // Backstop: if the item never readies (silent stall), fail visibly.
        timeoutTask?.cancel()
        timeoutTask = Task { @MainActor in
            try? await Task.sleep(for: loadTimeout)
            guard !Task.isCancelled else { return }
            if playback == .loading {
                couldNotPlay("This episode is taking too long to load. The source may be temporarily unavailable.")
            }
        }

        watched = 0
        let interval = CMTime(seconds: 5, preferredTimescale: 600)
        let seriesID = series.seriesID
        let episodeTitle = episode.title
        timeObserver = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            Task { @MainActor in
                // A tick queued before a rebuild belongs to the old player.
                guard player === p else { return }
                if p.rate > 0 { watched += 5 }
                if watched == 30 { rescue.held() }
                if watched >= 60 { retried = false }
                persistProgress(at: time.seconds,
                                duration: p.currentItem?.duration.seconds,
                                for: archiveID,
                                seriesID: seriesID,
                                episodeTitle: episodeTitle)
                SyncNudge.nudge(modelContext, periodic: p.rate > 0)
            }
        }

        // #1: gate the auto-surfacing Next-Episode prompt to the first 3s + last
        // 15s of the episode (a 1s tick — finer than the 10s progress observer).
        let promptInterval = CMTime(seconds: 1, preferredTimescale: 600)
        promptObserver = p.addPeriodicTimeObserver(forInterval: promptInterval, queue: .main) { time in
            let t = time.seconds
            let d = p.currentItem?.duration.seconds ?? 0
            let show = t < 3 || (d > 0 && d.isFinite && d - t <= 15)
            // Delivered on the main queue (queue: .main above).
            MainActor.assumeIsolated {
                if show != showNextPrompt { showNextPrompt = show }
            }
        }

        // Auto-advance when the current item finishes.
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item, queue: .main,
        ) { _ in
            Task { @MainActor in
                if let next = series.episode(after: episode) {
                    currentEpisode = next
                }
            }
        }
    }

    /// Rebuild through the remux with the sound moved, at the same moment.
    private func setAudioOffset(_ seconds: Double) {
        guard abs(seconds - audioOffset) >= 0.05,
              let at = player?.currentTime().seconds else { return }
        audioSyncResume = at.isFinite && at > 0.5 ? at : nil
        audioOffset = seconds
        awdiag("AWLIFE episode AUDIO SYNC %+.1f resumeAt=%.1f", seconds, audioSyncResume ?? -1)
        teardownPlayer(finalPersist: true)
        setupPlayer(for: currentEpisode)
    }

    private func teardownPlayer(finalPersist: Bool) {
        if let obs = timeObserver { player?.removeTimeObserver(obs) }
        if let obs = promptObserver { player?.removeTimeObserver(obs); promptObserver = nil }
        if let e = endObserver { NotificationCenter.default.removeObserver(e); endObserver = nil }
        showNextPrompt = false
        freezeGuard.detach()
        nowPlaying.end()
        if finalPersist, let p = player, pendingSeek == nil {
            let ep = playingEpisode ?? currentEpisode
            persistProgress(at: p.currentTime().seconds,
                            duration: p.currentItem?.duration.seconds,
                            for: ep.archiveID,
                            seriesID: series.seriesID,
                            episodeTitle: ep.title)
            SyncNudge.nudge(modelContext)
        }
        playingEpisode = nil
        pendingSeek = nil
        player?.pause()
        // No item, no pipeline: a paused player keeps streaming on tvOS.
        player?.replaceCurrentItem(with: nil)
        player = nil
        timeObserver = nil
        streamLoader = nil
        statusObserver?.invalidate()
        statusObserver = nil
        timeoutTask?.cancel()
        timeoutTask = nil
    }

    private func persistProgress(at position: Double, duration: Double?,
                                 for archiveID: String,
                                 seriesID: String,
                                 episodeTitle: String) {
        // A held resume seek means the playhead is not the viewer's position.
        guard pendingSeek == nil else { return }
        // The shared write path: history (first watch, play count, completed)
        // is kept the same way as for films.
        WatchProgress.record(in: modelContext, archiveID: archiveID,
                             position: position, duration: duration,
                             seriesID: seriesID, episodeTitle: episodeTitle)
    }
}

#endif
