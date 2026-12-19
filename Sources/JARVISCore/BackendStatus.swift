public enum BackendStatus: String, CaseIterable, Equatable, Sendable {
    case notConfigured
    case connecting
    case connected
    case disconnected
    case unavailable

    public var title: String {
        switch self {
        case .notConfigured: "Foundation"
        case .connecting: "Connecting"
        case .connected: "Online"
        case .disconnected: "Offline"
        case .unavailable: "Unavailable"
        }
    }

    public var detail: String {
        switch self {
        case .notConfigured: "No backend"
        case .connecting: "Checking backend"
        case .connected: "Ready to assist"
        case .disconnected: "Backend disconnected"
        case .unavailable: "Backend unavailable"
        }
    }

    public var isConnected: Bool {
        self == .connected
    }
}
