#if os(iOS)
import SwiftUI
import AVKit
import AVFoundation
import SwiftData

// Touch-native player: AVPlayerViewController (free transport, scrubber, AirPlay,
// PiP) built on the SHARED Core `ResilientStreamLoader` (Decision 021) so Archive's
// idle-connection resets are handled identically to tvOS. Resumes from + persists
// WatchProgress (SwiftData), which syncs to the Apple TV via CloudKit.
//
// Continuous play (#10 / F4): an optional `PlaybackQueue` supplies the next item to
// play when the current one ends. The Coordinator swaps it in on the SAME AVPlayer
// (`replaceCurrentItem`) so playback is seamless — episodes binge-advance, movies
// autoplay per the user's AutoplayMode (off → queue returns nil → stops).
/// A label with breathing room, so a caption is not flush against its backing.
final class PaddedLabel: UILabel {
    private let inset = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: inset)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + inset.left + inset.right,
                      height: s.height + inset.top + inset.bottom)
    }
}

struct PlayerView: UIViewControllerRepresentable {
    let archiveID: String
    let videoURL: URL?
    /// The film's running time from the catalog: the loopback proxy paces its
    /// delivery by the film's bitrate (size ÷ running time; `ProxyPace`).
    var runtimeSeconds: Double? = nil
    var queue: PlaybackQueue?
    // Shown in the title+description overlay that fades with the transport
    // controls (AVPlayerViewController shows no title on iOS, so this overlay is
    // the only place the user sees what's playing).
    var overlayTitle: String = ""
    var overlaySubtitle: String? = nil
    var overlayDescription: String? = nil
    // When present, the player loads this HLS playlist (MP4 + WebVTT) instead of
    // the bare MP4, so AVPlayerViewController shows native subtitles (Decision 039).
    var subtitleHLSURL: URL? = nil
    /// The published WebVTT, so the track can be CHECKED against what is
    /// actually said rather than trusted (SubtitleReview).
    var publishedVTTURL: URL? = nil
    /// Called when the title will never play, so the host can close the player
    /// and say so instead of leaving a spinner up indefinitely.
    var onUnplayable: ((String) -> Void)? = nil
    /// Transcribe the streaming audio when the film carries no subtitle track —
    /// the viewer's own Settings switch (SubtitleAccountSection).
    private var liveCaptionsEnabled: Bool { LiveCaptions.transcribeWhenMissing }
    /// The viewer's caption-type choice from the subtitles sheet; nil = the
    /// default path (file when published, else automatic).
    var captionChoice: CaptionPlaybackChoice? = nil
    /// Handed the live `AVPlayer` once it exists, so Watch Together Studio can
    /// add its OUTPUTS to the same item (iOS-DESIGN §8.8). Called again on a
    /// rebuild — a Decision-077 copy fallback brings a new player, exactly as
    /// it brings a new SharePlay coordinator. Adding an output is not a
    /// parallel transport, so §8.1 holds.
    var onPlayerReady: ((AVPlayer) -> Void)? = nil
    /// A tap anywhere on the video, seen ALONGSIDE the player's own (it never
    /// cancels them): Channels shows its channel strip with the controls
    /// (iOS-DESIGN §2.5d).
    var onTap: (() -> Void)? = nil
    /// Reaches the coordinator from SwiftUI, for the in-player caption
    /// capsule (§8.5's overlay pattern).
    var handle: PlayerHandle? = nil

    func onTapVideo(_ action: @escaping () -> Void) -> PlayerView {
        var copy = self
        copy.onTap = action
        return copy
    }

    func controlled(by handle: PlayerHandle) -> PlayerView {
        var copy = self
        copy.handle = handle
        return copy
    }

    private static func startingChoice(archiveID: String, hls: URL?) -> CaptionPlaybackChoice {
        CaptionPreference.start(hasFile: hls != nil
            || SubtitleStore.cachedVTT(for: archiveID) != nil
            || OfflineLibrary.subtitleURL(for: archiveID) != nil)
    }

    /// Play a movie/standalone item. Pass `store` to enable movie autoplay
    /// (gated by `store.autoplayMode`; .off means play just this one).
    init(item: Catalog.Item, autoplayIn store: AppStore? = nil,
         onUnplayable: ((String) -> Void)? = nil,
         captionChoice: CaptionPlaybackChoice? = nil,
         onPlayerReady: ((AVPlayer) -> Void)? = nil,
         startAt: TimeInterval? = nil) {
        self.captionChoice = captionChoice
            ?? Self.startingChoice(archiveID: item.archiveID, hls: item.subtitleHLSURL)
        startOffset = startAt
        self.onPlayerReady = onPlayerReady
        archiveID = item.archiveID
        runtimeSeconds = item.runtimeSeconds.map { Double($0) }
        // Honour the viewer's chosen copy (ArchiveVersions). Rebuilt from the
        // stored file name, so this needs no network and cannot delay playback.
        videoURL = item.videoURLParsed.map {
            ArchiveVersions.preferredURL(for: item.archiveID, default: $0)
        }
        subtitleHLSURL = item.subtitleHLSURL
        publishedVTTURL = item.publishedVTTURL
        self.onUnplayable = onUnplayable
        queue = store.map { MovieAutoplayQueue(start: item, store: $0) }
        overlayTitle = item.title
        overlaySubtitle = [item.year.map(String.init), item.genres.first]
            .compactMap { $0 }.joined(separator: " · ")
        overlayDescription = item.synopsis
    }
    /// Play a TV episode. Pass `series` to binge-advance to the next episode on
    /// end; `onAdvance` reports the new archiveID so a host view's episode state
    /// stays truthful (manual prev/next relies on it).
    init(episode: Episode, in series: Series? = nil,
         startAt: TimeInterval? = nil,
         captionChoice: CaptionPlaybackChoice? = nil,
         onUnplayable: ((String) -> Void)? = nil,
         onAdvance: ((String) -> Void)? = nil) {
        startOffset = startAt
        self.captionChoice = captionChoice
            ?? Self.startingChoice(archiveID: episode.archiveID, hls: nil)
        self.onUnplayable = onUnplayable
        archiveID = episode.archiveID
        videoURL = episode.videoURLParsed
        queue = series.map { EpisodeQueue(series: $0, start: episode) }
        self.onAdvance = onAdvance
        overlayTitle = episode.title
        overlayDescription = episode.overview
    }

    /// Tune into a channel lineup (programs + woven commercials), starting the
    /// first item at `startOffset` (join-in-progress, #92) and playing straight
    /// through. Channel playback ignores per-title resume — live TV doesn't.
    init?(lineup: [Catalog.Item], startOffset: TimeInterval) {
        guard let first = lineup.first(where: { $0.videoURLParsed != nil }) else { return nil }
        archiveID = first.archiveID
        videoURL = first.videoURLParsed
        queue = LineupQueue(lineup: lineup, startAt: first.archiveID)
        self.startOffset = startOffset
        persistsProgress = false   // live TV: no resume, no Watched pollution
        overlayTitle = first.title
        overlayDescription = first.synopsis
    }

    /// One title of a playlist (§4.3b): the rest follow it whatever the Autoplay
    /// setting says, and each saves its own place, unlike a channel.
    init(playlist items: [Catalog.Item], at index: Int,
         onUnplayable: ((String) -> Void)? = nil,
         onFinished: (() -> Void)? = nil,
         onAdvance: ((String) -> Void)? = nil) {
        self.init(item: items[index], onUnplayable: onUnplayable)
        queue = LineupQueue(lineup: items, startAt: items[index].archiveID, from: index)
        self.onAdvance = onAdvance
        self.onFinished = onFinished
    }

    private var onAdvance: ((String) -> Void)? = nil
    /// A list has played out; a film with nothing after it stays on its last frame.
    private var onFinished: (() -> Void)? = nil
    private var startOffset: TimeInterval? = nil
    private var persistsProgress = true

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        let c = Coordinator(archiveID: archiveID, ctx: ctx, queue: queue, onAdvance: onAdvance, onFinished: onFinished,
                            persistsProgress: persistsProgress)
        c.onUnplayable = onUnplayable
        // A captioned film that drops to the plain MP4 loses its subtitle track
        // with it; live captions are what should take over there.
        c.liveCaptionsAllowed = liveCaptionsEnabled
        c.inStudio = onPlayerReady != nil
        return c
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        // NO PiP IN THE STUDIO (the only caller that passes onPlayerReady).
        // A host who swipes home mid-show would get a floating film while the
        // camera and encoder are suspended and the audience sees a frozen
        // frame; the Studio puts up a card instead (launch audit, iOS).
        let inStudio = onPlayerReady != nil
        vc.allowsPictureInPicturePlayback = !inStudio     // PiP button (#1)
        vc.canStartPictureInPictureAutomaticallyFromInline = !inStudio
        vc.speeds = AVPlaybackSpeed.systemDefaultSpeeds   // native speed menu (#7, iOS 16+)
        vc.updatesNowPlayingInfoCenter = true             // lock-screen / Control Center
        vc.delegate = context.coordinator
        context.coordinator.playerVC = vc
        context.coordinator.handle = handle
        handle?.coordinator = context.coordinator
        context.coordinator.markLive()
        // In-app picture-in-picture (iOS-DESIGN §4.4a): a new film ends the
        // one floating in PiP, and this player can step aside for its own.
        PiPKeeper.shared.endFloating()
        context.coordinator.dismissScreen = { [dismiss] in dismiss() }
        if onTap != nil {
            context.coordinator.onTap = onTap
            let tap = UITapGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.videoTapped))
            tap.cancelsTouchesInView = false
            tap.delegate = context.coordinator
            vc.view.addGestureRecognizer(tap)
        }

        // iOS/iPadOS REQUIRE an active .playback audio session or AVPlayer
        // frequently fails to start, stalls, or plays silently — especially with
        // our custom resource loader (Decision 021) or when the ringer is silent.
        // tvOS doesn't need this; this is the main iOS-vs-tvOS playback gap.
        //
        // NOT IN THE STUDIO. The Studio has already set a recording session
        // for the show; resetting it to .playback here and having the Studio
        // set it back put three category changes under a playing film, a
        // camera and a microphone — the film lost its broadcast audio or
        // paused, and the camera stalled after one frame (iPhone 12,
        // 2026-09-24). A .playAndRecord session plays the film just as well.
        if !inStudio {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }

        // The caption-type choice reshapes the ASSET (owner 2026-08-26): the
        // file rides the captioned-HLS wrapper; Automatic/Off take the plain
        // paths where the engine (or nothing) captions. Applied at playback
        // start — the sheet's picker is read here.
        let effectiveHLS = (captionChoice == .automatic || captionChoice == .off)
            ? nil : subtitleHLSURL
        // Receiver-fetchable URLs for AirPlay (A0) — see Coordinator.directVideoURL.
        context.coordinator.directVideoURL = videoURL
        context.coordinator.directHLSURL = effectiveHLS
        context.coordinator.fullSubtitleHLS = subtitleHLSURL
        context.coordinator.publishedVTT = publishedVTTURL
        context.coordinator.currentChoice = captionChoice ?? (subtitleHLSURL != nil ? .file : .automatic)
        context.coordinator.publishChoice()

        // DOWNLOADED FIRST (Decision 099). A film on disk is a plain local file:
        // no resilient loader, no HLS wrapper, no node resolution — none of that
        // machinery exists to solve a problem a `file://` URL has. It is also the
        // one asset shape that works with the radio off, which is the point.
        // `context.coordinator.directVideoURL` keeps the REMOTE url so AirPlay
        // still has something a receiver can fetch (Decision 051).
        // Not in a room: a downloaded file may be another copy than the host's.
        let localFileURL = StudioRoomCopy.isActive(for: archiveID)
            ? nil : OfflineLibrary.videoURL(for: archiveID)

        var pItem: AVPlayerItem
        if let local = localFileURL {
            pItem = AVPlayerItem(url: local)
        } else if effectiveHLS != nil, let mp4 = videoURL {
            // A CAPTIONED FILM PLAYS LIKE ANY OTHER ONE, and draws its published
            // words in the overlay. This is Decision 070, which tvOS has run
            // since August, finally carried to iOS and macOS — the memory note
            // that recorded scoping them out said in as many words that
            // "low-RAM iPhones plausibly have the same bomb". They do.
            //
            // The wrapper declares the whole MP4 as ONE segment, and a segment
            // is AVFoundation's atomic buffering unit, so
            // `preferredForwardBufferDuration` is ignored and the entire film
            // is pulled into memory. MEASURED on The Grapes of Wrath, 2.19 GB,
            // the film a viewer reported on 2026-09-11 as playing "about five
            // minutes and then stops" (tools/test_captioned_buffer_growth.swift,
            // one shape per process):
            //
            //     wrapper   4,195s buffered vs 300s asked (14x)   1,368 MB, climbing
            //     loader      193s buffered vs 300s asked         55 MB, flat
            //
            // A phone's media pipeline is jetsammed long before a feature ends,
            // and ~5 minutes is where a mobile link reaches that ceiling. This
            // was never a geography problem and never a bandwidth problem.
            //
            // Both captioned shapes carried it, not just ours: iOS 27 was
            // handed the PUBLISHED master directly so the system could offer a
            // generated track beside the authored one, and that playlist is the
            // same single segment (`#EXT-X-TARGETDURATION:7740`, one EXTINF).
            // Generation is redundant on a film that already has captions, so
            // nothing of value is lost with it.
            //
            // What IS lost is the native CC menu for these films; the transport
            // menu's caption-type control already covers the switch, exactly as
            // on tvOS. Restoring the menu means segmenting the playlist, which
            // needs fMP4 — Decision 106 already built that for tvOS 27
            // (MP4Fragmenter + LocalMediaServer) and it is the follow-up here.
            let (asset, loader) = ResilientStreamLoader.makeAsset(for: mp4)
            context.coordinator.loader = loader   // retain (delegate is held weakly)
            pItem = AVPlayerItem(asset: asset)
            context.coordinator.fallbackVideoURL = mp4
            context.coordinator.loaderIsPrimary = true
        } else if let hls = effectiveHLS {
            pItem = AVPlayerItem(url: hls)         // no MP4 to node-resolve; native HLS
        } else if let mp4 = videoURL, captionChoice == nil || captionChoice == .file,
                  SubtitleStore.cachedVTT(for: archiveID) != nil {
            // Subtitles fetched or transcribed on this device (SubtitleFinder).
            // These were served as a local HLS wrapper, which writes the film as
            // ONE segment exactly as the published one does — the same bomb,
            // one directory over. The cues render in the overlay instead.
            let (asset, loader) = ResilientStreamLoader.makeAsset(for: mp4)
            context.coordinator.loader = loader
            pItem = AVPlayerItem(asset: asset)
            context.coordinator.fallbackVideoURL = mp4
            context.coordinator.loaderIsPrimary = true
        } else if let url = videoURL,
                  SystemCaptions.prefersDirectPlayback(hasPublishedSubtitles: false) {
            // From 27 the system captions video that carries none — but only for
            // an ordinary asset. Through `aw-stream://` no subtitle track is
            // ever offered (measured on macOS 27, one shape per process), so the
            // resilient loader gives way here for films with no subtitles of
            // their own. `fallbackVideoURL` keeps the loader one stall away.
            //
            // Through the loopback proxy, PACED (Decision 147): the player still
            // sees a plain MP4, so the system still captions it (measured on
            // iOS 27 and tvOS 27 — segmented HLS loses the captions), but the
            // proxy decides how far ahead it downloads. iPhone 12, Brute Force,
            // 2 min, three runs: 36–37 MB, 0 stalls, startup 0.59–0.77 s,
            // against 66 MB and 0.97 s direct. The plain URL if it cannot start.
            let paced = LocalMediaServer.shared.proxyURL(for: url, durationSeconds: runtimeSeconds)
            pItem = AVPlayerItem(url: paced ?? url)
            context.coordinator.fallbackVideoURL = url
        } else if let url = videoURL {
            let (asset, loader) = ResilientStreamLoader.makeAsset(for: url)
            context.coordinator.loader = loader   // retain (delegate is held weakly)
            pItem = AVPlayerItem(asset: asset)
            // A mid-film failure here used to END THE FILM. Recovery was armed
            // on `fallbackVideoURL`, which only the captioned shapes set, so on
            // the path most films actually take the first `.failed` went
            // straight to "the copy may have been removed" and latched.
            context.coordinator.fallbackVideoURL = url
            context.coordinator.loaderIsPrimary = true
        } else {
            return vc
        }
        // Native title+description: AVPlayerViewController renders externalMetadata
        // in its own chrome, shown/hidden WITH the transport controls (the Apple TV
        // app's behavior). This replaces a custom overlay — it's controls-synced
        // for free and survives load.
        // `AW_PLAY_URL=<file path or url>`, DEBUG only: play THIS instead of
        // the film — the lip-sync stimulus (WATCH-TOGETHER §9.dddddd), as the
        // Mac's door does. Gated for the same reason: honouring it in a
        // release build would let anyone make the player fetch anything.
        let playURLOverride: URL? = {
            #if DEBUG
            guard let s = ProcessInfo.processInfo.environment["AW_PLAY_URL"], !s.isEmpty else { return nil }
            if s.contains("://") { return URL(string: s) }
            // A bare name is in the app's own Documents — where `devicectl
            // device copy to --domain-type appDataContainer` can put a file.
            // Not tmp: the system empties it between launches, and a door
            // whose file has gone never reaches a show.
            return s.hasPrefix("/") ? URL(fileURLWithPath: s)
                : URL.documentsDirectory.appendingPathComponent(s)
            #else
            return nil
            #endif
        }()
        if let playURLOverride { pItem = AVPlayerItem(url: playURLOverride) }
        #if DEBUG
        // Research door (owner 2026-09-28, "keep direct, research a hybrid"):
        // AW_PLAY_PATH=direct|proxy|hls forces the source so the OS's generated
        // captions and the bytes can be measured per path.
        let researchPath = ProcessInfo.processInfo.environment["AW_PLAY_PATH"]
        if let forced = researchPath, let url = videoURL {
            let local = forced == "hls" ? LocalMediaServer.shared.hlsURL(for: url)
                      : forced == "proxy" ? LocalMediaServer.shared.proxyURL(for: url, durationSeconds: runtimeSeconds) : url
            pItem = AVPlayerItem(url: local ?? url)
            awdiag("AWPLAYER research path=%@ runtime=%.0f url=%@", forced, runtimeSeconds ?? -1, (local ?? url).absoluteString)
        }
        #endif
        pItem.externalMetadata = playerExternalMetadata(title: overlayTitle, subtitle: overlaySubtitle,
                                                        description: overlayDescription)
        context.coordinator.fallbackMetadata = pItem.externalMetadata
        if let url = context.coordinator.fallbackVideoURL {
            context.coordinator.rescue.begin(title: archiveID, playing: url, own: url, baked: nil,
                                             runtime: runtimeSeconds)
            #if DEBUG
            // Harness door, as on Apple TV: the first AW_FAIL_COPIES copies are not there.
            if ProcessInfo.processInfo.environment["AW_FAIL_COPIES"] != nil,
               let nowhere = URL(string: "https://archive.org/download/aw-no-such-item/none.mp4") {
                pItem = AVPlayerItem(url: nowhere)
            }
            #endif
        }
        pItem.preferredForwardBufferDuration = 300
        let player = AVPlayer(playerItem: pItem)
        #if DEBUG
        if researchPath != nil {
            // The phone has no nettop: AVFoundation's own access log carries the
            // three numbers that matter — bytes, stalls, startup — plus the buffer.
            Task { @MainActor in
                let t0 = Date()
                for _ in 0..<8 {
                    try? await Task.sleep(for: .seconds(15))
                    guard let it = player.currentItem else { continue }
                    let ev = it.accessLog()?.events ?? []
                    let bytes = ev.reduce(Int64(0)) { $0 + $1.numberOfBytesTransferred }
                    let stalls = ev.reduce(0) { $0 + $1.numberOfStalls }
                    let startup = ev.first?.startupTime ?? -1
                    let now = player.currentTime().seconds
                    let ahead = it.loadedTimeRanges.map { $0.timeRangeValue }
                        .first { $0.start.seconds <= now && now <= $0.end.seconds }
                        .map { $0.end.seconds - now } ?? 0
                    awdiag("AWPLAYER research +%.0fs bytes=%lldMB stalls=%d startup=%.2fs ahead=%.0fs pos=%.0f",
                           Date().timeIntervalSince(t0), bytes >> 20, stalls, startup, ahead, now)
                }
            }
            Task { @MainActor in
                let offered = await SystemCaptions.waitForLegibleOption(on: player, within: 30)
                awdiag("AWPLAYER research legibleOption=%@", offered ? "yes" : "no")
                // Seek once the item is live — a seek at creation was overridden by
                // the player's own start position (it opened on the credits).
                if let at = ProcessInfo.processInfo.environment["AW_AUTOPLAY_AT"].flatMap(Double.init) {
                    try? await Task.sleep(for: .seconds(3))
                    await player.seek(to: CMTime(seconds: at, preferredTimescale: 600))
                    awdiag("AWPLAYER research at=%.0f", player.currentTime().seconds)
                }
                if offered {
                    let sel = await SystemCaptions.selectIfWanted(on: player)
                    let text = await SystemCaptions.emitsCaptions(on: player, within: 90)
                    awdiag("AWPLAYER research selected=%@ captionText=%@", sel ? "yes" : "no", text ? "yes" : "no")
                }
            }
        }
        #endif
        #if DEBUG
        // Harness door: a silent player for device runs (never audible at the owner).
        if ProcessInfo.processInfo.environment["AW_MUTE"] == "1" { player.isMuted = true }
        // AW_MUTE=quiet: audio still renders, at 0.1% (caption research, 2026-09-28).
        if ProcessInfo.processInfo.environment["AW_MUTE"] == "quiet" { player.volume = 0.001 }
        #endif
        // SharePlay: main player only — never the caption scout (see
        // WatchTogether.attach). Re-attached on every build because a rebuilt
        // player carries a new coordinator.
        WatchTogether.shared.attach(player, archiveID: archiveID)
        // FOLLOW A ROOM (§11), if one was joined from Library. Beside
        // SharePlay's attach because they are the same kind of thing — one
        // syncs Apple devices in a call, the other syncs anything anywhere —
        // and this is where the `AVPlayer` exists. Silent from here (§11.2a).
        if let code = RoomJoin_iOS.shared.pending,
           RoomJoin_iOS.shared.pendingFilm.map({ $0 == archiveID }) ?? true {
            RoomJoin_iOS.shared.pending = nil
            RoomJoin_iOS.shared.pendingFilm = nil
            #if DEBUG
            // A door join makes no sound in the room the test phone sits in.
            if ProcessInfo.processInfo.environment["AW_ROOM_JOIN"] != nil { player.isMuted = true }
            #endif
            Task { @MainActor in
                await StudioSyncFollower.shared.join(code: code, player: player) { _ in }
            }
        }
        onPlayerReady?(player)
        vc.player = player
        context.coordinator.observe(player, item: pItem)
        PlaybackDiag.attach(item: pItem, player: player)   // no-op unless AW_PLAYBACK_DIAG=1

        // Channel join-in-progress beats per-title resume; otherwise resume.
        if let so = startOffset {
            if so > 5 { player.seek(to: CMTime(seconds: so, preferredTimescale: 600)) }
        } else if playURLOverride == nil, let p = context.coordinator.savedProgress(), p > 10 {
            player.seek(to: CMTime(seconds: p, preferredTimescale: 600))
        }
        player.play()

        // Live captions for a film with NO subtitle track: tap the audio that is
        // already streaming and transcribe it on device. Costs no extra bytes —
        // the player is decoding this audio regardless.
        // iOS 27+: the SYSTEM captions natively — its generated track sits in
        // the player's own subtitle menu (the owner's screenshot: Language ->
        // "English (US) Transcribed"), styled and toggled by native UI. Our
        // engine overlay drawing on top of that produced FLASHING double
        // captions (owner, 2026-08-27), and a custom switcher button was
        // chrome the native menu already replaces. The engine runs ONLY where
        // the system cannot: iOS 26. Native support, native UI, native APIs.
        if let local = localFileURL {
            // Offline. The published WebVTT came down with the film, so File
            // mode renders those human words through the overlay the engine
            // already draws into (see OfflineSubtitles for why not HLS).
            // Automatic still works with no network — the engine transcribes on
            // device — and the choice control means the two can never both draw.
            let choice = captionChoice
                ?? (OfflineLibrary.subtitleURL(for: archiveID) != nil ? .file : .automatic)
            if choice == .file, let subs = OfflineSubtitles(archiveID: archiveID) {
                context.coordinator.startOfflineSubtitles(subs, in: vc)
            } else if choice == .automatic, !SystemCaptions.isAvailable,
                      liveCaptionsEnabled, LiveCaptions.isSupported {
                context.coordinator.startLiveCaptions(url: local, in: vc)
            }
        } else if effectiveHLS == nil, captionChoice != .off,
                  let local = SubtitleStore.cachedVTT(for: archiveID) {
            // On-device subtitles, drawn in the same overlay.
            context.coordinator.startPublishedSubtitles(vtt: local, in: vc)
        } else if effectiveHLS != nil, let vtt = publishedVTTURL {
            // The published human words, drawn in the overlay — there is no
            // native track to carry them any more (see the asset branch above).
            context.coordinator.startPublishedSubtitles(vtt: vtt, in: vc)
            // ...and still CHECKED against what is being said, where we can
            // listen. A published file can belong to a different cut, or be
            // right and land seconds late (Decisions 062 / 073); the review now
            // decides which of the two renderers keeps the label rather than
            // whether to deselect a track.
            if !SystemCaptions.isAvailable, liveCaptionsEnabled, captionChoice != .off,
               LiveCaptions.isSupported, let src = videoURL {
                context.coordinator.reviewPublishedSubtitles(vtt: vtt, source: src, in: vc)
            }
        } else if !SystemCaptions.isAvailable,
           liveCaptionsEnabled, captionChoice != .off, LiveCaptions.isSupported,
           let src = videoURL {
            context.coordinator.startLiveCaptions(url: src, in: vc)
        }
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.persist(vc.player, syncNow: true)
        // Home refreshes Continue Watching and the widgets' snapshot.
        NotificationCenter.default.post(name: .awPlayerClosed, object: nil)
        // The screen closed BECAUSE picture-in-picture started: the film goes
        // on in the floating window, held by PiPKeeper, not paused here.
        if coordinator.isPiPActive { return }
        vc.player?.pause()
        // The engine's loop holds the coordinator strongly while it runs, so
        // it is stopped here or it transcribes a closed film (and its scout
        // keeps downloading it).
        coordinator.stopCaptions()
        // Closing the player leaves the room, as the Mac does — or it went on
        // polling and telling the host "I'm here" (audit A16).
        StudioSyncFollower.shared.leaveIfFollowing()
        coordinator.releaseAudioSession()
    }

    @MainActor
    final class Coordinator: NSObject, AVPlayerViewControllerDelegate, UIGestureRecognizerDelegate {
        var onTap: (() -> Void)?
        @objc func videoTapped() { onTap?() }
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        private(set) var archiveID: String
        let ctx: ModelContext
        let queue: PlaybackQueue?
        let onAdvance: ((String) -> Void)?
        let onFinished: (() -> Void)?
        let persistsProgress: Bool
        var loader: ResilientStreamLoader?
        weak var playerVC: AVPlayerViewController?
        private var timeObserver: Any?
        private var endObserver: NSObjectProtocol?
        private var backgroundObserver: NSObjectProtocol?
        private var foregroundObserver: NSObjectProtocol?
        private var interruptionObserver: NSObjectProtocol?
        private(set) var isPiPActive = false
        /// The Studio owns its own recording session (§8.2's exception).
        var inStudio = false
        weak var handle: PlayerHandle?
        /// The live engine's render loop, cancelled with the engine.
        private var liveCaptionsTask: Task<Void, Never>?
        private var rateObs: NSKeyValueObservation?
        /// Closes the SwiftUI screen the player sits in (its presenter's
        /// `dismiss`), so picture-in-picture leaves the app to browse.
        var dismissScreen: (() -> Void)?
        private weak var player: AVPlayer?
        // HLS-subtitle → resilient-MP4 fallback (non-faststart MP4s fail to start
        // as a single HLS segment; the loader handles moov-at-EOF via byte ranges).
        var fallbackVideoURL: URL?
        /// The playing asset IS the resilient loader — so a rebuild re-pins a
        /// storage node rather than trading captions away, and the start-hang
        /// timer below does not apply (a slow first moov read is not a fault).
        var loaderIsPrimary = false
        var fallbackMetadata: [AVMetadataItem] = []
        // AirPlay (backlog A0). A custom-scheme resource-loader asset CANNOT be
        // routed to an AirPlay receiver: the delegate that serves `aw-stream://`
        // lives on THIS device, so the receiver has no way to fetch the media.
        // Apple states video AirPlay is unsupported with a custom resource
        // loader, and every playback path here is loader-backed (Decisions 021 /
        // 031 / 034 for MP4, Config C for captioned HLS) — so AirPlay would have
        // failed on every title. When a route engages we swap to a URL the
        // RECEIVER can pull itself, and swap the resilient path back in when it
        // disengages. The loader's resume/failover cannot help on AirPlay anyway:
        // the receiver owns the connection, exactly the trade Decision 047
        // records for Roku.
        var directVideoURL: URL?          // published progressive MP4
        var directHLSURL: URL?            // published HLS — receiver-fetchable AND keeps captions
        /// The published wrapper regardless of the current choice — the
        /// in-player switcher needs it to restore File mode mid-play.
        var fullSubtitleHLS: URL?
        var currentChoice: CaptionPlaybackChoice?
        /// Drives the overlay for an ONLINE captioned film (see startPublishedSubtitles).
        var publishedSubtitleTask: Task<Void, Never>?
        /// The published WebVTT, kept so a caption-type switch can restart the overlay.
        var publishedVTT: URL?

        /// IN-PLAYER caption-type switching (owner 2026-08-27: tvOS has it in
        /// the transport menu; iOS only had the pre-play sheet picker). The
        /// choice reshapes the ASSET, so switching mid-play is an item swap
        /// at position — the same pattern the AirPlay route change uses.
        func setCaptionChoice(_ choice: CaptionPlaybackChoice, on vc: AVPlayerViewController) {
            guard choice != (currentChoice ?? .file) || currentChoice == nil else { return }
            currentChoice = choice
            publishChoice()
            guard let player = vc.player else { return }
            let pos = player.currentTime()
            directHLSURL = (choice == .file) ? fullSubtitleHLS : nil
            switch choice {
            case .file:
                stopLiveEngine()
                offlineSubtitleTask?.cancel(); offlineSubtitleTask = nil
                publishedSubtitleTask?.cancel(); publishedSubtitleTask = nil
                if let item = makeLocalItem() { swap(to: item, resumingAt: pos, on: player) }
                // The published words draw in the overlay whether the film is on
                // disk or streaming — there is no HLS wrapper to carry a track
                // in either case now (Decision 099 offline, Decision 070 online).
                if OfflineLibrary.videoURL(for: archiveID) != nil,
                   let subs = OfflineSubtitles(archiveID: archiveID) {
                    startOfflineSubtitles(subs, in: vc)
                } else if let vtt = publishedVTT {
                    startPublishedSubtitles(vtt: vtt, in: vc)
                }
            case .automatic:
                offlineSubtitleTask?.cancel(); offlineSubtitleTask = nil
                publishedSubtitleTask?.cancel(); publishedSubtitleTask = nil
                showsPublishedOverlay = false
                captionLabel?.isHidden = true
                if let item = makeLocalItem() { swap(to: item, resumingAt: pos, on: player) }
                // iOS 27+: the system captions the plain asset natively; our
                // engine would double-caption (the flashing). Engine only
                // where the system cannot (iOS 26).
                // The downloaded file is the source when there is one — the
                // remote URL is unreachable in the case this feature exists for.
                if !SystemCaptions.isAvailable, liveCaptions == nil, LiveCaptions.isSupported,
                   let src = OfflineLibrary.videoURL(for: archiveID) ?? directVideoURL {
                    startLiveCaptions(url: src, in: vc)
                }
            case .off:
                stopLiveEngine()
                offlineSubtitleTask?.cancel(); offlineSubtitleTask = nil
                publishedSubtitleTask?.cancel(); publishedSubtitleTask = nil
                showsPublishedOverlay = false
                captionLabel?.isHidden = true
                if let item = makeLocalItem() { swap(to: item, resumingAt: pos, on: player) }
            }
        }

        /// Whether this title has a subtitle FILE to choose, for the capsule.
        var hasCaptionFile: Bool {
            fullSubtitleHLS != nil || publishedVTT != nil
                || SubtitleStore.cachedVTT(for: archiveID) != nil
                || OfflineLibrary.subtitleURL(for: archiveID) != nil
        }

        func publishChoice() {
            handle?.choice = currentChoice ?? (hasCaptionFile ? .file : .automatic)
            handle?.hasFile = hasCaptionFile
        }

        private func stopLiveEngine() {
            liveCaptionsTask?.cancel(); liveCaptionsTask = nil
            liveCaptions?.stop(); liveCaptions = nil
        }

        /// Every caption renderer off: the screen closed, or the title changed.
        func stopCaptions() {
            stopLiveEngine()
            offlineSubtitleTask?.cancel(); offlineSubtitleTask = nil
            publishedSubtitleTask?.cancel(); publishedSubtitleTask = nil
        }

        /// Players on screen or floating. A player rebuilt in place (an
        /// episode chevron, a channel change) can be made before the old one
        /// is dismantled, so the session is released only when none is left.
        private static var livePlayers = 0
        private var countedLive = false

        func markLive() {
            guard !countedLive else { return }
            countedLive = true
            Self.livePlayers += 1
        }

        /// Give the session back so music another app was playing can resume.
        /// Not in the Studio, which restores its own (§8.2).
        func releaseAudioSession() {
            if countedLive { countedLive = false; Self.livePlayers -= 1 }
            guard !inStudio else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard Self.livePlayers <= 0 else { return }
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }

        private var externalObs: NSKeyValueObservation?
        private var isExternalActive = false
        /// How many times playback may be rebuilt through the resilient loader
        /// before the film is declared unplayable. This was a Bool — exactly
        /// one attempt for an entire feature.
        static let maxRecovery = 5
        private var recoveryAttempts = 0
        private var recoveryReset: DispatchWorkItem?
        /// True once every rebuild is spent; only then may a failure be reported
        /// to the viewer as an unplayable title.
        private var recoveryExhausted: Bool { recoveryAttempts >= Self.maxRecovery }
        /// Still on the captioned path — nothing has forced a drop to the
        /// resilient loader yet.
        private var onCaptionedPath: Bool { recoveryAttempts == 0 }
        private var statusObs: NSKeyValueObservation?
        private var fallbackWork: DispatchWorkItem?
        /// The search for a copy that plays (tvOS-DESIGN §8.0, one rule everywhere).
        let rescue = CopyRescue()
        private var switching = false
        /// Reports a title that will never play, so the host can dismiss and say
        /// so. Without it an unplayable item spins forever — see `loadWatchdog`.
        var onUnplayable: ((String) -> Void)?
        private var loadWatchdog: DispatchWorkItem?
        private var didReportUnplayable = false
        private var unplayableObs: NSKeyValueObservation?
        var liveCaptions: LiveCaptions?
        var captionLabel: UILabel?
        /// Drives the downloaded-subtitle overlay; cancelled on teardown.
        var offlineSubtitleTask: Task<Void, Never>?
        var liveCaptionsAllowed = true
        /// False while a published track is only being JUDGED — the
        /// player is already drawing its own subtitles, and a second
        /// set underneath them is the double-caption bug in miniature.
        var showsCaptionOverlay = true
        /// The FILE renderer's own gate, separate from the engine's
        /// `showsCaptionOverlay`. The two used to share one flag because they
        /// never ran together; an online captioned film now draws its published
        /// file WHILE the engine listens to judge it, and one flag for two
        /// writers is a fight over the same label.
        var showsPublishedOverlay = true
        private let captionStall = CaptionStallMonitor()   // Part (c): stutter → resilient MP4

        init(archiveID: String, ctx: ModelContext, queue: PlaybackQueue?,
             onAdvance: ((String) -> Void)? = nil, onFinished: (() -> Void)? = nil,
             persistsProgress: Bool = true) {
            self.archiveID = archiveID; self.ctx = ctx; self.queue = queue
            self.onAdvance = onAdvance
            self.onFinished = onFinished
            self.persistsProgress = persistsProgress
        }

        func observe(_ player: AVPlayer, item playerItem: AVPlayerItem) {
            self.player = player
            // Persist progress every 10s so resume survives a crash, not just dismiss.
            // The observer fires on the main queue, so assumeIsolated is safe and
            // keeps us out of Swift 6's nonisolated-capture warnings.
            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 5, preferredTimescale: 1), queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.persistCurrent() }
            }
            // A pause pushes progress at once, so another device resumes here.
            rateObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
                let paused = p.timeControlStatus == .paused
                MainActor.assumeIsolated { if paused { self?.persist(self?.player, syncNow: true) } }
            }
            registerEnd(for: playerItem)

            // AirPlay route engaged/disengaged — see `directVideoURL` above.
            externalObs = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] p, _ in
                let active = p.isExternalPlaybackActive
                MainActor.assumeIsolated { self?.externalPlaybackChanged(active) }
            }

            // HLS-subtitle → resilient-MP4 fallback. If the HLS item fails, or
            // never becomes ready within a grace window (a non-faststart MP4 as a
            // single HLS segment can hang), recreate playback through the resilient
            // loader so the film plays even without the caption track.
            // EVERY item is watched, not just captioned ones. These observers used
            // to be armed only when `fallbackVideoURL != nil` — i.e. only on the
            // captioned-HLS path — so a plain MP4 that could never load had no
            // status observer, no timeout and no error surface, and simply span
            // forever. That is what an archive.org item removed since the last
            // catalog build looks like to a viewer: an eternal spinner.
            // tvOS has had a 60s backstop all along; iOS and macOS had none.
            watchForUnplayable(playerItem)

            if fallbackVideoURL != nil {
                statusObs = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
                    MainActor.assumeIsolated { if item.status == .failed { self?.scheduleRecovery() } }
                }
                // Only for an asset that is NOT already the resilient loader.
                // Rebuilding a loader item at 15s would restart a legitimately
                // slow moov read — on the very connections this exists to
                // survive — and five of those end in a false "unavailable".
                if !loaderIsPrimary {
                    let work = DispatchWorkItem { [weak self] in
                        if self?.player?.currentItem?.status != .readyToPlay {
                            self?.recoverThroughLoader()
                        }
                    }
                    fallbackWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
                    // Part (c): also fall back when the native-HLS path merely STUTTERS
                    // mid-stream (not just on a hard load failure) — the resilient loader
                    // is only used once we've dropped CC, so a persistent stall is a
                    // strict win. Gated against transient blips inside the monitor.
                    captionStall.attach(player: player, item: playerItem) { [weak self] in
                        self?.recoverThroughLoader()
                    }
                }
            }

            // Background play: AVKit pauses any player it is DISPLAYING when the
            // app backgrounds. The supported way to keep audio running (with the
            // `audio` background mode + .playback session) is to detach the player
            // from the view controller on background and reattach on foreground.
            // Skipped while PiP owns the video — detaching would kill the PiP window.
            backgroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil,
                queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.enterBackground() }
            }
            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification, object: nil,
                queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.enterForeground() }
            }

            // Audio-session interruptions (a call, an alarm, Siri, another app
            // taking the session). The system DEACTIVATES our session and pauses
            // playback; nothing reactivated it, so after an interruption — the
            // common case when an app has been backgrounded a long time — audio
            // stayed dead until the player was torn down and rebuilt.
            // Reactivating on .ended is the documented recovery, and we only
            // auto-resume when the system says we should.
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main) { [weak self] note in
                // Pull the primitives out here: Notification isn't Sendable, so
                // capturing it into the isolated closure is a Swift 6 error.
                let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let optsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                MainActor.assumeIsolated {
                    self?.handleInterruption(typeRaw: typeRaw, optionsRaw: optsRaw)
                }
            }
        }

        private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
            guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw)
            else { return }
            switch type {
            case .began:
                break                                   // the system already paused us
            case .ended:
                try? AVAudioSession.sharedInstance().setActive(true)
                let opts = optionsRaw.map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
                if opts.contains(.shouldResume) { player?.play() }
            @unknown default:
                break
            }
        }

        private var resumeObs: NSKeyValueObservation?

        /// Replace the current item and resume at `pos` EXACTLY.
        ///
        /// A seek issued straight after `replaceCurrentItem` is DROPPED: the new
        /// item has no loaded timeline yet, so AVFoundation has nothing to seek
        /// within and playback begins at 0. That restarted the film every time an
        /// AirPlay route engaged, every time playback came back to the phone, and
        /// on every caption-stall fallback. The fix is to wait for
        /// `.readyToPlay`, then seek with ZERO tolerance (the viewer asked to land
        /// exactly where they left off, not at the nearest keyframe), and only
        /// then play.
        private func swap(to item: AVPlayerItem, resumingAt pos: CMTime, on player: AVPlayer) {
            item.externalMetadata = fallbackMetadata
            item.preferredForwardBufferDuration = 300
            registerEnd(for: item)
            // A swapped-in item (AirPlay, CC fallback, next episode) gets the same
            // watchdog — otherwise only the FIRST item of a session is covered.
            watchForUnplayable(item)
            resumeObs = nil
            player.replaceCurrentItem(with: item)
            guard pos.isNumeric, pos.seconds > 1 else { player.play(); return }
            // .initial so an item that is ALREADY ready still seeks.
            resumeObs = item.observe(\.status, options: [.initial, .new]) { [weak self] it, _ in
                guard it.status == .readyToPlay else { return }   // .failed -> the
                MainActor.assumeIsolated {                        // fallback observers own it
                    self?.resumeObs = nil
                    player.seek(to: pos, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                        player.play()
                    }
                }
            }
        }

        /// Watch an item for "this will never play", on every path.
        ///
        /// Two ways a title dies: AVFoundation reports `.failed` (the loader gave
        /// up — an item removed from archive.org 503s and lands here), or nothing
        /// happens at all. The watchdog covers the silent case; 60s matches the
        /// tvOS backstop, and is generous enough that a cold storage node still
        /// wins. A captioned item is left to `fallbackToLoader` first — dropping
        /// CC to play is always better than an error — and only reported if that
        /// fallback has already been spent.
        private func watchForUnplayable(_ item: AVPlayerItem) {
            didReportUnplayable = false
            let obs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    switch it.status {
                    case .readyToPlay:
                        self.loadWatchdog?.cancel(); self.loadWatchdog = nil
                    case .failed:
                        // With a source to recover from, `scheduleRecovery` has it.
                        guard self.fallbackVideoURL == nil else { return }
                        self.reportUnplayable(it.error?.localizedDescription)
                    default: break
                    }
                }
            }
            unplayableObs = obs
            loadWatchdog?.cancel()
            // Nothing at all is a failure too. It used to wait for a recovery that
            // only a REPORTED failure could start, so a silent film spun forever.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.player?.currentItem?.status != .readyToPlay else { return }
                self.switchCopy { [weak self] in
                    let last = DispatchWorkItem { [weak self] in
                        guard let self, self.player?.currentItem?.status != .readyToPlay else { return }
                        self.reportUnplayable(nil)
                    }
                    self?.loadWatchdog = last
                    DispatchQueue.main.asyncAfter(deadline: .now() + 35, execute: last)
                }
            }
            loadWatchdog = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)
        }

        private func reportUnplayable(_ detail: String?) {
            guard !didReportUnplayable else { return }
            didReportUnplayable = true
            hideBusy()
            loadWatchdog?.cancel(); loadWatchdog = nil
            player?.pause()
            // Say what is true — and a film that PLAYED for minutes and then
            // stopped is a lost connection, not a missing copy. The viewer who
            // reported this (2026-09-11) was told the copy "may have been
            // removed" about a film they had been watching, which sends them
            // looking for another title instead of pressing play again.
            // Progress is persisted every 5s (see addPeriodicTimeObserver), so
            // the offer to resume is a promise this code can keep.
            let played = player?.currentTime().seconds ?? 0
            onUnplayable?(played > 5
                ? "Playback stopped — the connection to archive.org was lost. "
                  + "Your place is saved; try playing again in a moment."
                : "This title couldn't be played. The copy on archive.org "
                  + "may have been removed or is temporarily unavailable.")
            if let detail { print("[AWPLAY] unplayable \(archiveID): \(detail)") }
        }

        /// Transcribe the streaming audio and show it under the picture.
        ///
        /// The caption overlay label, in the player's own content overlay and
        /// styled by the viewer's system caption settings. Shared by the live
        /// engine and the offline file renderer so the two can never drift into
        /// looking like different features.
        private func installCaptionLabel(in vc: AVPlayerViewController) -> UILabel {
            let label = PaddedLabel()
            // Unclamped (the tvOS loop, v1.42.845): stacked cues at a large system
            // caption size ran past a fixed line count, and a caption cut short
            // is a caption that lies. Bottom-anchored, so it grows upward.
            label.numberOfLines = 0
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            label.isUserInteractionEnabled = false   // AVKit owns the gestures
            label.isHidden = true
            SystemCaptionStyle.apply(to: label)            // the viewer's system caption style
            if let overlay = vc.contentOverlayView {
                overlay.addSubview(label)
                NSLayoutConstraint.activate([
                    label.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                    label.bottomAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.bottomAnchor,
                                                  constant: -64),
                    label.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor,
                                                 multiplier: 0.9),
                ])
            }
            captionLabel = label
            return label
        }

        /// Render a DOWNLOADED subtitle file against the playhead (Decision 099).
        ///
        /// No scout, no recognizer, no network: the cues are already on disk and
        /// already timed. The loop matches the engine's cadence so the two read
        /// identically on screen, and stops with the player.
        /// Draw a PUBLISHED WebVTT through the caption overlay.
        ///
        /// Same renderer as the downloaded case — only the source of the bytes
        /// differs, which is the point: one overlay means the two can never
        /// drift into looking like different features.
        func startPublishedSubtitles(vtt: URL, in vc: AVPlayerViewController) {
            publishedSubtitleTask?.cancel()
            publishedSubtitleTask = Task { @MainActor [weak self] in
                guard let subs = await OfflineSubtitles.published(vtt),
                      let self, !Task.isCancelled else { return }
                self.startOfflineSubtitles(subs, in: vc)
            }
        }

        func startOfflineSubtitles(_ subs: OfflineSubtitles, in vc: AVPlayerViewController) {
            showsPublishedOverlay = true
            let label = installCaptionLabel(in: vc)
            offlineSubtitleTask?.cancel()
            offlineSubtitleTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    guard let self, let player = self.player else { break }
                    let text = self.showsPublishedOverlay
                        ? subs.line(at: player.currentTime().seconds) : ""
                    label.numberOfLines = 0
                    label.text = text.isEmpty ? nil : text
                        .components(separatedBy: "\n")
                        .map { "  \($0)  " }
                        .joined(separator: "\n")
                    label.isHidden = text.isEmpty
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
        }

        /// The film's audio is already being decoded for playback, so this costs
        /// no extra bytes — test_live_audio_tap.swift (git history) measured 9.1s of
        /// PCM captured in 8.8s of wall clock from a REMOTE asset.
        /// Transcribe AHEAD of playback and pop complete captions on in time.
        ///
        /// A second, muted player runs the same URL faster than playback and is
        /// the one that gets tapped — so a caption is ready before the viewer
        /// reaches it and can be shown whole, the way a captioned film reads.
        /// Tapping the PLAYING item can only ever trail the speech.
        func startLiveCaptions(url: URL, in vc: AVPlayerViewController,
                               showsImmediately: Bool = true) {
            showsCaptionOverlay = showsImmediately
            stopLiveEngine()
            let captions = LiveCaptions()
            liveCaptions = captions
            _ = installCaptionLabel(in: vc)

            liveCaptionsTask = Task { @MainActor [weak self] in
                guard let self else { return }
                // Let the system speak first: from iOS 27 it captions this film
                // itself, and ours would be a second, differently timed copy
                // over the top of it. ONLY for a film with no track of its own —
                // `showsImmediately == false` means the job is to JUDGE a
                // published track (Decision 062), and running the handover
                // first killed that judge on every 27 device: the published
                // track emits text, handOver reports "captioning", and the
                // review never ran.
                if showsImmediately,
                   await SystemCaptions.handOver(to: self.player, directURL: url) {
                    self.captionLabel?.removeFromSuperview()
                    self.captionLabel = nil
                    return
                }
                let from = self.player?.currentTime() ?? .zero
                await captions.start(url: url, from: from)
                while !Task.isCancelled, captions.isRunning {
                    let now = self.player?.currentTime() ?? .zero
                    captions.throttle(playhead: now)
                    let line = captions.line(at: now)
                    // Between captions, say why there are none — silence and a
                    // failed recognizer are otherwise indistinguishable.
                    let text = self.showsCaptionOverlay
                        ? (line.isEmpty ? captions.notice : line) : ""
                    // Stacked rapid-dialogue captions are two cues, either of
                    // which may wrap once.
                    self.captionLabel?.numberOfLines = 0
                    self.captionLabel?.text = text.isEmpty ? nil : text
                        .components(separatedBy: "\n")
                        .map { "  \($0)  " }
                        .joined(separator: "\n")
                    self.captionLabel?.isHidden = text.isEmpty
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
        }

        /// Check a published subtitle track against what is being said.
        ///
        /// Runs the same scout the uncaptioned path uses, but only long enough
        /// to form a verdict. If the file is good it is left alone and the
        /// scout stops; if it is mistimed or belongs to another film, the
        /// player's own track is switched off and our overlay takes over —
        /// carrying the corrected HUMAN words where we have them.
        /// Listen briefly and judge the published file, then decide WHICH
        /// renderer keeps the overlay.
        ///
        /// It used to decide whether to deselect a native subtitle track. There
        /// is no native track on a captioned film now (the HLS wrapper that
        /// carried it buffered whole films into memory), so the verdict lands
        /// on the same question one level down: a file that fails review stops
        /// drawing and the engine's own cues take the label; a file that passes
        /// keeps it and the engine stands down. Exactly one of them draws.
        func reviewPublishedSubtitles(vtt: URL, source: URL, in vc: AVPlayerViewController) {
            startLiveCaptions(url: source, in: vc, showsImmediately: false)
            guard let captions = liveCaptions else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let outcome = await SubtitleReview.review(vttURL: vtt, captions: captions)
                else { return }
                if outcome.replacesNativeTrack {
                    self.publishedSubtitleTask?.cancel()   // the file is wrong; the engine speaks
                    self.publishedSubtitleTask = nil
                    self.offlineSubtitleTask?.cancel()
                    self.offlineSubtitleTask = nil
                    self.showsPublishedOverlay = false
                    self.showsCaptionOverlay = true
                } else {
                    self.stopLiveEngine()                  // the file is good; stop listening
                }
            }
        }

        /// Rebuild playback through the resilient loader, resuming where the
        /// viewer was — and stay armed to do it again.
        ///
        /// This fired EXACTLY ONCE and tore down its own status observer on the
        /// way out, so nothing watched the rebuilt item. For a CAPTIONED film
        /// that was defensible: the single swap drops CC and lands on the
        /// resilient path for good. For a film with NO subtitles it was not,
        /// because Decision 067 starts those on the PLAIN url — so the viewer
        /// got one reconnect for an entire feature, and the second interruption
        /// ended the film.
        ///
        /// Reported 2026-09-11 by a viewer watching The Grapes of Wrath, whose
        /// archive.org item carries a single copy and no subtitles: it played
        /// about five minutes and stopped. archive.org resets idle connections
        /// as a matter of course — that is the entire reason Decision 021
        /// exists — so one retry was never a policy. It was an accident of the
        /// captioned path being the one this code was written for.
        private func recoverThroughLoader(at place: CMTime? = nil) {
            guard !recoveryExhausted, let url = fallbackVideoURL, let player else { return }
            recoveryAttempts += 1
            fallbackWork?.cancel(); fallbackWork = nil
            statusObs = nil
            captionStall.detach()
            let pos = place ?? whereTheyAre
            let (asset, ldr) = ResilientStreamLoader.makeAsset(for: url)
            loader = ldr
            let rebuilt = AVPlayerItem(asset: asset)
            swap(to: rebuilt, resumingAt: pos, on: player)
            armRecovery(on: rebuilt)
            print("[AWPLAY] recovery \(recoveryAttempts)/\(Self.maxRecovery) at \(pos.seconds)s")
            // The subtitle track went with the HLS path — caption the audio
            // instead, rather than leaving this film silently uncaptioned.
            if liveCaptionsAllowed, liveCaptions == nil, LiveCaptions.isSupported,
               let vc = playerVC {
                startLiveCaptions(url: url, in: vc)
            }
        }

        /// Watch the REBUILT item so a later interruption is recoverable too,
        /// and forgive the budget once playback has genuinely held.
        ///
        /// A two-hour film may legitimately meet several resets an hour apart.
        /// Those must not share an allowance with a burst of failures inside a
        /// few seconds, which is what a bare counter would do.
        private func armRecovery(on item: AVPlayerItem) {
            statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
                MainActor.assumeIsolated {
                    if it.status == .readyToPlay { self?.hideBusy() }
                    if it.status == .failed { self?.scheduleRecovery() }
                }
            }
            recoveryReset?.cancel()
            let reset = DispatchWorkItem { [weak self] in self?.recoveryAttempts = 0 }
            recoveryReset = reset
            DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: reset)
        }

        /// Back off between attempts, so a source that is genuinely gone is not
        /// hammered five times in a second and pronounced dead before the
        /// network has had a chance to come back.
        private func scheduleRecovery() {
            // A film that will not START gets another copy at once; one that stopped
            // in the middle gets its own back first, so the resume is seamless.
            let played = player?.currentTime().seconds ?? 0
            if recoveryExhausted || !(played > 30) {
                switchCopy { [weak self] in self?.retrySameCopy() }
            } else { retrySameCopy() }
        }

        private func retrySameCopy() {
            guard !recoveryExhausted else { return reportUnplayable(nil) }
            let delay = min(Double(recoveryAttempts) * 2.0, 8.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.recoverThroughLoader()
            }
        }

        /// Where the film is, or where it was about to start: a film that failed before
        /// its first frame stands at zero, and recovering there lost the saved place.
        private var whereTheyAre: CMTime {
            let now = player?.currentTime() ?? .zero
            if now.isValid, now.seconds > 5 { return now }
            return savedProgress().flatMap { $0 > 10 ? CMTime(seconds: $0, preferredTimescale: 600) : nil } ?? .zero
        }

        private weak var busy: UIActivityIndicatorView?

        /// A spinner in place of the system's struck-out play symbol, which says the
        /// film is broken while we are still looking for a copy or a network.
        private func showBusy() {
            guard busy == nil, let vc = playerVC, let over = vc.contentOverlayView else { return }
            player?.replaceCurrentItem(with: nil)
            let spin = UIActivityIndicatorView(style: .large)
            spin.color = .white
            spin.translatesAutoresizingMaskIntoConstraints = false
            over.addSubview(spin)
            NSLayoutConstraint.activate([spin.centerXAnchor.constraint(equalTo: over.centerXAnchor),
                                         spin.centerYAnchor.constraint(equalTo: over.centerYAnchor)])
            spin.startAnimating()
            busy = spin
        }

        private func hideBusy() { busy?.removeFromSuperview(); busy = nil }

        /// Play another copy of this film, where the viewer was; `none` when there is no other.
        private func switchCopy(none: @escaping @MainActor () -> Void) {
            guard !switching else { return }
            switching = true
            let id = archiveID
            let at = whereTheyAre
            showBusy()
            Task { @MainActor [weak self] in
                // No network is nobody's bad copy: wait for it, then play this one.
                let wasDown = !NetworkMonitor.shared.isUp
                if wasDown, await NetworkMonitor.shared.comes() {
                    guard let self else { return }
                    self.switching = false
                    self.recoveryAttempts = 0
                    if self.archiveID == id { self.recoverThroughLoader(at: at) }
                    return
                }
                guard let self else { return }
                let other = wasDown ? nil : await self.rescue.next()
                self.switching = false
                guard self.archiveID == id, let player = self.player else { return }
                guard let other else { return none() }
                awdiag("AWPLAY copy %d -> %@", self.rescue.tried.count + 1, other.absoluteString)
                self.fallbackVideoURL = other
                self.directVideoURL = other
                self.rescue.begin(title: id, playing: other, own: other, baked: nil, runtime: nil)
                let (asset, ldr) = ResilientStreamLoader.makeAsset(for: other)
                self.loader = ldr
                let item = AVPlayerItem(asset: asset)
                self.swap(to: item, resumingAt: at, on: player)
                self.armRecovery(on: item)
                self.watchForUnplayable(item)
                DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in
                    guard let self, self.fallbackVideoURL == other, (self.player?.rate ?? 0) > 0 else { return }
                    self.rescue.held()
                }
            }
        }

        /// Swap between a receiver-fetchable asset (AirPlay) and the resilient
        /// on-device path. Preserves position, metadata and the end observer.
        private func externalPlaybackChanged(_ active: Bool) {
            guard active != isExternalActive, let player else { return }
            isExternalActive = active
            let item: AVPlayerItem?
            if active {
                // The stall/fallback machinery watches the LOCAL loader paths;
                // it must not fire against a receiver-owned stream.
                fallbackWork?.cancel(); fallbackWork = nil
                statusObs = nil
                captionStall.detach()
                // Prefer the published HLS: the receiver fetches it directly and
                // keeps the WebVTT caption renditions. MP4 is the fallback.
                //
                // Routed through AirPlayRouting so the URL is CHECKED to be
                // receiver-fetchable rather than assumed. `directHLSURL ??
                // directVideoURL` would hand the receiver whatever was set —
                // including, if either ever came from a loader-backed path, a
                // custom-scheme URL only this device can serve, which is the
                // exact failure the swap exists to fix.
                if PlaybackDiag.enabled {
                    print(AirPlayRouting.describe(hls: directHLSURL, mp4: directVideoURL))
                }
                guard let url = AirPlayRouting.receiverURL(hls: directHLSURL,
                                                           mp4: directVideoURL) else {
                    // Nothing the receiver can pull — leave the local item alone
                    // rather than replace it with something that cannot play.
                    isExternalActive = false
                    return
                }
                item = AVPlayerItem(url: url)
            } else {
                item = makeLocalItem()
            }
            guard let item else { return }
            swap(to: item, resumingAt: player.currentTime(), on: player)
        }

        /// Rebuild the on-device item, mirroring `makeUIViewController`'s branch
        /// so returning from AirPlay restores the same path playback started on.
        private func makeLocalItem() -> AVPlayerItem? {
            // A downloaded copy outranks every remote shape here too — coming
            // back from AirPlay must not start streaming a film that is on disk.
            if let file = OfflineLibrary.videoURL(for: archiveID) {
                return AVPlayerItem(url: file)
            }
            // The captioned shape is no longer a distinct ASSET — a captioned
            // film streams through the resilient loader like every other one
            // and draws its cues in the overlay (see the asset branch in
            // makeUIViewController). Returning here would rebuild the wrapper
            // that buffers whole films, on every AirPlay return and every
            // caption-type switch.
            if let mp4 = directVideoURL {
                let (asset, l) = ResilientStreamLoader.makeAsset(for: mp4)
                loader = l
                return AVPlayerItem(asset: asset)
            }
            if let hls = directHLSURL { return AVPlayerItem(url: hls) }
            return nil
        }

        private func enterBackground() {
            guard !isPiPActive, let vc = playerVC, vc.player != nil else { return }
            // A playing film is about to go into picture-in-picture (§4.4a):
            // detaching it here, before AVKit has flagged PiP, left the window
            // on a frozen frame (measured on the iPhone 12, 2026-09-27).
            if vc.allowsPictureInPicturePlayback, vc.canStartPictureInPictureAutomaticallyFromInline,
               AVPictureInPictureController.isPictureInPictureSupported(),
               (player?.rate ?? 0) > 0 { return }
            persist(player, syncNow: true)
            vc.player = nil
        }

        private func enterForeground() {
            guard let vc = playerVC, vc.player == nil, let player else { return }
            vc.player = player
        }

        // MARK: AVPlayerViewControllerDelegate (PiP lifecycle)

        // IN-APP PICTURE-IN-PICTURE (iOS-DESIGN §4.4a). Owner, 2026-09-27:
        // "make in-app picture-in-picture work well to allow for playing a
        // movie while browsing for another movie to watch or add to
        // playlists." The full-screen player used to STAY over the app while
        // PiP ran, so there was nothing to browse. Now: when PiP starts, the
        // player and this coordinator are handed to PiPKeeper and the screen
        // closes; restore presents the same controller again; closing either
        // one saves progress and stops.
        func playerViewControllerWillStartPictureInPicture(_ vc: AVPlayerViewController) {
            isPiPActive = true
            PiPKeeper.shared.hold(vc, coordinator: self)
        }

        func playerViewControllerDidStartPictureInPicture(_ vc: AVPlayerViewController) {
            // Only when the player is on screen inside the app's own cover;
            // a restored UIKit presentation dismisses itself below.
            if vc.presentingViewController == nil { dismissScreen?() }
            else { vc.dismiss(animated: true) }
        }

        func playerViewControllerDidStopPictureInPicture(_ vc: AVPlayerViewController) {
            isPiPActive = false
            // Closed from the floating window rather than restored: done.
            if vc.view.window == nil { PiPKeeper.shared.finish(vc) }
        }

        func playerViewController(
            _ vc: AVPlayerViewController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler
            completionHandler: @escaping (Bool) -> Void
        ) {
            if vc.view.window != nil { completionHandler(true); return }
            PiPKeeper.shared.restore(vc, completion: completionHandler)
        }

        /// The restored player's own close button (it is presented modally,
        /// so AVKit gives it one).
        func playerViewController(
            _ vc: AVPlayerViewController,
            willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator
        ) {
            guard PiPKeeper.shared.isHolding(vc) else { return }
            coordinator.animate(alongsideTransition: nil) { ctx in
                if !ctx.isCancelled, !self.isPiPActive { PiPKeeper.shared.finish(vc) }
            }
        }

        /// On end-of-item: persist (marks it complete) and, if a queue supplies a
        /// next item, swap it onto the same player without re-presenting.
        private func registerEnd(for item: AVPlayerItem) {
            if let e = endObserver { NotificationCenter.default.removeObserver(e) }
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.advance() }
            }
        }

        private func advance() {
            persist(player, syncNow: true)   // captures end position → WatchProgress marks complete
            guard let player, let nxt = queue?.next(afterFinishing: archiveID) else {
                onFinished?()
                return
            }
            archiveID = nxt.id
            onAdvance?(nxt.id)
            // Everything below belonged to the title that just ended: its
            // recovery URL, its caption renderers, its stall monitor and its
            // AirPlay targets. Carried over, a reconnect replayed the PREVIOUS
            // film and AirPlay handed the receiver the wrong one.
            fallbackWork?.cancel(); fallbackWork = nil
            statusObs = nil
            captionStall.detach()
            recoveryReset?.cancel(); recoveryReset = nil
            recoveryAttempts = 0
            stopCaptions()
            captionLabel?.removeFromSuperview(); captionLabel = nil
            showsCaptionOverlay = true
            showsPublishedOverlay = true
            let local = OfflineLibrary.videoURL(for: nxt.id)
            directVideoURL = nxt.url
            directHLSURL = nil
            fullSubtitleHLS = nil
            publishedVTT = nil
            fallbackVideoURL = local == nil ? nxt.url : nil
            loaderIsPrimary = local == nil
            currentChoice = nil
            fallbackMetadata = playerExternalMetadata(title: nxt.title, description: nxt.description)
            guard let item = makeLocalItem() else { return }
            let resume = savedProgress().flatMap { $0 > 10 ? CMTime(seconds: $0, preferredTimescale: 600) : nil }
            swap(to: item, resumingAt: resume ?? .zero, on: player)
            if let url = fallbackVideoURL {
                rescue.begin(title: nxt.id, playing: url, own: url, baked: nil, runtime: nil)
                armRecovery(on: item)
            }
            publishChoice()
            guard let vc = playerVC else { return }
            if let vtt = SubtitleStore.cachedVTT(for: nxt.id) {
                startPublishedSubtitles(vtt: vtt, in: vc)
            } else if !SystemCaptions.isAvailable, liveCaptionsAllowed, LiveCaptions.isSupported {
                startLiveCaptions(url: local ?? nxt.url, in: vc)
            }
        }

        /// Persist the player we're holding (avoids capturing an AVPlayer in the
        /// Sendable observer closures).
        func persistCurrent() { persist(player) }

        /// Where to resume — nil for a title already finished, which starts
        /// over rather than at its credits.
        func savedProgress() -> Double? {
            let id = archiveID
            guard let wp = (try? ctx.fetch(FetchDescriptor<WatchProgress>(
                predicate: #Predicate { $0.archiveID == id })))?.first,
                  !wp.isComplete else { return nil }
            return wp.positionSeconds
        }

        /// `syncNow` for a close, a pause, a background or an advance; the
        /// five-second tick pushes at most once a minute.
        func persist(_ player: AVPlayer?, syncNow: Bool = false) {
            guard persistsProgress, let player, let cur = player.currentItem else { return }
            let pos = player.currentTime().seconds
            let dur = cur.duration.seconds
            guard pos.isFinite, pos > 0 else { return }
            // Shared write path — watch-history semantics (first-watch,
            // session count, durable everCompleted) live in ONE place.
            WatchProgress.record(in: ctx, archiveID: archiveID,
                                 position: pos, duration: dur)
            SyncNudge.nudge(ctx, periodic: !syncNow)
        }

        // isolated deinit (SE-0371): touch the MainActor-isolated observers natively under
        // the Swift 6 language mode without a nonisolated(unsafe) escape hatch.
        isolated deinit {
            offlineSubtitleTask?.cancel()
            publishedSubtitleTask?.cancel()
            liveCaptionsTask?.cancel()
            liveCaptions?.stop()
            rateObs = nil
            captionStall.detach()
            externalObs = nil
            resumeObs = nil
            if let t = timeObserver { player?.removeTimeObserver(t) }
            if let e = endObserver { NotificationCenter.default.removeObserver(e) }
            if let b = backgroundObserver { NotificationCenter.default.removeObserver(b) }
            if let f = foregroundObserver { NotificationCenter.default.removeObserver(f) }
            if let i = interruptionObserver { NotificationCenter.default.removeObserver(i) }
        }
    }
}

// MARK: - Native player metadata (title + description in AVKit's chrome)

/// External metadata for the AVPlayerItem so AVPlayerViewController shows the
/// title + description in its OWN controls overlay, synced with the transport
/// (the Apple TV app's behavior). The empty creation-date overrides blank the
/// MP4's bogus embedded year (see tvOS `suppressedDateMetadata`).
private func playerExternalMetadata(title: String, subtitle: String? = nil,
                                    description: String?) -> [AVMetadataItem] {
    func entry(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem? {
        guard !value.isEmpty else { return nil }
        let m = AVMutableMetadataItem()
        m.identifier = id
        m.value = value as NSString
        m.extendedLanguageTag = "und"
        return m
    }
    var meta = [entry(.commonIdentifierTitle, title)]
    if let s = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
        // Subtitle line under the title (WWDC22 player title/subtitle/info layout).
        meta.append(entry(.iTunesMetadataTrackSubTitle, s))
    }
    if let d = description?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
        // Tapping the title reveals iOS's native info panel with this description.
        meta.append(entry(.commonIdentifierDescription, d))
    }
    let dateBlanks: [AVMetadataItem] = ([
        .commonIdentifierCreationDate, .quickTimeMetadataCreationDate, .quickTimeUserDataCreationDate,
    ] as [AVMetadataIdentifier]).map { id in
        let m = AVMutableMetadataItem()
        m.identifier = id
        m.value = "" as NSString
        m.extendedLanguageTag = "und"
        return m
    }
    return meta.compactMap { $0 } + dateBlanks
}

// MARK: - Playback queues (what plays next)

@MainActor
protocol PlaybackQueue: AnyObject {
    /// The next item to play after `archiveID` finishes, or nil to stop.
    /// Carries title/description so the player's overlay updates on advance.
    func next(afterFinishing archiveID: String) -> (id: String, url: URL, title: String, description: String?)?
}

/// Movie continuous play: delegates to the shared ContinuousPlayback engine using
/// the user's AutoplayMode. Returns nil when the mode is .off.
@MainActor
final class MovieAutoplayQueue: PlaybackQueue {
    private let store: AppStore
    private var current: Catalog.Item
    init(start: Catalog.Item, store: AppStore) { self.current = start; self.store = store }

    func next(afterFinishing _: String) -> (id: String, url: URL, title: String, description: String?)? {
        // An episode continues through its series (EpisodeQueue), never into
        // a random film.
        guard !current.isEpisode,
              let n = ContinuousPlayback.next(after: current, mode: store.autoplayMode, store: store),
              let u = n.videoURLParsed else { return nil }
        current = n
        return (n.archiveID, u, n.title, n.synopsis)
    }
}

/// Channel lineup: plays the array straight through, skipping unplayable items.
@MainActor
final class LineupQueue: PlaybackQueue {
    private let items: [Catalog.Item]
    private var idx: Int
    init(lineup: [Catalog.Item], startAt archiveID: String, from index: Int? = nil) {
        items = lineup
        idx = index ?? lineup.firstIndex(where: { $0.archiveID == archiveID }) ?? 0
    }

    func next(afterFinishing _: String) -> (id: String, url: URL, title: String, description: String?)? {
        idx += 1
        while idx < items.count {
            if let u = items[idx].videoURLParsed {
                return (items[idx].archiveID, u, items[idx].title, items[idx].synopsis)
            }
            idx += 1
        }
        return nil
    }
}

/// Episode binge: the next canonical episode in the series, or nil at the finale.
@MainActor
final class EpisodeQueue: PlaybackQueue {
    private let series: Series
    private var current: Episode
    init(series: Series, start: Episode) { self.series = series; self.current = start }

    func next(afterFinishing _: String) -> (id: String, url: URL, title: String, description: String?)? {
        guard let n = series.episode(after: current), let u = n.videoURLParsed else { return nil }
        current = n
        return (n.archiveID, u, n.title, n.overview)
    }
}


/// SwiftUI's line to a live player's coordinator: the caption capsule reads
/// the current choice from it and switches through it.
@MainActor
@Observable
final class PlayerHandle {
    @ObservationIgnored weak var coordinator: PlayerView.Coordinator?
    var choice: CaptionPlaybackChoice = .automatic
    var hasFile = false

    func setCaptionChoice(_ choice: CaptionPlaybackChoice) {
        CaptionPreference.remembered = choice
        guard let c = coordinator, let vc = c.playerVC else { return }
        c.setCaptionChoice(choice, on: vc)
    }
}

/// When the player's overlay controls show: with AVKit's own, on a tap, and
/// gone a few seconds later so nothing sits over the film. They fade rather
/// than leave, because a menu open from them must survive the timer. VoiceOver
/// keeps them: a control that vanishes on a clock cannot be reached by swiping.
@MainActor
@Observable
final class PlayerChromeTimer {
    private(set) var visible = true
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func show(for seconds: Double = 4) {
        visible = true
        hideTask?.cancel()
        #if !SHOTS  // a picture of the player shows its controls (tools/shots.json)
        guard !UIAccessibility.isVoiceOverRunning else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.visible = false
        }
        #endif
    }

    func toggle() {
        if visible, !UIAccessibility.isVoiceOverRunning {
            hideTask?.cancel()
            visible = false
        } else {
            show()
        }
    }
}

struct PlayerChrome<Content: View>: View {
    let timer: PlayerChromeTimer
    @ViewBuilder let content: Content

    var body: some View {
        content
            .opacity(timer.visible ? 1 : 0)
            .allowsHitTesting(timer.visible)
            .accessibilityHidden(!timer.visible)
            .animation(.easeInOut(duration: 0.25), value: timer.visible)
            // Below AVKit's top row: its volume control holds the corner in
            // both orientations, and a capsule there sits on top of it.
            .padding(.top, 64).padding(.trailing, 16)
            .onAppear { timer.show() }
    }
}

/// The caption-type switch over a playing film — File, Automatic, Off — in
/// the §8.5 overlay capsule. The choice reshapes the asset, so it is applied
/// as an item swap at position by the coordinator.
struct CaptionChoiceCapsule: View {
    let handle: PlayerHandle

    var body: some View {
        Menu {
            Picker("Captions", selection: Binding(
                get: { handle.choice },
                set: { handle.setCaptionChoice($0) })) {
                if handle.hasFile {
                    Text("Subtitle File").tag(CaptionPlaybackChoice.file)
                }
                Text("Automatic").tag(CaptionPlaybackChoice.automatic)
                Text("Off").tag(CaptionPlaybackChoice.off)
            }
        } label: {
            Image(systemName: handle.choice == .off ? "captions.bubble" : "captions.bubble.fill")
                .font(.body)
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.black.opacity(0.45), in: .capsule)
        }
        .accessibilityLabel("Captions")
        .accessibilityValue(handle.choice == .off ? "Off" : handle.choice == .file ? "Subtitle File" : "Automatic")
    }
}

/// Holds the one player that is floating in picture-in-picture while the app
/// is browsed underneath it (iOS-DESIGN §4.4a). SwiftUI tears a screen's
/// controller down when the screen closes, so something has to keep the
/// AVPlayerViewController and its coordinator (progress, queue, captions)
/// alive until the viewer restores or closes the window.
@MainActor
final class PiPKeeper {
    static let shared = PiPKeeper()
    private var vc: AVPlayerViewController?
    private var coordinator: PlayerView.Coordinator?

    func hold(_ vc: AVPlayerViewController, coordinator: PlayerView.Coordinator) {
        self.vc = vc
        self.coordinator = coordinator
    }

    func isHolding(_ vc: AVPlayerViewController) -> Bool { self.vc === vc }

    /// Back to full screen: present the SAME controller over whatever the
    /// viewer is looking at, then let AVKit move the picture into it.
    func restore(_ vc: AVPlayerViewController, completion: @escaping (Bool) -> Void) {
        guard let top = Self.topViewController() else { completion(false); return }
        // It was a child of the closed screen; a child cannot be presented.
        if vc.parent != nil {
            vc.willMove(toParent: nil)
            vc.view.removeFromSuperview()
            vc.removeFromParent()
        }
        vc.modalPresentationStyle = .fullScreen
        top.present(vc, animated: true) { completion(true) }
    }

    /// Saved and stopped: the window was closed, or the restored player was.
    func finish(_ vc: AVPlayerViewController) {
        guard self.vc === vc else { return }
        coordinator?.persist(vc.player, syncNow: true)
        NotificationCenter.default.post(name: .awPlayerClosed, object: nil)
        vc.player?.pause()
        coordinator?.stopCaptions()
        coordinator?.releaseAudioSession()
        self.vc = nil
        coordinator = nil
    }

    /// A new film is starting: the floating one ends.
    func endFloating() {
        guard let vc else { return }
        finish(vc)
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

#endif
