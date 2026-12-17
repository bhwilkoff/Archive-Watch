import Foundation
import Compression

// Downloads the prebuilt SQLite catalog DB and caches it for the app to query
// on disk (Decision 017/019, docs/architecture/catalog-delivery.md). The DB is
// hosted as a GitHub Release asset (off the Pages bandwidth budget; release
// CDN). First paint uses the bundled seed.sqlite; this fetches the full DB in
// the background and AppStore swaps it in.
//
// The asset is shipped raw-DEFLATE compressed (`catalog.sqlite.zz`, ~24 MB vs
// ~100 MB). GitHub Release assets are served as application/octet-stream with
// no Content-Encoding, so URLSession can't auto-decompress — we inflate on
// device with Apple's native Compression framework (hardware-accelerated, no
// third-party zlib), STREAMING file→file so peak memory stays ~64 KB rather
// than holding the 100 MB DB in RAM (Decision 017's whole point on a 3 GB
// Apple TV shared with 4K AVPlayer). Raw DEFLATE is the framework's native
// COMPRESSION_ZLIB input, so there's no fragile gzip-header parsing.

actor CatalogRefreshService {

    static let shared = CatalogRefreshService()

    /// Raw-DEFLATE prebuilt DB hosted as a GitHub Release asset. URLSession
    /// follows the redirect to the asset CDN automatically.
    private let dbURL = URL(string: "https://github.com/bhwilkoff/Archive-Watch/releases/download/catalog-db/catalog.sqlite.zz")!
    private static let dbETagKey = "catalogDBETag"
    private static let lastCheckedKey = "catalogDBLastCheckedAt"
    /// Filename of the catalog generation currently in use.
    private static let dbFilenameKey = "catalogDBFilename"
    /// A valid full DB is tens of MB; a far smaller inflate means corruption.
    private static let minValidBytes = 10_000_000
    /// How long a check stays fresh before a foreground resume re-checks.
    static let defaultStaleAfter: TimeInterval = 6 * 3600

    // tvOS only permits writes to Caches / tmp — never Application Support.
    private var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    /// Pre-generational path. Still read (so an existing install keeps working)
    /// and swept once nothing has it open.
    private var legacyDBURL: URL { cachesDirectory.appendingPathComponent("catalog.sqlite") }

    /// Each download lands in its OWN file rather than overwriting the live one.
    ///
    /// The previous swap did `removeItem(dbCacheURL)` + `moveItem(...)`, which
    /// unlinks a file the open `CatalogDB` handle is still reading — libsqlite3
    /// logs it outright: "BUG IN CLIENT OF libsqlite3.dylib: database integrity
    /// compromised by API violation: vnode unlinked while in use" (observed on
    /// the simulator, tick 15). It was survivable because the old handle is
    /// dropped moments later, but it is a genuine use-after-unlink — and the
    /// foreground refresh path added a SECOND swap, so it now happens routinely
    /// rather than once per launch. Writing a new generation instead means a
    /// file that anything might be reading is never mutated.
    private func newGenerationURL() -> URL {
        let stamp = Int(Date().timeIntervalSince1970)
        return cachesDirectory.appendingPathComponent("catalog-\(stamp).sqlite")
    }

    /// Throw away a cached catalog the reader could not get through, so the
    /// store's `reopenCatalog` downloads a whole one, and no later launch
    /// reopens the same broken file.
    ///
    /// `sqlite3_open` reads pages near the START of the file, and `init?`
    /// confirms the schema with one `meta` lookup — so a download torn further
    /// in OPENS CLEANLY and only fails on a real query. Without this, a bad
    /// copy is permanent: every launch reopens it, every launch fails the same
    /// way, and deleting the app does not help if the refetch tears too.
    ///
    /// Android learned this first (`queryRaw` recovers by discarding the
    /// download and its ETag); the Apple side never got the same treatment,
    /// and a tvOS crash report shows `sqlite3_step` faulting under
    /// `CatalogDB.browse` from `HomeView.rebuild()` on an Apple TV 4K (2nd
    /// generation) — a crash while Home draws its first shelves, which from
    /// the sofa is an app that blinks and does not open.
    ///
    /// The ETag MUST go with the file. Keeping it means the next request is
    /// answered 304 Not Modified and we keep the corruption forever.
    func discardCachedDatabase(reason: String) {
        let path = currentDatabasePath()
        UserDefaults.standard.removeObject(forKey: Self.dbETagKey)
        UserDefaults.standard.removeObject(forKey: Self.dbFilenameKey)
        if let path { try? FileManager.default.removeItem(atPath: path) }
        print("[AppStore] discarded cached catalog (\(reason))")
    }

    /// Every catalog file handed to the app in this process. Any of them may
    /// be the one a `CatalogDB` has open, so the sweep never deletes them.
    private var handedOut: Set<String> = []
    /// The newest file handed to the app: what it has open, as far as this
    /// service can know. A download made in the background (BackgroundRefresh)
    /// is not handed out, so the next foreground adopts it.
    private var lastHandedOut: String?

    private func record(_ path: String?) -> String? {
        if let path { handedOut.insert(path); lastHandedOut = path }
        return path
    }

    /// Path to the already-downloaded DB, if present — the path the app opens.
    func cachedDatabasePath() -> String? {
        record(currentDatabasePath())
    }

    private func currentDatabasePath() -> String? {
        if let name = UserDefaults.standard.string(forKey: Self.dbFilenameKey) {
            let url = cachesDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url.path }
        }
        // Pre-generational install: the legacy file IS the current DB.
        return FileManager.default.fileExists(atPath: legacyDBURL.path) ? legacyDBURL.path : nil
    }

    /// Delete every catalog generation except the one in use. Called at the
    /// START of a download, never during a swap: by then the previous
    /// generation's handle has long been released, whereas deleting mid-swap is
    /// exactly the use-after-unlink this scheme exists to avoid. Bounds the
    /// cache at ~2 DBs.
    private func sweepStaleDatabases() {
        let keep = UserDefaults.standard.string(forKey: Self.dbFilenameKey)
        // With no recorded generation, the LEGACY file is the one currently
        // open (a just-updated install reads it at launch) — deleting it here
        // would recreate the very use-after-unlink this scheme removes.
        let inUse = keep ?? legacyDBURL.lastPathComponent
        // ...and whatever this process opened, which a background download may
        // since have superseded without the app swapping yet.
        let open = Set(handedOut.map { ($0 as NSString).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cachesDirectory.path)) ?? []
        for name in files where name.hasPrefix("catalog") && name != inUse && !open.contains(name)
            && (name.hasSuffix(".sqlite") || name.hasSuffix(".inflating")) {
            try? FileManager.default.removeItem(at: cachesDirectory.appendingPathComponent(name))
        }
    }

    /// Set while a download is in flight. The launch path calls
    /// `downloadDatabase` unconditionally while the foreground path calls
    /// `refreshIfStale`, and on a FIRST launch both fire — nothing has been
    /// checked yet, so the resume path also sees "stale". Observed on the
    /// simulator: two generations written a second apart, i.e. the ~44 MB asset
    /// pulled twice on every fresh install. The actor serialises them, so a
    /// simple in-flight flag makes the second call a no-op.
    private var isDownloading = false

    /// True when the release hasn't been checked for a newer DB within `ttl`.
    func isStale(ttl: TimeInterval = defaultStaleAfter) -> Bool {
        let last = UserDefaults.standard.double(forKey: Self.lastCheckedKey)
        guard last > 0 else { return true }
        return Date().timeIntervalSince1970 - last >= ttl
    }

    /// Foreground/resume path. The launch path (`downloadDatabase`) only ever
    /// runs once per process, so an app resumed after days served the catalog
    /// from its last cold launch forever. This is the re-check: throttled by
    /// `ttl`, and it reports a path ONLY when the bytes actually changed, so
    /// callers bump `dbGeneration` (re-querying every view) exactly once per
    /// real update rather than on every foreground.
    func refreshIfStale(ttl: TimeInterval = defaultStaleAfter) async -> String? {
        guard !isDownloading else { return nil }
        // A newer DB already on disk (downloaded in the background) is adopted
        // now, whether or not the release is due another check.
        if let newest = currentDatabasePath(), let open = lastHandedOut, newest != open {
            return record(newest)
        }
        guard isStale(ttl: ttl) else { return nil }
        return await downloadDatabase(onlyIfChanged: true)
    }

    /// Download the compressed catalog DB to Caches and inflate it (ETag-
    /// conditional so an unchanged DB isn't re-fetched). Returns the local
    /// path, or the cached path on 304/failure. Validated by the caller
    /// opening it via CatalogDB.
    ///
    /// `onlyIfChanged` returns nil instead of the cached path when the release
    /// is unchanged or unreachable — the resume path uses it to distinguish
    /// "nothing new" from "here is a newer DB".
    ///
    /// `handOut: false` is for a download nobody opens (the background
    /// refresh): its file is adopted at the next foreground instead.
    func downloadDatabase(onlyIfChanged: Bool = false, handOut: Bool = true) async -> String? {
        let giving = handOut
        func give(_ path: String?) -> String? { giving ? record(path) : path }
        func unchanged() -> String? { onlyIfChanged ? nil : give(currentDatabasePath()) }
        isDownloading = true
        defer { isDownloading = false }
        // Safe point to reclaim superseded generations — nothing holds them now.
        sweepStaleDatabases()
        var request = URLRequest(url: dbURL)
        request.cachePolicy = .reloadRevalidatingCacheData
        if let etag = UserDefaults.standard.string(forKey: Self.dbETagKey),
           currentDatabasePath() != nil {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        do {
            let (tmp, response) = try await URLSession.shared.download(for: request)
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard let http = response as? HTTPURLResponse else { return unchanged() }
            // A check counts when it is finished: unchanged, or the file here and
            // unpacked. A server's error, or an app closed while unpacking, is tried
            // again at the next opening instead of hours later.
            func checked() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckedKey) }
            if http.statusCode == 304 { checked(); return unchanged() }
            guard http.statusCode == 200 else { return unchanged() }

            // Inflate to a sibling temp file, validate, then publish it as a NEW
            // generation — never overwrite the file a CatalogDB may have open.
            let destination = newGenerationURL()
            let staging = destination.appendingPathExtension("inflating")
            try? FileManager.default.removeItem(at: staging)
            let unpacked = Result { try Self.inflate(src: tmp, dst: staging) }
            checked()   // a damaged release too: not 44 MB again at every opening
            try unpacked.get()

            let attrs = try? FileManager.default.attributesOfItem(atPath: staging.path)
            let size = (attrs?[.size] as? Int) ?? 0
            guard size >= Self.minValidBytes else {
                try? FileManager.default.removeItem(at: staging)
                return unchanged()
            }
            try FileManager.default.moveItem(at: staging, to: destination)
            UserDefaults.standard.set(destination.lastPathComponent, forKey: Self.dbFilenameKey)
            if let etag = http.value(forHTTPHeaderField: "ETag") {
                UserDefaults.standard.set(etag, forKey: Self.dbETagKey)
            }
            return give(destination.path)
        } catch {
            return unchanged()
        }
    }

    // MARK: - Streaming raw-DEFLATE inflate (Apple Compression framework)

    /// Inflate a raw-DEFLATE file to `dst`, streaming in ~64 KB chunks so peak
    /// memory stays small. The Compression framework advances `src_ptr`/
    /// `src_size` through a STABLE source buffer as it consumes input; we only
    /// refill once a chunk is fully consumed. (Re-binding the source every
    /// iteration silently corrupts well-compressing data — verified against the
    /// real 96 MB DB: byte-identical + PRAGMA integrity_check ok.)
    static func inflate(src: URL, dst: URL) throws {
        let input = try FileHandle(forReadingFrom: src)
        FileManager.default.createFile(atPath: dst.path, contents: nil)
        let output = try FileHandle(forWritingTo: dst)
        defer { try? input.close(); try? output.close() }

        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: -1)!, dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: -1)!, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                == COMPRESSION_STATUS_OK else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defer { compression_stream_destroy(&stream) }

        let cap = 65_536
        let srcBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
        defer { srcBuf.deallocate(); dstBuf.deallocate() }

        stream.src_size = 0
        var atEOF = false
        var status = COMPRESSION_STATUS_OK
        repeat {
            if stream.src_size == 0 && !atEOF {
                let chunk = input.readData(ofLength: cap)
                if chunk.isEmpty {
                    atEOF = true
                } else {
                    chunk.copyBytes(to: srcBuf, count: chunk.count)
                    stream.src_ptr = UnsafePointer(srcBuf)
                    stream.src_size = chunk.count
                }
            }
            stream.dst_ptr = dstBuf
            stream.dst_size = cap
            status = compression_stream_process(&stream, atEOF ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            let produced = cap - stream.dst_size
            if produced > 0 { output.write(Data(bytes: dstBuf, count: produced)) }
            if status == COMPRESSION_STATUS_END { break }
            guard status == COMPRESSION_STATUS_OK else { throw CocoaError(.fileReadCorruptFile) }
        } while true
    }
}
