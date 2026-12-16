import Foundation

/// What a filter value is called on screen. One table for every Apple surface,
/// so a Type is not "Silent" in one place and "Silent Era" in the next.
extension CatalogFacet {
    func title(for value: String) -> String {
        switch self {
        case .type:
            switch value {
            case "feature-film": return "Films"
            case "tv-series": return "TV Shows"
            case "silent-film": return "Silent"
            case "short-film": return "Shorts"
            case "animation": return "Animation"
            case "documentary": return "Documentary"
            case "newsreel": return "Newsreels"
            case "ephemeral": return "Ephemera"
            default: return value.capitalized
            }
        case .decade: return "\(value)s"
        case .length: return RuntimeBand(rawValue: value)?.label ?? value
        case .theme: return Self.sentenceCase(value)
        case .genre: return value.prefix(1).uppercased() + value.dropFirst()
        case .studio: return value
        }
    }

    /// Keywords arrive lowercase. `capitalized` made "World War Ii" and
    /// "Based On Novel Or Book".
    private static func sentenceCase(_ raw: String) -> String {
        if raw.hasPrefix("world war ") { return "World War " + raw.dropFirst(10).uppercased() }
        let words = raw.split(separator: " ").map { word in
            ["i", "ii", "iii", "usa", "wwii", "wwi", "fbi", "nasa"].contains(String(word))
                ? word.uppercased() : String(word)
        }
        let joined = words.joined(separator: " ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }
}

extension CatalogFacets {
    /// The stored value for a facet, as its list spells it.
    subscript(facet: CatalogFacet) -> String? {
        get {
            switch facet {
            case .type: return contentType
            case .genre: return genre
            case .decade: return decade.map(String.init)
            case .length: return runtime?.rawValue
            case .theme: return keyword
            case .studio: return studio
            }
        }
        set {
            switch facet {
            case .type: contentType = newValue
            case .genre: genre = newValue
            case .decade: decade = newValue.flatMap(Int.init)
            case .length: runtime = newValue.flatMap(RuntimeBand.init(rawValue:))
            case .theme: keyword = newValue
            case .studio: studio = newValue
            }
        }
    }

    /// The set values in facet order: "Drama", "1940s".
    var summary: [String] {
        CatalogFacet.allCases.compactMap { facet in self[facet].map(facet.title(for:)) }
    }
}

/// The few hundred series cards are held in memory, so their grid and their
/// filter lists are answered here, by the same rule as `CatalogDB.facetOptions`.
enum SeriesFacets {
    static let facets: [CatalogFacet] = [.genre, .decade]

    static func shows(_ all: [Catalog.Item], matching f: CatalogFacets) -> [Catalog.Item] {
        all.filter { show in
            if let d = f.decade, show.decade != d { return false }
            if let g = f.genre, !show.genres.contains(g) { return false }
            return true
        }
    }

    static func options(_ facet: CatalogFacet, in all: [Catalog.Item], given f: CatalogFacets) -> [FacetOption] {
        var rest = f
        rest[facet] = nil
        var counts: [String: Int] = [:]
        for show in shows(all, matching: rest) {
            let values = facet == .genre ? Array(Set(show.genres)) : show.decade.map { [String($0)] } ?? []
            for value in values { counts[value, default: 0] += 1 }
        }
        let list = counts.map { FacetOption(value: $0.key, count: $0.value) }
        return facet == .decade ? list.sorted { $0.value < $1.value }
                                : list.sorted { ($1.count, $0.value) < ($0.count, $1.value) }
    }
}
