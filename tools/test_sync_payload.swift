// The iCloud payload rules: a bad entry or a bad record must never erase what is
// in the cloud, and Mark as Not Watched must survive the next sync.
import Foundation

struct Entry: Codable { var archiveID: String; var addedAt: Date }

@main
struct SyncPayloadTest {
    static func main() throws {
        var failed = false
        func expect(_ ok: Bool, _ what: String) {
            print(ok ? "PASS" : "FAIL", what)
            if !ok { failed = true }
        }
        let payload = Data(#"[{"archiveID":"a","addedAt":10},{"archiveID":"b"},7]"#.utf8)
        let got: (entries: [Entry], unread: [Any]) = try SyncPayload.decode(payload)
        expect(got.entries.map(\.archiveID) == ["a"], "one bad entry does not empty the list")
        let back = try SyncPayload.encode(got.entries, keeping: got.unread)
        let list = try JSONSerialization.jsonObject(with: back) as? [Any]
        expect(list?.count == 3, "what could not be read is written back")

        var threw = false
        do { let _: (entries: [Entry], unread: [Any]) = try SyncPayload.decode(Data("{oops".utf8)) }
        catch { threw = true }
        expect(threw, "an unreadable record is an error, not an empty list")

        let old = Date(timeIntervalSince1970: 1), new = Date(timeIntervalSince1970: 2)
        expect(SyncPayload.mergedEverDone(mine: false, mineAt: new, cloud: true, cloudAt: old) == false,
               "a newer un-mark stays")
        expect(SyncPayload.mergedEverDone(mine: false, mineAt: old, cloud: true, cloudAt: new) == true,
               "a newer mark arrives")
        expect(SyncPayload.mergedEverDone(mine: nil, mineAt: new, cloud: true, cloudAt: old) == true,
               "a record without the flag only adds")
        exit(failed ? 1 : 0)
    }
}
