import Foundation

public struct RankedMemory: Equatable, Sendable {
    public var item: MemoryItem
    public var score: Double
    public var stale: Bool
    public init(item: MemoryItem, score: Double, stale: Bool) {
        self.item = item; self.score = score; self.stale = stale
    }
}

/// Local relevance, conflict and consolidation rules for long-term notes.
public enum MemoryRelevance {
    public static let staleAfter: TimeInterval = 120 * 24 * 60 * 60

    public static func tokens(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
    }

    public static func score(query: String, item: MemoryItem, now: Date = .now) -> RankedMemory {
        let queryTokens = tokens(query)
        let itemTokens = tokens(item.title + " " + item.content)
        let overlap = queryTokens.isEmpty ? 0 : Double(queryTokens.intersection(itemTokens).count) / Double(queryTokens.count)
        let age = max(0, now.timeIntervalSince(item.updatedAt))
        let recency = max(0.15, 1 - age / (365 * 24 * 60 * 60))
        let stale = age > staleAfter && overlap < 0.34
        return RankedMemory(item: item, score: overlap * 0.75 + recency * 0.25, stale: stale)
    }

    public static func recall(query: String, items: [MemoryItem], now: Date = .now, limit: Int = 4) -> [MemoryItem] {
        items.map { score(query: query, item: $0, now: now) }
            .filter { !$0.stale && $0.score >= 0.28 }
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map(\.item)
    }

    /// Newer notes win when two long-term notes share a title and disagree.
    public static func resolveConflicts(_ items: [MemoryItem]) -> [MemoryItem] {
        var kept: [String: MemoryItem] = [:]
        for item in items.sorted(by: { $0.updatedAt < $1.updatedAt }) {
            kept[item.title.lowercased()] = item
        }
        return kept.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    public static func consolidate(_ items: [MemoryItem]) -> [MemoryItem] {
        var merged: [String: MemoryItem] = [:]
        for item in resolveConflicts(items) {
            let key = tokens(item.title).sorted().joined(separator: " ")
            if var existing = merged[key] {
                if !existing.content.contains(item.content) {
                    existing.content = String((existing.content + "\n" + item.content).prefix(4000))
                    existing.updatedAt = max(existing.updatedAt, item.updatedAt)
                }
                merged[key] = existing
            } else {
                merged[key] = item
            }
        }
        return merged.values.sorted { $0.updatedAt > $1.updatedAt }
    }
}
