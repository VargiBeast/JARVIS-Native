import Foundation

/// Stable local settings keys. Credentials are deliberately not part of this
/// store; the existing Keychain stores own them.
public struct NativePreferenceStore {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var localConfiguration: ModelConfiguration {
        let candidate = ModelConfiguration(host: defaults.string(forKey: "jarvis.ollama.host") ?? ModelConfiguration().host,
                                           model: defaults.string(forKey: "jarvis.ollama.model") ?? ModelConfiguration().model)
        return candidate.isLocalEndpoint && (try? candidate.validatedBaseURL()) != nil ? candidate : ModelConfiguration()
    }

    public var selectedConfiguration: ModelConfiguration {
        defaults.string(forKey: "jarvis.ai.provider") == "gemini" ? .gemini : localConfiguration
    }

    public func saveLocal(_ configuration: ModelConfiguration) {
        guard configuration.isLocalEndpoint, (try? configuration.validatedBaseURL()) != nil else { return }
        defaults.set(configuration.host, forKey: "jarvis.ollama.host")
        defaults.set(configuration.model, forKey: "jarvis.ollama.model")
    }

    public func saveSelected(_ configuration: ModelConfiguration) {
        if configuration.usesGemini {
            // Only save an explicitly selected provider; never infer consent
            // merely from an environment API key.
            defaults.set("gemini", forKey: "jarvis.ai.provider")
        } else if configuration.isLocalEndpoint, (try? configuration.validatedBaseURL()) != nil {
            saveLocal(configuration)
            defaults.set("ollama", forKey: "jarvis.ai.provider")
        }
    }

    public var performanceProfile: PerformanceProfile {
        PerformanceProfile(rawValue: defaults.string(forKey: "jarvis.ai.performance") ?? "") ?? .turbo
    }
    public func savePerformance(_ value: PerformanceProfile) { defaults.set(value.rawValue, forKey: "jarvis.ai.performance") }

    public var fastModel: String { defaults.string(forKey: "jarvis.ai.fastModel") ?? "" }
    public func saveFastModel(_ value: String) { defaults.set(value, forKey: "jarvis.ai.fastModel") }

    /// The preference survives restart, but an active microphone session never does.
    public var prefersContinuousVoice: Bool { defaults.bool(forKey: "jarvis.voice.continuous") }
    public func saveContinuousVoice(_ enabled: Bool) { defaults.set(enabled, forKey: "jarvis.voice.continuous") }

    public var automaticUpdateChecks: Bool { defaults.object(forKey: "jarvis.update.automatic") as? Bool ?? true }
    public func saveAutomaticUpdateChecks(_ enabled: Bool) { defaults.set(enabled, forKey: "jarvis.update.automatic") }
    public var downloadsUpdates: Bool { defaults.object(forKey: "jarvis.update.download") as? Bool ?? true }
    public func saveDownloadsUpdates(_ enabled: Bool) { defaults.set(enabled, forKey: "jarvis.update.download") }
    public var skippedUpdate: String? { defaults.string(forKey: "jarvis.update.skipped") }
    public func saveSkippedUpdate(_ version: String?) { defaults.set(version, forKey: "jarvis.update.skipped") }
    public var announcedUpdate: String? { defaults.string(forKey: "jarvis.update.announced") }
    public func saveAnnouncedUpdate(_ version: String) { defaults.set(version, forKey: "jarvis.update.announced") }
    /// The news to show once the new version is running.
    public var pendingUpdateNotes: [ReleaseNotes] { defaults.data(forKey: "jarvis.update.notes").flatMap { try? JSONDecoder().decode([ReleaseNotes].self, from: $0) } ?? [] }
    public func savePendingUpdateNotes(_ notes: [ReleaseNotes]) { defaults.set(try? JSONEncoder().encode(notes), forKey: "jarvis.update.notes") }
    public var includePreviewUpdates: Bool { defaults.object(forKey: "jarvis.update.previews") as? Bool ?? false }
    public func saveIncludePreviewUpdates(_ enabled: Bool) { defaults.set(enabled, forKey: "jarvis.update.previews") }
    public var lastUpdateCheck: Date? { defaults.object(forKey: "jarvis.update.lastCheck") as? Date }
    public func saveLastUpdateCheck(_ date: Date) { defaults.set(date, forKey: "jarvis.update.lastCheck") }

    public func loadInterfaceSound() -> InterfaceSoundPreferences { Self.readInterfaceSound(from: defaults) }
    public func saveInterfaceSound(_ preferences: InterfaceSoundPreferences) { Self.writeInterfaceSound(preferences, to: defaults) }

    public var liveSoundAwareness: Bool { defaults.object(forKey: "jarvis.voice.soundAwareness") as? Bool ?? true }
    public func saveLiveSoundAwareness(_ enabled: Bool) { defaults.set(enabled, forKey: "jarvis.voice.soundAwareness") }

    public var cloudSpeechAllowed: Bool { defaults.bool(forKey: "jarvis.voice.cloudConsent") }
    public func saveCloudSpeech(_ allowed: Bool) { defaults.set(allowed, forKey: "jarvis.voice.cloudConsent") }

    public func loadAmbient() -> AmbientPreferences {
        guard let data = defaults.data(forKey: "jarvis.ambient.preferences") else { return .init() }
        return (try? JSONDecoder().decode(AmbientPreferences.self, from: data)) ?? .init()
    }

    public func saveAmbient(_ preferences: AmbientPreferences) throws {
        defaults.set(try JSONEncoder().encode(preferences), forKey: "jarvis.ambient.preferences")
        defaults.set(preferences.appleMail, forKey: "jarvis.ambient.appleMail")
    }

    public func loadVoice(base: VoiceConfiguration = .fromEnvironment(),
                          environment: [String: String] = ProcessInfo.processInfo.environment) -> VoiceConfiguration {
        guard let data = defaults.data(forKey: "jarvis.voice.configuration"),
              var result = try? JSONDecoder().decode(VoiceConfiguration.self, from: data) else { return base }
        // Explicit launch environment values take precedence over saved values.
        if environment["FISH_VOICE_ID"] != nil { result.fishVoiceID = base.fishVoiceID }
        if environment["FISH_MODEL"] != nil { result.fishModel = base.fishModel }
        if environment["FISH_BASE_URL"] != nil { result.fishBaseURL = base.fishBaseURL }
        if environment["JARVIS_SPEECH_RATE"] != nil { result.speechRate = base.speechRate }
        if environment["KOKORO_VOICE"] != nil { result.kokoroVoice = base.kokoroVoice }
        if environment["KOKORO_PYTHON"] != nil { result.kokoroPythonPath = base.kokoroPythonPath }
        if environment["MLX_WHISPER_CMD"] != nil { result.mlxWhisperCommand = base.mlxWhisperCommand }
        if environment["WHISPER_CLI"] != nil { result.whisperCLIPath = base.whisperCLIPath }
        if environment["WHISPER_MODEL"] != nil { result.whisperModelPath = base.whisperModelPath }
        if environment["WHISPER_LANG"] != nil { result.whisperLanguage = base.whisperLanguage }
        if environment["JARVIS_STT"] != nil { result.primarySTT = base.primarySTT }
        if environment["JARVIS_AUTO_SPEAK"] != nil { result.autoSpeakEnabled = base.autoSpeakEnabled }
        if environment["JARVIS_SILENCE_MS"] != nil { result.silenceTimeoutMs = base.silenceTimeoutMs }
        if environment["JARVIS_MAX_RECORD_MS"] != nil { result.maxRecordingMs = base.maxRecordingMs }
        return result
    }

    public func saveVoice(_ configuration: VoiceConfiguration) throws {
        defaults.set(try JSONEncoder().encode(configuration), forKey: "jarvis.voice.configuration")
    }
}

public enum LaunchParticleQuality: String, CaseIterable, Identifiable, Sendable {
    case efficient, adaptive, ultra
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .efficient: "Efficient"
        case .adaptive: "Adaptive"
        case .ultra: "Ultra"
        }
    }
    public var initialCount: Int {
        switch self {
        case .efficient: 65_536
        case .adaptive: 262_144
        case .ultra: 524_288
        }
    }
    public var ceiling: Int {
        switch self {
        case .efficient: 262_144
        case .adaptive, .ultra: 1_048_576
        }
    }
}

extension NativePreferenceStore {
    public static func readInterfaceSound(from d: UserDefaults) -> InterfaceSoundPreferences {
        var p = InterfaceSoundPreferences()
        let prefix = "jarvis.sound."
        p.enabled = d.object(forKey: prefix + "enabled") as? Bool ?? p.enabled
        p.startupEnabled = d.object(forKey: prefix + "startup") as? Bool ?? p.startupEnabled
        p.effectsEnabled = d.object(forKey: prefix + "effects") as? Bool ?? p.effectsEnabled
        p.masterVolume = d.object(forKey: prefix + "masterVolume") as? Double ?? p.masterVolume
        p.startupVolume = d.object(forKey: prefix + "startupVolume") as? Double ?? p.startupVolume
        p.effectsVolume = d.object(forKey: prefix + "effectsVolume") as? Double ?? p.effectsVolume
        return p.normalized
    }

    public static func writeInterfaceSound(_ settings: InterfaceSoundPreferences, to d: UserDefaults) {
        let p = settings.normalized, prefix = "jarvis.sound."
        d.set(p.enabled, forKey: prefix + "enabled")
        d.set(p.startupEnabled, forKey: prefix + "startup")
        d.set(p.effectsEnabled, forKey: prefix + "effects")
        d.set(p.masterVolume, forKey: prefix + "masterVolume")
        d.set(p.startupVolume, forKey: prefix + "startupVolume")
        d.set(p.effectsVolume, forKey: prefix + "effectsVolume")
    }
}
