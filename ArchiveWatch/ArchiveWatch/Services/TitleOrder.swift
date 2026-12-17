import Foundation

/// Where a title stands in A to Z, for a list already in memory. The database does
/// the same in SQL (`CatalogDB.titleOrder`): past a quotation mark or a bracket and
/// past The, A or An; then numbers and other alphabets, after Z both ways.
enum TitleOrder {
    private static let marks = CharacterSet(charactersIn: " \"'“”‘’«»([¡¿.…,#!*-")

    static func key(_ title: String) -> String {
        func bare(_ s: Substring) -> Substring {
            s.drop { $0.unicodeScalars.allSatisfy(marks.contains) }
        }
        let t = bare(title[...])
        for article in ["the ", "an ", "a "] where t.lowercased().hasPrefix(article) {
            let rest = bare(t.dropFirst(article.count))
            if !rest.isEmpty { return String(rest) }
        }
        return String(t)
    }

    static func sorted<T>(_ list: [T], descending: Bool = false, title: (T) -> String) -> [T] {
        list.map { item -> (item: T, key: String, tail: Bool) in
            let k = key(title(item))
            let first = k.first.map { String($0).folding(options: .diacriticInsensitive, locale: nil) } ?? ""
            return (item, k, !(first.first?.isASCII == true && first.first?.isLetter == true))
        }
        .sorted { a, b in
            if a.tail != b.tail { return b.tail }
            return a.key.localizedCaseInsensitiveCompare(b.key) == (descending ? .orderedDescending : .orderedAscending)
        }
        .map(\.item)
    }
}
