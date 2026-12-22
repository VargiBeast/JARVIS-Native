import Foundation
import Testing
@testable import JARVISCore

@Test func nativePreferencesRetainProviderAndLocalModelAcrossStoreInstances() throws {
    let suite = "jarvis.tests.settings.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let initial = NativePreferenceStore(defaults: defaults)
    let local = ModelConfiguration(host: "http://127.0.0.1:11434", model: "qwen3.5:9b")
    initial.saveSelected(local)
    initial.saveSelected(.gemini)
    initial.savePerformance(.quality)
    initial.saveFastModel("qwen3.5:4b")
    initial.saveCloudSpeech(true)
    let reloaded = NativePreferenceStore(defaults: defaults)
    #expect(reloaded.selectedConfiguration == .gemini)
    #expect(reloaded.localConfiguration == local)
    #expect(reloaded.performanceProfile == .quality)
    #expect(reloaded.fastModel == "qwen3.5:4b")
    #expect(reloaded.cloudSpeechAllowed)
    reloaded.saveSelected(local)
    #expect(NativePreferenceStore(defaults: defaults).selectedConfiguration == local)
}

@Test func olderAmbientAndVoiceSettingsMigrateWithoutResettingOtherValues() throws {
    let ambient = try JSONDecoder().decode(AmbientPreferences.self,
        from: Data(#"{"wakeEnabled":true,"phoneSharing":true,"weatherLabel":"Home","cloudContextSpeech":"invalid"}"#.utf8))
    #expect(ambient.wakeEnabled)
    #expect(ambient.phoneSharing)
    #expect(ambient.weatherLabel == "Home")
    #expect(!ambient.cloudContextSpeech)
    let voice = try JSONDecoder().decode(VoiceConfiguration.self,
        from: Data(#"{"autoSpeakEnabled":false,"fishVoiceID":"custom","whisperLanguage":"no","primaryTTS":"kokoro"}"#.utf8))
    #expect(!voice.autoSpeakEnabled)
    #expect(voice.fishVoiceID == "custom")
    #expect(voice.whisperLanguage == "no")
    #expect(voice.primaryTTS == .kokoro)
    let ambientRoundTrip = try JSONDecoder().decode(AmbientPreferences.self, from: JSONEncoder().encode(ambient))
    let voiceRoundTrip = try JSONDecoder().decode(VoiceConfiguration.self, from: JSONEncoder().encode(voice))
    #expect(ambientRoundTrip == ambient)
    #expect(voiceRoundTrip == voice)
}

@Test func voicePersistenceHonorsExplicitLaunchOverrides() throws {
    let suite = "jarvis.tests.voice.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = NativePreferenceStore(defaults: defaults)
    var saved = VoiceConfiguration(primaryTTS: .kokoro, whisperLanguage: "no")
    saved.autoSpeakEnabled = false
    try store.saveVoice(saved)
    let restored = NativePreferenceStore(defaults: defaults)
    #expect(restored.loadVoice(base: .init(), environment: [:]) == saved)
    let overridden = restored.loadVoice(base: .init(whisperLanguage: "en"), environment: ["WHISPER_LANG":"en"])
    #expect(overridden.whisperLanguage == "en")
    #expect(!overridden.autoSpeakEnabled)
    #expect(overridden.primaryTTS == .kokoro)
}

@Test func nativePreferencesRetainAmbientSettingsAndRejectInvalidLocalEndpoint() throws {
    let suite = "jarvis.tests.ambient.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = NativePreferenceStore(defaults: defaults)
    var preferences = AmbientPreferences()
    preferences.phoneSharing = true
    preferences.weatherLabel = "Home"
    try store.saveAmbient(preferences)
    #expect(NativePreferenceStore(defaults: defaults).loadAmbient() == preferences)
    store.saveSelected(ModelConfiguration(host: "https://example.com", model: "not-local"))
    #expect(store.selectedConfiguration == ModelConfiguration())
}
