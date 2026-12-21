import Foundation
import os

public struct JARVISLogger: Sendable {

    public enum Category: String, Sendable {
        case application
        case generation
        case systemMetrics
    }

    private let logger: Logger

    private static let voiceLogger = Logger(
        subsystem: "com.jarvis.native",
        category: "voice"
    )

    public init(category: Category) {
        self.logger = Logger(
            subsystem: "com.jarvis.native",
            category: category.rawValue
        )
    }

    // Instance logging for application services.

    public func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }

    public func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }

    // Static logging for voice services.

    public static func info(_ message: String) {
        voiceLogger.info("\(message, privacy: .public)")
    }

    public static func error(_ message: String) {
        voiceLogger.error("\(message, privacy: .public)")
    }

    public static func debug(_ message: String) {
        voiceLogger.debug("\(message, privacy: .public)")
    }
}
