public enum TaskLifecycleState: String, CaseIterable, Hashable, Codable, Sendable {
    case planned
    case running
    case completed
    case failed
    case cancelled
    case unverified

    public var displayName: String {
        switch self {
        case .planned: "Planned"
        case .running: "Running"
        case .completed: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        case .unverified: "Unverified"
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            true
        case .planned, .running, .unverified:
            false
        }
    }
}
