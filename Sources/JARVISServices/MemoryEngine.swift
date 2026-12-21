import Foundation
import JARVISCore

public enum MemoryEngineError: LocalizedError, Equatable, Sendable {
    case database(String)
    case invalidDatabase(String)
    case unsupportedSchemaVersion(Int)
    case importFailed(String)

    public var errorDescription: String? {
        switch self {
        case .database(let detail): "Memory database error: \(detail)"
        case .invalidDatabase(let detail): "Invalid database: \(detail)"
        case .unsupportedSchemaVersion(let version): "Database schema version \(version) is newer than this application supports."
        case .importFailed(let detail): "Legacy import failed: \(detail)"
        }
    }
}

public struct LegacyImportResult: Equatable, Sendable {
    public let importedConversations: Int
    public let importedMessages: Int
    public let skippedDuplicates: Int

    public init(importedConversations: Int, importedMessages: Int, skippedDuplicates: Int) {
        self.importedConversations = importedConversations
        self.importedMessages = importedMessages
        self.skippedDuplicates = skippedDuplicates
    }
}

public protocol MemoryEngine: Sendable {
    func initialize() async throws
    func loadConversations() async throws -> [Conversation]
    func saveTurn(_ conversation: Conversation) async throws
    func saveConversation(_ conversation: Conversation) async throws
    func saveMessage(_ message: ConversationMessage, conversationID: UUID, position: Int) async throws
    func deleteConversation(id: UUID) async throws
    func setConversationSaved(id: UUID, isSaved: Bool) async throws
    func loadMemories(tier: MemoryTier?) async throws -> [MemoryItem]
    func saveMemory(_ memory: MemoryItem) async throws
    func deleteMemory(id: UUID) async throws
    func search(query: String, limit: Int) async throws -> [MemorySearchResult]
    func applyRetention(now: Date) async throws -> Int
    func importLegacyDatabase(at url: URL) async throws -> LegacyImportResult

    /// Working-memory key-value context (session / task scratchpad). Not auto-injected into prompts in M3.
    func loadWorkingContext() async throws -> [String: String]
    func setWorkingContext(key: String, value: String) async throws
    func clearWorkingContext(key: String?) async throws
}

extension MemoryEngine {
    public func saveTurn(_ conversation: Conversation) async throws {
        try await saveConversation(conversation)
        for index in conversation.messages.indices.suffix(2) {
            try await saveMessage(conversation.messages[index], conversationID: conversation.id, position: index)
        }
    }
}
