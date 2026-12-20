import Foundation

public enum ConversationRole: String, Codable, Equatable, Sendable {
    case user
    case assistant
}

public enum MessageStatus: String, Codable, Equatable, Sendable {
    case complete
    case streaming
    case cancelled
    case failed
}

public struct ConversationMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let role: ConversationRole
    public var content: String
    public var status: MessageStatus
    public var errorMessage: String?
    public let createdAt: Date
    public var responseDurationSeconds: Double?
    public var timeToFirstTokenSeconds: Double?
    public var tokensPerSecond: Double?
    public var modelLoadDurationSeconds: Double?
    public var isColdStart: Bool?

    public init(
        id: UUID = UUID(),
        role: ConversationRole,
        content: String,
        status: MessageStatus = .complete,
        errorMessage: String? = nil,
        createdAt: Date = .now,
        responseDurationSeconds: Double? = nil,
        timeToFirstTokenSeconds: Double? = nil,
        tokensPerSecond: Double? = nil,
        modelLoadDurationSeconds: Double? = nil,
        isColdStart: Bool? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.status = status
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.responseDurationSeconds = responseDurationSeconds
        self.timeToFirstTokenSeconds = timeToFirstTokenSeconds
        self.tokensPerSecond = tokensPerSecond
        self.modelLoadDurationSeconds = modelLoadDurationSeconds
        self.isColdStart = isColdStart
    }
}

public struct Conversation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var messages: [ConversationMessage]
    public let createdAt: Date
    public var updatedAt: Date
    public var isSaved: Bool

    public init(
        id: UUID = UUID(),
        title: String = "New conversation",
        messages: [ConversationMessage] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isSaved: Bool = false
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isSaved = isSaved
    }
}
