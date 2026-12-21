import Foundation
import os

public enum JARVISLogger {
    private static let logger = Logger(subsystem: "com.jarvis.native", category: "voice")

    public static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    public static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }

    public static func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }
}
