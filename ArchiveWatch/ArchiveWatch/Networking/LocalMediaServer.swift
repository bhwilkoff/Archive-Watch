import AVFoundation
import Synchronization
import Foundation
import Network

// A loopback HTTP server that fronts archive.org for AVPlayer (Decision 079).
//
// WHY: AVFoundation keys every platform capability on "is this a plain
// asset?". The custom-scheme resource loader — however good its transport —
// hides the asset from tvOS 27's generated captions (measured, Decision
// 067) and from AVAssetReader/export (Decision 054), and required the
// Decision 051 URL swap for AirPlay (which WORKS, and stays exactly as it
// is — the receiver gets the published origin URL on route engage). A `http://127.0.0.1` URL is a PLAIN
// HTTP asset: AVFoundation uses its entire native machinery against it, and
// we own only the far side of the socket — retrying, resuming, and failing
// over against archive.org exactly as Decisions 021/031/034 require, while
// the player neither knows nor cares. This is the production-proven pattern
// (KTVHTTPCache et al.); Apple's own forum guidance calls an on-device
// reverse proxy the valid alternative to the resource loader.
//
// NATIVE-FIRST CONDITION (owner, Decision 079): the proxy exists to RESTORE
// native-tool compatibility, never to replace native playback — files
// verified compliant and well-served should play their direct URL; this
// server is the resilience layer for the rest.
//
// HTTP contract (every item measured to matter, Decision 075's "media
// damaged" lesson): exact 206 + Content-Range + Content-Length on ranged
// GETs; 200 + Content-Length on rangeless; HEAD support; identity encoding
// (never chunked, never gzip); Content-Type video/mp4; Accept-Ranges: bytes;
// bytes streamed to the socket as they arrive from origin (Decision 031 —
// whole-chunk buffering recreates stepwise buffer growth). AVFoundation
// opens several concurrent sockets and abandons them on seeks — a peer
// close is cancellation, not an error.
//
// Security/lifecycle: loopback bind only; per-launch random path token so
// no other process can enumerate; ephemeral port; URLs are never persisted
// (the port changes every launch — the Firefox bug class). Started lazily
// on first use; lives for the process lifetime (cheap: one kqueue listener).
final class LocalMediaServer: @unchecked Sendable {
    static let shared = LocalMediaServer()

    private let queue = DispatchQueue(label: "aw-localserver")
    /// The listener gets its OWN queue: its state handler and the `port`
    /// property both dispatch onto the listener's queue, and sharing the
    /// registry queue deadlocked the very first `proxyURL` call (holding
    /// the queue in `queue.sync` while polling `l.port`, which dispatches
    /// to that same queue — measured hang, first harness run).
    private let listenerQueue = DispatchQueue(label: "aw-localserver-listen")
    private var listener: NWListener?
    private var port: UInt16 = 0
    private let token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    /// key (stable hash of origin URL) -> origin resource
    private var resources: [String: MediaResource] = [:]
    /// Keys by last use, oldest first. A resource can hold a parsed movie and
    /// its fragment plan, so only the most recent few are kept.
    private var resourceOrder: [String] = []
    private static let maxResources = 16
    /// Live connections. The handler must be RETAINED for the connection's
    /// life — NWConnection callbacks hold it weakly, and an unretained
    /// handler deallocates the instant `handle()` returns, leaving every
    /// request unanswered (measured: 8/8 harness failures, all silent).
    private var handlers: [ObjectIdentifier: ConnectionHandler] = [:]

    // MARK: Public

    /// The loopback URL AVPlayer should play for `origin`. Starts the server
    /// on first use. Returns nil only if the listener cannot start at all —
    /// callers fall back to the origin URL (never a hard failure).
    func proxyURL(for origin: URL, durationSeconds: Double? = nil) -> URL? {
        queue.sync {
            startLocked()
            guard port != 0 else { return nil }
            let key = Self.key(for: origin)
            if resources[key] == nil {
                resources[key] = MediaResource(origin: origin, durationSeconds: durationSeconds)
            } else if let d = durationSeconds, resources[key]?.durationSeconds == nil {
                resources[key]?.durationSeconds = d
            }
            resourceOrder.removeAll { $0 == key }
            resourceOrder.append(key)
            while resourceOrder.count > Self.maxResources {
                resources[resourceOrder.removeFirst()] = nil
            }
            return URL(string: "http://127.0.0.1:\(port)/v/\(token)/\(key).mp4")
        }
    }

    /// True when `url` is one of ours. AirPlay works today via the
    /// Decision 051 swap and is UNCHANGED by the proxy: on route engage the
    /// receiver gets the published origin URL (it could never fetch
    /// 127.0.0.1), same as it always has.
    /// The HLS view of the same origin. Used on tvOS 27+, where a
    /// non-fragmented mp4 loses its audio a few minutes in.
    ///
    /// `audioOffset` (Audio Sync, tvOS-DESIGN §8.2a) names a variant whose
    /// segments carry the sound moved by that many seconds. It is part of the
    /// URL so a changed offset is a new asset to AVFoundation, never a cached
    /// segment of the old one; at 0 the URL is exactly today's.
    func hlsURL(for origin: URL, audioOffset: Double = 0) -> URL? {
        guard let plain = proxyURL(for: origin) else { return nil }
        let ms = Self.offsetMs(audioOffset)
        let ext = ms == 0 ? ".m3u8" : "_a\(ms).m3u8"
        return URL(string: plain.absoluteString.replacingOccurrences(of: ".mp4", with: ext))
    }

    /// Whole milliseconds, clamped to the menu's range so a URL cannot ask the
    /// planner for an arbitrary shift.
    static func offsetMs(_ seconds: Double) -> Int {
        Int((min(max(seconds, -5), 5) * 1000).rounded())
    }

    /// Whether the remux of `origin` has a sound track; nil until it has been
    /// planned (or when it is not being remuxed at all).
    func hasSound(for origin: URL?) -> Bool? {
        guard let origin else { return nil }
        let key = Self.key(for: origin)
        guard let m = queue.sync(execute: { resources[key] })?.movie else { return nil }
        return m.tracks.contains { $0.handler == "soun" }
    }

    /// `<key>` or `<key>_a<ms>` -> (key, ms).
    fileprivate static func splitVariant(_ name: String) -> (key: String, ms: Int) {
        guard let r = name.range(of: "_a", options: .backwards),
              let ms = Int(name[r.upperBound...]) else { return (name, 0) }
        return (String(name[..<r.lowerBound]), offsetMs(Double(ms) / 1000))
    }

    func isProxyURL(_ url: URL) -> Bool {
        url.host == "127.0.0.1" && url.path.hasPrefix("/v/\(token)/")
    }

    /// The origin behind a proxy URL (for the AirPlay swap).
    func origin(for url: URL) -> URL? {
        guard isProxyURL(url) else { return nil }
        let key = url.deletingPathExtension().lastPathComponent
        return queue.sync { resources[key]?.origin }
    }

    // MARK: Listener

    /// The port films were handed. A restart asks for it again, so a film paused
    /// before the app was suspended keeps a URL that works.
    private var lastPort: UInt16 = 0

    private func startLocked() {
        guard listener == nil else { return }
        if let p = NWEndpoint.Port(rawValue: lastPort), lastPort != 0, openLocked(on: p) { return }
        _ = openLocked(on: .any)
    }

    private func openLocked(on wanted: NWEndpoint.Port) -> Bool {
        do {
            let params = NWParameters.tcp
            params.requiredInterfaceType = .loopback
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: wanted)
            let ready = DispatchSemaphore(value: 0)
            l.newConnectionHandler = { [weak self] conn in
                self?.handle(conn)
            }
            l.stateUpdateHandler = { [weak self, weak l] state in
                let server = self, l = l   // constants, not the captured weak vars
                switch state {
                case .ready:
                    awdiag("AWPROXY listening on 127.0.0.1:%d", Int(l?.port?.rawValue ?? 0))
                    ready.signal()
                case .failed(let err):
                    awdiag("AWPROXY listener failed: %@", "\(err)")
                    server?.queue.async {
                        // Only its own: a restart may already have replaced it.
                        guard let server, let l, server.listener === l else { return }
                        server.listener = nil; server.port = 0
                    }
                    ready.signal()
                default: break
                }
            }
            l.start(queue: listenerQueue)
            // Wait for readiness (bounded) so the FIRST proxyURL call returns a
            // complete URL. Safe: the handler runs on listenerQueue, not the
            // registry queue this method holds.
            _ = ready.wait(timeout: .now() + 2)
            guard case .ready = l.state, let p = l.port?.rawValue, p != 0 else { l.cancel(); return false }
            listener = l; port = p; lastPort = p
            return true
        } catch {
            awdiag("AWPROXY failed to start: %@", "\(error)")
            return false
        }
    }

    /// Call when the app comes back. The system takes a suspended app's listening
    /// socket and does not always say so: `listener` is still there, nothing
    /// answers, and every film fails until the app is quit (owner, 2026-12-16).
    /// So it is ASKED, and restarted when it does not answer.
    func revive() async {
        let p = queue.sync { lastPort }
        guard p != 0 else { return }          // never started; the first film starts it
        if await answers(on: p) { awdiag("AWPROXY on return: answering on %d", Int(p)); return }
        awdiag("AWPROXY on return: no answer on %d", Int(p))
        #if DEBUG
        if ProcessInfo.processInfo.environment["AW_NO_REVIVE"] != nil { return }   // the control
        #endif
        queue.sync {
            listener?.cancel(); listener = nil; port = 0
            startLocked()
            awdiag("AWPROXY restarted on %d", Int(port))
        }
    }

    private func answers(on p: UInt16) async -> Bool {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 2
        let session = URLSession(configuration: c)
        defer { session.finishTasksAndInvalidate() }
        guard let url = URL(string: "http://127.0.0.1:\(p)/ping") else { return false }
        return (try? await session.data(from: url)) != nil    // any status is an answer
    }

    #if DEBUG
    /// Harness door (AW_FAULT=server): the socket goes and nobody is told.
    func dropSilently() { queue.sync { listener?.stateUpdateHandler = nil; listener?.cancel() } }
    #endif

    /// Called on the listener's queue; `handlers` belongs to `queue`, the
    /// same queue `connectionEnded` removes from.
    private func handle(_ conn: NWConnection) {
        let handler = ConnectionHandler(conn: conn, server: self)
        queue.async {
            self.handlers[ObjectIdentifier(handler)] = handler
            handler.start()
        }
    }

    fileprivate func connectionEnded(_ handler: ConnectionHandler) {
        queue.async { self.handlers[ObjectIdentifier(handler)] = nil }
    }

    /// The film's AUDIO TRACK ALONE, written to a local fragmented mp4.
    ///
    /// WHY THIS EXISTS (WATCH-TOGETHER §9.jjjj/§9.kkkk). tvOS plays the film as
    /// HLS — Decision 106, because tvOS 27 loses the audio of a non-fragmented
    /// mp4 — and **an HLS asset vends no `AVAssetTrack`s**, so the Studio's
    /// `MTAudioProcessingTap` has nothing to attach to and every television
    /// broadcast went out silent. That is a documented AVFoundation limitation
    /// with no official workaround; the video counterpart
    /// (`AVPlayerItemVideoOutput`) works with HLS, which is exactly why the
    /// picture arrived and the sound did not.
    ///
    /// The fix uses what this project already owns rather than a second full
    /// download of the film: `MP4Fragmenter` has parsed the source's `moov` and
    /// models every track by handler, so a `Movie` filtered to the `"soun"`
    /// track produces an audio-only fragmented mp4 through the SAME
    /// `initSegment`/`plan`/`fragment` path — no new muxing, and only the audio
    /// sample ranges are ever fetched (~90 kb/s against the film's ~3.7 Mb/s).
    /// The result is a real local asset, which DOES vend tracks, so an
    /// `AVAssetReader` can read it.
    ///
    /// Returns nil when the film has no audio track at all — a real and common
    /// case in a silent-cinema catalog, and NOT a failure.
    /// Prime by ORIGIN url — what a caller outside this file actually holds.
    func primeFilmAudio(forOrigin origin: URL, fromSeconds t0: Double,
                        seconds span: Double) async -> (frames: Int, firstAt: Double, throughAt: Double) {
        await primeFilmAudio(forKey: Self.key(for: origin), fromSeconds: t0, seconds: span)
    }

    /// Hand the Studio the film audio covering `t0`, once, at go-live.
    ///
    /// The tee only sees segments the player fetches AFTER a show starts, and
    /// by then the player is buffered 75-125 s ahead — so the audio under the
    /// CURRENT picture was fetched before anyone was listening and never comes
    /// again. Without this the decoder's first packet is from the buffer head
    /// and the whole show runs that far out of sync (§9.rrrr).
    ///
    /// Returns the frames delivered and the FILM TIME the first of them
    /// starts at. That second value is the mapping's control: this route was
    /// ASKED for audio at `t0` from an index it computed itself, so if what
    /// comes back does not land on `t0` the film-time arithmetic is wrong —
    /// checked against a known outside value rather than against its own
    /// self-consistency (§9.rrrr).
    func primeFilmAudio(forKey key: String, fromSeconds t0: Double,
                        seconds span: Double) async -> (frames: Int, firstAt: Double, throughAt: Double) {
        guard let resource = resource(forKey: key), await resource.prepareHLS(),
              let movie = resource.movie, let plan = resource.plan,
              let ti = movie.tracks.firstIndex(where: { $0.handler == "soun" })
        else { return (0, -1, -1) }
        let t = movie.tracks[ti]
        let rate = Double(t.timescale)
        guard rate > 0 else { return (0, -1, -1) }
        var delivered = 0
        var firstAt = -1.0
        // The film time the last delivered fragment ENDS at. A caller pulling a
        // window at a time advances by THIS, never by the span it asked for —
        // fragments do not align to the request, so advancing by the span
        // re-delivers the overlap and the film stutters.
        var throughAt = -1.0

        for f in plan.fragments {
            guard let ft = f.tracks.first(where: { $0.trackID == t.id }) else { continue }
            // An MP4 sample of a sound track is one AAC frame of 1024 samples.
            let start = Double(ft.firstSample * 1024) / rate
            let end = Double((ft.firstSample + ft.count) * 1024) / rate
            guard end > t0, start < t0 + span else { continue }

            var want: [(Int, Int)] = []
            for sIdx in ft.firstSample..<(ft.firstSample + ft.count) {
                guard sIdx < t.samples.count else { break }
                want.append((t.samples[sIdx].offset, t.samples[sIdx].size))
            }
            want.sort { $0.0 < $1.0 }
            var merged: [(lo: Int, hi: Int)] = []
            for (off, size) in want {
                if var last = merged.last, off <= last.hi + 262_144 {
                    last.hi = max(last.hi, off + size); merged[merged.count - 1] = last
                } else { merged.append((off, off + size)) }
            }
            var chunks: [(lo: Int, hi: Int, data: Data)] = []
            for r in merged {
                guard let d = await StreamPump.rangeData(resource.origin, r.lo, r.hi - 1)
                else { return (delivered, firstAt, throughAt) }
                chunks.append((r.lo, r.lo + d.count, d))
            }
            var acc: [Data] = []
            for sIdx in ft.firstSample..<(ft.firstSample + ft.count) {
                guard sIdx < t.samples.count else { break }
                let sm = t.samples[sIdx]
                for c in chunks where c.lo <= sm.offset && sm.offset + sm.size <= c.hi {
                    acc.append(c.data.subdata(
                        in: (sm.offset - c.lo)..<(sm.offset - c.lo + sm.size)))
                    break
                }
            }
            if !acc.isEmpty {
                if firstAt < 0 { firstAt = start }
                throughAt = end
                FilmAudioBridge.shared.deliver(acc, firstSample: ft.firstSample,
                                               sampleRate: Int(t.timescale))
                delivered += acc.count
            }
        }
        return (delivered, firstAt, throughAt)
    }

    func writeAudioOnlyFile(forKey key: String, to url: URL) async -> Bool {
        guard let resource = resource(forKey: key),
              await resource.prepareHLS(), let movie = resource.movie else { return false }
        var audio = movie
        audio.tracks = movie.tracks.filter { $0.handler == "soun" }
        guard !audio.tracks.isEmpty else { return false }

        let plan = MP4Fragmenter.plan(audio)
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: plan.initSegment),
              let handle = try? FileHandle(forWritingTo: url) else { return false }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()

        // FETCHED IN PARALLEL, MUXED SERIALLY — and the split is forced twice
        // over, once by speed and once by the compiler.
        //
        // The first version fetched one ranged GET per fragment, in order. A
        // 74-minute film at 2-second fragments is ~2,200 sequential round
        // trips: the build never finished inside a four-minute window, and
        // because it runs before the rest of `runStudio`'s diagnostics it took
        // them down with it — the log came back with NO Studio lines at all,
        // which is what pointed at the blocking call (§9.llll).
        //
        // Merging across fragments is not available: audio samples are
        // interleaved with video chunks, so a gap wide enough to bridge them
        // pulls the whole film. The request COUNT is the cost, so the round
        // trips overlap instead of shrinking.
        //
        // Only byte ranges and `Data` cross into the task group. Passing the
        // `Movie` in was rejected by Swift 6 as a sending-closure data race,
        // and the fix is the right shape anyway: fetching is concurrent, muxing
        // stays serial and ordered, so fragments can never be written out of
        // sequence by completion order.
        let batchSize = 8
        var index = 0
        while index < plan.fragments.count {
            let upper = min(index + batchSize, plan.fragments.count)

            var ranges: [Int: [(lo: Int, hi: Int)]] = [:]
            for i in index..<upper {
                var want: [(Int, Int)] = []
                for ft in plan.fragments[i].tracks {
                    guard let ti = audio.tracks.firstIndex(where: { $0.id == ft.trackID })
                    else { continue }
                    let t = audio.tracks[ti]
                    for sIdx in ft.firstSample..<(ft.firstSample + ft.count) {
                        want.append((t.samples[sIdx].offset, t.samples[sIdx].size))
                    }
                }
                want.sort { $0.0 < $1.0 }
                var merged: [(lo: Int, hi: Int)] = []
                for (off, size) in want {
                    if var last = merged.last, off <= last.hi + 262_144 {
                        last.hi = max(last.hi, off + size); merged[merged.count - 1] = last
                    } else { merged.append((off, off + size)) }
                }
                ranges[i] = merged
            }

            let origin = resource.origin
            var fetched: [Int: [(lo: Int, hi: Int, data: Data)]] = [:]
            await withTaskGroup(of: (Int, [(lo: Int, hi: Int, data: Data)]?).self) { group in
                for i in index..<upper {
                    let want = ranges[i] ?? []
                    group.addTask {
                        var out: [(lo: Int, hi: Int, data: Data)] = []
                        for r in want {
                            guard let d = await StreamPump.rangeData(origin, r.lo, r.hi - 1) else {
                                return (i, nil)
                            }
                            out.append((r.lo, r.lo + d.count, d))
                        }
                        return (i, out)
                    }
                }
                for await (i, chunks) in group { if let chunks { fetched[i] = chunks } }
            }

            for i in index..<upper {
                guard let chunks = fetched[i],
                      let built = try? MP4Fragmenter.fragment(audio, plan.fragments[i],
                                                              media: { off, len in
                          for c in chunks where c.lo <= off && off + len <= c.hi {
                              return c.data.subdata(in: (off - c.lo)..<(off - c.lo + len))
                          }
                          throw URLError(.dataNotAllowed)
                      }) else { return false }
                try? handle.write(contentsOf: built)
            }
            index = upper
        }
        return true
    }

    fileprivate func resource(forKey key: String) -> MediaResource? {
        queue.sync { resources[key] }
    }

    fileprivate var pathPrefix: String { "/v/\(token)/" }

    static func key(for url: URL) -> String {
        // FNV-1a 64 over the absolute string — stable within a launch, no
        // meaning outside it.
        var h: UInt64 = 0xcbf29ce484222325
        for b in url.absoluteString.utf8 {
            h = (h ^ UInt64(b)) &* 0x100000001b3
        }
        return String(h, radix: 16)
    }
}

// MARK: - One origin file

/// The origin URL plus its cached size, shared by every connection that
/// plays it. Byte fetching itself is per-connection (`StreamPump`) so
/// concurrent player sockets never serialize behind one transfer.
final class MediaResource: @unchecked Sendable {
    let origin: URL
    private let lock = NSLock()
    private var _contentLength: Int64?

    /// The film's running time, when the caller knows it — what turns a byte
    /// count into a bitrate for pacing (see `ProxyPace`).
    var durationSeconds: Double?

    init(origin: URL, durationSeconds: Double? = nil) {
        self.origin = origin
        self.durationSeconds = durationSeconds
    }

    var contentLength: Int64? {
        lock.lock(); defer { lock.unlock() }
        return _contentLength
    }

    func setContentLength(_ v: Int64) {
        lock.lock(); _contentLength = v; lock.unlock()
    }

    // --- HLS (tvOS 27 loses audio on a NON-fragmented mp4; fragmented and
    // HLS are immune -- measured on the owner's Apple TV). The film is
    // remuxed to fragments on the fly and published as a VOD playlist.
    // Segments go over real HTTP because a custom-scheme HLS media segment
    // is refused with -12881 (harness-proven 2026-07-22).
    private var _movie: MP4Fragmenter.Movie?
    private var _plan: MP4Fragmenter.Plan?
    private var preparing = false
    private var _refused = false
    /// The Archive has said it will not serve this file (StreamPump.OriginRead).
    var refused: Bool { lock.lock(); defer { lock.unlock() }; return _refused }
    private func setRefused(_ v: Bool) { lock.lock(); _refused = v; lock.unlock() }

    var plan: MP4Fragmenter.Plan? { lock.lock(); defer { lock.unlock() }; return _plan }
    var movie: MP4Fragmenter.Movie? { lock.lock(); defer { lock.unlock() }; return _movie }

    /// Audio Sync variants, planned on first request. Only the latest few are
    /// kept: a viewer stepping through the menu leaves a trail of them.
    private var offsetPlans: [(ms: Int, plan: MP4Fragmenter.Plan)] = []

    func plan(offsetMs: Int) -> MP4Fragmenter.Plan? {
        lock.lock()
        guard offsetMs != 0, let m = _movie else { defer { lock.unlock() }; return _plan }
        if let hit = offsetPlans.first(where: { $0.ms == offsetMs }) { lock.unlock(); return hit.plan }
        lock.unlock()
        let p = MP4Fragmenter.plan(m, seconds: 2.0, audioOffset: Double(offsetMs) / 1000)
        lock.lock(); defer { lock.unlock() }
        if let hit = offsetPlans.first(where: { $0.ms == offsetMs }) { return hit.plan }
        offsetPlans.append((offsetMs, p))
        if offsetPlans.count > 3 { offsetPlans.removeFirst() }
        return p
    }

    /// Fetch ftyp + moov and compute the whole fragment layout once.
    /// NSLock may not be held across an `await`, so every critical section
    /// here is a small synchronous helper.
    private func claimPreparation() -> Bool? {
        lock.lock(); defer { lock.unlock() }
        if _plan != nil { return true }
        if preparing { return false }
        preparing = true
        return nil
    }
    private func releasePreparation() { lock.lock(); preparing = false; lock.unlock() }
    private func store(_ m: MP4Fragmenter.Movie, _ p: MP4Fragmenter.Plan) {
        lock.lock(); _movie = m; _plan = p; lock.unlock()
    }

    func prepareHLS() async -> Bool {
        if let early = claimPreparation() { return early }
        defer { releasePreparation() }
        setRefused(false)
        let first = await StreamPump.read(origin, 0, 65_535)
        guard case .data(let head) = first else {
            if case .refused = first {
                setRefused(true)
                awdiag("AWHLS refused: %@", origin.lastPathComponent)
            }
            return false
        }
        // Header-only scan: a faststart moov is megabytes and this probe is
        // kilobytes, so a containment-checked box walk reports "no moov".
        let heads = MP4Fragmenter.scanHeaders(head)
        let ftyp = heads.first { $0.type == "ftyp" }.flatMap { h -> Data? in
            guard h.offset + h.size <= head.count else { return nil }
            return head.subdata(in: h.offset..<(h.offset + h.size))
        } ?? Data()

        // WALK to the moov rather than assuming it is at the front. Plenty of
        // archive.org uploads are not faststart: they are ftyp + mdat + moov,
        // and the moov sits behind a gigabyte of media. Every box states its
        // own size, so the chain can be skipped WITHOUT downloading the
        // payload -- one small read per hop. Guessing by scanning bytes for
        // "moov" would match inside media data; this cannot.
        var mv: MP4Fragmenter.Header? = heads.first { $0.type == "moov" }
        if mv == nil {
            var cursor = heads.last.map { $0.offset + $0.size } ?? head.count
            var hops = 0
            while mv == nil, hops < 12, cursor > 0 {
                hops += 1
                guard let probe = await StreamPump.rangeData(origin, cursor, cursor + 4095),
                      probe.count >= 8 else { break }
                let hs = MP4Fragmenter.scanHeaders(probe)
                guard let first = hs.first, first.size >= 8 else { break }
                if let found = hs.first(where: { $0.type == "moov" }) {
                    mv = MP4Fragmenter.Header(type: "moov",
                                              offset: cursor + found.offset,
                                              size: found.size)
                    break
                }
                cursor += hs.reduce(0) { $0 + $1.size }
            }
            if mv != nil { awdiag("AWHLS moov found late (non-faststart)") }
        }

        guard let mv, mv.size > 8, mv.size < 128_000_000,
              let moov = await StreamPump.rangeData(origin, mv.offset, mv.offset + mv.size - 1),
              moov.count >= mv.size else {
            awdiag("AWHLS could not locate moov for %@", origin.lastPathComponent)
            return false
        }
        var buf = ftyp; buf.append(moov)
        guard let m = try? MP4Fragmenter.parse(head: buf) else { return false }
        let p = MP4Fragmenter.plan(m, seconds: 2.0)
        store(m, p)
        awdiag("AWHLS planned %d segments for %@", p.fragments.count, origin.lastPathComponent)
        return true
    }
}

// MARK: - Per-connection HTTP handling

/// Parses one HTTP/1.1 connection's requests and streams responses. Serial
/// per connection (HTTP/1.1 pipelining is not a thing AVFoundation does);
/// concurrency comes from AVFoundation opening several connections.
private final class ConnectionHandler: @unchecked Sendable {
    private let conn: NWConnection
    private unowned let server: LocalMediaServer
    private var buffer = Data()
    /// Set by the serving task, cancelled from the connection's queue.
    private let pumpLock = NSLock()
    private var _pump: StreamPump?
    private var pump: StreamPump? {
        get { pumpLock.lock(); defer { pumpLock.unlock() }; return _pump }
        set { pumpLock.lock(); _pump = newValue; pumpLock.unlock() }
    }

    init(conn: NWConnection, server: LocalMediaServer) {
        self.conn = conn
        self.server = server
    }

    func start() {
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                // Peer gone — AVFoundation abandons sockets on seeks; this
                // is cancellation, not error (Decision 079 research).
                self?.pump?.cancel()
                if let self { self.server.connectionEnded(self) }
            default: break
            }
        }
        conn.start(queue: DispatchQueue(label: "aw-localserver-conn"))
        readRequest()
    }

    private func readRequest() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            if let headerEnd = self.buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = self.buffer.subdata(in: self.buffer.startIndex..<headerEnd.lowerBound)
                self.buffer.removeSubrange(self.buffer.startIndex..<headerEnd.upperBound)
                self.serve(head: String(decoding: head, as: UTF8.self))
            } else if error != nil || isComplete {
                self.conn.cancel()
            } else if self.buffer.count > 64_000 {
                self.conn.cancel()   // not an HTTP request we recognize
            } else {
                self.readRequest()
            }
        }
    }

    private func serve(head: String) {
        let lines = head.components(separatedBy: "\r\n")
        guard let request = lines.first?.components(separatedBy: " "),
              request.count >= 2 else { conn.cancel(); return }
        let method = request[0]
        let path = request[1]
        var range: (lo: Int64, hi: Int64?)?
        for line in lines.dropFirst() {
            let lower = line.lowercased()
            if lower.hasPrefix("range:"),
               let m = line.range(of: "bytes=", options: .caseInsensitive) {
                let spec = line[m.upperBound...].trimmingCharacters(in: .whitespaces)
                let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
                if parts.count == 2, let lo = Int64(parts[0]) {
                    range = (lo, Int64(parts[1]))
                }
            }
        }
        guard method == "GET" || method == "HEAD", path.hasPrefix(server.pathPrefix) else {
            send(status: "404 Not Found", headers: ["Content-Length": "0"], thenClose: true)
            return
        }
        let comp = String(path.split(separator: "/").last ?? "")

        // --- HLS routes. Relative URIs in the playlist resolve beside it, so
        // every name shares the resource key and the existing lookup works.
        if comp.hasSuffix(".m3u8") {
            let name = String(comp.dropLast(5))
            let v = LocalMediaServer.splitVariant(name)
            if let r = server.resource(forKey: v.key) {
                Task { await self.serveHLS(r, key: v.key, what: .playlist(name), offsetMs: v.ms, method: method) }
                return
            }
        }
        if comp.hasSuffix(".init.mp4"), let r = server.resource(forKey: String(comp.dropLast(9))) {
            Task { await self.serveHLS(r, key: String(comp.dropLast(9)), what: .initSegment, offsetMs: 0, method: method) }
            return
        }
        if comp.hasSuffix(".m4s"), let dot = comp.range(of: ".seg", options: .backwards),
           let idx = Int(comp[dot.upperBound...].dropLast(4)) {
            let v = LocalMediaServer.splitVariant(String(comp[comp.startIndex..<dot.lowerBound]))
            if let r = server.resource(forKey: v.key) {
                Task { await self.serveHLS(r, key: "", what: .segment(idx), offsetMs: v.ms, method: method) }
                return
            }
        }

        guard let key = path.split(separator: "/").last.map({ String($0).replacingOccurrences(of: ".mp4", with: "") }),
              let resource = server.resource(forKey: key) else {
            send(status: "404 Not Found", headers: ["Content-Length": "0"], thenClose: true)
            return
        }
        Task { await self.respond(resource, method: method, range: range) }
    }

    /// `.playlist` carries the name its segments are served under: the key,
    /// or the key plus an Audio Sync variant.
    fileprivate enum HLSWhat { case playlist(String), initSegment, segment(Int) }

    private func serveHLS(_ resource: MediaResource, key: String,
                          what: HLSWhat, offsetMs: Int, method: String) async {
        guard await resource.prepareHLS(), let plan = resource.plan(offsetMs: offsetMs),
              let movie = resource.movie else {
            // 503 is "ask me again", and AVPlayer does, for 20 s. Said only of a
            // connection that may yet work, never of a file that is not there.
            send(status: resource.refused ? "404 Not Found" : "503 Service Unavailable",
                 headers: ["Content-Length": "0"], thenClose: true)
            return
        }
        var body = Data()
        var type = "video/mp4"
        switch what {
        case .playlist(let name):
            body = Data(Self.playlist(movie, plan, key: key, segments: name).utf8)
            type = "application/vnd.apple.mpegurl"
        case .initSegment:
            body = plan.initSegment
        case .segment(let i):
            guard i >= 0, i < plan.fragments.count else {
                send(status: "404 Not Found", headers: ["Content-Length": "0"], thenClose: true)
                return
            }
            let f = plan.fragments[i]
            // Only the byte ranges this segment needs, merged so the holes
            // between a coarse audio/video interleave are never downloaded.
            var want: [(Int, Int)] = []
            for ft in f.tracks {
                guard let ti = movie.tracks.firstIndex(where: { $0.id == ft.trackID }) else { continue }
                let t = movie.tracks[ti]
                for sIdx in ft.firstSample..<(ft.firstSample + ft.count) {
                    want.append((t.samples[sIdx].offset, t.samples[sIdx].size))
                }
            }
            want.sort { $0.0 < $1.0 }
            var merged: [(lo: Int, hi: Int)] = []
            for (off, size) in want {
                if var last = merged.last, off <= last.hi + 262_144 {
                    last.hi = max(last.hi, off + size); merged[merged.count - 1] = last
                } else { merged.append((off, off + size)) }
            }
            var chunks: [(lo: Int, hi: Int, data: Data)] = []
            for r in merged {
                guard let d = await StreamPump.rangeData(resource.origin, r.lo, r.hi - 1) else {
                    send(status: "502 Bad Gateway", headers: ["Content-Length": "0"], thenClose: true)
                    return
                }
                chunks.append((r.lo, r.lo + d.count, d))
            }
            // THE TEE THAT USED TO BE HERE IS GONE (§9.tttt).
            //
            // It handed the Studio whatever audio this route happened to fetch.
            // That felt free — these bytes are already in hand — and it was the
            // wrong SCHEDULE: the player buffers, so the frames ran 75-125 s in
            // front of the picture and every television broadcast went out that
            // far out of sync (§9.rrrr). Correcting it afterwards took a
            // playhead push, a priming fetch, a drop rule and a hold rule.
            //
            // The Studio now PULLS the audio it wants by film position instead
            // (`primeFilmAudio`), so it only ever asks for what the picture is
            // about to reach. Sync stopped being something to correct and
            // became a property of what gets requested.
            guard let built = try? MP4Fragmenter.fragment(movie, f, media: { off, len in
                for c in chunks where c.lo <= off && off + len <= c.hi {
                    return c.data.subdata(in: (off - c.lo)..<(off - c.lo + len))
                }
                throw URLError(.dataNotAllowed)
            }) else {
                send(status: "500 Internal Server Error", headers: ["Content-Length": "0"], thenClose: true)
                return
            }
            body = built
            #if DEBUG
            if ProcessInfo.processInfo.environment["AW_SYNC_DIAG"] == "1" {
                let starts = f.tracks.compactMap { ft -> String? in
                    guard let t = movie.tracks.first(where: { $0.id == ft.trackID }) else { return nil }
                    return String(format: "%@=%.3f", t.handler,
                                  Double(ft.baseDecodeTime) / Double(t.timescale))
                }
                awdiag("AWSYNC served seg=%d offsetMs=%d %@", i, offsetMs,
                       starts.joined(separator: " "))
            }
            #endif
        }
        send(status: "200 OK", headers: [
            "Content-Type": type,
            "Content-Length": "\(body.count)",
            "Accept-Ranges": "bytes",
        ], thenClose: false)
        if method == "GET" { _ = await write(body) }
        conn.cancel()
    }

    /// A VOD playlist naming every fragment, so the player never has to scan
    /// the film to discover its structure.
    fileprivate static func playlist(_ m: MP4Fragmenter.Movie,
                                     _ p: MP4Fragmenter.Plan, key: String,
                                     segments name: String) -> String {
        let ref = m.tracks.first { $0.handler == "vide" } ?? m.tracks[0]
        var durs: [Double] = []
        for f in p.fragments {
            var d: UInt64 = 0
            if let ft = f.tracks.first(where: { $0.trackID == ref.id }) {
                for i in ft.firstSample..<(ft.firstSample + ft.count) {
                    d += UInt64(ref.samples[i].duration)
                }
            }
            durs.append(Double(d) / Double(ref.timescale))
        }
        var out = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-PLAYLIST-TYPE:VOD\n"
        out += "#EXT-X-TARGETDURATION:\(Int(ceil(durs.max() ?? 6)))\n"
        out += "#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-INDEPENDENT-SEGMENTS\n"
        out += "#EXT-X-MAP:URI=\"\(key).init.mp4\"\n"
        for (i, d) in durs.enumerated() {
            out += String(format: "#EXTINF:%.5f,\n\(name).seg%d.m4s\n", d, i)
        }
        return out + "#EXT-X-ENDLIST\n"
    }

    private func respond(_ resource: MediaResource, method: String,
                         range: (lo: Int64, hi: Int64?)?) async {
        // Total size: cached, else one ranged probe against origin.
        var total = resource.contentLength
        if total == nil {
            total = await StreamPump.probeLength(resource.origin)
            if let t = total { resource.setContentLength(t) }
        }
        guard let total else {
            send(status: "502 Bad Gateway", headers: ["Content-Length": "0"], thenClose: true)
            return
        }

        let lo = range?.lo ?? 0
        var hi = range?.hi ?? (total - 1)
        hi = min(hi, total - 1)
        if lo >= total {
            send(status: "416 Range Not Satisfiable",
                 headers: ["Content-Range": "bytes */\(total)", "Content-Length": "0"],
                 thenClose: false)
            readRequest()
            return
        }
        let length = hi - lo + 1
        var headers: [String: String] = [
            "Content-Type": "video/mp4",
            "Accept-Ranges": "bytes",
            "Content-Length": "\(length)",
            "Connection": "keep-alive",
        ]
        let status: String
        if range != nil {
            status = "206 Partial Content"
            headers["Content-Range"] = "bytes \(lo)-\(hi)/\(total)"
        } else {
            status = "200 OK"
        }
        send(status: status, headers: headers, thenClose: false)
        if method == "HEAD" {
            readRequest()
            return
        }

        let pump = StreamPump(origin: resource.origin, from: lo, to: hi + 1)
        self.pump = pump
        pump.pace = ProxyPace(total: total, durationSeconds: resource.durationSeconds)
        let ok = await pump.run { [weak self] data in
            await self?.write(data) ?? false
        }
        self.pump = nil
        if ok {
            readRequest()          // keep-alive: next request on this socket
        } else {
            conn.cancel()
        }
    }

    private func send(status: String, headers: [String: String], thenClose: Bool) {
        var head = "HTTP/1.1 \(status)\r\n"
        for (k, v) in headers { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        conn.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] _ in
            if thenClose { self?.conn.cancel() }
        })
    }

    /// Backpressured write: waits for the send to be accepted before the
    /// pump fetches more, so a paused player doesn't balloon memory.
    private func write(_ data: Data) async -> Bool {
        await withCheckedContinuation { cont in
            conn.send(content: data, completion: .contentProcessed { error in
                cont.resume(returning: error == nil)
            })
        }
    }
}

// MARK: - Pacing

/// How fast one proxy response may deliver (owner 2026-09-28: "however we can
/// optimize playback is to our benefit"). A plain-file player reads as fast as
/// bytes arrive and does not stop at its own buffer target: measured, the
/// direct path took ~45 minutes of a 1.3 Mbps film in its first 15 s, ~430 MB.
/// Through the proxy the player still sees an ordinary MP4 — which is what
/// keeps the system's generated captions (measured on iOS 27 and tvOS 27;
/// segmented HLS loses them) — while this decides how far ahead it gets:
///   burst  — the first `burstSeconds` of film at full speed, per response,
///            so a start and every seek (a new range request) are immediate;
///   then   — `multiple` × the film's own bitrate, which keeps the buffer
///            growing at twice real time, never draining, without a download
///            of the whole film in the first minute.
/// Bitrate is the file's size over its running time; with no running time the
/// floor rate applies. DEBUG: AW_PACE=off disables it, AW_PACE_X sets `multiple`.
actor ProxyPace {
    static let burstSeconds: Double = 60
    static let floorBytesPerSecond: Double = 1_500_000        // ~12 Mbps, if the bitrate is unknown
    private let enabled: Bool
    private let rate: Double        // bytes per second after the burst
    private let burst: Double       // bytes allowed immediately
    private var sent: Double = 0
    private let start = Date()

    init(total: Int64, durationSeconds: Double?) {
        var multiple = 2.0
        var on = true
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["AW_PACE"] == "off" { on = false }
        if let x = env["AW_PACE_X"].flatMap(Double.init) { multiple = x }
        #endif
        let bitrate = durationSeconds.flatMap { $0 > 60 ? Double(total) / $0 : nil }
        let base = bitrate ?? Self.floorBytesPerSecond
        enabled = on
        rate = max(base * multiple, 250_000)
        burst = max(base * Self.burstSeconds, 8 * 1024 * 1024)
    }

    /// Waits until `count` more bytes fit the budget.
    func wait(beforeSending count: Int) async {
        guard enabled else { return }
        let allowed = burst + rate * Date().timeIntervalSince(start)
        let over = sent + Double(count) - allowed
        if over > 0 { try? await Task.sleep(for: .seconds(over / rate)) }
        sent += Double(count)
    }
}

// MARK: - Origin fetching

/// Streams one byte range from archive.org with the Decisions 021/031/034
/// contract: chunked ranged GETs on a short idle timeout, resume from the
/// exact delivered byte on any failure, storage-node pin from the first
/// redirect, blacklist-and-failover on hard node errors, never a bitrate
/// ceiling. This is the resource loader's transport engine re-fronted for
/// an HTTP consumer; the invariants are identical.
final class StreamPump: @unchecked Sendable {
    private let origin: URL
    private var offset: Int64
    private let end: Int64          // exclusive
    private var cancelled = false
    private let lock = NSLock()
    private var currentTask: URLSessionDataTask?
    /// Paces BETWEEN origin requests, never inside one: a pause mid-response
    /// left the origin read idle past the 12 s timeout and every paced chunk
    /// ended in -1001 and a retry (measured on the Mac, 2026-09-28).
    var pace: ProxyPace?

    private static let chunkSize: Int64 = 8 * 1024 * 1024
    private static let maxRetries = 6

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12      // the D021 short idle timeout
        cfg.timeoutIntervalForResource = 0
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    /// Post-redirect node pinning, shared across pumps for the same host
    /// session so every connection benefits (Decision 031).
    private static let pins = NodePins()

    init(origin: URL, from: Int64, to: Int64) {
        self.origin = origin
        self.offset = from
        self.end = to
    }

    func cancel() {
        lock.lock(); cancelled = true; let t = currentTask; lock.unlock()
        t?.cancel()
    }

    private func setTask(_ t: URLSessionDataTask?) {
        lock.lock(); currentTask = t; lock.unlock()
    }

    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    /// Streams [offset, end) to `sink` as slices arrive. Returns true on
    /// clean completion, false on cancellation/exhausted retries.
    func run(_ sink: @escaping (Data) async -> Bool) async -> Bool {
        var retries = 0
        while offset < end && !isCancelled {
            let hi = min(offset + Self.chunkSize, end)
            if let pace { await pace.wait(beforeSending: Int(hi - offset)) }
            if isCancelled { return false }
            let chunkStart = Date()
            let target = Self.pins.target(for: origin)
            var req = URLRequest(url: target)
            req.setValue("bytes=\(offset)-\(hi - 1)", forHTTPHeaderField: "Range")
            req.networkServiceType = .video

            let stream = PumpChunk()
            setTask(nil)
            do {
                if NetDoor.isClosed { throw URLError(.notConnectedToInternet) }
                try await stream.run(Self.session, req,
                                     onTask: { [weak self] t in self?.setTask(t) },
                                     onData: { [weak self] data in
                                         guard let self, !self.isCancelled else { return false }
                                         let accepted = await sink(data)
                                         if accepted { self.offset += Int64(data.count) }
                                         return accepted
                                     })
                if let final = stream.finalURL, final != target {
                    Self.pins.pin(final, for: origin)
                }
                #if DEBUG
                // AW_LINK_MBPS: simulate a slow link (Decision 076's throttled
                // gate) by holding each chunk to that rate — DEBUG only.
                if let mbps = ProcessInfo.processInfo.environment["AW_LINK_MBPS"].flatMap(Double.init), mbps > 0 {
                    let need = Double(stream.delivered) * 8 / (mbps * 1_000_000)
                    let spent = Date().timeIntervalSince(chunkStart)
                    if need > spent { try? await Task.sleep(for: .seconds(need - spent)) }
                }
                #endif
                if stream.delivered > 0 { retries = 0 }
                if stream.status == 416 { return true }   // past EOF: clean end
                if stream.delivered == 0 && offset < end {
                    // 0-byte success = origin misbehaving; treat as retryable
                    retries += 1
                    if retries > Self.maxRetries { return false }
                }
            } catch {
                if isCancelled { return false }
                let st = stream.status
                if (500...599).contains(st) || st == 403 || st == 404 {
                    Self.pins.markFailed(host: target.host ?? "", for: origin)
                    if PlaybackDiag.enabled {
                        awdiag("AWPROXY node %@ failed (%d) -> rotating", target.host ?? "?", st)
                    }
                } else if target != origin {
                    Self.pins.unpin(for: origin)
                }
                retries += 1
                if PlaybackDiag.enabled {
                    awdiag("AWPROXY retry#%d off=%lld err=%@", retries, offset, "\(error)")
                }
                if retries > Self.maxRetries { return false }
                try? await Task.sleep(nanoseconds: UInt64(min(2.0, 0.25 * Double(retries)) * 1_000_000_000))
            }
        }
        return !isCancelled
    }

    /// A buffered ranged read for the HLS routes, going through the SAME
    /// session and node pins as the streaming pump so fragments inherit
    /// Decision 031's pinning and 034's failover instead of re-inventing them.
    static func rangeData(_ origin: URL, _ lo: Int, _ hi: Int) async -> Data? {
        if case .data(let d) = await read(origin, lo, hi) { return d }
        return nil
    }

    /// `.refused` is the Archive SAYING no: two storage nodes without the file, or every
    /// try answered with an error. A slow or broken connection is `.failed`, and is
    /// worth asking again; a refusal is not, and another copy is waiting (Decision 194).
    enum OriginRead { case data(Data), refused, failed }

    static func read(_ origin: URL, _ lo: Int, _ hi: Int) async -> OriginRead {
        var notFound = 0, answered = 0
        for attempt in 0..<4 {
            let target = pins.target(for: origin)
            var req = URLRequest(url: target)
            req.setValue("bytes=\(lo)-\(hi)", forHTTPHeaderField: "Range")
            req.timeoutInterval = 30
            if !NetDoor.isClosed,
               let (d, resp) = try? await session.data(for: req), let http = resp as? HTTPURLResponse {
                if RangeResponse.isUsable(http, requestedStart: Int64(lo)) {
                    if let final = http.url, final != origin { pins.pin(final, for: origin) }
                    return .data(d)
                }
                answered += 1
                if http.statusCode == 404 || http.statusCode == 410 { notFound += 1 }
                pins.markFailed(host: http.url?.host ?? target.host ?? "", for: origin)
            } else {
                pins.markFailed(host: target.host ?? "", for: origin)
            }
            if notFound >= 2 { return .refused }
            if attempt < 3 { try? await Task.sleep(nanoseconds: UInt64((attempt + 1) * 400_000_000)) }
        }
        return answered == 4 ? .refused : .failed
    }

    /// Total size via one ranged probe (Content-Range total).
    static func probeLength(_ origin: URL) async -> Int64? {
        var req = URLRequest(url: origin)
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        req.timeoutInterval = 30
        guard let (_, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse else { return nil }
        if let cr = http.value(forHTTPHeaderField: "Content-Range"),
           let totalStr = cr.split(separator: "/").last, let total = Int64(totalStr) {
            return total
        }
        if http.statusCode == 200 {
            return http.expectedContentLength > 0 ? http.expectedContentLength : nil
        }
        return nil
    }
}

/// Whether a response to a ranged GET carries the bytes that were asked for.
/// A node that ignores `Range` answers 200 with the file from byte 0; spliced
/// in at a later offset, that is a corrupt stream, so only a request that
/// started at 0 may accept a 200, and a 206 must start where it was asked.
enum RangeResponse {
    static func requestedStart(_ req: URLRequest?) -> Int64 {
        guard let spec = req?.value(forHTTPHeaderField: "Range"),
              let eq = spec.firstIndex(of: "=") else { return 0 }
        let lo = spec[spec.index(after: eq)...].split(separator: "-", omittingEmptySubsequences: false).first
        return lo.flatMap { Int64($0) } ?? 0
    }

    static func isUsable(_ response: URLResponse, requestedStart start: Int64) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        switch http.statusCode {
        case 206:
            guard let cr = http.value(forHTTPHeaderField: "Content-Range") else { return start == 0 }
            return cr.hasPrefix("bytes \(start)-")
        case 200...299:
            return start == 0
        default:
            return false
        }
    }
}

/// Node pinning + failover state shared across pumps (Decisions 031/034).
private final class NodePins: @unchecked Sendable {
    private let lock = NSLock()
    private var pinned: [String: URL] = [:]        // origin absoluteString -> node URL
    private var failedHosts: [String: Set<String>] = [:]

    func target(for origin: URL) -> URL {
        lock.lock(); defer { lock.unlock() }
        let key = origin.absoluteString
        if let p = pinned[key], !(failedHosts[key] ?? []).contains(p.host ?? "") {
            return p
        }
        return origin
    }

    func pin(_ node: URL, for origin: URL) {
        lock.lock(); pinned[origin.absoluteString] = node; lock.unlock()
    }

    func unpin(for origin: URL) {
        lock.lock(); pinned[origin.absoluteString] = nil; lock.unlock()
    }

    func markFailed(host: String, for origin: URL) {
        lock.lock()
        let key = origin.absoluteString
        failedHosts[key, default: []].insert(host)
        pinned[key] = nil
        // Forgive everyone rather than deadlock when all known nodes failed.
        if (failedHosts[key]?.count ?? 0) > 4 { failedHosts[key] = [] }
        lock.unlock()
    }
}

/// One streamed ranged GET delivering slices via callback; counts delivered
/// bytes so the pump resumes byte-exactly (Decision 031's ChunkStream, with
/// an async sink and backpressure).
private final class PumpChunk: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private(set) var delivered = 0
    private(set) var finalURL: URL?
    private(set) var status = 0
    private var onData: ((Data) async -> Bool)?
    private var cont: CheckedContinuation<Void, Error>?
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    /// Serializes slice delivery so backpressure holds.
    private let deliverQueue = AsyncSerialQueue()

    func run(_ session: URLSession, _ req: URLRequest,
             onTask: (URLSessionDataTask) -> Void,
             onData: @escaping (Data) async -> Bool) async throws {
        self.onData = onData
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                lock.lock()
                cont = c
                let t = session.dataTask(with: req)
                t.delegate = self
                task = t
                lock.unlock()
                onTask(t)
                t.resume()
            }
        } onCancel: {
            lock.lock(); let t = task; lock.unlock()
            t?.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        finalURL = response.url
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        status = code
        if (200...299).contains(code),
           !RangeResponse.isUsable(response, requestedStart: RangeResponse.requestedStart(dataTask.originalRequest)) {
            // Wrong bytes for this offset: refuse, and the pump retries.
            status = 0
            completionHandler(.cancel)
            return
        }
        completionHandler((200...299).contains(code) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        // Suspend the transport while the consumer drains — real
        // backpressure, so a paused AVPlayer pauses the origin fetch too.
        dataTask.suspend()
        let d = data
        deliverQueue.enqueue { [weak self] in
            guard let self, let onData = self.onData else { dataTask.cancel(); return }
            let ok = await onData(d)
            if ok {
                self.delivered += d.count
                dataTask.resume()
            } else {
                dataTask.cancel()
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        // Take the continuation synchronously (delegate queue), but resume
        // it only AFTER queued slice deliveries drain, so `delivered` is
        // final when run() returns.
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        let status = self.status
        deliverQueue.enqueue {
            if let error {
                c?.resume(throwing: error)
            } else if !(200...299).contains(status) && status != 416 {
                c?.resume(throwing: URLError(.badServerResponse))
            } else {
                c?.resume()
            }
        }
    }
}

/// Minimal serial async executor (order-preserving) for delegate callbacks
/// that must await an async consumer.
private final class AsyncSerialQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var tail: Task<Void, Never> = Task {}

    func enqueue(_ op: @escaping @Sendable () async -> Void) {
        lock.lock()
        let prev = tail
        tail = Task { [prev] in
            await prev.value
            await op()
        }
        lock.unlock()
    }
}

// MARK: - System-captions probe (diagnostic)

/// AW_SYSCAP_PROBE=1: the D079 verification instrument. Observe-only — lists
/// the item's legible options and reports whether the system's generated
/// track is OFFERED, and whether it ever EMITS text (offered ≠ selected ≠
/// emitting: the distinction that cost four decisions to learn, D063/065/
/// 067). Run with AW_NO_CAPTIONS=1 so nothing of ours is in the process.
@MainActor
final class SystemCaptionProbe {
    static let enabled = ProcessInfo.processInfo.environment["AW_SYSCAP_PROBE"] == "1"
    private var output: AVPlayerItemLegibleOutput?
    private var delegate: ProbeDelegate?

    func attach(to item: AVPlayerItem) {
        guard Self.enabled else { return }
        Task { @MainActor in
            let asset = item.asset
            let group = try? await asset.loadMediaSelectionGroup(for: .legible)
            let names = group?.options.map { $0.displayName } ?? []
            awdiag("AWSYSCAP legible options: %@", names.isEmpty ? "(none)" : names.joined(separator: " | "))
            if let group {
                let selected = item.currentMediaSelection.selectedMediaOption(in: group)
                awdiag("AWSYSCAP selected: %@", selected?.displayName ?? "(none)")
                // Select the first option so an offered-but-unselected track
                // gets its fair chance to emit (the D065 lesson).
                if selected == nil, let first = group.options.first {
                    item.select(first, in: group)
                    awdiag("AWSYSCAP selected option: %@", first.displayName)
                }
            }
            let out = AVPlayerItemLegibleOutput()
            out.suppressesPlayerRendering = false
            let d = ProbeDelegate()
            out.setDelegate(d, queue: .main)
            item.add(out)
            self.output = out
            self.delegate = d
        }
    }

    private final class ProbeDelegate: NSObject, AVPlayerItemLegibleOutputPushDelegate {
        private let emittedCount = Mutex(0)
        func legibleOutput(_ output: AVPlayerItemLegibleOutput,
                           didOutputAttributedStrings strings: [NSAttributedString],
                           nativeSampleBuffers nativeSamples: [Any],
                           forItemTime itemTime: CMTime) {
            let text = strings.map(\.string).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let emitted = emittedCount.withLock { $0 += 1; return $0 }
            if emitted <= 10 || emitted % 25 == 0 {
                awdiag("AWSYSCAP EMIT #%d t=%.1f: %@", emitted, itemTime.seconds, String(text.prefix(60)))
            }
        }
    }
}

/// Harness door: AW_NET_DOWN=<from>,<to>, seconds after launch with no network
/// (a real box reached over Wi-Fi cannot have its Wi-Fi switched off and answer).
enum NetDoor {
    #if DEBUG
    private static let down: ClosedRange<Double>? = {
        let p = (ProcessInfo.processInfo.environment["AW_NET_DOWN"] ?? "").split(separator: ",").compactMap { Double($0) }
        return p.count == 2 && p[0] < p[1] ? p[0]...p[1] : nil
    }()
    private static let launched = Date()
    static var isClosed: Bool { down?.contains(Date().timeIntervalSince(launched)) ?? false }
    #else
    static var isClosed: Bool { false }
    #endif
}
