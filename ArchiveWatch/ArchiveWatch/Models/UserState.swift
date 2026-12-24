import Foundation
import SwiftData

// User state lives in SwiftData (Decision 009 — no accounts, no cloud).
// WatchProgress tracks resume positions; Favorite is a thumbs-up set.
// Both key on archiveID so they survive catalog refreshes.

@Model
final class WatchProgress {
    @Attribute(.unique) var archiveID: String
    var positionSeconds: Double
    var durationSeconds: Double
    var lastWatchedAt: Date
    // When the archiveID belongs to a TV episode, `seriesID` is set so
    // Continue Watching can surface the parent series card (episodes
    // don't appear in the main catalog by themselves). Nil for films.
    var seriesID: String?
    var episodeTitle: String?

    // WATCH HISTORY (owner, 2026-08-15: "a full record of every movie/video
    // you have ever watched"). All optional so existing stores migrate
    // lightweight and older sync payloads decode unchanged.
    /// When this title was FIRST watched on any device (min across devices).
    var firstWatchedAt: Date?
    /// Distinct viewing sessions (a new session = >6h since the last write;
    /// max across devices).
    var playCount: Int?
    /// Once true, always true — a rewatch resets positionSeconds but must
    /// never take away "you have watched this" (OR across devices).
    var everCompleted: Bool?
    var completedAt: Date?

    init(archiveID: String, positionSeconds: Double = 0, durationSeconds: Double = 0,
         seriesID: String? = nil, episodeTitle: String? = nil) {
        self.archiveID = archiveID
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.lastWatchedAt = Date()
        self.seriesID = seriesID
        self.episodeTitle = episodeTitle
    }

    /// 0–1. Zero when we don't know duration yet.
    var fraction: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(1, positionSeconds / durationSeconds)
    }

    /// Treat anything past 95% as finished — hide from Continue Watching.
    /// "49m left" / "1h 12m left" (or "12m watched" with no known length).
    /// One wording for Continue Watching on every Apple platform.
    var remainingLabel: String {
        if durationSeconds > 0 {
            let m = minutes(durationSeconds - positionSeconds)
            if m >= 60 { return "\(m / 60)h \(m % 60)m left" }
            return "\(m)m left"
        }
        return "\(minutes(positionSeconds))m watched"
    }

    /// Rounded up: a film with forty seconds to go read "0m left".
    private func minutes(_ seconds: Double) -> Int { max(1, Int((seconds / 60).rounded(.up))) }

    var isComplete: Bool {
        guard durationSeconds > 0 else { return false }
        return positionSeconds / durationSeconds >= 0.95
    }

    /// "Have I watched this?" — durable across rewatches. The Watched shelf
    /// and per-title badges read THIS, not isComplete: before everCompleted
    /// existed, resuming a finished film from the start silently erased its
    /// watched status everywhere.
    var isWatched: Bool { everCompleted == true || isComplete }

    /// THE one write path for playback progress + watch history, shared by
    /// every platform's player (tvOS DetailView, iOS PlayerView, macOS
    /// PlayerWindow). History semantics live here once: first-watch date,
    /// session counting (>6h gap = new session), and the durable
    /// everCompleted flag. `historyOnly` records THAT a title was watched
    /// (channel tune-ins) without touching the resume position, so Continue
    /// Watching never sees channel programs — the invariant that predates
    /// this history work.
    @MainActor
    static func record(in ctx: ModelContext, archiveID: String,
                       position: Double, duration: Double?,
                       historyOnly: Bool = false,
                       seriesID: String? = nil, episodeTitle: String? = nil) {
        guard position.isFinite, position > 0 else { return }
        // For `historyOnly`, `position` is the seconds WATCHED, not the
        // playhead: a channel joins its program minutes in.
        if historyOnly, position < 60 { return }   // a channel-surf is not "watched"
        let descriptor = FetchDescriptor<WatchProgress>(
            predicate: #Predicate<WatchProgress> { $0.archiveID == archiveID })
        let now = Date()
        do {
            if let w = try ctx.fetch(descriptor).first {
                if now.timeIntervalSince(w.lastWatchedAt) > 6 * 3600 {
                    w.playCount = (w.playCount ?? 1) + 1
                }
                if w.firstWatchedAt == nil {
                    w.firstWatchedAt = min(w.lastWatchedAt, now)
                }
                if !historyOnly {
                    w.positionSeconds = position
                    if let d = duration, d.isFinite, d > 0 { w.durationSeconds = d }
                    if w.isComplete, w.everCompleted != true {
                        w.everCompleted = true
                        w.completedAt = now
                    }
                }
                if let seriesID { w.seriesID = seriesID }
                if let episodeTitle { w.episodeTitle = episodeTitle }
                w.lastWatchedAt = now
            } else {
                let w = WatchProgress(
                    archiveID: archiveID,
                    positionSeconds: historyOnly ? 0 : position,
                    durationSeconds: historyOnly ? 0
                        : ((duration?.isFinite == true) ? (duration ?? 0) : 0),
                    seriesID: seriesID, episodeTitle: episodeTitle)
                w.firstWatchedAt = now
                w.playCount = 1
                if w.isComplete { w.everCompleted = true; w.completedAt = now }
                ctx.insert(w)
            }
            try ctx.save()
        } catch {
            // Progress persistence must never take down playback.
        }
    }

    /// Put a title into the watch history NOW, by the viewer's own choice.
    ///
    /// The automatic history write for an ephemeral lineup waits 60 seconds so
    /// a channel-surf is not "watched"; this is the viewer saying "keep this"
    /// from a Party Play wall, which needs no such gate. Position and duration
    /// are untouched, so Continue Watching never sees it (same rule as
    /// `historyOnly`), and an existing record simply gets today's date.
    static func remember(in ctx: ModelContext, archiveID: String) {
        let descriptor = FetchDescriptor<WatchProgress>(
            predicate: #Predicate<WatchProgress> { $0.archiveID == archiveID })
        let now = Date()
        do {
            if let w = try ctx.fetch(descriptor).first {
                if now.timeIntervalSince(w.lastWatchedAt) > 6 * 3600 {
                    w.playCount = (w.playCount ?? 1) + 1
                }
                if w.firstWatchedAt == nil { w.firstWatchedAt = min(w.lastWatchedAt, now) }
                w.lastWatchedAt = now
            } else {
                let w = WatchProgress(archiveID: archiveID, positionSeconds: 0, durationSeconds: 0)
                w.firstWatchedAt = now
                w.playCount = 1
                ctx.insert(w)
            }
            try ctx.save()
        } catch {
            // A history write must never take down playback.
        }
    }

    /// Mark a title watched, or un-mark it, by the viewer's own choice.
    ///
    /// Playback infers completion, but inference is not always right — a film
    /// abandoned at 92% reads as finished, and one seen elsewhere never
    /// registers at all. Since "watched" is now shown as a badge rather than a
    /// separate list (owner, 2026-08-17), the viewer needs a way to correct it,
    /// so this is the same durable `everCompleted` flag the sync carries, the
    /// newer record winning — never a second source of truth.
    /// The durable watched state for one title (everCompleted OR >=95%).
    static func isWatched(archiveID: String, in ctx: ModelContext) -> Bool {
        let d = FetchDescriptor<WatchProgress>(
            predicate: #Predicate<WatchProgress> { $0.archiveID == archiveID })
        guard let r = try? ctx.fetch(d).first else { return false }
        return (r.everCompleted ?? false) || r.isComplete
    }

    /// Seconds still to watch, or nil when there is nothing to resume — the
    /// number behind a "Resume · 34 min" label. Shared so every platform
    /// answers the question the same way (tvOS computed it inline first).
    static func remainingSeconds(archiveID: String, in ctx: ModelContext) -> Int? {
        let d = FetchDescriptor<WatchProgress>(
            predicate: #Predicate<WatchProgress> { $0.archiveID == archiveID })
        guard let r = try? ctx.fetch(d).first,
              !r.isComplete, r.positionSeconds > 10, r.durationSeconds > 0
        else { return nil }
        return max(0, Int(r.durationSeconds - r.positionSeconds))
    }

    @discardableResult
    static func setWatched(_ watched: Bool, in ctx: ModelContext,
                           archiveID: String) -> Bool {
        let descriptor = FetchDescriptor<WatchProgress>(
            predicate: #Predicate<WatchProgress> { $0.archiveID == archiveID })
        do {
            let now = Date()
            let record = try ctx.fetch(descriptor).first ?? {
                let w = WatchProgress(archiveID: archiveID,
                                      positionSeconds: 0, durationSeconds: 0)
                w.firstWatchedAt = now
                w.playCount = 1
                ctx.insert(w)
                return w
            }()
            record.everCompleted = watched
            record.completedAt = watched ? (record.completedAt ?? now) : nil
            // Un-marking must also clear a position that would otherwise put the
            // title straight back into Continue Watching at 99%.
            if !watched, record.isComplete { record.positionSeconds = 0 }
            record.lastWatchedAt = now
            try ctx.save()
            return true
        } catch {
            return false
        }
    }
}

@Model
final class Favorite {
    @Attribute(.unique) var archiveID: String
    var addedAt: Date

    init(archiveID: String) {
        self.archiveID = archiveID
        self.addedAt = Date()
    }
}

// #12: a user-created playlist / custom collection. Ordered archiveIDs kept on
// the model (small lists); resolved to Catalog.Items at display time. CloudKit
// mirror lands with #11 (Decision 022).
@Model
final class Playlist {
    @Attribute(.unique) var id: String
    var name: String
    var archiveIDs: [String]
    var createdAt: Date
    // #11b: last local edit time. CloudKit sync merges playlists by RECENCY
    // (last-writer-wins) so a removal propagates — the old count-based merge
    // could never shrink a list. Defaulted for lightweight migration of stores
    // created before this field existed.
    var modifiedAt: Date = Date.distantPast
    /// The viewer's own place for this list among their lists ("My Order"),
    /// ascending. Optional for lightweight migration; a list with none (one
    /// made since the last arrangement, or before this field) sorts FIRST,
    /// newest first, so a new list appears where it is looked for. Synced with
    /// the list (owner, 2026-10-27: "please implement full manual ordering for
    /// playlists").
    var sortIndex: Int? = nil

    init(id: String = UUID().uuidString, name: String, archiveIDs: [String] = [],
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.archiveIDs = archiveIDs
        self.createdAt = createdAt
        self.modifiedAt = Date()
    }

    func contains(_ archiveID: String) -> Bool { archiveIDs.contains(archiveID) }

    /// Stamp an edit so sync treats this device's copy as the newest.
    func touch() { modifiedAt = Date() }

    /// The viewer's lists in "My Order" — the one rule every platform uses.
    static func inMyOrder(_ lists: [Playlist]) -> [Playlist] {
        lists.sorted { a, b in
            switch (a.sortIndex, b.sortIndex) {
            case let (x?, y?): return x != y ? x < y : a.createdAt > b.createdAt
            case (nil, _?): return true
            case (_?, nil): return false
            case (nil, nil): return a.createdAt > b.createdAt
            }
        }
    }

    /// Give `lists`, already in the order the viewer arranged, their places.
    /// Only a list whose place changed is stamped, so sync carries the move
    /// without rewriting every list.
    static func arrange(_ lists: [Playlist]) {
        for (i, p) in lists.enumerated() where p.sortIndex != i {
            p.sortIndex = i
            p.touch()
        }
    }
}

/// How a playlist's films, or the list of playlists, is shown. "My Order" is
/// the viewer's own arrangement (a viewer, 2026-10-25: "Popular sorting by us
/// users is our own rearrangement of the items being respected").
enum PlaylistSort: String, CaseIterable, Identifiable {
    case myOrder, alphabetical, reverseAlphabetical, newest, oldest
    var id: String { rawValue }
    var label: String {
        switch self {
        case .myOrder:             "My Order"
        case .alphabetical:        "A–Z"
        case .reverseAlphabetical: "Z–A"
        case .newest:              "Newest"
        case .oldest:              "Oldest"
        }
    }

    /// Remembered on this device: one choice for the list of playlists, and
    /// one per playlist for its films (iOS-DESIGN §9.5 key names, shared by
    /// every Apple platform).
    static func remembered(_ key: String) -> PlaylistSort {
        UserDefaults.standard.string(forKey: key).flatMap(PlaylistSort.init(rawValue:)) ?? .myOrder
    }
    func remember(_ key: String) { UserDefaults.standard.set(rawValue, forKey: key) }
    static let listKey = "playlistSort.lists"
    static func contentsKey(_ playlistID: String) -> String { "playlistSort.\(playlistID)" }
}

// #11b (Decision 022): a record that a synced item was DELETED, with when. Local
// SwiftData drops a deleted row entirely, so without this a deletion can't beat a
// stale cloud copy on pull — the item would resurrect. Tombstones are pushed to
// CloudKit so every device learns of the deletion; last-writer-wins by timestamp
// (a re-add newer than the tombstone clears it). Keyed "fav:<id>" / "pl:<id>" /
// "wp:<id>" / "ch:<id>".
@Model
final class Tombstone {
    @Attribute(.unique) var key: String
    var deletedAt: Date

    init(key: String, deletedAt: Date = Date()) {
        self.key = key
        self.deletedAt = deletedAt
    }
}

// #1b: a user-created 24-hour channel — a saved full-DB filter (any combination
// of genre / content type / decade) realized as a continuous lineup via the same
// engine as the preset channels. Syncs with #11 once enabled.
@Model
final class UserChannel {
    @Attribute(.unique) var id: String
    var name: String
    var genre: String?
    var contentType: String?
    var decade: Int?
    /// A channel that plays one of the viewer's playlists, in its order
    /// (2026-11-21). Set at creation; when present the filters are unused.
    /// Optional for lightweight migration, and every sync writer carries it.
    var playlistID: String?
    var createdAt: Date

    init(id: String = UUID().uuidString, name: String,
         genre: String? = nil, contentType: String? = nil, decade: Int? = nil,
         playlistID: String? = nil) {
        self.id = id
        self.name = name
        self.genre = genre
        self.contentType = contentType
        self.decade = decade
        self.playlistID = playlistID
        self.createdAt = Date()
    }
}

/// The viewer's own order of every channel, preset and their own, as guide ids
/// ("drama", "user-<id>"). One row. Synced as its own record, newest wins
/// (`at`), so a device that knows nothing of it cannot erase it. A channel the
/// order does not name follows in the default order (a viewer, 2026-11-17:
/// "People will want their favorite channels grouped nearby").
@Model
final class ChannelArrangement {
    @Attribute(.unique) var key: String = "order"
    var ids: [String] = []
    var modifiedAt: Date = Date.distantPast

    init(ids: [String], modifiedAt: Date = Date()) {
        self.ids = ids
        self.modifiedAt = modifiedAt
    }
}

/// Handoff's activity type for "this film's page" — declared in every app's
/// NSUserActivityTypes. One name, where it was a literal in four places.
enum ArchiveHandoff {
    static let viewing = "com.bhwilkoff.archivewatch.viewing"
}

extension ChannelArrangement {
    /// The stored order, or empty when the viewer has never arranged.
    static func ids(in ctx: ModelContext) -> [String] {
        ((try? ctx.fetch(FetchDescriptor<ChannelArrangement>())) ?? []).first?.ids ?? []
    }

    /// Stores the guide's full order as the viewer left it, and pushes it.
    @MainActor
    static func save(_ ids: [String], in ctx: ModelContext) {
        let rows = (try? ctx.fetch(FetchDescriptor<ChannelArrangement>())) ?? []
        if let row = rows.first { row.ids = ids; row.modifiedAt = Date() }
        else { ctx.insert(ChannelArrangement(ids: ids)) }
        try? ctx.save()
        SyncNudge.nudge(ctx)
    }
}

extension UserChannel {
    /// A channel needs at least one filter to be a channel ("Choose at least
    /// one filter." where Create is greyed out). One rule for tvOS, iOS and
    /// macOS, where it was written three times.
    static func canCreate(genre: String?, contentType: String?, decade: Int?,
                          playlistID: String? = nil) -> Bool {
        playlistID != nil || genre != nil || contentType != nil || decade != nil
    }
}


enum PlaylistCount {
    static func label(_ n: Int) -> String { "\(n) \(n == 1 ? "title" : "titles")" }

    /// A playlist page's warning when titles it names have left the catalog,
    /// the one fact the viewer cannot discover by looking (SharedListView's).
    static func missingLine(_ missing: Int) -> String? {
        guard missing > 0 else { return nil }
        return "\(missing) \(missing == 1 ? "title in this playlist is" : "titles in this playlist are") no longer in the catalog."
    }
}
