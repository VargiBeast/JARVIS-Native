import Foundation

/// Private, in-memory contextual turns appear alongside ordinary persistent chat
/// messages. Keeping them separate from ConversationMessage is intentional:
/// connected inboxes, camera images and device data never become model history.
public struct SessionToolTurn: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let conversationID: UUID
    public let createdAt: Date
    public let request: String
    public var response: String
    public var state: State
    public var cards: [HUDPresentation]
    public var document: DynamicHUDDocument?
    public var image: Data?
    public var workspace: WorkspaceKind?

    public enum State: String, Sendable { case running, complete, failed, cancelled }

    public init(id: UUID = UUID(), conversationID: UUID, createdAt: Date = .now,
                request: String, response: String = "", state: State = .running,
                cards: [HUDPresentation] = [], document: DynamicHUDDocument? = nil, image: Data? = nil, workspace: WorkspaceKind? = nil) {
        self.id = id; self.conversationID = conversationID; self.createdAt = createdAt
        self.request = request; self.response = response; self.state = state
        self.cards = cards; self.document = document; self.image = image; self.workspace = workspace
    }
}

public enum UnifiedTranscriptItem: Identifiable, Equatable, Sendable {
    case message(ConversationMessage)
    case tool(SessionToolTurn)

    public var id: UUID {
        switch self { case .message(let message): message.id; case .tool(let turn): turn.id }
    }
    public var createdAt: Date {
        switch self { case .message(let message): message.createdAt; case .tool(let turn): turn.createdAt }
    }

    public static func merge(conversation: Conversation?, toolTurns: [SessionToolTurn]) -> [Self] {
        guard let conversation else { return [] }
        let messages = conversation.messages.map(Self.message)
        let tools = toolTurns.filter { $0.conversationID == conversation.id }.map(Self.tool)
        return (messages + tools).enumerated().sorted {
            if $0.element.createdAt == $1.element.createdAt { return $0.offset < $1.offset }
            return $0.element.createdAt < $1.element.createdAt
        }.map(\.element)
    }
}
