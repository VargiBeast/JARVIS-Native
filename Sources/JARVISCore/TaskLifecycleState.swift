public enum TaskLifecycleState: String, CaseIterable, Sendable {
    case planned
    case running
    case completed
    case failed
    case unverified

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed:
            true
        case .planned, .running, .unverified:
            false
        }
    }
}
