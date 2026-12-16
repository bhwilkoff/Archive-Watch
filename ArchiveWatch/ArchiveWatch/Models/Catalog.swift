import Foundation

// Decodes an array field that may be ABSENT from the JSON to an empty array instead of throwing.
// tv-episode items (Decision 045) are materialized with a minimal JSON that omits the film-only
// arrays (collections/subjects/genres/countries/cast/shelves); without this every episode row
// failed to decode and `browse()`/`search()` silently dropped ALL of them — episodes never
// appeared as items anywhere (Add-a-Clip, search, Detail). The KeyedDecodingContainer overload is
// what turns a MISSING key into the default (synthesized Decodable otherwise throws on absence).
@propertyWrapper
struct DefaultEmptyArray<Element: Decodable & Hashable & Sendable>: Decodable, Hashable, Sendable {
    var wrappedValue: [Element]
    init(wrappedValue: [Element] = []) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        wrappedValue = (try? c.decode([Element].self)) ?? []
    }
}

extension KeyedDecodingContainer {
    func decode<Element>(_ type: DefaultEmptyArray<Element>.Type,
                         forKey key: Key) throws -> DefaultEmptyArray<Element> {
        try decodeIfPresent(type, forKey: key) ?? DefaultEmptyArray()
    }
}

// The pre-built, bundled seed catalog — produced by tools/build-catalog.mjs
// and shipped inside the app bundle. First launch renders from this with
// zero network. SwiftData's ContentItem takes over once the app starts
// persisting user state (favorites, continue-watching, re-enrichments).

struct Catalog: Decodable, Sendable {
    /// Decision 166: an episode of a series held as files on ONE archive.org
    /// item has the id `<item>@<token>` (`UFO.complete@e01`). archive.org ids
    /// never contain "@", so the real item is always the part before the first.
    static func archiveItemID(_ id: String) -> String {
        guard let at = id.firstIndex(of: "@") else { return id }
        return String(id[..<at])
    }

    static func isBundleFile(_ id: String) -> Bool { id.contains("@") }

    /// The archive.org page for a title; a bundle episode's names its own file
    /// (archive.org serves `/details/<item>/<file>`).
    static func detailsURL(archiveID: String, video: URL?) -> String {
        let item = archiveItemID(archiveID)
        guard isBundleFile(archiveID), let file = archiveFileName(in: video),
              let enc = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
        else { return "https://archive.org/details/\(item)" }
        return "https://archive.org/details/\(item)/\(enc)"
    }

    /// The file an archive.org download URL names, decoded
    /// (`/download/<item>/<file>` → `<file>`), or nil for any other URL.
    static func archiveFileName(in url: URL?) -> String? {
        guard let url, url.host?.hasSuffix("archive.org") == true else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 3, parts[0] == "download" else { return nil }
        return parts.dropFirst(2).joined(separator: "/")
    }

    /// Turn a stored downloadURL into a valid, playable URL.
    ///
    /// archive.org filenames routinely contain raw spaces and `#`
    /// ("Ladies in Retirement (1941, USA) - Full Movie.mp4", the DeOldify
    /// restorations with `#` in the name). A raw space makes `URL(string:)`
    /// return nil (the title "does not play"); a raw `#` is parsed as a fragment
    /// delimiter so the filename is truncated. The pipeline now percent-encodes
    /// these (remediate_catalog.encode_download_urls), but this is the
    /// belt-and-suspenders so ANY raw URL still plays. Only the two truly-invalid
    /// characters are replaced — parens/commas are legal in URLs, and existing
    /// %XX escapes are left untouched (no double-encoding).
    static func playableURL(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        if !raw.contains(" ") && !raw.contains("#") { return URL(string: raw) }
        let fixed = raw.replacingOccurrences(of: " ", with: "%20")
                       .replacingOccurrences(of: "#", with: "%23")
        return URL(string: fixed)
    }

    let version: Int
    let generatedAt: String
    let generator: String?
    let stats: Stats
    let items: [Item]

    struct Stats: Decodable, Sendable {
        let totalItems: Int
        let itemsWithIMDb: Int?
        let itemsWithTMDb: Int?
        let itemsWithWikidata: Int?
        let fullyEnriched: Int?
        let itemsPlayable: Int?
    }

    struct Item: Decodable, Identifiable, Sendable, Hashable {
        let archiveID: String
        let title: String
        /// The film's primary title according to the external match (TMDb/OMDb).
        ///
        /// `title` is the ARCHIVE uploader's, and the two often disagree because
        /// one film circulated under several release titles — `the_last_three`
        /// is "Nazty Nuisance", `Reefer Madness` is "Tell Your Children". The
        /// pipeline has always collected this; nothing displayed it, so a
        /// correct match read as a mismatched description (owner, 2026-09-02).
        let canonicalTitle: String?
        let year: Int?
        let decade: Int?
        let runtimeSeconds: Int?
        let synopsis: String?
        @DefaultEmptyArray var collections: [String]
        @DefaultEmptyArray var subjects: [String]
        let mediatype: String?
        let language: String?
        let imdbID: String?
        let tmdbID: Int?
        let wikidataQID: String?
        let tvmazeID: Int?
        let videoFile: VideoFile?
        let downloadURL: String?
        let posterURL: String?
        let backdropURL: String?
        let hasRealArtwork: Bool?
        /// Optional because a record with no art has none: required, it made the
        /// whole record unreadable, and 141 TV episodes were missing from every
        /// Apple app with nothing to say so (2026-12-16).
        let artworkSource: String?
        let contentType: String
        @DefaultEmptyArray var genres: [String]
        @DefaultEmptyArray var countries: [String]
        @DefaultEmptyArray var cast: [CastMember]
        let director: String?
        let directorProfilePath: String?   // TMDb photo path for the director (Detail's first chip)
        let producer: String?
        let seriesName: String?
        let network: String?
        let enrichmentTier: String?
        @DefaultEmptyArray var shelves: [String]

        // Additive fields from the federated pipeline (tools/export_catalog.py).
        // All optional so old catalog.json files still decode without a migration.
        let rightsStatus: String?
        /// The rights audit's OWN verdict (`audit_rights.bucket`), derived at
        /// database-build time. Optional because a device plays from a cached
        /// database and is not entitled to today's schema — and because an
        /// absent verdict must read as "unknown", which `StudioRights` treats
        /// as a refusal (docs/WATCH-TOGETHER.md §3.4).
        let rightsBucket: String?

        /// THE MARQUEE'S BAR: only buckets the audit calls SAFE on positive
        /// evidence — pre-1930 by age, a government work, an explicit archive
        /// licence, or Creative Commons. `presumed_pd` is excluded because it
        /// is an ERA assumption (1929-1963) rather than evidence, and it is
        /// where every wrongly-claimed title sat when the owner complained:
        /// Yojimbo, The Pink Panther, The Grapes of Wrath, High and Low.
        ///
        /// It also, for free, resolves an editorial problem the rights rule
        /// was not aimed at. Every Nazi PROPAGANDA film in the catalogue —
        /// Triumph des Willens, Der Sieg des Glaubens, Tag der Freiheit, the
        /// Goebbels and Hitler speeches — is `presumed_pd` and leaves the
        /// marquee, while the Allied EVIDENCE of the same period (Nazi
        /// Concentration Camps, the Nuremberg reels) is `safe_gov` and is
        /// untouched. Those two things are not the same and no other field in
        /// this catalogue separates them.
        ///
        /// Measured 2026-09-20: 7,158 items qualify with real designed art.
        /// The hero shows SEVEN.
        /// `safe_archive_license` IS DELIBERATELY NOT HERE, and it was for
        /// about twenty minutes until the marquee was looked at on the glass.
        /// That bucket means the archive ITEM carries a licence statement —
        /// which is an UPLOADER's claim, and Decision 114 already named what
        /// that is worth: *"A bare CC claim rescues nothing."* Measured: 40
        /// of its items qualify for the hero and **24 of them are 1964 or
        /// later** — Naked Massacre (1976), Werewolf of Washington (1973),
        /// Track of the Moon Beast (1976), and a film from 2005. Dropping it
        /// costs 40 candidates out of 3,652 and removes the worst of what was
        /// left. It remains a KEEP bucket for Home and Browse, where the
        /// audit's judgement stands; it simply may not SPEAK for the app.
        static let heroSafeBuckets: Set<String> =
            ["safe_pd_age", "safe_gov", "safe_cc"]

        /// AND A MODERN YEAR DISQUALIFIES EVERY BUCKET BUT `safe_pd_age`.
        ///
        /// Owner, 2026-09-21, looking at Home: *"I just saw 'Dollar Store
        /// Killers' come up on the hero row ... why that movie (and an
        /// obviously modern poster) made it through?"*
        ///
        /// It made it through because a bucket NAME is not the evidence
        /// behind it. `dollar_store` is a 2025 thriller whose archive item
        /// lists `collections: ["prelinger"]`, so the audit bucketed it
        /// `safe_gov` — and recorded `rightsEvidence: "source_unverified"`
        /// while doing so. The client never sees that field: `build_sqlite`
        /// writes it only into `item_json`, never into the `items` table, so
        /// this gate can check the bucket and nothing else, and `safe_gov` is
        /// on the list above. A TMDb match (`tmdbID 1473792`) then supplied
        /// the modern poster and the synopsis.
        ///
        /// The same hole holds 347 modern-year items across the KEEP buckets
        /// on `source_unverified` evidence — among them **Taxi Season 1**
        /// (1980) and Die Harald Schmidt Show (1995) — which is the
        /// television problem SCRATCHPAD already reserves for the owner, and
        /// is NOT decided here.
        ///
        /// What IS decided here is the marquee, because the rule it already
        /// states for itself is positive evidence only, and this is the case
        /// where the bucket overstates it. `safe_pd_age` keeps its exemption
        /// because age is evidence and nothing modern can wear it. Measured:
        /// 642 of 6,553 hero candidates are 1978-or-later, ALL of them
        /// outside `safe_pd_age`, and they are NASA SCI Files, "This Is
        /// Prelinger Archives" and Dollar Store — a ten percent cost in
        /// candidates and nothing a cinematheque would have put on its
        /// marquee.
        static let heroModernYear = 1978

        /// Whether this item may carry the full-bleed marquee.
        var isHeroRightsSafe: Bool {
            guard let b = rightsBucket else { return false }
            guard Catalog.Item.heroSafeBuckets.contains(b) else { return false }
            if let y = year, y >= Catalog.Item.heroModernYear, b != "safe_pd_age" {
                return false
            }
            return true
        }
        let qualityScore: Int?
        let popularityScore: Int?
        let bestSourceType: String?
        // Authoritative silent-film flag. When present and true, overrides the
        // contentType-based check — the pipeline's multi-signal classifier
        // (collection membership + director whitelist + audio absence + year)
        // is far more accurate than a year threshold on the app side.
        let isSilentFilm: Bool?
        // Build-time adult flag (Decision 012). Optional so older catalogs
        // decode unchanged; absent → not adult. Lets views that resolve items
        // by id (e.g. Continue Watching) honor the filter the same as the
        // CatalogDB WHERE-clause path.
        let isAdult: Bool?

        // TV series card additions. For contentType == "tv-series", the
        // `archiveID` acts as the series slug ("bonanza-1960") and the
        // full episode list is lazy-loaded from /series/{seriesID}.json.
        // These are nil for every non-series item.
        let seriesID: String?
        let yearEnd: Int?
        let seasonsCount: Int?
        let episodesCount: Int?
        let networks: [String]?
        let creator: String?

        // Episode-item linkage (contentType == "tv-episode", Decision 045): a
        // playable episode materialized as a first-class catalog item, so it
        // gets the same favorite/playlist/share/Clip/Detail/search machinery as
        // a film. seriesID points at its spine; these carry the display byline.
        let seasonNumber: Int?
        let episodeNumber: Int?
        let seriesTitle: String?

        // OMDb rich fields (tools/omdb_backfill.py). Optional so old
        // catalogs decode unchanged. imdbRating/Votes feed shelf ranking
        // and a "Top Rated" surface; contentRating complements the
        // Decision-012 adult filter with a real MPAA/TV signal.
        let imdbRating: Double?
        let imdbVotes: Int?
        /// A series card's TVmaze rating (0–10). Shown only where IMDb has
        /// none, and named as TVmaze's (Decision 171).
        let tvmazeRating: Double?
        /// The Top Rated sort key the pipeline computes (Decision 171,
        /// tools/best_rating.py); nil when unrated or from an older DB.
        let ratingRank: Double?
        let contentRating: String?
        let synopsisSource: String?

        // Color vs black-and-white, classified from the actual video frames by
        // tools/classify_color.py (mean ffmpeg signalstats saturation). "color"
        // or "bw"; nil = not yet classified. Optional so old catalogs decode
        // unchanged.
        let colorMode: String?

        // Playback verified from the BYTES by tools/check_liveness.py — a ranged
        // GET of the video's first KB confirming it is a real, non-empty video
        // (not a 0-byte or error-page .mp4 that the metadata API still lists).
        // nil = not probed yet, NOT a failure: items that fail are excluded
        // upstream and never reach the app. Optional so older catalogs decode
        // unchanged.
        let playbackVerified: Bool?

        /// Decision 149: never CHOSEN for the viewer (propaganda) — no shelf,
        /// hero, lineup or random pick; Search, Detail and Browse still reach it.
        let noRecommend: Bool?
        var isRecommendable: Bool { noRecommend != true }

        // Subtitle/caption tracks (tools/enrich_subtitles.py). Additive +
        // optional. Each is a side-loadable track the players attach to the
        // progressive MP4 (archive.org's own ASR captions, OpenSubtitles, or
        // generated). nil/absent = no captions known yet.
        let captions: [Caption]?

        // HLS master playlist (tools/build_subtitle_assets.py) that wraps the
        // MP4 + WebVTT subtitle tracks — the NATIVE way AVPlayerViewController
        // shows a CC menu (Decision 039). Present only once the Pages assets are
        // built. Apple players use this URL instead of the bare MP4.
        let subtitleHLS: String?

        // Community / usage signals harvested from archive.org
        // (tools/harvest_community_signals.py). Additive + optional. Power the
        // community-aware popularity sort and the Detail-page community stats.
        let downloads: Int?
        let numFavorites: Int?
        let avgRating: Double?
        let numReviews: Int?
        let viewsAllTime: Int?
        let views30d: Int?
        // Genuine reviews of the TITLE, filtered in the pipeline
        // (tools/comment_fit.py) so the app only ever shows reviews about the FILM
        // — never file-quality talk or inappropriate comments. nil = none kept.
        let reviews: [Review]?

        // Metadata expansion (Decision 046 / docs/METADATA-EXPANSION.md). All
        // additive + optional — only ~41% of films carry them and older catalogs
        // decode unchanged. Arrays MUST use @DefaultEmptyArray (a plain [String]
        // throws on absence and silently drops the whole item from every list).
        // The strings are detail-flavor; keywords/akaTitles are also in the FTS
        // index for search, and keywords/studios have value-indexed join tables
        // for filtering.
        @DefaultEmptyArray var keywords: [String]
        @DefaultEmptyArray var akaTitles: [String]
        @DefaultEmptyArray var studios: [String]
        let originalTitle: String?
        let writer: String?
        let composer: String?
        let cinematographer: String?
        let franchise: String?
        let tagline: String?
        let releaseDate: String?
        let awards: String?

        // Owner decision 2026-08-15: when the best copy cannot stream
        // (degraded archive.org node, bitrate above what the source can
        // serve), the app falls back to a vetted lower-quality copy rather
        // than showing an error — "fallback is only appropriate when the
        // full version isn't feasible." Baked by tools/bake_fallbacks.py
        // from same-imdb duplicate copies and same-item derivatives; the
        // identity is pipeline-vetted (Decision 026), never a runtime title
        // match. Optional + additive so old catalogs decode unchanged.
        let fallbackVideoURL: String?

        var id: String { archiveID }
        var subtitleHLSURL: URL? { subtitleHLS.flatMap(URL.init(string:)) }
        var fallbackVideoURLParsed: URL? { Catalog.playableURL(fallbackVideoURL) }

        /// The published English WebVTT, when we host one.
        ///
        /// This is what makes a published track CHECKABLE on device: the HLS
        /// master is for the player, but judging a file against what is being
        /// said (SubtitleAgreement) needs the cue text itself.
        var publishedVTTURL: URL? {
            let english = captions?.first {
                $0.lang.lowercased().hasPrefix("en") && $0.vttURL != nil
            } ?? captions?.first { $0.vttURL != nil }
            if let s = english?.vttURL, let u = URL(string: s) { return u }
            // Fall back to the sibling of the HLS master, which is where
            // build_subtitle_assets.py puts it.
            return subtitleHLSURL.map {
                $0.deletingLastPathComponent().appendingPathComponent("en.vtt")
            }
        }
        /// "Also known as …", or nil when there is nothing useful to say.
        ///
        /// Only `canonicalTitle` is used. `akaTitles` is mostly the
        /// foreign-language pile (Caligari carries eight translations of its own
        /// name) — 5,575 items have one of those against 1,646 with a genuinely
        /// different primary title, and listing translations would be clutter
        /// where this is meant to remove confusion.
        ///
        /// Nil when either title CONTAINS the other, so "Coeur fidele AKA The
        /// Faithful Heart" does not get told it is also known as "Cœur fidèle".
        var alsoKnownAs: String? {
            guard let canon = canonicalTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !canon.isEmpty else { return nil }
            let a = Self.titleKey(canon), b = Self.titleKey(title)
            guard !a.isEmpty, !b.isEmpty, a != b,
                  !a.contains(b), !b.contains(a) else { return nil }
            return canon
        }

        /// Comparison key: case, leading article, parentheticals and punctuation
        /// all differ between an Archive upload and a database record without
        /// naming a different film.
        /// Ligatures folded IDENTICALLY on all three platforms. NFD handles
        /// combining accents but does NOT split these (U+0153 has no
        /// decomposition mapping), and each platform's own folding differs —
        /// so they are listed rather than assumed.
        static let ligatures: [(String, String)] = [
            ("œ", "oe"), ("Œ", "oe"), ("æ", "ae"), ("Æ", "ae"), ("ß", "ss"),
            ("ø", "o"), ("Ø", "o"), ("ł", "l"), ("Ł", "l"), ("đ", "d"), ("Đ", "d"),
        ]

        static func titleKey(_ s: String) -> String {
            var t = s
            for (from, to) in ligatures { t = t.replacingOccurrences(of: from, with: to) }
            // Accent folding suppresses 170 items whose "alternate" title is
            // their OWN name differently accented — Thais/Thaïs,
            // Tannhauser/Tannhäuser. Telling a viewer a film is also known as
            // a respelling of itself is the noise this line exists to remove.
            t = t.folding(options: [.diacriticInsensitive], locale: nil).lowercased()
            t = t.replacingOccurrences(of: "\\(.*?\\)", with: " ",
                                       options: .regularExpression)
            t = t.replacingOccurrences(of: "^(the|a|an)\\s+", with: "",
                                       options: .regularExpression)
            return t.replacingOccurrences(of: "[^a-z0-9]+", with: "",
                                          options: .regularExpression)
        }

        var posterURLParsed: URL? { posterURL.flatMap(URL.init(string:)) }
        var backdropURLParsed: URL? { backdropURL.flatMap(URL.init(string:)) }
        var videoURLParsed: URL? { Catalog.playableURL(downloadURL) }

        /// The video's bytes were probed and are a real playable file. Used to
        /// gate the most prominent surfaces (the full-bleed hero) so the app
        /// never MARQUEES a title that turns out not to play — the rest of the
        /// catalog stays browsable while probe coverage climbs.
        var isPlaybackVerified: Bool { playbackVerified == true }

        /// True when the poster is a real designed artwork (TMDb, Wikidata, Commons, TVmaze),
        /// false when it's just the Archive first-frame thumbnail.
        var hasDesignedArtwork: Bool {
            hasRealArtwork ?? ((artworkSource ?? "archive") != "archive")
        }

        /// Real *professional* poster art — excludes our frame-extracted
        /// ("generated") covers. The Home page uses this so the front page only
        /// shows true designed posters, never a screenshot-derived card.
        var hasProfessionalArtwork: Bool {
            hasDesignedArtwork && artworkSource != "generated"
        }

        /// Title-level identity for cross-shelf de-duplication on Home. Two
        /// archive.org uploads of the SAME film share an imdbID (and usually a
        /// title+year) but differ in archiveID, so an archiveID-only seen-set
        /// lets the same title repeat across shelves. Prefer the imdbID; fall
        /// back to a normalized title+year; finally the archiveID so two genuinely
        /// distinct yearless same-titled items don't collapse into one.
        var dedupKey: String {
            Self.dedupKey(archiveID: archiveID, imdbID: imdbID, title: title, year: year)
        }

        /// The same key from bare columns, so a shelf can de-duplicate rows it
        /// has not decoded.
        static func dedupKey(archiveID: String, imdbID: String?, title: String, year: Int?) -> String {
            if let im = imdbID?.lowercased(), !im.isEmpty { return "imdb:" + im }
            let norm = title.lowercased()
                .folding(options: .diacriticInsensitive, locale: nil)
                .filter { $0.isLetter || $0.isNumber }
            if !norm.isEmpty, let y = year { return "ty:\(norm)|\(y)" }
            return "id:" + archiveID
        }

        /// Known color status from frame analysis. nil when unclassified.
        var isColor: Bool? {
            switch colorMode { case "color": return true; case "bw": return false; default: return nil }
        }
        var isBlackAndWhite: Bool { colorMode == "bw" }

        /// Authoritative silent-film predicate. Prefers the pipeline's
        /// multi-signal flag; falls back to the legacy contentType check
        /// for catalogs generated before the pipeline switchover.
        var isSilent: Bool {
            isSilentFilm ?? (contentType == "silent-film")
        }

        /// Display-safe synopsis: HTML stripped, entities decoded, normalised whitespace.
        /// The builder strips most of this; this is belt-and-braces for old catalogs.
        var displaySynopsis: String? {
            guard let raw = synopsis, !raw.isEmpty else { return nil }
            return HTMLStripper.strip(raw)
        }

        /// Where the synopsis came from, in words a viewer can weigh. Every
        /// synopsis carries a `synopsisSource` since 2026-09-16
        /// (tools/synopsis_provenance.py); "archive" is the uploader's own
        /// description on archive.org — notes, opinions, sometimes a review —
        /// and is SAID to be that rather than presented as the film's synopsis.
        /// The owner found reviewer text standing in for plots across the
        /// catalog; the honest fix is to show every source, not just the weak
        /// ones (learning-orientation: expose provenance).
        var synopsisProvenance: String? {
            guard displaySynopsis != nil else { return nil }
            switch (synopsisSource ?? "").lowercased() {
            case "tmdb":           return "Synopsis from TMDb"
            case "omdb":           return "Synopsis from OMDb"
            case "wikipedia":      return "Synopsis from Wikipedia"
            case "tvmaze":         return "Synopsis from TVmaze"
            case "agent-reviewed": return "Synopsis, reviewed"
            default:               return "Uploader's description on archive.org"
            }
        }
        var synopsisIsUploaderText: Bool {
            !["tmdb", "omdb", "wikipedia", "tvmaze", "agent-reviewed"].contains((synopsisSource ?? "").lowercased())
        }

        /// "7.8" — IMDb rating formatted for display, or nil if unrated.
        var imdbRatingDisplay: String? {
            guard let r = imdbRating, r > 0 else { return nil }
            return String(format: "%.1f", r)
        }

        /// "IMDb 7.8", or "TVmaze 8.9" for a series IMDb does not rate: the
        /// rating a text meta line shows, named by the crowd that gave it
        /// (Decision 171). archive.org's reviewers have their own row.
        var ratingLine: String? {
            if let r = imdbRatingDisplay { return "IMDb \(r)" }
            if let t = tvmazeRating, t > 0 { return String(format: "TVmaze %.1f", t) }
            return nil
        }

        /// Top Rated order (Decision 171): the pipeline's rank first; an older
        /// DB without one falls back to the raw rating, then votes. nil when
        /// the two are level, so each caller breaks the tie its own way.
        static func ratedBefore(_ a: Item, _ b: Item) -> Bool? {
            let ka = a.ratingRank ?? -Double.infinity, kb = b.ratingRank ?? -Double.infinity
            if ka != kb { return ka > kb }
            let ra = a.imdbRating ?? a.tvmazeRating ?? -1, rb = b.imdbRating ?? b.tvmazeRating ?? -1
            if ra != rb { return ra > rb }
            let va = a.imdbVotes ?? 0, vb = b.imdbVotes ?? 0
            if va != vb { return va > vb }
            return nil
        }

        /// Compact vote count, e.g. "149K", "21K", "1.4K", "302".
        var imdbVotesDisplay: String? {
            guard let v = imdbVotes, v > 0 else { return nil }
            if v >= 1_000_000 { return String(format: "%.1fM", Double(v) / 1_000_000) }
            if v >= 1_000     { return "\(v / 1000)K" }
            return "\(v)"
        }

        /// Compact archive.org community counts for the Detail stats row.
        private static func compact(_ n: Int) -> String {
            if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
            if n >= 1_000     { return String(format: "%.1fK", Double(n) / 1_000) }
            return "\(n)"
        }
        /// "304K views" worth of all-time views, or nil.
        var viewsDisplay: String? {
            guard let v = viewsAllTime ?? downloads, v > 0 else { return nil }
            return Self.compact(v)
        }
        /// Favorite count, e.g. "730", or nil.
        var favoritesDisplay: String? {
            guard let f = numFavorites, f > 0 else { return nil }
            return Self.compact(f)
        }
        /// archive.org community star rating "4.8", or nil if unrated.
        var avgRatingDisplay: String? {
            guard let r = avgRating, r > 0 else { return nil }
            return String(format: "%.1f", r)
        }
        /// Genuine, pipeline-filtered reviews to show on Detail (already fit-checked).
        var displayReviews: [Review] {
            (reviews ?? []).filter { ($0.body?.isEmpty == false) || ($0.title?.isEmpty == false) }
        }

        /// Human byline for the Detail screen. For features: director. For TV: network.
        /// For ephemeral/PSA: producer/publisher/sponsor. Falls back to null.
        var byline: String? {
            if let director { return "Directed by \(director)" }
            if contentType == "tv-series", let network { return "Aired on \(network)" }
            if let producer { return "Produced by \(producer)" }
            return nil
        }

        /// A first-class episode item (Decision 045). Its `seriesID` points at
        /// the spine so Detail can offer "Part of <series>".
        var isEpisode: Bool { contentType == "tv-episode" }

        /// "S1 · E17" / "Ep. 17" byline for an episode item, else nil.
        var episodeNumberLabel: String? {
            if let s = seasonNumber, let e = episodeNumber { return EpisodeNumber.label(season: s, episode: e) }
            if let e = episodeNumber { return "Ep. \(e)" }
            return nil
        }

        /// Whether Clip Studio (the Create feature) is offered for this item.
        /// Defense in depth on top of Decision 027 (copyrighted titles are
        /// already excluded from the catalog upstream): only offer clipping
        /// for content we can confidently call free. A playable video is
        /// required; rightsStatus must be PD/CC or absent (nil → "" → allowed,
        /// since the visible catalog is PD/CC-only post-027). An explicit
        /// "unknown" / rights-reserved status is NOT clippable.
        var isClippable: Bool {
            guard videoURLParsed != nil else { return false }
            switch (rightsStatus ?? "").lowercased() {
            case "", "public_domain", "publicdomain", "public-domain", "cc0", "creative_commons":
                return true
            case let s where s.hasPrefix("cc") || s.contains("public"):
                return true
            default:
                return false
            }
        }

        /// Canonical archive.org source page for provenance/attribution.
        var sourceDetailsURL: String { Catalog.detailsURL(archiveID: archiveID, video: videoURLParsed) }

        /// The always-available archive.org item thumbnail (a real video frame for most playable
        /// items). The UNIVERSAL poster fallback so a tile is NEVER blank when the designed poster
        /// URL is dead/throttled — every platform's poster view layers this behind the real poster.
        var archiveThumbURL: URL? {
            let item = Catalog.archiveItemID(archiveID)
            let id = item.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item
            return URL(string: "https://archive.org/services/img/\(id)")
        }

        /// Burned-in provenance credit line for exported clips — the
        /// attribution wedge (CREATE-STUDIO-PLAN §1). Fair use by default, never
        /// public domain (owner 2026-09-29); names a CC dedication when that is the right.
        var clipCreditLine: String {
            let rights = (rightsStatus ?? "").lowercased().contains("creative")
                ? "Creative Commons" : "Fair use"
            return "archivewatch.org · \(rights)"
        }

        static func == (lhs: Item, rhs: Item) -> Bool { lhs.archiveID == rhs.archiveID }
        func hash(into hasher: inout Hasher) { hasher.combine(archiveID) }
    }

    struct VideoFile: Decodable, Sendable, Hashable {
        let name: String
        let format: String
        let sizeBytes: Int?
        let tier: Int
    }

    struct CastMember: Decodable, Sendable, Hashable {
        let name: String
        let character: String?
        let order: Int
        let profilePath: String?
        // TMDb person id (Decision 046) — reliable "more by this actor" and the
        // Callsheet person deep-link (Decision 038, previously blocked on this).
        // Optional so older catalogs decode unchanged.
        let tmdbPersonID: Int?
        /// The part, unless they play themselves ("Ozzie Nelson / Ozzie Nelson").
        var role: String? {
            character.map { $0.caseInsensitiveCompare(name) == .orderedSame ? "Self" : $0 }
        }
    }

    /// A subtitle/caption track that players side-load onto the video.
    /// `format` is "srt" or "vtt"; web/Apple convert SRT→VTT, Android plays
    /// either natively. `source` records provenance (archive-asr, archive,
    /// opensubtitles, generated) for labeling + attribution.
    struct Caption: Decodable, Sendable, Hashable {
        let lang: String            // BCP-47-ish: "en", "es", "fr", …
        let label: String?          // display label, e.g. "English (auto)"
        let format: String          // "srt" | "vtt"
        let url: String             // archive.org source (Android side-loads this)
        let source: String?
        let vttURL: String?         // CORS-hosted VTT on Pages (web `<track>`)
        var urlParsed: URL? { URL(string: url) }
        var displayLabel: String { label ?? lang.uppercased() }
    }

    /// A genuine review of the title, already pipeline-filtered (comment_fit.py)
    /// — the app never has to judge fit at runtime, only display these.
    struct Review: Decodable, Sendable, Hashable, Identifiable {
        let reviewer: String?
        let title: String?
        let body: String?
        let stars: Int?             // 1...5, or nil for an unrated comment
        let date: String?           // "YYYY-MM-DD"
        var id: String { (reviewer ?? "") + "|" + (date ?? "") + "|" + (title ?? "") }
        var displayName: String { (reviewer?.isEmpty == false ? reviewer : nil) ?? "Archive viewer" }
    }
}

// The curator-maintained shelves + category taxonomy. Lives alongside the
// catalog on disk; the app reads both to decide what shelves to build and
// how to tint them.

struct Featured: Decodable, Sendable {
    let version: Int
    let categories: [Category]
    let shelves: [Shelf]
    let adultCollections: [String]?

    // The CANONICAL Home shelf order, replicated on every platform (owner 2026-06-29: "I prefer the
    // order and titles of the Apple TV app… replicated across all platforms"). featured.json file
    // order is NOT used for Home — this priority list is. Ids absent from the catalog are skipped.
    static let homeShelfPriority: [String] = [
        "popular-features", "new-arrivals", "wikidata-pd", "hour-or-less", "film-noir", "scifi-horror",
        "silent-hall-of-fame", "melies", "video-cellar", "comedy",
        "animation-all", "vintage-cartoons", "nasa", "classic-tv-1960s",
        "classic-tv-1950s", "classic-tv-1970s", "ephemera", "newsreels",
        "educational", "picfixer", "silent-era", "popular-classic-tv",
        "all-time-features",
    ]

    /// The featured shelves in canonical Home order (used by tvOS/iOS/macOS Home).
    var orderedHomeShelves: [Shelf] {
        Self.homeShelfPriority.compactMap { id in shelves.first { $0.id == id } }
    }
    // Editorial demotion: series whose episode RIGHTS are uncertain sort to
    // the END of TV lists instead of leading them (still searchable/playable;
    // owner direction 2026-06-11 re: Saturday Night Live).
    let deprioritizedSeries: [String]?

    struct Category: Decodable, Sendable, Identifiable {
        let id: String
        let displayName: String
        let shortName: String?
        let accent: String
        let posterAspect: String?
    }

    struct Shelf: Decodable, Sendable, Identifiable {
        let id: String
        let title: String
        let subtitle: String?
        let category: String?
        let type: String
        // Only one of these is populated depending on `type`.
        let items: [CuratedItem]?
        let query: String?
        let sort: [String]?
        let limit: Int?

        /// A shelf that is ABOUT television, declared in featured.json. Its
        /// members are standalone programmes (`tv-special`), which every other
        /// Home shelf deliberately excludes.
        ///
        /// `category` is otherwise PRESENTATIONAL — it picks the shelf's accent
        /// colour (Decision 013's content-meaning palette), not its membership.
        /// Seven shelves declare a category no member's contentType matches, and
        /// that is correct rather than broken: NASA is filed `documentary` for a
        /// teal accent while its items are typed `short-film`, which is exactly
        /// the form-vs-meaning split D013 draws. Measured 2026-08-19 across all
        /// 25 shelves; the ONLY shelves declaring `tv-series` are the four
        /// Classic TV ones plus popular-classic-tv, so reading membership off
        /// this field here cannot capture a shelf that meant it as a colour.
        var isTV: Bool { category == "tv-series" }
    }

    struct CuratedItem: Decodable, Sendable {
        let archiveID: String
        let note: String?
    }

    func category(id: String) -> Category? { categories.first(where: { $0.id == id }) }
}


// ---------------------------------------------------------------------------
// TV series (lazy-loaded from /series/{seriesID}.json)
// ---------------------------------------------------------------------------
// The main catalog carries a compact SeriesCard per show (as a
// Catalog.Item with contentType="tv-series"). When the user opens a
// series, SeriesStore fetches the per-series JSON on demand — that's
// where the full episode list + per-episode metadata lives. Keeping
// episode detail out of the main catalog keeps the main download
// small even for shows with 100+ episodes.

struct Series: Decodable, Sendable, Hashable, Identifiable {
    let version: Int
    let seriesID: String
    let title: String
    let yearStart: Int?
    let yearEnd: Int?
    let overview: String?
    let posterURL: String?
    let backdropURL: String?
    let genres: [String]
    let networks: [String]
    let creator: String?
    let cast: [Catalog.CastMember]?   // from TVmaze (tools/enrich_tv_cast.py)
    private let fileSeasons: [Season]
    let episodesCount: Int?
    /// Total episodes in the canonical run (TVmaze), vs `episodesCount` which
    /// is how many we actually have playable. Drives the "X of Y" affordance.
    let canonicalEpisodesCount: Int?

    /// Specials (season 0) after the numbered seasons: the page opened on them.
    var seasons: [Season] {
        fileSeasons.filter { $0.seasonNumber != 0 } + fileSeasons.filter { $0.seasonNumber == 0 }
    }

    private enum CodingKeys: String, CodingKey {
        case version, seriesID, title, yearStart, yearEnd, overview, posterURL, backdropURL, genres
        case networks, creator, cast, episodesCount, canonicalEpisodesCount
        case fileSeasons = "seasons"
    }

    var id: String { seriesID }
    var posterURLParsed: URL? { posterURL.flatMap(URL.init(string:)) }
    var backdropURLParsed: URL? { backdropURL.flatMap(URL.init(string:)) }

    /// A flattened list of episodes in season+episode order. Useful
    /// for the player's prev/next logic.
    var flatEpisodes: [Episode] {
        seasons.flatMap { $0.episodes }
    }

    func episode(after current: Episode) -> Episode? {
        let all = flatEpisodes
        guard let idx = all.firstIndex(of: current), idx + 1 < all.count else { return nil }
        return all[idx + 1]
    }

    func episode(before current: Episode) -> Episode? {
        let all = flatEpisodes
        guard let idx = all.firstIndex(of: current), idx > 0 else { return nil }
        return all[idx - 1]
    }

    static func == (lhs: Series, rhs: Series) -> Bool { lhs.seriesID == rhs.seriesID }
    func hash(into hasher: inout Hasher) { hasher.combine(seriesID) }
}

struct Season: Decodable, Sendable, Hashable {
    /// `nil` means the episodes couldn't be confidently assigned to a
    /// season number (Archive singletons, anthology one-offs); render
    /// them under an "Unassigned" / "More Episodes" group.
    let seasonNumber: Int?
    let episodes: [Episode]

    var displayTitle: String {
        if let n = seasonNumber { return n == 0 ? "Specials" : "Season \(n)" }
        return "More Episodes"
    }
}

struct Episode: Decodable, Sendable, Hashable, Identifiable {
    let archiveID: String
    let seasonNumber: Int?
    let episodeNumber: Int?
    let title: String
    let overview: String?
    let stillURL: String?
    let airDate: String?
    let year: Int?
    let runtimeSeconds: Int?
    let videoFile: Catalog.VideoFile?
    let downloadURL: String?

    var id: String { archiveID }
    var stillURLParsed: URL? { stillURL.flatMap(URL.init(string:)) }
    var videoURLParsed: URL? { Catalog.playableURL(downloadURL) }

    /// Compact label like "S1 · E2" or "Ep. 12" when season is unknown.
    var numberLabel: String? {
        if let s = seasonNumber, let e = episodeNumber {
            return EpisodeNumber.label(season: s, episode: e)
        }
        if let e = episodeNumber { return "Ep. \(e)" }
        return nil
    }

    static func == (lhs: Episode, rhs: Episode) -> Bool { lhs.archiveID == rhs.archiveID }
    func hash(into hasher: inout Hasher) { hasher.combine(archiveID) }
}

// ---------------------------------------------------------------------------
// Carriers for navigating to an Episode
// ---------------------------------------------------------------------------
// We push this struct (rather than the raw Episode) onto the navigation
// path so the destination has both the Episode and its parent Series.
// That lets the player compute prev/next without a second fetch.

struct EpisodeContext: Hashable, Sendable, Identifiable {
    let series: Series
    let episode: Episode
    var id: String { episode.archiveID }
}

/// Season 0 is where TVmaze files a show's specials: a label read "S0 · E0".
enum EpisodeNumber {
    static func label(season: Int, episode: Int, separator: String = " · ") -> String {
        if season == 0 { return episode > 0 ? "Special \(episode)" : "Special" }
        return "S\(season)\(separator)E\(episode)"
    }
}
