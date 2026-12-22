import Foundation

/// The persisted log cannot accept arbitrary strings, transcripts, device names, URLs or keys.
public enum DiagnosticSeverity: String, Codable, Sendable { case debug, info, warning, error }
public enum DiagnosticKind: String, Codable, Sendable {
    case applicationStarted, applicationStopped, applicationSuspended, applicationResumed, applicationError
    case microphonePermission, microphoneStarting, microphoneReady, microphoneRetry, microphoneBufferMissing, microphoneCaptured, microphoneStopped, microphoneError
    case recognitionStarting, recognitionWhisper, recognitionApple, recognitionMLX, recognitionRetry, recognitionCompleted, recognitionNoSpeech, recognitionCancelled, recognitionError
    case ttsStarting, ttsFish, ttsKokoro, ttsSystem, ttsFallback, ttsCompleted, ttsCancelled, ttsError
    case kokoroLoading, kokoroGenerated, kokoroError, playbackStarted, playbackFinished, playbackError, playbackStopped
    case orbIdle, orbListening, orbThinking, orbSpeaking, orbError
    case phoneListenerStarting, phoneListenerReady, phoneListenerError, phoneConnected, phoneEnrolled, phoneRejected, phoneReport, phoneRevoked, phoneOffline, phoneStopped
}
public struct DiagnosticEvent: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let severity: DiagnosticSeverity
    public let kind: DiagnosticKind
    public let session: UUID?
    public let value: Int?
    public let secondary: Int?
    public init(kind: DiagnosticKind, severity: DiagnosticSeverity = .info, session: UUID? = nil,
                value: Int? = nil, secondary: Int? = nil, at timestamp: Date = .now) {
        self.id = UUID(); self.timestamp = timestamp; self.kind = kind; self.severity = severity
        self.session = session; self.value = value; self.secondary = secondary
    }
}
