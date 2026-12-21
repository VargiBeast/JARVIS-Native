import XCTest
@testable import JARVISCore
@testable import JARVISServices

final class VoiceTests: XCTestCase {
    func testSentenceSplit() {
        let parts = FishAudioService.splitSentences("Hello there. How are you? Fine!")
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[0], "Hello there.")
        XCTAssertEqual(parts[1], "How are you?")
        XCTAssertEqual(parts[2], "Fine!")
    }

    func testSentenceSplitMultipleTerminators() {
        let parts = FishAudioService.splitSentences("Wait! Really? Yes. Okay")
        XCTAssertEqual(parts.count, 4)
        XCTAssertEqual(parts[0], "Wait!")
        XCTAssertEqual(parts[1], "Really?")
        XCTAssertEqual(parts[2], "Yes.")
        XCTAssertEqual(parts[3], "Okay")
    }

    func testSentenceSplitTrailingTextAndEmpty() {
        XCTAssertEqual(FishAudioService.splitSentences(""), [])
        XCTAssertEqual(FishAudioService.splitSentences("   "), [])
        let single = FishAudioService.splitSentences("Just one sentence without terminator")
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0], "Just one sentence without terminator")
    }

    func testSentenceSplitSingleWithTerminator() {
        let parts = FishAudioService.splitSentences("Done.")
        XCTAssertEqual(parts, ["Done."])
    }

    func testDefaultFishVoiceID() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.fishVoiceID, JARVISVoiceIDs.fishPrimary)
        XCTAssertEqual(JARVISVoiceIDs.fishPrimary, "05b36da8574341d0803391491850db20")
    }

    func testVoiceConfigurationDefaults() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.fishModel, "s3-pro-free")
        XCTAssertTrue(config.autoSpeakEnabled)
        XCTAssertEqual(config.primaryTTS, .fishAudio)
        XCTAssertEqual(config.fallbackTTS, .kokoro)
        XCTAssertEqual(config.primarySTT, .appleSpeech)
        XCTAssertGreaterThan(config.silenceTimeoutMs, 0)
        XCTAssertGreaterThan(config.maxRecordingMs, config.silenceTimeoutMs)
    }

    func testProviderSelectionOrder() {
        XCTAssertEqual(TTSEngineKind.fishAudio.displayName, "Fish Audio S3 Pro")
        XCTAssertEqual(TTSEngineKind.kokoro.displayName, "Kokoro (local)")
        XCTAssertEqual(TTSEngineKind.system.displayName, "System (AVSpeech)")
    }

    func testVoiceErrorMessagesIdentifyComponent() {
        XCTAssertTrue(VoiceError.microphonePermissionDenied.localizedDescription.contains("Microphone"))
        XCTAssertTrue(VoiceError.fishAudioUnauthorized.localizedDescription.contains("Fish"))
        XCTAssertTrue(VoiceError.emptyTranscript.localizedDescription.contains("STT"))
        XCTAssertTrue(VoiceError.kokoroUnavailable("x").localizedDescription.contains("Kokoro"))
        XCTAssertTrue(VoiceError.recordingFailed("x").localizedDescription.contains("Recording"))
    }

    func testVoicePhaseEquatable() {
        XCTAssertEqual(VoicePhase.idle, VoicePhase.idle)
        XCTAssertNotEqual(VoicePhase.listening, VoicePhase.speaking)
    }

    func testAssistantStateAllowsListeningAndSpeaking() {
        XCTAssertTrue(AssistantState.idle.canTransition(to: .listening))
        XCTAssertTrue(AssistantState.thinking.canTransition(to: .speaking))
        XCTAssertTrue(AssistantState.speaking.canTransition(to: .listening))
    }

    func testFromEnvironmentPreservesDefaultVoice() {
        let config = VoiceConfiguration.fromEnvironment()
        XCTAssertFalse(config.fishVoiceID.isEmpty)
        XCTAssertEqual(config.fishVoiceID, JARVISVoiceIDs.fishPrimary)
    }

    func testFishCredentialStoreServiceConstants() {
        XCTAssertEqual(FishAudioCredentialStore.service, "JARVIS-FISH-API-KEY")
        XCTAssertEqual(FishAudioCredentialStore.preferredAccount, "JARVIS")
    }

    func testFishKeySourceEnum() {
        XCTAssertEqual(FishAPIKeySource.missing.rawValue, "missing")
        XCTAssertEqual(FishAPIKeySource.keychain.rawValue, "keychain")
        XCTAssertEqual(FishAPIKeySource.environment.rawValue, "environment")
    }

    /// Confirms primary→fallback only; system is not an implicit third tier in configuration defaults.
    func testDefaultFallbackIsKokoroNotSystem() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.primaryTTS, .fishAudio)
        XCTAssertEqual(config.fallbackTTS, .kokoro)
        XCTAssertNotEqual(config.fallbackTTS, .system)
    }
}
