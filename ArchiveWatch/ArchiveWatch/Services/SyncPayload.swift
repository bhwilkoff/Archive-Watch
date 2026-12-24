import Foundation

/// The pure rules of a sync record's JSON payload, apart from CloudKit so
/// `tools/test_sync_payload.swift` can run them.
enum SyncPayload {
    /// The record holds bytes that are not a JSON list. Nothing may be written over it.
    struct Unreadable: LocalizedError {
        var errorDescription: String? { "Some synced data could not be read, so nothing was changed in iCloud." }
    }

    /// Entry by entry: one bad entry neither empties the list nor is lost.
    /// `unread` is handed back to `encode` so it is written as it was found.
    static func decode<T: Decodable>(_ data: Data?) throws -> (entries: [T], unread: [Any]) {
        guard let data else { return ([], []) }
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { throw Unreadable() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var entries: [T] = [], unread: [Any] = []
        for item in list {
            if JSONSerialization.isValidJSONObject(item),
               let bytes = try? JSONSerialization.data(withJSONObject: item),
               let entry = try? decoder.decode(T.self, from: bytes) {
                entries.append(entry)
            } else {
                unread.append(item)
            }
        }
        return (entries, unread)
    }

    static func encode<T: Encodable>(_ entries: [T], keeping unread: [Any]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(entries)
        guard !unread.isEmpty else { return data }
        let list = (try JSONSerialization.jsonObject(with: data)) as? [Any] ?? []
        return try JSONSerialization.data(withJSONObject: list + unread)
    }

    /// The merged "ever completed" flag, Android's `mergedEverDone`: when both
    /// records carry it the newer one wins, so Mark as Not Watched stays. A
    /// record without the field only ever adds (Decision 078).
    static func mergedEverDone(mine: Bool?, mineAt: Date, cloud: Bool?, cloudAt: Date) -> Bool? {
        guard let mine else { return cloud }
        guard let cloud else { return mine }
        return cloudAt > mineAt ? cloud : mine
    }
}
