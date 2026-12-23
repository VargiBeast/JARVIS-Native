import Foundation
import Security

public enum FishAPIKeySource: String, Sendable, Equatable {
    case environment
    case keychain
    case missing
}

public enum FishAudioCredentialStore {
    public static let service = "JARVIS-FISH-API-KEY"
    public static let preferredAccount = "JARVIS"

    public static func apiKey() -> String? { resolve().key }

    public static func resolve() -> (key: String?, source: FishAPIKeySource) {
        if let environmentKey = ProcessInfo.processInfo.environment["FISH_API_KEY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !environmentKey.isEmpty {
            return (environmentKey, .environment)
        }

        var accounts: [String] = [preferredAccount, NSUserName(), ""]
        let full = NSFullUserName()
        if !full.isEmpty { accounts.append(full) }

        var seen = Set<String>()
        for account in accounts {
            if seen.contains(account) { continue }
            seen.insert(account)
            if let key = readKeychain(account: account) { return (key, .keychain) }
        }
        if let key = readKeychainAnyAccount() { return (key, .keychain) }
        return (nil, .missing)
    }

    @discardableResult
    public static func saveAPIKey(_ key: String) throws -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw VoiceError.notConfigured("[Fish Audio] Cannot save an empty API key.")
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw VoiceError.notConfigured("[Fish Audio] API key encoding failed.")
        }
        let existingQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: preferredAccount
        ]
        let changes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let update = SecItemUpdate(existingQuery as CFDictionary, changes as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else {
            throw VoiceError.notConfigured("Keychain update failed. The existing key was retained.")
        }
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: preferredAccount,
            kSecAttrLabel as String: "J.A.R.V.I.S. Fish Audio API Key",
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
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
              !key.isEmpty else { return nil }
        return key
    }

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
              !key.isEmpty else { return nil }
        return key
    }
}

public enum VoicePhase: String, Codable, Sendable, Equatable {
    case idle, requestingMicrophone, listening, transcribing, processing, speaking, error
}

/// Shared rules for turn-taking, independent of the UI or microphone device.
public enum ContinuousVoicePolicy {
    public static func canRearm(active: Bool, suspended: Bool, phase: VoicePhase, busy: Bool) -> Bool {
        active && !suspended && phase == .idle && !busy
    }

    public static func shouldRecycleSilence(continuous: Bool, elapsedMs: Int, maximumMs: Int, speechMs: Int, minimumSpeechMs: Int) -> Bool {
        continuous && elapsedMs >= maximumMs && speechMs < minimumSpeechMs
    }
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
    case whisperCLI
    case appleSpeech
    case mlxWhisper
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .whisperCLI: return "Whisper CLI (local)"
        case .appleSpeech: return "Apple Speech"
        case .mlxWhisper: return "MLX Whisper"
        }
    }
}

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
    /// Path to whisper-cli binary (whisper.cpp).
    public var whisperCLIPath: String
    /// Path to ggml model file.
    public var whisperModelPath: String
    /// Language code for whisper-cli (`no`, `en`, `auto`, …).
    public var whisperLanguage: String
    public var latencyMode: String
    public var silenceTimeoutMs: Int
    public var minimumSpeechMs: Int
    public var maxRecordingMs: Int
    public var speechRMSThreshold: Float

    public init(
        autoSpeakEnabled: Bool = true,
        primaryTTS: TTSEngineKind = .fishAudio,
        fallbackTTS: TTSEngineKind = .kokoro,
        primarySTT: STTEngineKind = .whisperCLI,
        fishVoiceID: String = JARVISVoiceIDs.fishPrimary,
        fishModel: String = "s3-pro-free",
        fishBaseURL: String = "https://api.fish.audio",
        speechRate: Double = 1.0,
        kokoroVoice: String = "bm_george",
        kokoroPythonPath: String = "",
        mlxWhisperCommand: String = "mlx_whisper",
        whisperCLIPath: String = "/opt/homebrew/bin/whisper-cli",
        whisperModelPath: String = "~/.local/share/whisper/ggml-small.bin",
        whisperLanguage: String = "auto",
        latencyMode: String = "balanced",
        silenceTimeoutMs: Int = 1450,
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
        self.whisperCLIPath = whisperCLIPath
        self.whisperModelPath = whisperModelPath
        self.whisperLanguage = whisperLanguage
        self.latencyMode = latencyMode
        self.silenceTimeoutMs = silenceTimeoutMs
        self.minimumSpeechMs = minimumSpeechMs
        self.maxRecordingMs = maxRecordingMs
        self.speechRMSThreshold = speechRMSThreshold
    }

    // Decode each field independently to preserve older saved configurations.
    private enum CodingKeys: String, CodingKey {
        case autoSpeakEnabled
        case primaryTTS
        case fallbackTTS
        case primarySTT
        case fishVoiceID
        case fishModel
        case fishBaseURL
        case speechRate
        case kokoroVoice
        case kokoroPythonPath
        case mlxWhisperCommand
        case whisperCLIPath
        case whisperModelPath
        case whisperLanguage
        case latencyMode
        case silenceTimeoutMs
        case minimumSpeechMs
        case maxRecordingMs
        case speechRMSThreshold
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autoSpeakEnabled = (try? c.decode(Bool.self, forKey: .autoSpeakEnabled)) ?? autoSpeakEnabled
        primaryTTS = (try? c.decode(TTSEngineKind.self, forKey: .primaryTTS)) ?? primaryTTS
        fallbackTTS = (try? c.decode(TTSEngineKind.self, forKey: .fallbackTTS)) ?? fallbackTTS
        primarySTT = (try? c.decode(STTEngineKind.self, forKey: .primarySTT)) ?? primarySTT
        fishVoiceID = (try? c.decode(String.self, forKey: .fishVoiceID)) ?? fishVoiceID
        fishModel = (try? c.decode(String.self, forKey: .fishModel)) ?? fishModel
        fishBaseURL = (try? c.decode(String.self, forKey: .fishBaseURL)) ?? fishBaseURL
        speechRate = (try? c.decode(Double.self, forKey: .speechRate)) ?? speechRate
        kokoroVoice = (try? c.decode(String.self, forKey: .kokoroVoice)) ?? kokoroVoice
        kokoroPythonPath = (try? c.decode(String.self, forKey: .kokoroPythonPath)) ?? kokoroPythonPath
        mlxWhisperCommand = (try? c.decode(String.self, forKey: .mlxWhisperCommand)) ?? mlxWhisperCommand
        whisperCLIPath = (try? c.decode(String.self, forKey: .whisperCLIPath)) ?? whisperCLIPath
        whisperModelPath = (try? c.decode(String.self, forKey: .whisperModelPath)) ?? whisperModelPath
        whisperLanguage = (try? c.decode(String.self, forKey: .whisperLanguage)) ?? whisperLanguage
        latencyMode = (try? c.decode(String.self, forKey: .latencyMode)) ?? latencyMode
        silenceTimeoutMs = (try? c.decode(Int.self, forKey: .silenceTimeoutMs)) ?? silenceTimeoutMs
        minimumSpeechMs = (try? c.decode(Int.self, forKey: .minimumSpeechMs)) ?? minimumSpeechMs
        maxRecordingMs = (try? c.decode(Int.self, forKey: .maxRecordingMs)) ?? maxRecordingMs
        speechRMSThreshold = (try? c.decode(Float.self, forKey: .speechRMSThreshold)) ?? speechRMSThreshold
        if fishVoiceID.isEmpty { fishVoiceID = JARVISVoiceIDs.fishPrimary }
        if !speechRate.isFinite { speechRate = 1.0 }
        if !speechRMSThreshold.isFinite { speechRMSThreshold = 0.018 }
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
        if let v = env["WHISPER_CLI"], !v.isEmpty { config.whisperCLIPath = v }
        if let v = env["WHISPER_MODEL"], !v.isEmpty { config.whisperModelPath = v }
        if let v = env["WHISPER_LANG"], !v.isEmpty { config.whisperLanguage = v }
        if let v = env["JARVIS_AUTO_SPEAK"] {
            config.autoSpeakEnabled = !(v == "0" || v.lowercased() == "false")
        }
        if let v = env["JARVIS_STT"]?.lowercased() {
            if v.contains("apple") { config.primarySTT = .appleSpeech }
            else if v.contains("mlx") { config.primarySTT = .mlxWhisper }
            else if v.contains("whisper") { config.primarySTT = .whisperCLI }
        }
        if let v = env["JARVIS_SILENCE_MS"], let n = Int(v) { config.silenceTimeoutMs = n }
        if let v = env["JARVIS_MAX_RECORD_MS"], let n = Int(v) { config.maxRecordingMs = n }
        if config.fishVoiceID.isEmpty {
            config.fishVoiceID = JARVISVoiceIDs.fishPrimary
        }
        return config
    }

    public var hasFishAPIKey: Bool { fishAPIKey != nil }
    public var fishAPIKey: String? { FishAudioCredentialStore.apiKey() }
    public var fishAPIKeySource: FishAPIKeySource { FishAudioCredentialStore.resolve().source }

    public static var voiceDebugEnabled: Bool {
        let v = ProcessInfo.processInfo.environment["JARVIS_VOICE_DEBUG"]?.lowercased()
        return v == "1" || v == "true" || v == "yes"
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
            return "[STT] No speech detected"
        case .fishAudioUnauthorized:
            return "[Fish Audio] API key missing or invalid. Save it in Settings or set FISH_API_KEY."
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

public extension VoiceConfiguration {
    /// Explicit voice preferences first, but Kokoro is always available as a
    /// local fallback candidate before the final system-voice safety net.
    func speechChain(allowFish: Bool) -> [TTSEngineKind] {
        var chain: [TTSEngineKind] = []
        let first: TTSEngineKind = primaryTTS == .fishAudio && !allowFish ? .kokoro : primaryTTS
        for engine in [first, .kokoro, fallbackTTS == .fishAudio && !allowFish ? .kokoro : fallbackTTS, .system] {
            guard (allowFish || engine != .fishAudio), !chain.contains(engine) else { continue }
            chain.append(engine)
        }
        return chain
    }
}
