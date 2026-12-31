import CloudKit
import Observation
import SwiftData

// #11 (Decision 022): cross-device sync of Favorites, Playlists, and Watch
// Progress via the CloudKit PRIVATE database (keyed to the user's iCloud
// account; Sign in with Apple provides the in-app opt-in).
//
// DESIGN (rewritten 2026-06-11): four FIXED-ID records of one type ("AWSync"),
// fetched directly by record ID and merged client-side — NO CKQuery anywhere.
// The previous per-item-record design pulled with
// `CKQuery(predicate: NSPredicate(value: true))`, which requires a QUERYABLE
// INDEX on `recordName` that CloudKit never creates by itself (not even in the
// Development environment). Every pull failed with "recordName is not marked
// queryable", the silent `catch` hid it, and cross-device sync NEVER worked —
// pushes succeeded, pulls returned nothing (owner report 2026-06-11). Fetching
// by record ID needs no schema indexes at all, and a single record type means
// a single one-click schema deploy to Production.
//
// Merge semantics (unchanged from #11b):
//  - Tombstones first: per-key newest deletedAt wins; an item NEWER than its
//    tombstone was re-added and clears it; otherwise the item dies everywhere.
//  - Favorites: union (tombstone-aware).
//  - Playlists: last-writer-wins by modifiedAt (so removals propagate).
//  - WatchProgress: last-writer-wins by lastWatchedAt.
// Writes use .allKeys over the just-fetched record; if two devices race, each
// still holds its local truth and the union/LWW merge re-converges on the
// loser's next cycle (60 s timer / foreground).
//
// OBSERVABILITY: lastSyncAt / lastError are @Observable and surfaced in
// Settings on both platforms — a failing sync must never be invisible again.
//
// GATED by `CloudSync.entitlementConfigured`; no-ops without it or an available
// iCloud account. See docs/runbooks/cloudkit-setup.md — note the ONE-TIME owner
// step: deploy the schema to Production (TestFlight/App Store builds talk to
// the Production environment, which never auto-creates record types).
enum CloudSync {
    #if SHOTS
    static let entitlementConfigured = false   // the capture build never syncs
    #else
    static let entitlementConfigured = true
    #endif
    static let containerID = "iCloud.app.archivewatch.tvos"
}

@MainActor
@Observable
final class CloudKitSyncService {
    static let shared = CloudKitSyncService()
    private init() {}

    private(set) var lastSyncAt: Date?
    private(set) var lastError: String?

    private var isSyncing = false
    /// True while Delete Account purges the cloud copy: no sync may start, and
    /// one already running may not push the data back up.
    private var isPurging = false
    private var purgeEpoch = 0
    /// Attempts per sync call, including the first.
    private static let maxSyncAttempts = 3

    private static let recordType = "AWSync"
    private enum Blob: String, CaseIterable {
        case tombstones, favorites, playlists, progress, channels, channelOrder
        var recordID: CKRecord.ID { CKRecord.ID(recordName: rawValue) }
    }

    private struct AccountUnavailable: LocalizedError {
        var errorDescription: String? { "iCloud account unavailable on this device." }
    }

    private var database: CKDatabase? {
        guard CloudSync.entitlementConfigured else { return nil }
        return CKContainer(identifier: CloudSync.containerID).privateCloudDatabase
    }

    // MARK: - Blob payloads

    private struct FavoriteEntry: Codable { var archiveID: String; var addedAt: Date }
    private struct PlaylistEntry: Codable {
        var id: String; var name: String; var archiveIDs: [String]
        var createdAt: Date; var modifiedAt: Date
        // "My Order" among the viewer's lists (2026-10-27). Optional so
        // payloads from older builds and the web decode unchanged.
        var sortIndex: Int? = nil
    }
    private struct ProgressEntry: Codable {
        var archiveID: String; var positionSeconds: Double; var durationSeconds: Double
        var lastWatchedAt: Date; var seriesID: String?; var episodeTitle: String?
        // Watch-history fields (2026-08-15). Optional so payloads written by
        // older builds decode unchanged — and vice versa.
        var firstWatchedAt: Date?; var playCount: Int?
        var everCompleted: Bool?; var completedAt: Date?
    }
    private struct TombstoneEntry: Codable { var key: String; var deletedAt: Date }
    private struct ChannelEntry: Codable {
        var id: String; var name: String
        var genre: String?; var contentType: String?; var decade: Int?
        var createdAt: Date
        // A playlist channel (2026-11-21). Optional so older payloads decode.
        var playlistID: String? = nil
    }
    /// The viewer's channel order: one entry, newest `at` wins.
    private struct ChannelOrderEntry: Codable { var ids: [String]; var at: Date }

    // MARK: - Public API

    /// Best-effort two-way sync. Never throws to the caller — sync must never
    /// block the app. No-ops without the entitlement or an available iCloud
    /// account. Reentrancy-guarded so overlapping triggers (foreground + timer +
    /// post-edit) don't run concurrently.
    func sync(_ context: ModelContext) async {
        // Sync is the signed-in viewer's choice (Decision 022): nothing leaves
        // the device without a Sign in with Apple identity, whichever caller asks.
        guard AccountStore.hasStoredSignIn, !isPurging else { return }
        guard let database, !isSyncing else { return }
        #if DEBUG
        if PlaylistTestDoor.offline { return }
        #endif
        isSyncing = true
        defer { isSyncing = false }
        let epoch = purgeEpoch
        // Retry transient failures here rather than dropping them. Previously a
        // single network blip set lastError and returned, leaving the user
        // unsynced until the next 60s tick or foreground event — and if the
        // periodic loop wasn't running (the frozen-scenePhase bug), the
        // foreground attempt was the ONLY one. A dropped sync is exactly the
        // "account doesn't sync" symptom.
        var attempt = 0
        while true {
            do {
                try await performSync(context, database: database, epoch: epoch)
                lastSyncAt = Date()
                lastError = nil
                return
            } catch {
                attempt += 1
                guard attempt < Self.maxSyncAttempts,
                      let delay = Self.retryDelay(for: error, attempt: attempt) else {
                    lastError = Self.describe(error)
                    return
                }
                // Surface the in-progress state; a successful retry clears it.
                lastError = Self.describe(error)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    /// How long to wait before retrying, or nil when the error is permanent
    /// (not signed in, quota, permission) and retrying can't help.
    private static func retryDelay(for error: Error, attempt: Int) -> TimeInterval? {
        let backoff = min(pow(2.0, Double(attempt)), 8)      // 2s, 4s, 8s
        if error is AccountUnavailable || error is SyncPayload.Unreadable { return nil }
        guard let ck = error as? CKError else { return backoff }
        if let after = ck.retryAfterSeconds { return max(after, backoff) }
        switch ck.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable,
             .requestRateLimited, .zoneBusy, .internalError:
            return backoff
        default:
            return nil                                       // permanent
        }
    }

    private func performSync(_ context: ModelContext, database: CKDatabase,
                             epoch: Int) async throws {
        do {
            let status = try await CKContainer(identifier: CloudSync.containerID).accountStatus()
            guard status == .available else { throw AccountUnavailable() }
            var records: [Blob: CKRecord] = [:]
            for blob in Blob.allCases {
                records[blob] = try await fetchOrNew(database, blob)
            }
            // Read every record before changing anything: an unreadable one
            // stops the sync with both copies as they were.
            let cloudTombs: (entries: [TombstoneEntry], unread: [Any]) = try decode(records[.tombstones]!)
            let cloudFavs: (entries: [FavoriteEntry], unread: [Any]) = try decode(records[.favorites]!)
            let cloudLists: (entries: [PlaylistEntry], unread: [Any]) = try decode(records[.playlists]!)
            let cloudProgress: (entries: [ProgressEntry], unread: [Any]) = try decode(records[.progress]!)
            let cloudChannels: (entries: [ChannelEntry], unread: [Any]) = try decode(records[.channels]!)
            let cloudOrder: (entries: [ChannelOrderEntry], unread: [Any]) = try decode(records[.channelOrder]!)
            // 1. Tombstones: merge cloud+local, apply to local data, learn
            //    which were cleared by a newer re-add.
            var tombs = mergedTombstones(context, cloudTombs.entries)
            tombs = applyTombstones(context, tombs)
            // 2. Data merges (tombstone-aware), updating local SwiftData.
            let favs = mergeFavorites(context, cloudFavs.entries, tombs)
            let lists = mergePlaylists(context, cloudLists.entries, tombs)
            let progress = mergeProgress(context, cloudProgress.entries, tombs)
            let channels = mergeChannels(context, cloudChannels.entries, tombs)
            let order = mergeChannelOrder(context, cloudOrder.entries)
            try context.save()
            // A purge or a sign-out that landed while this sync was fetching
            // must not be undone by pushing the merged copy back.
            guard epoch == purgeEpoch, AccountStore.hasStoredSignIn else { return }
            // 3. Push the merged truth back.
            try await save(database, records[.tombstones]!,
                           SyncPayload.encode(tombs, keeping: cloudTombs.unread))
            try await save(database, records[.favorites]!,
                           SyncPayload.encode(favs, keeping: cloudFavs.unread))
            try await save(database, records[.playlists]!,
                           SyncPayload.encode(lists, keeping: cloudLists.unread))
            try await save(database, records[.progress]!,
                           SyncPayload.encode(progress, keeping: cloudProgress.unread))
            try await save(database, records[.channels]!,
                           SyncPayload.encode(channels, keeping: cloudChannels.unread))
            try await save(database, records[.channelOrder]!,
                           SyncPayload.encode(order, keeping: cloudOrder.unread))
        } catch {
            throw error          // the retry loop in sync() decides what's transient
        }
    }

    /// Account deletion (App Review 5.1.1(v)): purge this user's sync records
    /// from the CloudKit private database. True only when nothing is left there
    /// (or CloudKit isn't configured); the caller signs out only then, and
    /// shows `lastError` otherwise.
    func deleteAllCloudData() async -> Bool {
        guard let database else { return true }
        isPurging = true
        purgeEpoch += 1
        defer { isPurging = false }
        SyncNudge.cancelPending()
        // Let a sync already in flight finish (its push is refused by the epoch
        // check) before the records are deleted, so nothing lands after them.
        for _ in 0..<300 where isSyncing {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        do {
            let status = try await CKContainer(identifier: CloudSync.containerID).accountStatus()
            guard status == .available else { throw AccountUnavailable() }
            // The call returns even when a record was refused: each result says.
            let (_, deleted) = try await database.modifyRecords(
                saving: [], deleting: Blob.allCases.map(\.recordID))
            for result in deleted.values {
                do { try result.get() } catch let e as CKError where e.code == .unknownItem { }
            }
            // Legacy per-item records from the pre-rewrite design (only ever
            // reachable by query, which needs an index that may not exist) —
            // best-effort, never blocks the deletion completing.
            for type in ["Favorite", "Playlist", "WatchProgress", "Tombstone"] {
                if let (matches, _) = try? await database.records(
                    matching: CKQuery(recordType: type, predicate: NSPredicate(value: true))) {
                    let ids = matches.compactMap { try? $0.1.get() }.map(\.recordID)
                    if !ids.isEmpty {
                        _ = try? await database.modifyRecords(saving: [], deleting: ids)
                    }
                }
            }
            return true
        } catch {
            lastError = Self.describe(error)
            return false
        }
    }

    // MARK: - Record plumbing

    private func fetchOrNew(_ db: CKDatabase, _ blob: Blob) async throws -> CKRecord {
        do {
            return try await db.record(for: blob.recordID)
        } catch let e as CKError where e.code == .unknownItem {
            return CKRecord(recordType: Self.recordType, recordID: blob.recordID)
        }
    }

    private func decode<T: Decodable>(_ record: CKRecord) throws -> (entries: [T], unread: [Any]) {
        try SyncPayload.decode(record["payload"] as? Data)
    }

    private func save(_ db: CKDatabase, _ record: CKRecord, _ payload: Data) async throws {
        record["payload"] = payload as CKRecordValue
        record["modifiedAt"] = Date() as CKRecordValue
        let (saved, _) = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        // A record refused (a full iCloud, say) is in the results, not thrown.
        for result in saved.values { _ = try result.get() }
    }

    // MARK: - Merges

    private func mergedTombstones(_ ctx: ModelContext,
                                  _ cloud: [TombstoneEntry]) -> [TombstoneEntry] {
        var byKey: [String: Date] = [:]
        for t in cloud { byKey[t.key] = max(byKey[t.key] ?? .distantPast, t.deletedAt) }
        for t in (try? ctx.fetch(FetchDescriptor<Tombstone>())) ?? [] {
            byKey[t.key] = max(byKey[t.key] ?? .distantPast, t.deletedAt)
        }
        return byKey.map { TombstoneEntry(key: $0.key, deletedAt: $0.value) }
    }

    /// Apply tombstones to local SwiftData: delete items at-or-before their
    /// tombstone; an item NEWER than its tombstone was re-added, so the
    /// tombstone is dropped. Returns the surviving tombstone set, and mirrors
    /// it into local SwiftData so future local merges see the same truth.
    private func applyTombstones(_ ctx: ModelContext,
                                 _ tombs: [TombstoneEntry]) -> [TombstoneEntry] {
        let favs = dict((try? ctx.fetch(FetchDescriptor<Favorite>())) ?? [], \.archiveID)
        let lists = dict((try? ctx.fetch(FetchDescriptor<Playlist>())) ?? [], \.id)
        let progress = dict((try? ctx.fetch(FetchDescriptor<WatchProgress>())) ?? [], \.archiveID)
        let channels = dict((try? ctx.fetch(FetchDescriptor<UserChannel>())) ?? [], \.id)

        var surviving: [TombstoneEntry] = []
        for t in tombs {
            let parts = t.key.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let id = parts[1]
            var itemTime: Date?
            var deleteLocal: (() -> Void)?
            switch parts[0] {
            case "fav":
                itemTime = favs[id]?.addedAt
                deleteLocal = { favs[id].map { ctx.delete($0) } }
            case "pl":
                itemTime = lists[id]?.modifiedAt
                deleteLocal = { lists[id].map { ctx.delete($0) } }
            case "wp":
                itemTime = progress[id]?.lastWatchedAt
                deleteLocal = { progress[id].map { ctx.delete($0) } }
            case "ch":
                itemTime = channels[id]?.createdAt
                deleteLocal = { channels[id].map { ctx.delete($0) } }
            default:
                surviving.append(t)   // unknown kind — carry along
                continue
            }
            if let itemTime, itemTime > t.deletedAt {
                continue              // re-added after deletion -> tombstone dies
            }
            deleteLocal?()
            surviving.append(t)
        }
        // Mirror into local SwiftData (upsert surviving, drop cleared).
        let keep = Set(surviving.map(\.key))
        let local = (try? ctx.fetch(FetchDescriptor<Tombstone>())) ?? []
        for t in local where !keep.contains(t.key) { ctx.delete(t) }
        var localByKey = dict(local.filter { keep.contains($0.key) }, \.key)
        for t in surviving {
            if let existing = localByKey[t.key] {
                if t.deletedAt > existing.deletedAt { existing.deletedAt = t.deletedAt }
            } else {
                let m = Tombstone(key: t.key, deletedAt: t.deletedAt)
                ctx.insert(m); localByKey[t.key] = m
            }
        }
        return surviving
    }

    private func mergeFavorites(_ ctx: ModelContext, _ cloud: [FavoriteEntry],
                                _ tombs: [TombstoneEntry]) -> [FavoriteEntry] {
        let tombByKey = dictValues(tombs)
        var merged: [String: Date] = [:]
        for f in (try? ctx.fetch(FetchDescriptor<Favorite>())) ?? [] {
            merged[f.archiveID] = f.addedAt
        }
        for e in cloud {
            if let dead = tombByKey["fav:\(e.archiveID)"], dead >= e.addedAt { continue }
            if merged[e.archiveID] == nil {
                let f = Favorite(archiveID: e.archiveID)
                f.addedAt = e.addedAt
                ctx.insert(f)
                merged[e.archiveID] = e.addedAt
            } else {
                merged[e.archiveID] = max(merged[e.archiveID]!, e.addedAt)
            }
        }
        return merged.map { FavoriteEntry(archiveID: $0.key, addedAt: $0.value) }
    }

    private func mergePlaylists(_ ctx: ModelContext, _ cloud: [PlaylistEntry],
                                _ tombs: [TombstoneEntry]) -> [PlaylistEntry] {
        let tombByKey = dictValues(tombs)
        let local = dict((try? ctx.fetch(FetchDescriptor<Playlist>())) ?? [], \.id)
        var merged: [String: PlaylistEntry] = [:]
        for p in local.values {
            merged[p.id] = PlaylistEntry(id: p.id, name: p.name, archiveIDs: p.archiveIDs,
                                         createdAt: p.createdAt, modifiedAt: p.modifiedAt,
                                         sortIndex: p.sortIndex)
        }
        for e in cloud {
            if let dead = tombByKey["pl:\(e.id)"], dead >= e.modifiedAt { continue }
            if let existing = local[e.id] {
                if e.modifiedAt > existing.modifiedAt {   // recency wins -> removals propagate
                    existing.name = e.name
                    existing.archiveIDs = e.archiveIDs
                    existing.sortIndex = e.sortIndex
                    existing.modifiedAt = e.modifiedAt
                    merged[e.id] = e
                }
            } else {
                // Its own creation date, not this device's pull time: "newest"
                // meant "newest to arrive here" on every synced device.
                let p = Playlist(id: e.id, name: e.name, archiveIDs: e.archiveIDs,
                                 createdAt: e.createdAt)
                p.sortIndex = e.sortIndex
                p.modifiedAt = e.modifiedAt
                ctx.insert(p)
                merged[e.id] = e
            }
        }
        return Array(merged.values)
    }

    private func mergeProgress(_ ctx: ModelContext, _ cloud: [ProgressEntry],
                               _ tombs: [TombstoneEntry]) -> [ProgressEntry] {
        let tombByKey = dictValues(tombs)
        let local = dict((try? ctx.fetch(FetchDescriptor<WatchProgress>())) ?? [], \.archiveID)
        var merged: [String: ProgressEntry] = [:]
        for w in local.values {
            merged[w.archiveID] = ProgressEntry(
                archiveID: w.archiveID, positionSeconds: w.positionSeconds,
                durationSeconds: w.durationSeconds, lastWatchedAt: w.lastWatchedAt,
                seriesID: w.seriesID, episodeTitle: w.episodeTitle,
                firstWatchedAt: w.firstWatchedAt, playCount: w.playCount,
                everCompleted: w.everCompleted, completedAt: w.completedAt)
        }
        for e in cloud {
            if let dead = tombByKey["wp:\(e.archiveID)"], dead >= e.lastWatchedAt { continue }
            if let existing = local[e.archiveID] {
                let mineAt = existing.lastWatchedAt
                if e.lastWatchedAt > existing.lastWatchedAt {
                    existing.positionSeconds = e.positionSeconds
                    if e.durationSeconds > 0 { existing.durationSeconds = e.durationSeconds }
                    existing.lastWatchedAt = e.lastWatchedAt
                }
                // HISTORY is a union: earliest first-watch, highest play
                // count. Completed follows the newer record, so an un-mark
                // made anywhere stays (`SyncPayload.mergedEverDone`).
                if let cf = e.firstWatchedAt {
                    existing.firstWatchedAt = existing.firstWatchedAt.map { min($0, cf) } ?? cf
                }
                if let cp = e.playCount {
                    existing.playCount = max(existing.playCount ?? 0, cp)
                }
                let done = SyncPayload.mergedEverDone(
                    mine: existing.everCompleted, mineAt: mineAt,
                    cloud: e.everCompleted, cloudAt: e.lastWatchedAt)
                if done != existing.everCompleted {
                    existing.everCompleted = done
                    existing.completedAt = done == true ? (e.completedAt ?? existing.completedAt) : nil
                }
                merged[e.archiveID] = ProgressEntry(
                    archiveID: existing.archiveID, positionSeconds: existing.positionSeconds,
                    durationSeconds: existing.durationSeconds, lastWatchedAt: existing.lastWatchedAt,
                    seriesID: existing.seriesID, episodeTitle: existing.episodeTitle,
                    firstWatchedAt: existing.firstWatchedAt, playCount: existing.playCount,
                    everCompleted: existing.everCompleted, completedAt: existing.completedAt)
            } else {
                let w = WatchProgress(archiveID: e.archiveID,
                                      positionSeconds: e.positionSeconds,
                                      durationSeconds: e.durationSeconds,
                                      seriesID: e.seriesID,
                                      episodeTitle: e.episodeTitle)
                w.lastWatchedAt = e.lastWatchedAt
                w.firstWatchedAt = e.firstWatchedAt
                w.playCount = e.playCount
                w.everCompleted = e.everCompleted
                w.completedAt = e.completedAt
                ctx.insert(w)
                merged[e.archiveID] = e
            }
        }
        return Array(merged.values)
    }

    private func mergeChannels(_ ctx: ModelContext, _ cloud: [ChannelEntry],
                               _ tombs: [TombstoneEntry]) -> [ChannelEntry] {
        let tombByKey = dictValues(tombs)
        let local = dict((try? ctx.fetch(FetchDescriptor<UserChannel>())) ?? [], \.id)
        var merged: [String: ChannelEntry] = [:]
        for c in local.values {
            merged[c.id] = ChannelEntry(id: c.id, name: c.name, genre: c.genre,
                                        contentType: c.contentType, decade: c.decade,
                                        createdAt: c.createdAt, playlistID: c.playlistID)
        }
        for e in cloud {
            if let dead = tombByKey["ch:\(e.id)"], dead >= e.createdAt { continue }
            if merged[e.id] == nil {
                let uc = UserChannel(id: e.id, name: e.name, genre: e.genre,
                                     contentType: e.contentType, decade: e.decade,
                                     playlistID: e.playlistID)
                uc.createdAt = e.createdAt
                ctx.insert(uc)
                merged[e.id] = e
            }
        }
        return Array(merged.values)
    }

    /// Newest arrangement wins, whichever side it is on.
    private func mergeChannelOrder(_ ctx: ModelContext, _ cloud: [ChannelOrderEntry]) -> [ChannelOrderEntry] {
        let local = ((try? ctx.fetch(FetchDescriptor<ChannelArrangement>())) ?? []).first
        let remote = cloud.max { $0.at < $1.at }
        if let remote, remote.at > (local?.modifiedAt ?? .distantPast) {
            if let local { local.ids = remote.ids; local.modifiedAt = remote.at }
            else { ctx.insert(ChannelArrangement(ids: remote.ids, modifiedAt: remote.at)) }
            return [remote]
        }
        if let local, local.modifiedAt > .distantPast { return [ChannelOrderEntry(ids: local.ids, at: local.modifiedAt)] }
        return []
    }

    // MARK: - Helpers

    private func dict<T, K: Hashable>(_ items: [T], _ key: KeyPath<T, K>) -> [K: T] {
        Dictionary(items.map { ($0[keyPath: key], $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func dictValues(_ tombs: [TombstoneEntry]) -> [String: Date] {
        Dictionary(tombs.map { ($0.key, $0.deletedAt) }, uniquingKeysWith: max)
    }

    /// Human-readable failure, with the two setup mistakes called out by name.
    private static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        switch ck.code {
        case .notAuthenticated:
            return "Not signed in to iCloud on this device."
        case .networkUnavailable, .networkFailure:
            return "Network unavailable — will retry."
        case .invalidArguments, .badContainer, .badDatabase:
            return "CloudKit schema/container problem — has the schema been "
                 + "deployed to Production? (\(ck.localizedDescription))"
        case .quotaExceeded:
            return "iCloud storage is full on this account."
        case .permissionFailure:
            return "CloudKit permission failure — check the iCloud capability."
        default:
            return ck.localizedDescription
        }
    }
}

// MARK: - Deletion helpers + live-sync nudge

@MainActor
enum SyncNudge {
    /// Record a deletion so it propagates (and survives a stale cloud copy), then
    /// kick a debounced sync. Call this INSTEAD of a bare modelContext.delete for
    /// synced models.
    static func recordDeletion(_ key: String, in ctx: ModelContext) {
        // Merge with any existing tombstone for this key (keep latest time).
        let all = (try? ctx.fetch(FetchDescriptor<Tombstone>())) ?? []
        if let existing = all.first(where: { $0.key == key }) {
            existing.deletedAt = Date()
        } else {
            ctx.insert(Tombstone(key: key))
        }
        try? ctx.save()
        nudge(ctx)
    }

    private static var pending: Task<Void, Never>?
    private static var lastPeriodic: Date = .distantPast
    private static let periodicInterval: TimeInterval = 60

    /// Debounced push/pull after a local edit (~2 s) so rapid edits coalesce.
    ///
    /// `periodic: true` is for writes a player makes every few seconds while a
    /// film plays: those sync at most once a minute. Call it with the default
    /// on pause, dismiss and advance, so the position other devices resume
    /// from is the one the viewer left.
    static func nudge(_ ctx: ModelContext, periodic: Bool = false) {
        guard CloudSync.entitlementConfigured, AccountStore.hasStoredSignIn else { return }
        if periodic {
            let now = Date()
            let recent = CloudKitSyncService.shared.lastSyncAt.map {
                now.timeIntervalSince($0) < periodicInterval
            } ?? false
            guard !recent, now.timeIntervalSince(lastPeriodic) >= periodicInterval else { return }
            lastPeriodic = now
        }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            await CloudKitSyncService.shared.sync(ctx)
        }
    }

    static func cancelPending() {
        pending?.cancel()
        pending = nil
    }
}
