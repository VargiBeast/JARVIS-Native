import Foundation

/// Finds a command from a few letters. Order: starts with it, a word starts with it, contains it.
public enum PaletteSearch {
    public static func rank(_ query: String, in items: [(title: String, keywords: String)]) -> [Int] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return Array(items.indices) }
        var found: [(index: Int, score: Int)] = []
        for (index, item) in items.enumerated() {
            let title = item.title.lowercased(), all = title + " " + item.keywords.lowercased()
            guard words.allSatisfy({ all.contains($0) }) else { continue }
            let first = words[0]
            let score = title.hasPrefix(first) ? 0 : title.contains(" " + first) ? 1 : title.contains(first) ? 2 : 3
            found.append((index, score))
        }
        found.sort { left, right in left.score == right.score ? left.index < right.index : left.score < right.score }
        return found.map(\.index)
    }
}
