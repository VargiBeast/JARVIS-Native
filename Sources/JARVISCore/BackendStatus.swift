public enum BackendStatus: String, CaseIterable, Equatable, Sendable {
    case notConfigured
    case connecting
    case connected
    case disconnected
    case unavailable

    public var title: String {
        switch self {
        case .notConfigured: "Ollama"
        case .connecting: "Checking Ollama"
        case .connected: "Ollama connected"
        case .disconnected: "Ollama disconnected"
        case .unavailable: "Ollama unavailable"
        }
    }

    public var detail: String {
        switch self {
        case .notConfigured: "Not checked"
        case .connecting: "Checking local service"
        case .connected: "Local service reachable"
        case .disconnected: "Local service not reachable"
        case .unavailable: "Service returned an invalid response"
        }
    }

    public var isConnected: Bool {
        self == .connected
    }
}
