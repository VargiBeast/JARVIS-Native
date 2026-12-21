import Foundation
import Testing
import JARVISServices
import JARVISCore

private actor FixtureMic: MicrophoneCapturing {
    func requestPermission() async -> Bool { true }
    func startRecording() async throws {}
    func stopRecording() async throws -> Data { Data(repeating: 1, count: 100) }
    func cancel() async {}
    func currentLevel() async -> Float { 0 }
}

private actor HeldTranscript: SpeechRecognizing {
    var waiting: CheckedContinuation<String, Never>?
    func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        await withCheckedContinuation { waiting = $0 }
    }
    var started: Bool { waiting != nil }
    func finish() { waiting?.resume(returning: "Open Chrome"); waiting = nil }
}

@Test @MainActor func cancelledTranscriptCannotDispatchCommands() async throws {
    let speech = HeldTranscript()
    let voice = VoiceCoordinator(microphone: FixtureMic(), recognizer: speech)
    #expect(!voice.allowCloudSpeech)
    await voice.beginListening()
    let capture = Task { await voice.endListeningAndTranscribe() }
    for _ in 0..<100 {
        let ready = await speech.started
        if ready { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(await speech.started)
    await voice.cancelListening()
    await speech.finish()
    let result = await capture.value
    #expect(result == nil)
    #expect(voice.status.phase == .idle)
}

@Test func longSentencesRespectAudioChunkBoundaries() {
    let input = String(repeating: "é", count: 501)
    let chunks = FishAudioService.splitSentences(input, maxChunkCharacters: 120)
    #expect(chunks.allSatisfy { $0.count <= 120 })
    #expect(chunks.joined() == input)
}
