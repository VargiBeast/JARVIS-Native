import JARVISCore
import os

public enum JARVISLogCategory: String, Sendable {
    case application
    case systemMetrics
    case generation
}

public struct JARVISLogger: Sendable {
    private let logger: Logger

    public init(category: JARVISLogCategory) {
        logger = Logger(subsystem: JARVISIdentity.bundleIdentifier, category: category.rawValue)
    }

    public func debug(_ message: String) {
        logger.debug("\(message, privacy: .private)")
    }

    public func info(_ message: String) {
        logger.info("\(message, privacy: .private)")
    }

    public func warning(_ message: String) {
        logger.warning("\(message, privacy: .private)")
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .private)")
    }
}
