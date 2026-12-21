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
