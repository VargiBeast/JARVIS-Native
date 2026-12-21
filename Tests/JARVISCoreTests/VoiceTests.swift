import XCTest
@testable import JARVISCore
@testable import JARVISServices

final class VoiceTests: XCTestCase {
    func testSentenceSplit() {
        let parts = FishAudioService.splitSentences("Hello there. How are you? Fine!")
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[0], "Hello there.")
    }

    func testVoiceConfigurationDefaults() {
        let config = VoiceConfiguration()
        XCTAssertEqual(config.fishModel, "s3-pro")
        XCTAssertTrue(config.autoSpeakEnabled)
        XCTAssertEqual(config.primaryTTS, .fishAudio)
        XCTAssertEqual(config.fallbackTTS, .kokoro)
    }

    func testVoiceErrorMessages() {
        XCTAssertFalse(VoiceError.microphonePermissionDenied.localizedDescription.isEmpty)
        XCTAssertFalse(VoiceError.fishAudioUnauthorized.localizedDescription.isEmpty)
        XCTAssertFalse(VoiceError.emptyTranscript.localizedDescription.isEmpty)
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
