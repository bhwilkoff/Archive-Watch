import Foundation

/// What a filter value is called on screen. One table for every Apple surface,
/// so a Type is not "Silent" in one place and "Silent Era" in the next.
extension CatalogFacet {
    func title(for value: String) -> String {
        switch self {
        case .type:
            switch value {
            case "feature-film": return "Films"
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
