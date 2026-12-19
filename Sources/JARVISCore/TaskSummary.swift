import Foundation

public struct TaskSummary: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let state: TaskLifecycleState
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        state: TaskLifecycleState,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.state = state
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var isTerminal: Bool {
        state.isTerminal
    }

    public var stateLabel: String {
        state.displayName
    }
}
