// Every filter combines with every other, and every count in a filter list is
// the size of the grid that choice opens (docs/DESIGN-AUDIT-2026-12.md A1, A2).
// The oracle is plain set arithmetic over the same database, so a WHERE clause
// cannot agree with itself and be wrong.
//
//   xcrun swiftc -parse-as-library ArchiveWatch/ArchiveWatch/Store/CatalogDB.swift \
//     ArchiveWatch/ArchiveWatch/Models/Catalog.swift ArchiveWatch/ArchiveWatch/Services/HTMLStripper.swift \
//     ArchiveWatch/ArchiveWatch/Services/ArchiveLink.swift \
//     ArchiveWatch/ArchiveWatch/Studio/StudioRights.swift tools/test_facets.swift -lsqlite3 -o /tmp/awfacets
//   /tmp/awfacets catalog.sqlite
import Foundation
import SQLite3

actor CatalogRefreshService {
    static let shared = CatalogRefreshService()
    func discardCachedDatabase(reason: String) {}
}

struct Row { let type: String; let decade: Int?; let runtime: Int? }

@main
struct FacetTest {
    static func main() {
        let path = CommandLine.arguments[1]
        var h: OpaquePointer?
        guard sqlite3_open_v2(path, &h, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { exit(2) }
        func each(_ sql: String, _ f: (OpaquePointer) -> Void) {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(h, sql, -1, &st, nil) == SQLITE_OK, let s = st else { exit(3) }
            while sqlite3_step(s) == SQLITE_ROW { f(s) }
            sqlite3_finalize(s)
        }
        func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
        func int(_ s: OpaquePointer, _ i: Int32) -> Int? {
            sqlite3_column_type(s, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, i))
        }
        var films: [String: Row] = [:]
        each("SELECT archiveID, contentType, decade, runtimeSeconds, isAdult FROM items") { s in
            let t = text(s, 1)
            guard int(s, 4) == 0, !["tv-series", "tv-special", "tv-episode", "commercial"].contains(t) else { return }
            films[text(s, 0)] = Row(type: t, decade: int(s, 2), runtime: int(s, 3))
        }
        func members(_ sql: String) -> [String: Set<String>] {
            var out: [String: Set<String>] = [:]
            each(sql) { out[text($0, 1), default: []].insert(text($0, 0)) }
            return out
        }
        let genres = members("SELECT archiveID, genre FROM item_genres")
        let themes = members("SELECT archiveID, keyword FROM item_keywords")
        let studios = members("SELECT archiveID, studio FROM item_studios")

        func expected(_ f: CatalogFacets) -> Int {
            films.filter { id, r in
                if f.contentType == "documentary" {
                    guard genres["Documentary"]?.contains(id) == true, r.type != "animation" else { return false }
                } else if let t = f.contentType, r.type != t { return false }
                if let g = f.genre, genres[g]?.contains(id) != true { return false }
                if let k = f.keyword, themes[k]?.contains(id) != true { return false }
                if let s = f.studio, studios[s]?.contains(id) != true { return false }
                if let d = f.decade, r.decade != d { return false }
                switch f.runtime {
                case nil: return true
                case .underHour: return (r.runtime ?? 0) > 0 && r.runtime! < 3600
                case .hourTo90: return (r.runtime ?? 0) >= 3600 && r.runtime! <= 5400
                case .over90: return (r.runtime ?? 0) > 5400
                }
            }.count
        }

        guard let db = CatalogDB(path: path) else { print("cannot open"); exit(2) }
        var failures = 0, checks = 0
        func check(_ name: String, _ got: Int, _ want: Int) {
            checks += 1
            if got != want { failures += 1; print("FAIL \(name): got \(got), want \(want)") }
        }
        let cases: [(String, CatalogFacets)] = [
            ("everything", .init()),
            ("documentary + drama", .init(contentType: "documentary", genre: "Drama")),
            ("theme + decade", .init(decade: 1940, keyword: "film noir")),
            ("theme + type + length", .init(contentType: "feature-film", runtime: .hourTo90, keyword: "murder")),
            ("studio + genre + decade", .init(genre: "Western", decade: 1940, studio: "Republic Pictures")),
            ("studio + theme", .init(keyword: "pre-code", studio: "Paramount Pictures")),
            ("silent + comedy + 1920s", .init(contentType: "silent-film", genre: "Comedy", decade: 1920)),
        ]
        for (name, f) in cases {
            let want = expected(f)
            check(name + " count", db.browseCount(f), want)
            var seen = Set<String>(), offset = 0
            while offset < min(want, 900) {          // pages never repeat or skip
                let page = db.browse(f, sort: .newest, limit: 60, offset: offset)
                if page.isEmpty { break }
                page.forEach { seen.insert($0.archiveID) }
                offset += page.count
            }
            check(name + " pages", seen.count, min(want, offset))
            for facet in CatalogFacet.allCases {
                let options = db.facetOptions(facet, given: f)
                if options.contains(where: { $0.count == 0 }) { check(name + " empty \(facet)", 0, 1) }
                for o in options.prefix(6) {
                    var one = f
                    switch facet {
                    case .type: one.contentType = o.value
                    case .genre: one.genre = o.value
                    case .decade: one.decade = Int(o.value)
                    case .length: one.runtime = RuntimeBand(rawValue: o.value)
                    case .theme: one.keyword = o.value
                    case .studio: one.studio = o.value
                    }
                    check("\(name) > \(facet.label) \(o.value)", o.count, expected(one))
                }
            }
        }
        // A record the app cannot decode is a title that silently is not there.
        var records = 0, unreadable = 0
        each("SELECT json FROM item_json") { s in
            records += 1
            if CatalogDB.decodeItems([text(s, 0)]).isEmpty { unreadable += 1 }
        }
        check("every one of \(records) records can be read", unreadable, 0)

        // Search: the same rule over the titles a query matches. Every match is
        // reachable and counted, not the first 200 of them.
        for q in ["keaton", "the", "méliès", "war"] {
            let all = Set(db.search(q, limit: 100_000).map(\.archiveID))
            check("search \(q) count", db.searchCount(q), all.count)
            for f in [CatalogFacets(contentType: "documentary"), .init(contentType: "tv-series"),
                      .init(genre: "Comedy", decade: 1920), .init(contentType: "tv-series", decade: 1950)] {
                let hits = db.search(q, facets: f, limit: 100_000)
                check("search \(q) \(f.summary)", db.searchCount(q, f), hits.count)
                check("search \(q) \(f.summary) inside the search", Set(hits.map(\.archiveID)).subtracting(all).count, 0)
                if f.contentType == "documentary" {
                    // A search finds television documentaries too.
                    let want = db.search(q, limit: 100_000).filter {
                        $0.contentType != "animation" && genres["Documentary"]!.contains($0.archiveID)
                    }
                    check("search \(q) documentaries", hits.count, want.count)
                }
            }
            for o in db.facetOptions(.type, given: .init(), matching: q) {
                check("search \(q) > Type \(o.value)", o.count, db.search(q, facets: .init(contentType: o.value), limit: 100_000).count)
            }
        }
        check("accents", db.searchCount("méliès"), db.searchCount("melies"))
        // Two people called Charles King: each page holds only its own films.
        let king = db.byPerson("Charles King", id: 117675), other = db.byPerson("Charles King", id: 1516030)
        check("namesakes share no credited film", Set(king.map(\.archiveID)).intersection(other.map(\.archiveID))
            .filter { id in king.first { $0.archiveID == id }!.cast.contains { $0.name == "Charles King" && $0.tmdbPersonID != nil } }.count, 0)
        check("every Charles King film names him", king.filter { i in
            !((i.cast.map(\.name) + [i.director ?? "", i.writer ?? "", i.producer ?? "", i.composer ?? "", i.cinematographer ?? ""])
                .joined(separator: " ").localizedCaseInsensitiveContains("Charles King")) }.count, 0)
        check("the better known one has most of them", king.count > 60 && other.count < king.count ? 1 : 0, 1)

        // A category hidden in Settings hides what its own grid shows.
        for type in ["documentary", "silent-film", "animation"] {
            let grid = Set(db.browse(CatalogFacets(contentType: type), limit: 100_000).map(\.archiveID))
            db.hiddenTypes = [type]
            check("hidden \(type) grid", db.browseCount(CatalogFacets(contentType: type)), 0)
            check("hidden \(type) in Movies", db.browse(limit: 100_000).filter { grid.contains($0.archiveID) }.count, 0)
            check("hidden \(type) in Film Noir", db.byCollection("Film_Noir").filter { grid.contains($0.archiveID) }.count, 0)
            db.hiddenTypes = []
        }
        let t2 = Date()
        for facet in CatalogFacet.allCases { _ = db.facetOptions(facet, given: .init(), matching: "the") }
        print("all six lists under a broad search: \(Int(Date().timeIntervalSince(t2) * 1000)) ms")
        let start = Date()
        for facet in CatalogFacet.allCases { _ = db.facetOptions(facet, given: .init()) }
        print("all six lists, nothing set: \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        print(failures == 0 ? "PASS \(checks) checks" : "\(failures) of \(checks) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
