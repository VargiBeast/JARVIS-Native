import Combine
import Foundation
import JARVISCore

/// One microphone session, one recognition task, one ordered playback session.
@MainActor
public final class VoiceCoordinator: ObservableObject {
    @Published public private(set) var status = VoiceStatus()
    @Published public var configuration: VoiceConfiguration
    @Published public private(set) var outputLevel: Float = 0
    @Published public private(set) var microphoneHealth: MicrophoneHealth?
    @Published public var soundAwarenessEnabled = true {
        didSet {
            if !soundAwarenessEnabled {
                soundScene = nil
                Task { [microphone] in await microphone.configureSoundAwareness(false) }
            }
        }
    }
    @Published public private(set) var soundScene: LiveSoundScene?
    private var meterTask: Task<Void, Never>?
    private let broadcastTranscripts: Bool
    private let microphone: any MicrophoneCapturing
    private let recognizer: any SpeechRecognizing
    private let fish: FishAudioService
    private let kokoro: KokoroService
    private let playback: SpeechPlaybackService
    @Published public var allowCloudSpeech = false { didSet { if !allowCloudSpeech { stopSpeaking() } } }
    public var beforeListening: (@MainActor () -> Void)?
    public var beforeSpeaking: (@MainActor () -> Void)?
    private var captureID = UUID(), speechID = UUID()
    private var cancellingCapture = false
    private var playbackStop: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var vadTask: Task<Void, Never>?
    private var captureTask: Task<String?, Never>?
    private var interactionStarted: ContinuousClock.Instant?
    private var speechEnded: ContinuousClock.Instant?
    /// From the user's last word to the first word of the answer.
    @Published public private(set) var firstWordMs: Double?
    /// The sound of the last spoken request, for a model that can hear. Memory only.
    public private(set) var lastUtterance: Data?
    private var sentenceFeed = SentenceFeed()
    private var sentences: AsyncStream<String>.Continuation?
    private var feedID: UUID?
    private var endedFeed: UUID?

    public func roomClip() async -> SoundClip? { await microphone.roomClip() }

    public init(configuration: VoiceConfiguration = .fromEnvironment(),
                microphone: (any MicrophoneCapturing)? = nil,
                recognizer: (any SpeechRecognizing)? = nil,
                fish: FishAudioService = FishAudioService(), kokoro: KokoroService = KokoroService(),
                playback: SpeechPlaybackService = SpeechPlaybackService(), broadcastTranscripts: Bool = true) {
        var config = configuration
        if config.fishVoiceID.isEmpty { config.fishVoiceID = JARVISVoiceIDs.fishPrimary }
        if config.fishModel.isEmpty || config.fishModel == "s2.1-pro-free" { config.fishModel = FishAudioService.recommendedFreeModel }
        self.configuration = config; self.broadcastTranscripts = broadcastTranscripts
        self.microphone = microphone ?? MicrophoneService(); self.recognizer = recognizer ?? HybridSpeechRecognitionService()
        self.fish = fish; self.kokoro = kokoro; self.playback = playback
        refreshCredentialStatus()
    }
    public func refreshCredentialStatus() { status.fishKeySource = configuration.fishAPIKeySource.rawValue }
    public func refreshMicrophonePermission() async {
        status.microphonePermissionGranted = await microphone.requestPermission()
        DiagnosticLog.shared.record(.microphonePermission, value: status.microphonePermissionGranted == true ? 1 : 0)
    }

    public func beginListening(continuous: Bool = false) async {
        guard !cancellingCapture, captureTask == nil,
              ![.listening, .transcribing, .requestingMicrophone].contains(status.phase) else { return }
        beforeListening?()
        stopSpeaking()
        let session = UUID(); captureID = session
        vadTask?.cancel(); status.lastError = nil; status.lastTranscript = nil; status.metrics = .init()
        status.phase = .requestingMicrophone; status.inputLevel = 0; microphoneHealth = nil; soundScene = nil
        interactionStarted = .now
        let start = ContinuousClock.now
        do {
            await playbackStop?.value
            guard session == captureID else { return }
            try Task.checkCancellation()
            await microphone.configureSoundAwareness(continuous && soundAwarenessEnabled)
            guard session == captureID else { return }
            try await DiagnosticContext.$session.withValue(session) { try await microphone.startRecording() }
            guard session == captureID else { return }
            try Task.checkCancellation()
            status.microphonePermissionGranted = true
            status.metrics.microphoneStartMs = elapsedMs(since: start)
            microphoneHealth = await microphone.health()
            guard session == captureID else { return }
            status.phase = .listening
            DiagnosticLog.shared.record(.orbListening, session: session)
            startVADMonitor(session, continuous: continuous)
        } catch {
            guard session == captureID else { return }
            if error is CancellationError || Task.isCancelled {
                await microphone.cancel()
                if session == captureID { status.phase = .idle; status.inputLevel = 0; microphoneHealth = nil }
                return
            }
            status.phase = .error; status.lastError = error.localizedDescription
            if (error as? VoiceError) == .microphonePermissionDenied { status.microphonePermissionGranted = false }
            DiagnosticLog.shared.record(.microphoneError, .error, session: session, value: (error as NSError).code)
            DiagnosticLog.shared.record(.orbError, .warning, session: session)
        }
    }

    public func endListeningAndTranscribe() async -> String? {
        vadTask?.cancel(); vadTask = nil
        if status.phase == .requestingMicrophone { await cancelListening(); return nil }
        guard status.phase == .listening else { return nil }
        return await finishCaptureAndTranscribe()
    }
    public func cancelListening() async {
        guard !cancellingCapture else { return }
        cancellingCapture = true
        let cancelled = captureID; captureID = UUID()
        vadTask?.cancel(); vadTask = nil; captureTask?.cancel()
        await microphone.cancel()
        status.inputLevel = 0; microphoneHealth = nil; soundScene = nil
        if !broadcastTranscripts { status.lastTranscript = nil }
        if [.listening, .requestingMicrophone, .transcribing, .processing].contains(status.phase) { status.phase = .idle }
        cancellingCapture = false
        DiagnosticLog.shared.record(.recognitionCancelled, session: cancelled)
        DiagnosticLog.shared.record(.orbIdle, session: cancelled)
    }

    public func testKokoro() {
        speak("Good evening, boss. This is the local Kokoro voice test.", permitCloudForUtterance: false, testOnly: .kokoro)
    }
    public func speak(_ text: String, permitCloudForUtterance: Bool = true, testOnly: TTSEngineKind? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !cancellingCapture, ![.listening, .requestingMicrophone, .transcribing].contains(status.phase) else { return }
        beforeSpeaking?(); stopSpeaking()
        let session = UUID(); speechID = session
        status.phase = .speaking // reserve the audio output before async generation starts
        speakTask = Task { [weak self, stop = playbackStop] in
            await stop?.value
            guard !Task.isCancelled, let self, self.speechID == session else { return }
            await DiagnosticContext.$session.withValue(session) { await self.runSpeak(trimmed, permitCloud: permitCloudForUtterance, session: session, testOnly: testOnly) }
        }
    }
    /// Speaks a reply while it is still being written. Pass the whole text so far each time.
    public func feedSpeech(_ textSoFar: String, isFinal: Bool, id: UUID, permitCloud: Bool = true) {
        // An interrupted or failed reply must not start over from its first sentence.
        guard endedFeed != id else { return }
        if sentences == nil {
            guard !cancellingCapture, ![.listening, .requestingMicrophone, .transcribing].contains(status.phase) else { return }
            var preview = SentenceFeed()
            guard !preview.push(textSoFar, isFinal: isFinal).isEmpty else { return }
            beforeSpeaking?(); stopSpeaking()
            let session = UUID(); speechID = session; feedID = id
            status.phase = .speaking
            let (stream, continuation) = AsyncStream<String>.makeStream()
            sentences = continuation
            speakTask = Task { [weak self, stop = playbackStop] in
                await stop?.value
                guard !Task.isCancelled, let self, self.speechID == session else { return }
                await DiagnosticContext.$session.withValue(session) { await self.speakSentences(stream, permitCloud: permitCloud, session: session) }
            }
        }
        for sentence in sentenceFeed.push(textSoFar, isFinal: isFinal) { sentences?.yield(sentence) }
        if isFinal { sentences?.finish() }
    }

    private func speakSentences(_ stream: AsyncStream<String>, permitCloud: Bool, session: UUID) async {
        status.usingFallback = false; status.lastError = nil
        status.metrics.timeToFirstAudioMs = nil; status.metrics.playbackMs = nil
        refreshCredentialStatus()
        let config = configuration, allowFish = allowCloudSpeech && permitCloud, start = ContinuousClock.now
        var chain = config.speechChain(allowFish: allowFish)
        DiagnosticLog.shared.record(.ttsStarting)
        startMeter(session)
        defer { if speechID == session { meterTask?.cancel(); meterTask = nil; outputLevel = 0 } }
        for await sentence in stream {
            var spoken = false
            while !spoken, let engine = chain.first {
                guard speechID == session, !Task.isCancelled else { return }
                status.activeEngine = engine.displayName
                status.usingFallback = engine != config.primaryTTS
                do {
                    try await speakWithEngine(engine, text: sentence, configuration: config, allowFish: allowFish, start: start)
                    spoken = true
                } catch {
                    guard speechID == session, !Task.isCancelled, !(error is CancellationError), (error as? VoiceError) != .cancelled else { return }
                    status.lastError = engine.displayName + ": " + error.localizedDescription
                    DiagnosticLog.shared.record(.ttsError, .warning, value: (error as NSError).code)
                    // Keep the voice that works for the rest of the reply.
                    chain.removeFirst()
                }
            }
            guard spoken else { status.phase = .error; status.activeEngine = nil; endSentences(); return }
        }
        guard speechID == session, !Task.isCancelled else { return }
        if let interactionStarted { status.metrics.totalInteractionMs = elapsedMs(since: interactionStarted) }
        endSentences()
        status.phase = .idle
        DiagnosticLog.shared.record(.ttsCompleted)
    }

    private func startMeter(_ session: UUID) {
        meterTask = Task { [weak self, playback] in
            var smooth: Float = 0
            while !Task.isCancelled {
                let level = await playback.currentLevel()
                guard !Task.isCancelled, let self, self.speechID == session else { return }
                smooth = 0.55 * level + 0.45 * smooth
                self.outputLevel = smooth
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
            }
        }
    }

    private func endSentences() {
        sentences?.finish(); sentences = nil; sentenceFeed = SentenceFeed()
        if let feedID { endedFeed = feedID }
        feedID = nil
    }

    public func stopSpeaking() {
        endSentences()
        let old = speechID; speechID = UUID()
        speakTask?.cancel(); speakTask = nil; meterTask?.cancel(); meterTask = nil; outputLevel = 0
        playbackStop = Task { [playback, previous = playbackStop] in
            await previous?.value; await playback.stop()
        }
        if status.phase == .speaking {
            status.phase = .idle
            DiagnosticLog.shared.record(.ttsCancelled, session: old)
            DiagnosticLog.shared.record(.orbIdle, session: old)
        }
    }
    public func markProcessingComplete() { if status.phase == .processing { status.phase = .idle } }

    private func startVADMonitor(_ session: UUID, continuous: Bool) {
        vadTask?.cancel()
        let threshold = min(0.10, max(0.005, configuration.speechRMSThreshold))
        let silenceLimit = min(3000, max(900, configuration.silenceTimeoutMs))
        let minimum = min(1000, max(100, configuration.minimumSpeechMs))
        let maximum = min(60_000, max(3000, configuration.maxRecordingMs))
        vadTask = Task { [weak self] in
            guard let self else { return }
            var speech = 0, silence = 0, elapsed = 0, sceneTick = 0
            var noise: Float = 0.002
            // Transcription starts in the first pause, before it is certain that the person is done.
            var early: Task<String?, Never>?
            let ready = EarlyTranscript()
            defer { early?.cancel() }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                guard self.captureID == session, self.status.phase == .listening else { return }
                let level = await self.microphone.currentLevel()
                let health = await self.microphone.health()
                guard !Task.isCancelled, self.captureID == session, self.status.phase == .listening else { return }
                elapsed += 50; sceneTick += 1
                self.status.inputLevel = level; self.microphoneHealth = health
                if continuous && self.soundAwarenessEnabled && sceneTick.isMultiple(of: 5) {
                    let scene = await self.microphone.soundScene()
                    guard !Task.isCancelled, self.captureID == session, self.status.phase == .listening else { return }
                    if self.soundScene != scene { self.soundScene = scene }
                }
                if let health, (!health.running || (health.secondsSinceBuffer ?? 10) > 1.8) {
                    self.vadTask = nil
                    await self.microphone.cancel()
                    guard self.captureID == session else { return }
                    self.status.phase = .error; self.status.inputLevel = 0; self.soundScene = nil
                    self.status.lastError = "The microphone stopped delivering audio. Check Sound → Input, then start listening again."
                    DiagnosticLog.shared.record(.microphoneBufferMissing, .error, session: session)
                    DiagnosticLog.shared.record(.orbError, .warning, session: session)
                    return
                }
                if speech == 0 && level < threshold { noise = noise * 0.9 + level * 0.1 }
                let adaptive = min(threshold, max(0.005, noise * 2.8))
                if level >= adaptive {
                    speech += 50; silence = 0
                    if early != nil { early?.cancel(); early = nil; ready.text = nil }
                }
                else if speech > 0 { silence += 50 }
                if speech >= minimum, silence >= 300, early == nil, let wav = await self.microphone.peekRecording() {
                    guard !Task.isCancelled, self.captureID == session, self.status.phase == .listening else { return }
                    let config = self.configuration
                    early = Task { [recognizer = self.recognizer] in
                        let text = try? await recognizer.transcribe(audioWAV: wav, configuration: config)
                        guard !Task.isCancelled else { return nil }
                        ready.text = text
                        return text
                    }
                }
                let finished = silence >= 500 && ready.text.map(SpeechEnd.looksComplete) == true
                // Keep the same hardware tap open in the silent waiting phase.
                // Retain only a 1.2s pre-roll, not minutes of room audio.
                if continuous && elapsed >= 1500 && speech < minimum && (speech == 0 || silence >= 850) {
                    let trimmed = await self.microphone.retainIdlePreRoll()
                    guard !Task.isCancelled, self.captureID == session, self.status.phase == .listening else { return }
                    if trimmed { elapsed = 0; speech = 0; silence = 0 }
                }
                // Legacy/test capture implementations can still recycle bounded buffers without
                // sending silence to speech recognition or displaying a false error.
                if ContinuousVoicePolicy.shouldRecycleSilence(continuous: continuous, elapsedMs: elapsed,
                    maximumMs: maximum, speechMs: speech, minimumSpeechMs: minimum) {
                    self.vadTask = nil
                    await self.microphone.cancel()
                    guard self.captureID == session else { return }
                    self.status.inputLevel = 0; self.microphoneHealth = nil
                    self.status.phase = .idle
                    return
                }
                if speech >= minimum && (silence >= silenceLimit || finished) || elapsed >= maximum {
                    self.vadTask = nil
                    self.speechEnded = ContinuousClock.now - .milliseconds(silence)
                    let prepared = silence > 0 ? early : nil
                    early = nil
                    let text = await self.finishCaptureAndTranscribe(continuous: continuous, prepared: prepared)
                    if self.broadcastTranscripts, self.captureID == session, let text {
                        NotificationCenter.default.post(name: .jarvisVoiceTranscriptReady, object: nil, userInfo: ["transcript": text])
                    }
                    return
                }
                if !continuous && elapsed >= 8000 && speech == 0 {
                    self.vadTask = nil; await self.microphone.cancel()
                    guard self.captureID == session else { return }
                    self.status.phase = .error; self.status.inputLevel = 0
                    self.status.lastError = "No speech heard. Check the microphone input level and try again."
                    DiagnosticLog.shared.record(.recognitionNoSpeech, .warning, session: session)
                    DiagnosticLog.shared.record(.orbError, .warning, session: session)
                    return
                }
            }
        }
    }

    private func finishCaptureAndTranscribe(continuous: Bool = false, prepared: Task<String?, Never>? = nil) async -> String? {
        guard status.phase == .listening, captureTask == nil else { return nil }
        let session = captureID; status.phase = .transcribing; status.inputLevel = 0
        DiagnosticLog.shared.record(.orbThinking, session: session)
        let config = configuration
        let task = Task { [weak self] () -> String? in
            guard let self else { return nil }
            return await DiagnosticContext.$session.withValue(session) {
                let start = ContinuousClock.now
                do {
                    if continuous && self.soundAwarenessEnabled {
                        let scene = await self.microphone.soundScene()
                        guard self.captureID == session, !Task.isCancelled else { return nil }
                        self.soundScene = scene
                    }
                    let wav = try await self.microphone.stopRecording()
                    try Task.checkCancellation()
                    guard self.captureID == session else { return nil }
                    DiagnosticLog.shared.record(.recognitionStarting, value: wav.count)
                    self.lastUtterance = wav
                    let text: String
                    if let early = await prepared?.value, !early.isEmpty { text = early }
                    else { text = try await self.recognizer.transcribe(audioWAV: wav, configuration: config) }
                    try Task.checkCancellation()
                    guard self.captureID == session else { return nil }
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { throw VoiceError.emptyTranscript }
                    self.status.metrics.transcriptionMs = self.elapsedMs(since: start)
                    self.status.lastTranscript = trimmed; self.status.lastError = nil; self.status.phase = .processing
                    DiagnosticLog.shared.record(.recognitionCompleted, value: Int(self.elapsedMs(since: start)))
                    return trimmed
                } catch {
                    guard self.captureID == session, !Task.isCancelled else { return nil }
                    if continuous, (error as? VoiceError) == .emptyTranscript {
                        self.status.lastTranscript = nil; self.status.lastError = nil; self.microphoneHealth = nil
                        self.status.phase = .idle
                        return nil
                    }
                    self.status.phase = .error; self.status.lastTranscript = nil
                    self.status.lastError = (error as? VoiceError) == .emptyTranscript ? "No speech recognized. Check the microphone and selected language, then try again." : error.localizedDescription
                    DiagnosticLog.shared.record((error as? VoiceError) == .emptyTranscript ? .recognitionNoSpeech : .recognitionError, .warning, value: (error as NSError).code)
                    DiagnosticLog.shared.record(.orbError, .warning)
                    return nil
                }
            }
        }
        captureTask = task
        let result = await task.value
        captureTask = nil
        return captureID == session ? result : nil
    }

    private func runSpeak(_ text: String, permitCloud: Bool, session: UUID, testOnly: TTSEngineKind?) async {
        status.usingFallback = false; status.lastError = nil; status.activeEngine = nil
        status.metrics.timeToFirstAudioMs = nil; status.metrics.speechGenerationMs = nil; status.metrics.playbackMs = nil
        status.metrics.engineUsed = nil; status.metrics.usedFallback = false
        refreshCredentialStatus()
        let config = configuration
        let allowFish = allowCloudSpeech && permitCloud
        let chain = testOnly.map { [$0] } ?? config.speechChain(allowFish: allowFish)
        let start = ContinuousClock.now
        DiagnosticLog.shared.record(.ttsStarting)
        startMeter(session)
        defer {
            if speechID == session { meterTask?.cancel(); meterTask = nil; outputLevel = 0 }
        }
        var errors: [String] = []
        for engine in chain {
            guard speechID == session, !Task.isCancelled else { return }
            status.activeEngine = engine.displayName
            status.usingFallback = testOnly == nil && engine != config.primaryTTS
            if status.usingFallback { DiagnosticLog.shared.record(.ttsFallback, .warning) }
            do {
                try await speakWithEngine(engine, text: text, configuration: config, allowFish: allowFish, start: start)
                try Task.checkCancellation()
                guard speechID == session else { return }
                status.metrics.engineUsed = engine.displayName; status.metrics.usedFallback = status.usingFallback
                if !errors.isEmpty { status.lastError = errors.joined(separator: " | ") + " → Used " + engine.displayName }
                else if testOnly == nil && engine != config.primaryTTS { status.lastError = "Cloud speech not permitted for this response; used " + engine.displayName }
                if let interactionStarted { status.metrics.totalInteractionMs = elapsedMs(since: interactionStarted) }
                status.phase = .idle
                DiagnosticLog.shared.record(.ttsCompleted)
                DiagnosticLog.shared.record(.orbIdle)
                return
            } catch {
                guard speechID == session, !Task.isCancelled, !(error is CancellationError), (error as? VoiceError) != .cancelled else { return }
                errors.append(engine.displayName + ": " + error.localizedDescription)
                DiagnosticLog.shared.record(.ttsError, .warning, value: (error as NSError).code)
                // Once any audio played, never repeat the whole answer in another voice.
                if await playback.hasStartedAudio() { errors.append("Stopped after partial playback; no duplicate speech."); break }
            }
        }
        guard speechID == session, !Task.isCancelled else { return }
        status.phase = .error; status.activeEngine = nil; status.lastError = errors.joined(separator: " | ")
        DiagnosticLog.shared.record(.orbError, .error)
    }

    private func noteFirstWord() {
        guard let speechEnded else { return }
        self.speechEnded = nil
        let passed = elapsedMs(since: speechEnded)
        // Something said much later is not the answer to that question.
        if passed < 60_000 { firstWordMs = passed }
    }

    private func speakWithEngine(_ engine: TTSEngineKind, text: String, configuration: VoiceConfiguration,
                                 allowFish: Bool, start: ContinuousClock.Instant) async throws {
        switch engine {
        case .fishAudio: DiagnosticLog.shared.record(.ttsFish)
        case .kokoro: DiagnosticLog.shared.record(.ttsKokoro)
        case .system: DiagnosticLog.shared.record(.ttsSystem)
        }
        let parts = FishAudioService.splitSentences(text, maxChunkCharacters: engine == .fishAudio ? 500 : 1600)
        for part in parts.isEmpty ? [text] : parts {
            try Task.checkCancellation()
            let playStart: ContinuousClock.Instant
            if engine == .system {
                playStart = .now
                noteFirstWord()
                DiagnosticLog.shared.record(.orbSpeaking)
                let rate = configuration.speechRate.isFinite ? min(1.5, max(0.65, configuration.speechRate)) : 1
                try await playback.playSystemSpeech(part, rate: Float(0.5 * rate))
            } else {
                let audio: (Data, String)
                if engine == .fishAudio {
                    guard allowFish, allowCloudSpeech, configuration.hasFishAPIKey else { throw VoiceError.fishAudioUnauthorized }
                    audio = try await fish.synthesize(text: part, configuration: configuration)
                } else { audio = try await kokoro.synthesize(text: part, configuration: configuration) }
                try Task.checkCancellation()
                if status.metrics.timeToFirstAudioMs == nil { status.metrics.timeToFirstAudioMs = elapsedMs(since: start) }
                status.metrics.speechGenerationMs = elapsedMs(since: start)
                DiagnosticLog.shared.record(.orbSpeaking)
                playStart = .now
                noteFirstWord()
                try await playback.play(data: audio.0, mimeType: audio.1)
            }
            try Task.checkCancellation()
            status.metrics.playbackMs = (status.metrics.playbackMs ?? 0) + elapsedMs(since: playStart)
        }
    }
    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now)
        return Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }
}
@MainActor private final class EarlyTranscript { var text: String? }

public extension Notification.Name {
    static let jarvisVoiceTranscriptReady = Notification.Name("jarvisVoiceTranscriptReady")
}
