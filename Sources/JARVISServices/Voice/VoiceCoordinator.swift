import Combine
import Foundation
import JARVISCore

/// Orchestrates mic → STT → (caller sends to Ollama) → TTS → playback.
@MainActor
public final class VoiceCoordinator: ObservableObject {
    @Published public private(set) var status = VoiceStatus()
    @Published public var configuration: VoiceConfiguration
    @Published public private(set) var outputLevel: Float = 0
    private var meterTask: Task<Void, Never>?

    private let broadcastTranscripts: Bool
    private let microphone: any MicrophoneCapturing
    private let recognizer: any SpeechRecognizing
    private let fish: FishAudioService
    private let kokoro: KokoroService
    private let playback: SpeechPlaybackService
    @Published public var allowCloudSpeech = false {
        didSet { if !allowCloudSpeech { stopSpeaking() } }
    }
    public var beforeListening: (@MainActor () -> Void)?
    private var captureID = UUID()
    private var playbackStop: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var vadTask: Task<Void, Never>?
    private var interactionStarted: ContinuousClock.Instant?

    public init(
        configuration: VoiceConfiguration = .fromEnvironment(),
        microphone: (any MicrophoneCapturing)? = nil,
        recognizer: (any SpeechRecognizing)? = nil,
        fish: FishAudioService = FishAudioService(),
        kokoro: KokoroService = KokoroService(),
        playback: SpeechPlaybackService = SpeechPlaybackService(),
        broadcastTranscripts: Bool = true
    ) {
        var config = configuration
        if config.fishVoiceID.isEmpty {
            config.fishVoiceID = JARVISVoiceIDs.fishPrimary
        }
        if config.fishModel.isEmpty || config.fishModel == "s2.1-pro-free" {
            config.fishModel = FishAudioService.recommendedFreeModel
        }
        self.configuration = config
        self.broadcastTranscripts = broadcastTranscripts
        self.microphone = microphone ?? MicrophoneService()
        self.recognizer = recognizer ?? HybridSpeechRecognitionService()
        self.fish = fish
        self.kokoro = kokoro
        self.playback = playback
        refreshCredentialStatus()
    }

    public func refreshCredentialStatus() {
        status.fishKeySource = configuration.fishAPIKeySource.rawValue
    }

    public func refreshMicrophonePermission() async {
        status.microphonePermissionGranted = await microphone.requestPermission()
    }

    public func beginListening() async {
        guard ![.listening, .transcribing, .requestingMicrophone].contains(status.phase) else { return }
        beforeListening?()
        stopSpeaking()
        captureID = UUID()
        let session = captureID
        vadTask?.cancel()
        status.lastError = nil
        status.phase = .requestingMicrophone
        status.inputLevel = 0
        interactionStarted = .now
        let micStart = ContinuousClock.now
        do {
            await playbackStop?.value
            guard captureID == session else { return }
            try await microphone.startRecording()
            guard captureID == session else { await microphone.cancel(); return }
            status.microphonePermissionGranted = true
            status.metrics.microphoneStartMs = elapsedMs(since: micStart)
            status.phase = .listening
            startVADMonitor()
        } catch let error as VoiceError {
            status.phase = .error
            status.lastError = error.localizedDescription
            if case .microphonePermissionDenied = error {
                status.microphonePermissionGranted = false
            }
        } catch {
            status.phase = .error
            status.lastError = "[Microphone] \(error.localizedDescription)"
        }
    }

    public func endListeningAndTranscribe() async -> String? {
        vadTask?.cancel()
        vadTask = nil
        if status.phase == .requestingMicrophone { await cancelListening(); return nil }
        guard status.phase == .listening else { return nil }
        return await finishCaptureAndTranscribe()
    }

    public func cancelListening() async {
        captureID = UUID()
        vadTask?.cancel()
        vadTask = nil
        if !broadcastTranscripts {
            status.lastTranscript = nil
            markProcessingComplete()
        }
        await microphone.cancel()
        if status.phase == .listening || status.phase == .requestingMicrophone || status.phase == .transcribing {
            status.phase = .idle
            status.inputLevel = 0
        }
    }

    public func speak(_ text: String, permitCloudForUtterance: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stopSpeaking()
        speakTask = Task { [weak self, stop = playbackStop] in
            await stop?.value
            guard !Task.isCancelled else { return }
            await self?.runSpeak(trimmed, permitCloud: permitCloudForUtterance)
        }
    }

    public func stopSpeaking() {
        speakTask?.cancel()
        speakTask = nil
        meterTask?.cancel()
        meterTask = nil
        outputLevel = 0
        playbackStop = Task { [playback, previous = playbackStop] in
            await previous?.value
            await playback.stop()
        }
        if status.phase == .speaking {
            status.phase = .idle
        }
    }

    public func markProcessingComplete() {
        if status.phase == .processing { status.phase = .idle }
    }

    private func startVADMonitor() {
        vadTask?.cancel()
        let threshold = configuration.speechRMSThreshold
        let silenceLimit = configuration.silenceTimeoutMs
        let minSpeech = configuration.minimumSpeechMs
        let maxRecord = configuration.maxRecordingMs

        vadTask = Task { [weak self] in
            guard let self else { return }
            var speechSeen = false
            var silenceAccumMs = 0
            var speechAccumMs = 0
            var elapsedMsTotal = 0
            let tick = 50

            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(tick) * 1_000_000)
                guard !Task.isCancelled, self.isStillListening() else { return }

                let level = await self.microphone.currentLevel()
                guard !Task.isCancelled, self.isStillListening() else { return }
                self.publishLevel(level)
                elapsedMsTotal += tick

                if level >= threshold {
                    speechSeen = true
                    speechAccumMs += tick
                    silenceAccumMs = 0
                } else if speechSeen {
                    silenceAccumMs += tick
                }

                if (speechSeen && speechAccumMs >= minSpeech && silenceAccumMs >= silenceLimit)
                    || elapsedMsTotal >= maxRecord {
                    _ = await self.endListeningAndTranscribeFromVAD()
                    return
                }
            }
        }
    }

    private func isStillListening() -> Bool { status.phase == .listening }
    private func publishLevel(_ level: Float) { status.inputLevel = level }

    private func endListeningAndTranscribeFromVAD() async -> String? {
        vadTask = nil
        guard status.phase == .listening else { return nil }
        let text = await finishCaptureAndTranscribe()
        if broadcastTranscripts, let text {
            NotificationCenter.default.post(
                name: .jarvisVoiceTranscriptReady,
                object: nil,
                userInfo: ["transcript": text]
            )
        }
        return text
    }

    private func finishCaptureAndTranscribe() async -> String? {
        let session = captureID
        status.phase = .transcribing
        status.inputLevel = 0
        let t0 = ContinuousClock.now
        do {
            let wav = try await microphone.stopRecording()
            guard session == captureID, !Task.isCancelled else { return nil }
            let text = try await recognizer.transcribe(audioWAV: wav, configuration: configuration)
            guard session == captureID, !Task.isCancelled else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                // Silence / no speech — return to idle without a red error pill.
                status.phase = .idle
                status.lastError = nil
                status.lastTranscript = nil
                JARVISLogger.info("STT: empty transcript (no speech)")
                return nil
            }
            status.metrics.transcriptionMs = elapsedMs(since: t0)
            status.lastTranscript = trimmed
            status.lastError = nil
            status.phase = .processing
            return trimmed
        } catch VoiceError.emptyTranscript {
            guard session == captureID else { return nil }
            status.phase = .idle
            status.lastError = nil
            status.lastTranscript = nil
            JARVISLogger.info("STT: empty transcript (no speech)")
            return nil
        } catch let error as VoiceError {
            guard session == captureID else { return nil }
            status.phase = .error
            status.lastError = error.localizedDescription
            return nil
        } catch {
            guard session == captureID else { return nil }
            status.phase = .error
            status.lastError = "[STT] \(error.localizedDescription)"
            return nil
        }
    }

    private func runSpeak(_ text: String, permitCloud: Bool) async {
        status.phase = .speaking
        meterTask?.cancel()
        meterTask = Task { [weak self, playback] in
            while !Task.isCancelled {
                let level = await playback.currentLevel()
                guard !Task.isCancelled, let self else { return }
                self.outputLevel = level
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
        status.usingFallback = false
        status.lastError = nil
        status.activeEngine = nil
        refreshCredentialStatus()

        let t0 = ContinuousClock.now
        var firstAudioLogged = false
        status.metrics.timeToFirstAudioMs = nil
        status.metrics.speechGenerationMs = nil
        status.metrics.playbackMs = nil
        defer {
            // A cancelled previous utterance must not reset a newer meter.
            if !Task.isCancelled {
                meterTask?.cancel()
                meterTask = nil
                outputLevel = 0
            }
        }
        let primary: TTSEngineKind = configuration.primaryTTS == .fishAudio && !(allowCloudSpeech && permitCloud)
            ? .system : configuration.primaryTTS
        let fallback: TTSEngineKind = configuration.fallbackTTS == .fishAudio && !(allowCloudSpeech && permitCloud)
            ? .system : configuration.fallbackTTS

        if primary == .fishAudio {
            let source = configuration.fishAPIKeySource
            status.fishKeySource = source.rawValue
            JARVISLogger.info(source == .missing
                ? "TTS: Fish primary selected but API key missing"
                : "TTS: Fish API key available via \(source.rawValue); model=\(configuration.fishModel)")
        }

        do {
            try await speakWithEngine(primary, text: text, t0: t0, firstAudioLogged: &firstAudioLogged)
            try Task.checkCancellation()
            status.metrics.engineUsed = primary.displayName
            status.activeEngine = primary.displayName
            let consentFallback = primary != configuration.primaryTTS
            status.metrics.usedFallback = consentFallback
            status.usingFallback = consentFallback
            if consentFallback { status.lastError = "Fish Audio was not permitted for this response; used local system speech." }
            JARVISLogger.info("TTS engine used: \(primary.displayName) (primary)")
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            let primaryError = error.localizedDescription
            JARVISLogger.error("TTS primary failed")

            if fallback != primary && !firstAudioLogged {
                do {
                    status.usingFallback = true
                    try await speakWithEngine(fallback, text: text, t0: t0, firstAudioLogged: &firstAudioLogged)
                    try Task.checkCancellation()
                    status.metrics.engineUsed = fallback.displayName
                    status.activeEngine = fallback.displayName
                    status.metrics.usedFallback = true
                    status.lastError = "\(primaryError) → fell back to \(fallback.displayName)"
                    JARVISLogger.info("TTS engine used: \(fallback.displayName) (configured fallback)")
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    status.phase = .error
                    status.lastError = "\(primaryError) | Fallback \(fallback.displayName) failed: \(error.localizedDescription)"
                    status.activeEngine = nil
                    status.metrics.engineUsed = nil
                    return
                }
            } else {
                status.phase = .error
                status.lastError = primaryError
                status.activeEngine = nil
                status.metrics.engineUsed = nil
                return
            }
        }

        if let start = interactionStarted {
            status.metrics.totalInteractionMs = elapsedMs(since: start)
        }
        status.phase = .idle
    }

    private func speakWithEngine(
        _ engine: TTSEngineKind,
        text: String,
        t0: ContinuousClock.Instant,
        firstAudioLogged: inout Bool
    ) async throws {
        status.activeEngine = engine.displayName
        switch engine {
        case .fishAudio:
            guard allowCloudSpeech, configuration.hasFishAPIKey else { throw VoiceError.fishAudioUnauthorized }
            var voiceID = configuration.fishVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
            if voiceID.isEmpty { voiceID = JARVISVoiceIDs.fishPrimary }
            var config = configuration
            config.fishVoiceID = voiceID
            if config.fishModel.isEmpty || config.fishModel == "s2.1-pro-free" {
                config.fishModel = FishAudioService.recommendedFreeModel
            }

            let chunks = FishAudioService.splitSentences(text)
            let parts = chunks.isEmpty ? [text] : chunks
            guard !parts.isEmpty else { return }

            var nextIndex = 0
            var prefetch: Task<(Data, String), Error> = Task {
                try await self.fish.synthesize(text: parts[0], configuration: config)
            }

            defer { prefetch.cancel() }
            while nextIndex < parts.count {
                try Task.checkCancellation()
                let current = prefetch
                let (data, mime) = try await withTaskCancellationHandler {
                    try await current.value
                } onCancel: { current.cancel() }
                try Task.checkCancellation()
                if !firstAudioLogged {
                    status.metrics.timeToFirstAudioMs = elapsedMs(since: t0)
                    firstAudioLogged = true
                }

                nextIndex += 1
                if nextIndex < parts.count {
                    let idx = nextIndex
                    prefetch = Task {
                        try await self.fish.synthesize(text: parts[idx], configuration: config)
                    }
                }

                let playbackStart = ContinuousClock.now
                try await playback.play(data: data, mimeType: mime)
                try Task.checkCancellation()
                status.metrics.playbackMs = (status.metrics.playbackMs ?? 0) + elapsedMs(since: playbackStart)
            }

        case .kokoro:
            let (data, mime) = try await kokoro.synthesize(text: text, configuration: configuration)
            try Task.checkCancellation()
            if !firstAudioLogged {
                status.metrics.timeToFirstAudioMs = elapsedMs(since: t0)
                firstAudioLogged = true
            }
            status.metrics.speechGenerationMs = elapsedMs(since: t0)
            let playbackStart = ContinuousClock.now
            try await playback.play(data: data, mimeType: mime)
            try Task.checkCancellation()
            status.metrics.playbackMs = elapsedMs(since: playbackStart)

        case .system:
            // AVSpeechSynthesizer has no audio-ready callback on this path.
            firstAudioLogged = true
            let playbackStart = ContinuousClock.now
            try await playback.playSystemSpeech(text)
            try Task.checkCancellation()
            status.metrics.playbackMs = elapsedMs(since: playbackStart)
        }
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now)
        return Double(duration.components.seconds) * 1000.0
            + Double(duration.components.attoseconds) / 1e15
    }
}

public extension Notification.Name {
    static let jarvisVoiceTranscriptReady = Notification.Name("jarvisVoiceTranscriptReady")
}
