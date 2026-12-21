import XCTest
@testable import JARVISCore
@testable import JARVISServices

final class VoiceTests: XCTestCase {
    func testSentenceSplitBasic() {
        let parts = FishAudioService.splitSentences("Hello there. How are you? Fine!", maxChunkCharacters: 0)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[0], "Hello there.")
        XCTAssertEqual(parts[1], "How are you?")
        XCTAssertEqual(parts[2], "Fine!")
    }

    func testSentenceMergeForFewerNetworkBoundaries() {
        let parts = FishAudioService.splitSentences("Hello there. How are you? Fine!")
        // Default maxChunkCharacters merges short sentences into one continuous chunk.
        XCTAssertEqual(parts.count, 1)
        XCTAssertTrue(parts[0].contains("Hello there."))
        XCTAssertTrue(parts[0].contains("Fine!"))
    }

    func testSentenceSplitRespectsMaxChunk() {
        let longA = String(repeating: "A", count: 200) + "."
        let longB = String(repeating: "B", count: 200) + "."
        let parts = FishAudioService.splitSentences(longA + " " + longB, maxChunkCharacters: 220)
        XCTAssertEqual(parts.count, 2)
    }

    func testSentenceSplitEmptyAndSingle() {
        XCTAssertEqual(FishAudioService.splitSentences(""), [])
        XCTAssertEqual(FishAudioService.splitSentences("   "), [])
        XCTAssertEqual(FishAudioService.splitSentences("Done."), ["Done."])
    }

    func testDefaultFishVoiceID() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.fishVoiceID, JARVISVoiceIDs.fishPrimary)
        XCTAssertEqual(JARVISVoiceIDs.fishPrimary, "05b36da8574341d0803391491850db20")
    }

    func testFishFreeModelDefault() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.fishModel, "s3-pro-free")
        XCTAssertEqual(FishAudioService.recommendedFreeModel, "s3-pro-free")
        XCTAssertEqual(FishAudioService.recommendedPaidModel, "s3-pro")
    }

    func testVoiceConfigurationDefaults() {
        let config = VoiceConfiguration()
        XCTAssertTrue(config.autoSpeakEnabled)
        XCTAssertEqual(config.primaryTTS, .fishAudio)
        XCTAssertEqual(config.fallbackTTS, .kokoro)
        XCTAssertEqual(config.primarySTT, .appleSpeech)
        XCTAssertGreaterThan(config.silenceTimeoutMs, 0)
    }

    func testDefaultFallbackIsKokoroNotSystem() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.fallbackTTS, .kokoro)
        XCTAssertNotEqual(config.fallbackTTS, .system)
    }

    func testFishCredentialStoreServiceConstants() {
        XCTAssertEqual(FishAudioCredentialStore.service, "JARVIS-FISH-API-KEY")
        XCTAssertEqual(FishAudioCredentialStore.preferredAccount, "JARVIS")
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
}
