import Foundation

public enum MemoryTier: String, Codable, CaseIterable, Sendable {
    case conversation
    case working
    case longTerm
}

public struct MemoryItem: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var content: String
    public var tier: MemoryTier
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        content: String,
        tier: MemoryTier = .longTerm,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.tier = tier
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct MemorySearchResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: MemorySearchKind
    public let title: String
    public let snippet: String
    public let conversationID: UUID?
    public let messageID: UUID?

    public init(
        id: UUID,
        kind: MemorySearchKind,
        title: String,
        snippet: String,
        conversationID: UUID? = nil,
        messageID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.snippet = snippet
        self.conversationID = conversationID
        self.messageID = messageID
    }
}

public enum MemorySearchKind: String, Equatable, Sendable {
    case conversation
    case memory
}

public struct GenerationPerformanceMetrics: Equatable, Sendable {
    public let generationID: UUID
    public let status: MessageStatus
    public let submittedAt: Date
    public var responseDurationSeconds: Double?
    public var timeToFirstTokenSeconds: Double?
    public var tokensPerSecond: Double?
    public var modelLoadDurationSeconds: Double?

    public init(
        generationID: UUID,
        status: MessageStatus,
        submittedAt: Date,
        responseDurationSeconds: Double? = nil,
        timeToFirstTokenSeconds: Double? = nil,
        tokensPerSecond: Double? = nil,
        modelLoadDurationSeconds: Double? = nil
    ) {
        self.generationID = generationID
        self.status = status
        self.submittedAt = submittedAt
        self.responseDurationSeconds = responseDurationSeconds
        self.timeToFirstTokenSeconds = timeToFirstTokenSeconds
        self.tokensPerSecond = tokensPerSecond
        self.modelLoadDurationSeconds = modelLoadDurationSeconds
    }
}
