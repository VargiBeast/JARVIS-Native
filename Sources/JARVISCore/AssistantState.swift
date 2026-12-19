public enum AssistantState: String, CaseIterable, Identifiable, Sendable {
    case idle
    case listening
    case thinking
    case speaking
    case executing
    case waiting
    case error

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .idle: "Idle"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .speaking: "Speaking"
        case .executing: "Executing"
        case .waiting: "Waiting"
        case .error: "Error"
        }
    }
}
