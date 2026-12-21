import Foundation
import Security

public enum FishAPIKeySource: String, Sendable, Equatable {
    case environment
    case keychain
    case missing
}

/// Secure Fish Audio credential access.
/// Service: `JARVIS-FISH-API-KEY`. Prefer account `JARVIS`; also probe common accounts.
public enum FishAudioCredentialStore {
    public static let service = "JARVIS-FISH-API-KEY"
    public static let preferredAccount = "JARVIS"

    /// Resolve API key without logging its value.
    public static func apiKey() -> String? {
        resolve().key
    }

    public static func resolve() -> (key: String?, source: FishAPIKeySource) {
        if let environmentKey = ProcessInfo.processInfo.environment["FISH_API_KEY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !environmentKey.isEmpty {
            return (environmentKey, .environment)
        }

        // Preferred account first, then common variants, then any item for this service.
        var accounts: [String] = [preferredAccount, NSUserName(), ""]
        let full = NSFullUserName()
        if !full.isEmpty { accounts.append(full) }

        var seen = Set<String>()
        for account in accounts {
            if seen.contains(account) { continue }
            seen.insert(account)
            if let key = readKeychain(account: account) {
                return (key, .keychain)
            }
        }

        if let key = readKeychainAnyAccount() {
            return (key, .keychain)
        }

        return (nil, .missing)
    }

    /// Persist key under service `JARVIS-FISH-API-KEY` / account `JARVIS`.
    /// Never log the key value.
    @discardableResult
    public static func saveAPIKey(_ key: String) throws -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw VoiceError.notConfigured("[Fish Audio] Cannot save an empty API key.")
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw VoiceError.notConfigured("[Fish Audio] API key encoding failed.")
        }

        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: preferredAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: preferredAccount,
            kSecAttrLabel as String: "J.A.R.V.I.S. Fish Audio API Key",
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw VoiceError.notConfigured("[Fish Audio] Keychain save failed (OSStatus \(status)).")
        }
        return true
    }

    public static func deleteAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: preferredAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func readKeychain(account: String) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        query[kSecAttrAccount as String] = account

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return nil
        }
        return key
    }

    /// Last-resort: any generic password for this service (ignore account).
    private static func readKeychainAnyAccount() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return nil
        }
        return key
    }
}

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

/// Selected J.A.R.V.I.S. primary Fish Audio voice (do not substitute).
public enum JARVISVoiceIDs {
    public static let fishPrimary = "05b36da8574341d0803391491850db20"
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
    public var silenceTimeoutMs: Int
    public var minimumSpeechMs: Int
    public var maxRecordingMs: Int
    public var speechRMSThreshold: Float

    public init(
        autoSpeakEnabled: Bool = true,
        primaryTTS: TTSEngineKind = .fishAudio,
        fallbackTTS: TTSEngineKind = .kokoro,
        primarySTT: STTEngineKind = .appleSpeech,
        fishVoiceID: String = JARVISVoiceIDs.fishPrimary,
        fishModel: String = "s3-pro-free",
        fishBaseURL: String = "https://api.fish.audio",
        speechRate: Double = 1.0,
        kokoroVoice: String = "bm_george",
        kokoroPythonPath: String = "",
        mlxWhisperCommand: String = "mlx_whisper",
        latencyMode: String = "balanced",
        silenceTimeoutMs: Int = 1200,
        minimumSpeechMs: Int = 350,
        maxRecordingMs: Int = 30_000,
        speechRMSThreshold: Float = 0.018
    ) {
        self.autoSpeakEnabled = autoSpeakEnabled
        self.primaryTTS = primaryTTS
        self.fallbackTTS = fallbackTTS
        self.primarySTT = primarySTT
        self.fishVoiceID = fishVoiceID.isEmpty ? JARVISVoiceIDs.fishPrimary : fishVoiceID
        self.fishModel = fishModel
        self.fishBaseURL = fishBaseURL
        self.speechRate = speechRate
        self.kokoroVoice = kokoroVoice
        self.kokoroPythonPath = kokoroPythonPath
        self.mlxWhisperCommand = mlxWhisperCommand
        self.latencyMode = latencyMode
        self.silenceTimeoutMs = silenceTimeoutMs
        self.minimumSpeechMs = minimumSpeechMs
        self.maxRecordingMs = maxRecordingMs
        self.speechRMSThreshold = speechRMSThreshold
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
        if let v = env["JARVIS_STT"], v.lowercased().contains("mlx") {
            config.primarySTT = .mlxWhisper
        }
        if let v = env["JARVIS_SILENCE_MS"], let n = Int(v) { config.silenceTimeoutMs = n }
        if let v = env["JARVIS_MAX_RECORD_MS"], let n = Int(v) { config.maxRecordingMs = n }
        if config.fishVoiceID.isEmpty {
            config.fishVoiceID = JARVISVoiceIDs.fishPrimary
        }
        return config
    }

    public var hasFishAPIKey: Bool {
        fishAPIKey != nil
    }

    public var fishAPIKey: String? {
        FishAudioCredentialStore.apiKey()
    }

    public var fishAPIKeySource: FishAPIKeySource {
        FishAudioCredentialStore.resolve().source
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
    public var inputLevel: Float
    public var fishKeySource: String?
    public init(
        phase: VoicePhase = .idle,
        lastTranscript: String? = nil,
        lastError: String? = nil,
        activeEngine: String? = nil,
        usingFallback: Bool = false,
        metrics: VoiceMetrics = VoiceMetrics(),
        microphonePermissionGranted: Bool? = nil,
        inputLevel: Float = 0,
        fishKeySource: String? = nil
    ) {
        self.phase = phase
        self.lastTranscript = lastTranscript
        self.lastError = lastError
        self.activeEngine = activeEngine
        self.usingFallback = usingFallback
        self.metrics = metrics
        self.microphonePermissionGranted = microphonePermissionGranted
        self.inputLevel = inputLevel
        self.fishKeySource = fishKeySource
    }
}

public enum VoiceError: Error, LocalizedError, Sendable, Equatable {
    case microphonePermissionDenied
    case microphoneUnavailable
    case recordingFailed(String)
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
            return "[Microphone] Access denied. Enable in System Settings → Privacy & Security → Microphone."
        case .microphoneUnavailable:
            return "[Microphone] Device unavailable or invalid input format."
        case .recordingFailed(let message):
            return "[Recording] \(message)"
        case .transcriptionFailed(let message):
            return "[STT] \(message)"
        case .emptyTranscript:
            return "[STT] No speech detected. Hold the mic and speak clearly."
        case .fishAudioUnauthorized:
            return "[Fish Audio] API key missing or invalid. Save it in Settings (Keychain service JARVIS-FISH-API-KEY) or set FISH_API_KEY."
        case .fishAudioRateLimited:
            return "[Fish Audio] Rate limited."
        case .fishAudioFailed(let message):
            return "[Fish Audio] \(message)"
        case .kokoroUnavailable(let message):
            return "[Kokoro] \(message)"
        case .playbackFailed(let message):
            return "[Playback] \(message)"
        case .cancelled:
            return "Voice operation cancelled."
        case .notConfigured(let message):
            return message
        }
    }
}
