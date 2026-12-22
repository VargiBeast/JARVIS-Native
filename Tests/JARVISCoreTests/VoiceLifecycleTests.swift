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

private actor CountingRecognizer: SpeechRecognizing {
    private(set) var calls = 0
    func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        calls += 1
        return "Unexpected silence transcript"
    }
}

@Test @MainActor func continuousVoiceRecyclesSilentInputWithoutTranscribing() async throws {
    let speech = CountingRecognizer()
    let voice = VoiceCoordinator(configuration: VoiceConfiguration(maxRecordingMs: 3_000),
                                 microphone: FixtureMic(), recognizer: speech, broadcastTranscripts: false)
    await voice.beginListening(continuous: true)
    #expect(voice.status.phase == .listening)
    for _ in 0..<80 {
        if voice.status.phase != .listening { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    #expect(voice.status.phase == .idle)
    #expect(voice.status.lastError == nil)
    #expect(await speech.calls == 0)
    await voice.beginListening(continuous: true)
    #expect(voice.status.phase == .listening)
    await voice.cancelListening()
    #expect(voice.status.phase == .idle)
}

@Test func continuousVoiceOnlyRearmsWhenIdleAndNoWorkIsPending() {
    #expect(ContinuousVoicePolicy.canRearm(active: true, suspended: false, phase: .idle, busy: false))
    #expect(!ContinuousVoicePolicy.canRearm(active: false, suspended: false, phase: .idle, busy: false))
    #expect(!ContinuousVoicePolicy.canRearm(active: true, suspended: true, phase: .idle, busy: false))
    #expect(!ContinuousVoicePolicy.canRearm(active: true, suspended: false, phase: .idle, busy: true))
    let busyPhases: [VoicePhase] = [.requestingMicrophone, .listening, .transcribing, .processing, .speaking, .error]
    for phase in busyPhases {
        #expect(!ContinuousVoicePolicy.canRearm(active: true, suspended: false, phase: phase, busy: false))
    }
    #expect(ContinuousVoicePolicy.shouldRecycleSilence(continuous: true, elapsedMs: 3000, maximumMs: 3000, speechMs: 0, minimumSpeechMs: 350))
    #expect(!ContinuousVoicePolicy.shouldRecycleSilence(continuous: false, elapsedMs: 3000, maximumMs: 3000, speechMs: 0, minimumSpeechMs: 350))
    #expect(!ContinuousVoicePolicy.shouldRecycleSilence(continuous: true, elapsedMs: 3000, maximumMs: 3000, speechMs: 350, minimumSpeechMs: 350))
}

@Test func continuousVoicePreferencePersistsWithoutGrantingAnActiveSession() throws {
    let suite = "jarvis.tests.continuous.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = NativePreferenceStore(defaults: defaults)
    #expect(!preferences.prefersContinuousVoice)
    preferences.saveContinuousVoice(true)
    #expect(NativePreferenceStore(defaults: defaults).prefersContinuousVoice)
    preferences.saveContinuousVoice(false)
    #expect(!NativePreferenceStore(defaults: defaults).prefersContinuousVoice)
}
