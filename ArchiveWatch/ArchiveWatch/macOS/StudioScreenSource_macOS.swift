#if os(macOS)
// The call's PICTURE, captured as one window (§D23).
//
// Decision 131's third mode already tapped the call's AUDIO; this is the other
// half. `SCContentFilter(desktopIndependentWindow:)` captures exactly one
// window as a live stream, whatever display it is on and whatever overlaps it
// — so the Zoom/Meet/FaceTime grid the host is already looking at becomes a
// source, and the app still never carries a guest's voice or video over a
// transport of ours. No relay, no NAT traversal, no monthly bill.
//
// TWO THINGS THIS DELIBERATELY DOES NOT DO.
//
// 1. IT CAPTURES NO AUDIO. `SCStreamConfiguration.capturesAudio` is
//    APP-level even behind a window filter, so switching it on would deliver
//    the same audio `StudioCallAudioTap` already has — and the call would
//    arrive twice, a moment apart, which is exactly the double-audio fault
//    §D18 exists for. Picture here, sound there.
// 2. IT NEVER CAPTURES OUR OWN WINDOW. A Studio that captured the Studio
//    would composite its own preview into the program, and the preview draws
//    the program: an infinite corridor, live, on somebody's channel.
//
// macOS only — ScreenCaptureKit does not exist elsewhere, which is the same
// reason Decision 131 makes the Mac the only host for this mode.

import Foundation
import CoreMedia
import CoreVideo
@preconcurrency import ScreenCaptureKit

@MainActor
public final class StudioScreenSource: NSObject, SCStreamOutput, SCStreamDelegate {

    /// One capturable window, as the host would name it.
    public struct Window: Identifiable, Sendable, Equatable {
        public let id: CGWindowID
        public let app: String
        public let title: String
        /// The owning application, so §D25 can tap the SAME call's audio
        /// without asking the host to name it a second time.
        public let pid: pid_t
        public let bundleID: String
        /// What the picker shows: the app, and the window only when the app
        /// has more than one worth telling apart.
        public var label: String { title.isEmpty ? app : "\(app) — \(title)" }
    }

    /// WHY THE REFUSAL IS A STRING AND NOT A BOOL. The one genuinely unknown
    /// thing here is what a SIGNED, SANDBOXED app gets from the Screen
    /// Recording TCC service, and Decision 130's answer to an unknown is to
    /// measure it and let the product SAY what it measured. A silent failure
    /// would leave a host looking at a black tile with no idea whose fault it
    /// is.
    public private(set) var problem: String?

    public private(set) var isRunning = false
    private var stream: SCStream?
    /// Which stream this is, so a window changed from macOS's own sharing
    /// controls replaces the call whose window it was (§D40).
    public var streamID: ObjectIdentifier? { stream.map(ObjectIdentifier.init) }
    /// NOT main-actor isolated: this is called on the capture queue 30 times
    /// a second, and hopping to the main actor per frame would put the
    /// compositor behind whatever the UI is doing. A lock, because the start
    /// and the queue really do touch it from two threads.
    public let sink = FrameSink()

    /// HOLDS THE LATEST FRAME; the engine PULLS it, exactly as
    /// `CameraFrameTap` does. Pushing each frame into an actor would send a
    /// `CVPixelBuffer` across an isolation boundary 30 times a second, which
    /// Swift 6 correctly refuses, and hopping per frame would put the
    /// compositor behind whatever the UI is doing.
    ///
    /// The sample buffer that OWNS the pixels is retained beside it: releasing
    /// it returns the pixels to ScreenCaptureKit's pool, which can then draw
    /// into them while the compositor is reading. The same rule the program
    /// preview learned (§D5).
    public final class FrameSink: GuestFrameSource, @unchecked Sendable {
        private let lock = NSLock()
        private var frame: CVPixelBuffer?
        private var held: CMSampleBuffer?
        private var capturedAt: CFTimeInterval?
        func store(_ px: CVPixelBuffer, from sb: CMSampleBuffer) {
            // ScreenCaptureKit stamps frames on the host clock.
            let at = StudioCaptureClock.hostSeconds(CMSampleBufferGetPresentationTimeStamp(sb), from: nil)
            lock.lock(); frame = px; held = sb; capturedAt = at; lock.unlock()
        }
        func clear() { lock.lock(); frame = nil; held = nil; capturedAt = nil; lock.unlock() }
        public func latest() -> CVPixelBuffer? { lock.lock(); defer { lock.unlock() }; return frame }
        public func latestCapturedAt() -> CFTimeInterval? {
            lock.lock(); defer { lock.unlock() }; return capturedAt
        }
    }

    /// Counted on the capture queue, read from anywhere — see `FrameSink`.
    private let frameCount = Counter()

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func bump() { lock.lock(); n += 1; lock.unlock() }
        func reset() { lock.lock(); n = 0; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
    }
    /// Counted so a caller can tell "no permission" from "permitted and the
    /// window is not drawing" — two states that look identical on screen.
    public var framesDelivered: Int { frameCount.value }

    /// Every frame ScreenCaptureKit handed over, by status — so "the guests
    /// are not updating" can be answered from a number (owner, 2026-09-25:
    /// *"I was pretty sure that it wasn't updating when it should be"*).
    public let statusCounts = StatusCounts()
    public final class StatusCounts: @unchecked Sendable {
        private let lock = NSLock()
        private var n: [Int: Int] = [:]
        func bump(_ s: SCFrameStatus) { lock.lock(); n[s.rawValue, default: 0] += 1; lock.unlock() }
        public func snapshot() -> [SCFrameStatus: Int] {
            lock.lock(); defer { lock.unlock() }
            var out: [SCFrameStatus: Int] = [:]
            for (k, v) in n { if let s = SCFrameStatus(rawValue: k) { out[s] = v } }
            return out
        }
    }

    /// Every window a host could pick, minus our own.
    ///
    /// `onScreenWindowsOnly: true` is the right filter and not merely a
    /// smaller one: a minimised window delivers nothing, so offering it would
    /// be offering a black tile.
    /// `anyApp`: §D40a's windows may come from any app but a media player;
    /// a call's only from a calling app or a browser (Decision 138).
    public static func windows(anyApp: Bool = false) async -> [Window] {
        #if SHOTS  // listing windows asks to record the screen
        return []
        #else
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true)
            let mine = Bundle.main.bundleIdentifier
            return content.windows.compactMap { w in
                guard let app = w.owningApplication else { return nil }
                guard app.bundleIdentifier != mine else { return nil }   // never ourselves
                // Only a call's window (Decision 138) — never a player's.
                if anyApp {
                    guard !StudioCallApps.isMediaPlayer(bundleID: app.bundleIdentifier) else { return nil }
                } else {
                    guard StudioCallApps.kind(bundleID: app.bundleIdentifier) != .other else { return nil }
                }
                guard w.frame.width > 200, w.frame.height > 150 else { return nil }
                return Window(id: w.windowID,
                              app: app.applicationName,
                              title: w.title ?? "",
                              pid: app.processID,
                              bundleID: app.bundleIdentifier)
            }
            .sorted { ($0.app, $0.title) < ($1.app, $1.title) }
        } catch {
            return []
        }
        #endif
    }

    /// Starts capturing one window. Frames land in `sink`, to be pulled.
    @discardableResult
    public func start(windowID: CGWindowID, size: CGSize) async -> Bool {
        stop()
        problem = nil
        frameCount.reset()
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
                problem = "That window has closed."
                return false
            }
            return await start(filter: SCContentFilter(desktopIndependentWindow: window), size: size)
        } catch {
            problem = "\(error.localizedDescription)"
            return false
        }
    }

    /// Starts capturing the content the host chose in macOS's own picker
    /// (§D23b). The filter arrives from `SCContentSharingPicker`, so nothing
    /// here lists windows — which is what needed Screen Recording.
    @discardableResult
    public func start(filter: SCContentFilter, size: CGSize) async -> Bool {
        stop()
        problem = nil
        frameCount.reset()
        do {
            let config = SCStreamConfiguration()
            // THE WINDOW'S OWN SHAPE, not a 16:9 box. A fixed 1280x720 frame
            // pillarboxed every tall window and letterboxed every wide one, so
            // a tile arrived with black bars the host then had to crop away
            // (seen 2026-10-02: Calculator, a third of its tile black). The
            // window's size in pixels, no larger on its long side than the
            // size asked for.
            let fitted = Self.captureSize(content: filter.contentRect.size,
                                          scale: CGFloat(filter.pointPixelScale), within: size)
            config.width = Int(fitted.width)
            config.height = Int(fitted.height)
            // 30 fps to match the program; asking for more buys nothing a
            // broadcast can carry and costs the host's CPU.
            config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 5
            config.showsCursor = false        // a pointer in the guest tile is noise
            config.capturesAudio = false      // see the header: the tap owns sound

            let s = SCStream(filter: filter, configuration: config, delegate: self)
            try s.addStreamOutput(self, type: .screen,
                                  sampleHandlerQueue: DispatchQueue(
                                    label: "org.archivewatch.screen", qos: .userInitiated))
            try await s.startCapture()
            stream = s
            isRunning = true
            return true
        } catch {
            // NAME IT, in words a host can act on. A window chosen in the
            // system picker needs no Screen Recording grant (§D23b), so the
            // useful sentence is "choose it again", not a trip to Settings.
            problem = "macOS stopped showing that window (\(error.localizedDescription)) — "
                + "choose your call again."
            return false
        }
    }

    /// A window's capture size: its pixels, scaled down so neither side
    /// exceeds the longest side of `box`, even numbers (the encoder's
    /// chroma wants them). Falls back to `box` when the window has no size.
    static func captureSize(content: CGSize, scale: CGFloat, within box: CGSize) -> CGSize {
        let w = content.width * max(scale, 1), h = content.height * max(scale, 1)
        guard w > 1, h > 1 else { return box }
        let limit = max(box.width, box.height)
        let k = min(1, limit / max(w, h))
        func even(_ v: CGFloat) -> CGFloat { max(2, (v * k / 2).rounded() * 2) }
        return CGSize(width: even(w), height: even(h))
    }

    public func stop() {
        guard let s = stream else { isRunning = false; return }
        stream = nil
        isRunning = false
        sink.clear()
        Task { try? await s.stopCapture() }
    }

    // MARK: SCStreamOutput

    public nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer,
                                   of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid,
              let px = CMSampleBufferGetImageBuffer(sb) else { return }
        // SCK DELIVERS FRAMES FOR UNCHANGED SCREENS TOO, marked as such, and
        // compositing those is pure cost. The status is in the attachment.
        if let a = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false)
            as? [[SCStreamFrameInfo: Any]],
           let raw = a.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: raw), status != .complete {
            // COUNTED, not just dropped: a tile that is not updating is one
            // of these, and which one says why (idle = nothing changed,
            // blank/suspended = the window is hidden, minimised or paused).
            statusCounts.bump(status)
            return
        }
        statusCounts.bump(.complete)
        frameCount.bump()
        sink.store(px, from: sb)
    }

    public nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        // DROP THE LAST FRAME. Without this the sink keeps handing out the
        // final picture forever and the broadcast shows a FROZEN STILL OF
        // PEOPLE WHO HAVE LEFT — which looks live, and is the worst of the
        // three states a tile can be in. A comment on `guestFrame` claimed
        // this already happened; it did not, and that is exactly the kind of
        // claim this project keeps finding in its own comments.
        //
        // Cleared on the delegate thread rather than hopped to the main
        // actor, because the compositor reads this sink from its own thread
        // and a hop would leave the stale frame on air for as long as the
        // main actor is busy.
        sink.clear()
        // A HOP, NOT AN ASSERTION. ScreenCaptureKit calls this on ReplayKit's
        // XPC queue — e.g. when the host presses "Stop sharing" in macOS's
        // own controls — and `MainActor.assumeIsolated` TRAPPED there: the
        // owner's crash, 2026-09-25 (StudioScreenSource_macOS.swift:223 on
        // com.apple.NSXPCConnection.m-user.com.apple.replayd). The same fault
        // the Mac's sign-in completion had (SCRATCHPAD 7).
        let why = error.localizedDescription
        awdiag("AWGUEST stream stopped: %@", why)
        Task { @MainActor in
            self.isRunning = false
            self.problem = "Your call's window is no longer being shared — choose your call again."
        }
    }
}

/// §D23b — "Choose your call…": macOS's own window picker.
///
/// The host chooses in `SCContentSharingPicker`, a system process macOS
/// trusts, so the Studio needs no Screen Recording grant and never sees a list
/// of anyone's windows — the picker shows thumbnails, which answers "which
/// Chrome window?" the way no list of titles can. One window, never our own.
@MainActor @Observable
public final class StudioCallPicker: NSObject, SCContentSharingPickerObserver {
    public static let shared = StudioCallPicker()

    @ObservationIgnored private var onPick: ((SCContentFilter) -> Void)?
    @ObservationIgnored private var observing = false
    /// A choice made AFTER the first one — from the picker again or from
    /// macOS's own sharing controls — is the host changing their call, and
    /// must reach the tile. It used to be dropped, because only the pick that
    /// followed "Choose your call…" had a handler.
    @ObservationIgnored public var onChange: ((SCContentFilter, ObjectIdentifier?) -> Void)?
    public private(set) var problem: String?

    /// A filter crosses from whatever thread the picker calls back on to the
    /// main actor. It is handed over once and never touched on the way.
    private struct Handoff: @unchecked Sendable { let filter: SCContentFilter; let stream: ObjectIdentifier? }

    public func present(onPick: @escaping (SCContentFilter) -> Void) {
        self.onPick = onPick
        problem = nil
        let picker = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = .singleWindow
        if let me = Bundle.main.bundleIdentifier { config.excludedBundleIDs = [me] }
        picker.defaultConfiguration = config
        if !observing { picker.add(self); observing = true }
        picker.isActive = true
        picker.present(using: .window)
    }

    public nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                                 didUpdateWith filter: SCContentFilter,
                                                 for stream: SCStream?) {
        let h = Handoff(filter: filter, stream: stream.map(ObjectIdentifier.init))
        Task { @MainActor in
            if let pick = self.onPick {
                self.onPick = nil
                pick(h.filter)
            } else {
                self.onChange?(h.filter, h.stream)
            }
        }
    }

    public nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                                 didCancelFor stream: SCStream?) {
        Task { @MainActor in
            SCContentSharingPicker.shared.isActive = false
            self.onPick = nil
        }
    }

    public nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        let why = error.localizedDescription
        Task { @MainActor in
            SCContentSharingPicker.shared.isActive = false
            self.problem = "The window picker could not open (\(why))."
            self.onPick = nil
        }
    }
}
#endif
