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
            return [.listening, .thinking, .executing, .error].contains(nextState)

        case .listening:
            return [.idle, .thinking, .error].contains(nextState)

        case .thinking:
            return [.idle, .listening, .speaking, .executing, .waiting, .error].contains(nextState)

        case .speaking:
            return [.idle, .listening, .thinking, .error].contains(nextState)

        case .executing:
            return [.idle, .listening, .thinking, .waiting, .error].contains(nextState)

        case .waiting:
            return [.idle, .listening, .thinking, .speaking, .executing, .error].contains(nextState)

        case .error:
            return nextState == .idle
        }
    }
}
