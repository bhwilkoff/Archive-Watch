import SwiftUI

// Channel presets + the guide's channel shape, shared by the tvOS EPG grid and
// the iOS touch guide (PARITY §5: same channels, same date-seeded schedule via
// ChannelScheduler — only the guide LAYOUT is per-platform).
struct Channel: Identifiable, Hashable {
    let id: String
    let title: String
    let tagline: String
    let hex: String
    let icon: String
    var contentType: String? = nil
    var genre: String? = nil
    var accent: Color { Color(hex: hex) ?? .accentColor }

    static let all: [Channel] = [
        .init(id: "drama",   title: "Drama Theater",   tagline: "The big stories", hex: "#FF5C35", icon: "theatermasks.fill", genre: "Drama"),
        .init(id: "comedy",  title: "Comedy Hour",     tagline: "Laughs around the clock", hex: "#E8A317", icon: "face.smiling.fill", genre: "Comedy"),
        .init(id: "noir",    title: "Crime & Mystery", tagline: "Shadows and suspects", hex: "#2D5BFF", icon: "magnifyingglass", genre: "Crime"),
        .init(id: "thrill",  title: "Thriller",        tagline: "Edge of your seat", hex: "#0047FF", icon: "bolt.fill", genre: "Thriller"),
        .init(id: "horror",  title: "Horror",          tagline: "After dark", hex: "#7C5BBA", icon: "moon.stars.fill", genre: "Horror"),
        .init(id: "western", title: "Western Trail",   tagline: "The frontier rolls on", hex: "#C9A66B", icon: "hare.fill", genre: "Western"),
        .init(id: "scifi",   title: "Sci-Fi Theater",  tagline: "Worlds beyond", hex: "#3FA796", icon: "atom", genre: "Science Fiction"),
        .init(id: "silent",  title: "Silent Cinema",   tagline: "The age before sound", hex: "#C9A66B", icon: "film.stack.fill", contentType: "silent-film"),
        .init(id: "cartoon", title: "Cartoon Classics",tagline: "Animation all day", hex: "#FF4D8D", icon: "paintbrush.fill", contentType: "animation"),
        .init(id: "news",    title: "Newsreel Desk",   tagline: "History as it broke", hex: "#8A8F98", icon: "newspaper.fill", contentType: "newsreel"),
        .init(id: "docs",    title: "Documentary",     tagline: "Real stories", hex: "#3FA796", icon: "globe.americas.fill", contentType: "documentary"),
        // TV channels (not just movies) — built from playable classic-TV items.
        .init(id: "tv",        title: "Classic TV",   tagline: "Vintage television", hex: "#2D5BFF", icon: "tv.fill", contentType: "tv-special"),
        .init(id: "tv-comedy", title: "TV Comedy",    tagline: "Sitcoms & sketch", hex: "#E8A317", icon: "tv.fill", contentType: "tv-special", genre: "Comedy"),
        .init(id: "tv-drama",  title: "TV Drama",     tagline: "Series drama", hex: "#FF5C35", icon: "tv.fill", contentType: "tv-special", genre: "Drama"),
        .init(id: "tv-western",title: "TV Westerns",  tagline: "Saddle up, every hour", hex: "#C9A66B", icon: "tv.fill", contentType: "tv-special", genre: "Western"),
    ]
}

/// A channel as the guide sees it: identity + its program pool + its schedule.
struct GuideChannel: Identifiable {
    let id: String
    let number: Int
    let title: String
    let accent: Color
    let icon: String
    let slots: [ScheduledProgram]
}

/// One program's place in a guide row: the space before it and its width.
struct GuideBlock: Identifiable {
    let slot: ScheduledProgram
    let lead: CGFloat
    let width: CGFloat
    var id: ScheduledProgram.ID { slot.id }
}

extension GuideChannel {
    /// A row's blocks, each starting where its time falls. Stacked end to end
    /// they drifted: the schedule leaves a gap after every program for the
    /// commercials, so a row of cartoons was twenty minutes out by its end.
    static func blocks(_ slots: [ScheduledProgram], from start: Date, to end: Date,
                       pointsPerMinute ppm: CGFloat, spacing: CGFloat, minWidth: CGFloat) -> [GuideBlock] {
        var cursor: CGFloat = 0
        return slots.filter { $0.end > start && $0.start < end }.map { slot in
            let x = CGFloat(max(slot.start, start).timeIntervalSince(start) / 60) * ppm
            let right = CGFloat(min(slot.end, end).timeIntervalSince(start) / 60) * ppm
            let left = max(x, cursor)
            let width = max(minWidth, right - left - spacing)
            defer { cursor = left + width + spacing }
            return GuideBlock(slot: slot, lead: left - cursor, width: width)
        }
    }

    /// The guide in the viewer's order: the ids `order` names first, in its
    /// order, then every other channel where it already stood. Numbers stay
    /// with their channels, as on a television.
    static func arranged(_ channels: [GuideChannel], by saved: [String]) -> [GuideChannel] {
        var order = saved
        #if DEBUG
        // Harness door: an arranged guide, so a new channel joins the end.
        if ProcessInfo.processInfo.environment["AW_ARRANGED"] != nil {
            order = channels.map(\.id).filter { !$0.hasPrefix("user-") }
        }
        #endif
        guard !order.isEmpty else { return channels }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let named = channels.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
        return named + channels.filter { rank[$0.id] == nil }
    }

    /// Channel surfing, one rule for iPad, Apple TV and Mac (iOS-DESIGN §2.5d,
    /// tvOS-DESIGN §9.1c, macOS-DESIGN §B8b): `step` channels away (-1 up, +1
    /// down, wrapping), the program airing now from its current second — or
    /// that channel's next program if it is between two — skipping a channel
    /// with nothing scheduled.
    static func surf(_ channels: [GuideChannel], from index: Int, step: Int, now: Date = Date())
        -> (index: Int, programs: [Catalog.Item], offset: TimeInterval)? {
        guard !channels.isEmpty else { return nil }
        for k in 1...channels.count {
            let i = ((index + step * k) % channels.count + channels.count) % channels.count
            let ch = channels[i]
            guard let slot = ch.slots.first(where: { $0.contains(now) })
                ?? ch.slots.first(where: { $0.start > now }) else { continue }
            let programs = ch.slots.drop { $0.id != slot.id }.map(\.item)
            let offset = slot.contains(now) ? max(0, now.timeIntervalSince(slot.start)) : 0
            return (i, Array(programs), offset)
        }
        return nil
    }
}

/// One user channel's slots, for every Apple guide and schedule page (four
/// copies of this pool had drifted apart before). A playlist channel plays the
/// playlist's playable titles in its order on `ChannelScheduler.loop`; a
/// filter channel shuffles its pool daily, as the presets do.
@MainActor
enum UserChannelLineup {
    /// The filters a new channel can have: Browse's lists (tvOS-DESIGN §5.5), each
    /// narrowed by the others, so a channel that matches nothing cannot be made.
    /// Fixed lists let one be saved that then never appeared in the guide.
    static let facets: [CatalogFacet] = [.genre, .type, .decade]
    static func options(_ f: CatalogFacets, db: CatalogDB?) -> [CatalogFacet: [FacetOption]] {
        Dictionary(uniqueKeysWithValues: facets.map { ($0, db?.facetOptions($0, given: f, limit: 24) ?? []) })
    }
    static func autoName(_ f: CatalogFacets) -> String {
        let parts = [CatalogFacet.decade, .genre, .type].compactMap { facet in f[facet].map(facet.title(for:)) }
        return parts.isEmpty ? "My Channel" : parts.joined(separator: " ")
    }

    /// The viewer's channels as the guide shows them. One with nothing to play
    /// (its playlist deleted or emptied, its titles hidden) stays, so it can be
    /// deleted: it was saved on every device and shown on none.
    static func guide(_ channels: [UserChannel], store: AppStore, playlists: [Playlist],
                      now: Date) -> [GuideChannel] {
        func entry(_ id: String, _ name: String, _ n: Int, _ slots: [ScheduledProgram]) -> GuideChannel {
            GuideChannel(id: "user-\(id)", number: n + 2, title: name, accent: Color(hex: "#0047FF") ?? .blue,
                         icon: "dot.radiowaves.left.and.right", slots: slots)
        }
        var out = channels.enumerated().map { n, uc in
            entry(uc.id, uc.name, n, slots(uc, store: store, playlists: playlists, now: now))
        }
        #if DEBUG
        // Harness door: an emptied channel, without touching the owner's own.
        if ProcessInfo.processInfo.environment["AW_EMPTY_CHANNEL"] != nil {
            out.insert(entry("harness", "Emptied Channel", 0, []), at: 0)
        }
        #endif
        return out
    }

    static func slots(_ uc: UserChannel, store: AppStore, playlists: [Playlist], now: Date) -> [ScheduledProgram] {
        let id = "user-\(uc.id)"
        if let pid = uc.playlistID {
            guard let list = playlists.first(where: { $0.id == pid }) else { return [] }
            // One rule on every platform, or their clocks part: the first 300
            // stored titles, minus series cards and anything with no file. No
            // recommendation gate: these are the viewer's own choices.
            let items = store.dbItemsByIDs(Array(list.archiveIDs.prefix(300)))
                .filter { $0.videoURLParsed != nil && $0.contentType != "tv-series" }
            return ChannelScheduler.loop(programs: items, now: now)
        }
        let pool = store.dbBrowse(contentType: uc.contentType, decade: uc.decade,
                                  genre: uc.genre, sort: .popular, limit: 150)
            .filter { $0.videoURLParsed != nil && $0.isRecommendable }
        return ChannelScheduler.schedule(channelID: id, programs: pool, now: now)
    }
}
