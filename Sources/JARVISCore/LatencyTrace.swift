import Foundation

public struct LatencyTrace: Equatable, Sendable {
    public var speechEndedAt: Date?
    public var transcriptAt: Date?
    public var firstSpokenWordAt: Date?

    public init(speechEndedAt: Date? = nil, transcriptAt: Date? = nil, firstSpokenWordAt: Date? = nil) {
        self.speechEndedAt = speechEndedAt
        self.transcriptAt = transcriptAt
        self.firstSpokenWordAt = firstSpokenWordAt
    }

    public var endToFirstWord: TimeInterval? {
        guard let speechEndedAt, let firstSpokenWordAt else { return nil }
        return firstSpokenWordAt.timeIntervalSince(speechEndedAt)
    }

    public var metLocalTarget: Bool {
        guard let value = endToFirstWord else { return false }
        return value <= 1.0
    }
}

public enum LatencyBenchmark {
    /// CI-measurable slice: local interpretation of a finished transcript.
    public static func interpretMilliseconds(_ phrases: [String]) -> Double {
        let start = Date()
        for phrase in phrases { _ = SemanticInterpreter.interpret(phrase) }
        return Date().timeIntervalSince(start) * 1000
    }
}
