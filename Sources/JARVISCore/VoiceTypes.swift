import Foundation

public enum VoicePhase: String, Codable, Sendable, Equatable {
    case idle, requestingMicrophone, listening, transcribing, processing, speaking, error
}

public enum TTSEngineKind: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case fishAudio, kokoro, system
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .fishAudio: return "Fish Audio S3 Pro"
        case .kokoro: return "Kokoro (local)"
        case .system: return "System (AVSpeech)"
        }
    }
}

public enum STTEngineKind: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case mlxWhisper, appleSpeech
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .mlxWhisper: return "MLX Whisper (local)"
        case .appleSpeech: return "Apple Speech (on-device)"
        }
    }
}

public struct VoiceConfiguration: Codable, Sendable, Equatable {
    public var autoSpeakEnabled: Bool
    public var primaryTTS: TTSEngineKind
    public var fallbackTTS: TTSEngineKind
    public var primarySTT: STTEngineKind
    public var fishVoiceID: String
    public var fishModel: String
    public var fishBaseURL: String
    public var speechRate: Double
    public var kokoroVoice: String
    public var kokoroPythonPath: String
    public var mlxWhisperCommand: String
    public var latencyMode: String

    public init(
        autoSpeakEnabled: Bool = true,
        primaryTTS: TTSEngineKind = .fishAudio,
        fallbackTTS: TTSEngineKind = .kokoro,
        primarySTT: STTEngineKind = .mlxWhisper,
        fishVoiceID: String = "",
        fishModel: String = "s3-pro",
        fishBaseURL: String = "https://api.fish.audio",
        speechRate: Double = 1.0,
        kokoroVoice: String = "bm_george",
        kokoroPythonPath: String = "",
        mlxWhisperCommand: String = "mlx_whisper",
        latencyMode: String = "balanced"
    ) {
        self.autoSpeakEnabled = autoSpeakEnabled
        self.primaryTTS = primaryTTS
        self.fallbackTTS = fallbackTTS
        self.primarySTT = primarySTT
        self.fishVoiceID = fishVoiceID
        self.fishModel = fishModel
        self.fishBaseURL = fishBaseURL
        self.speechRate = speechRate
        self.kokoroVoice = kokoroVoice
        self.kokoroPythonPath = kokoroPythonPath
        self.mlxWhisperCommand = mlxWhisperCommand
        self.latencyMode = latencyMode
    }

    public static func fromEnvironment() -> VoiceConfiguration {
        var config = VoiceConfiguration()
        let env = ProcessInfo.processInfo.environment
        if let v = env["FISH_VOICE_ID"], !v.isEmpty { config.fishVoiceID = v }
        if let v = env["FISH_MODEL"], !v.isEmpty { config.fishModel = v }
        if let v = env["FISH_BASE_URL"], !v.isEmpty { config.fishBaseURL = v }
        if let v = env["JARVIS_SPEECH_RATE"], let d = Double(v) { config.speechRate = d }
        if let v = env["KOKORO_VOICE"], !v.isEmpty { config.kokoroVoice = v }
        if let v = env["KOKORO_PYTHON"], !v.isEmpty { config.kokoroPythonPath = v }
        if let v = env["MLX_WHISPER_CMD"], !v.isEmpty { config.mlxWhisperCommand = v }
        if let v = env["JARVIS_AUTO_SPEAK"] {
            config.autoSpeakEnabled = !(v == "0" || v.lowercased() == "false")
        }
        return config
    }

    public var hasFishAPIKey: Bool {
        guard let key = ProcessInfo.processInfo.environment["FISH_API_KEY"] else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var fishAPIKey: String? {
        let key = ProcessInfo.processInfo.environment["FISH_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key, !key.isEmpty else { return nil }
        return key
    }
}

public struct VoiceMetrics: Codable, Sendable, Equatable {
    public var microphoneStartMs: Double?
    public var transcriptionMs: Double?
    public var timeToFirstTokenMs: Double?
    public var timeToFirstAudioMs: Double?
    public var speechGenerationMs: Double?
    public var playbackMs: Double?
    public var totalInteractionMs: Double?
    public var engineUsed: String?
    public var usedFallback: Bool
    public init(
        microphoneStartMs: Double? = nil,
        transcriptionMs: Double? = nil,
        timeToFirstTokenMs: Double? = nil,
        timeToFirstAudioMs: Double? = nil,
        speechGenerationMs: Double? = nil,
        playbackMs: Double? = nil,
        totalInteractionMs: Double? = nil,
        engineUsed: String? = nil,
        usedFallback: Bool = false
    ) {
        self.microphoneStartMs = microphoneStartMs
        self.transcriptionMs = transcriptionMs
        self.timeToFirstTokenMs = timeToFirstTokenMs
        self.timeToFirstAudioMs = timeToFirstAudioMs
        self.speechGenerationMs = speechGenerationMs
        self.playbackMs = playbackMs
        self.totalInteractionMs = totalInteractionMs
        self.engineUsed = engineUsed
        self.usedFallback = usedFallback
    }
}

public struct VoiceStatus: Codable, Sendable, Equatable {
    public var phase: VoicePhase
    public var lastTranscript: String?
    public var lastError: String?
    public var activeEngine: String?
    public var usingFallback: Bool
    public var metrics: VoiceMetrics
    public var microphonePermissionGranted: Bool?
    public init(
        phase: VoicePhase = .idle,
        lastTranscript: String? = nil,
        lastError: String? = nil,
        activeEngine: String? = nil,
        usingFallback: Bool = false,
        metrics: VoiceMetrics = VoiceMetrics(),
        microphonePermissionGranted: Bool? = nil
    ) {
        self.phase = phase
        self.lastTranscript = lastTranscript
        self.lastError = lastError
        self.activeEngine = activeEngine
        self.usingFallback = usingFallback
        self.metrics = metrics
        self.microphonePermissionGranted = microphonePermissionGranted
    }
}

public enum VoiceError: Error, LocalizedError, Sendable, Equatable {
    case microphonePermissionDenied
    case microphoneUnavailable
    case transcriptionFailed(String)
    case emptyTranscript
    case fishAudioUnauthorized
    case fishAudioRateLimited
    case fishAudioFailed(String)
    case kokoroUnavailable(String)
    case playbackFailed(String)
    case cancelled
    case notConfigured(String)

    public var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied:
            return "Microphone access denied. Enable it in System Settings → Privacy & Security → Microphone."
        case .microphoneUnavailable:
            return "Microphone is unavailable."
        case .transcriptionFailed(let message):
            return "Speech recognition failed: \(message)"
        case .emptyTranscript:
            return "No speech detected."
        case .fishAudioUnauthorized:
            return "Fish Audio API key missing or invalid. Set FISH_API_KEY."
        case .fishAudioRateLimited:
            return "Fish Audio rate limited. Retrying with fallback if available."
        case .fishAudioFailed(let message):
            return "Fish Audio error: \(message)"
        case .kokoroUnavailable(let message):
            return "Kokoro unavailable: \(message)"
        case .playbackFailed(let message):
            return "Playback failed: \(message)"
        case .cancelled:
            return "Voice operation cancelled."
        case .notConfigured(let message):
            return message
        }
    }
}
