import Foundation

public enum EngineError: Error, Equatable, LocalizedError, Sendable {
    case cancelled(CancellationID)
    case unavailable(engine: String)
    case invalidResponse(engine: String, reason: String)
    case operationFailed(engine: String, reason: String)

    public var cancellationID: CancellationID? {
        guard case .cancelled(let id) = self else { return nil }
        return id
    }

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            "Operation cancelled."
        case .unavailable(let engine):
            "\(engine) is unavailable."
        case .invalidResponse(let engine, let reason):
            "\(engine) returned an invalid response: \(reason)"
        case .operationFailed(let engine, let reason):
            "\(engine) failed: \(reason)"
        }
    }
}
