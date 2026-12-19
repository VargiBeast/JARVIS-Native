public enum AssistantState: String, CaseIterable, Hashable, Identifiable, Sendable {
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

    public func canTransition(to nextState: AssistantState) -> Bool {
        if self == nextState {
            return true
        }

        switch self {
        case .idle:
            [.listening, .thinking, .executing, .error].contains(nextState)
        case .listening:
            [.idle, .thinking, .error].contains(nextState)
        case .thinking:
            [.idle, .listening, .speaking, .executing, .waiting, .error].contains(nextState)
        case .speaking:
            [.idle, .listening, .thinking, .error].contains(nextState)
        case .executing:
            [.idle, .listening, .thinking, .waiting, .error].contains(nextState)
        case .waiting:
            [.idle, .listening, .thinking, .speaking, .executing, .error].contains(nextState)
        case .error:
            nextState == .idle
        }
    }
}
