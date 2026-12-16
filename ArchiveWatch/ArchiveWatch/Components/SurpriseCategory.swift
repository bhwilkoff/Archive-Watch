/// The Settings category a Surprise tile draws from, if it draws from one.
enum SurpriseCategory {
    static func of(_ tile: String) -> String? {
        switch tile {
        case "film": "feature-film"
        case "tv": "tv-series"
        case "animation", "cartoon": "animation"
        case "newsreel": "newsreel"
        case "ephemera": "ephemeral"
        case "commercial": "commercial"
        default: nil
        }
    }
}
