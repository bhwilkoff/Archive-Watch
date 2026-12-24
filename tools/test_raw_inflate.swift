// A full disk while the catalog unpacks must be an error the app can catch, not
// an exception that ends it, and must leave no half-written file.
import Foundation

@main
struct RawInflateTest {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inflate-\(getpid())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plain = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
        let src = dir.appendingPathComponent("a.zz"), dst = dir.appendingPathComponent("a")
        try ((plain as NSData).compressed(using: .zlib) as Data).write(to: src)
        var failed = false
        func expect(_ ok: Bool, _ what: String) {
            print(ok ? "PASS" : "FAIL", what)
            if !ok { failed = true }
        }
        try RawInflate.inflate(src: src, dst: dst)
        expect(try Data(contentsOf: dst) == plain, "unpacks what was packed")

        // A file-size limit fails the write the way a full disk does.
        signal(SIGXFSZ, SIG_IGN)
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        let before = limit
        limit.rlim_cur = 100_000
        setrlimit(RLIMIT_FSIZE, &limit)
        var threw = false
        do { try RawInflate.inflate(src: src, dst: dst) } catch { threw = true }
        var restore = before
        setrlimit(RLIMIT_FSIZE, &restore)
        expect(threw, "a write that fails is a Swift error")
        expect(!FileManager.default.fileExists(atPath: dst.path), "and leaves no file behind")
        exit(failed ? 1 : 0)
    }
}
