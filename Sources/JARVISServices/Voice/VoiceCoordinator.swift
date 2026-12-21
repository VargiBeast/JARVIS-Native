import Foundation
import JARVISCore

/// Orchestrates mic → STT → (caller sends to Ollama) → TTS → playback.
/// Supports hold-to-talk and silence-based auto-stop (VAD).
@MainActor
public final class VoiceCoordinator: ObservableObject {
    @Published public private(set) var status = VoiceStatus()
    @Published public var configuration: VoiceConfiguration

    private let microphone: any MicrophoneCapturing
    private let recognizer: any SpeechRecognizing
    private let fish: FishAudioService
    private let kokoro: KokoroService
    private let playback: SpeechPlaybackService
    private var speakTask: Task<Void, Never>?
    private var vadTask: Task<Void, Never>?
    private var interactionStarted: ContinuousClock.Instant?

    public init(
        configuration: VoiceConfiguration = .fromEnvironment(),
        microphone: (any MicrophoneCapturing)? = nil,
        recognizer: (any SpeechRecognizing)? = nil,
        fish: FishAudioService = FishAudioService(),
        kokoro: KokoroService = KokoroService(),
        playback: SpeechPlaybackService = SpeechPlaybackService()
    ) {
        var config = configuration
        if config.fishVoiceID.isEmpty {
            config.fishVoiceID = JARVISVoiceIDs.fishPrimary
        }
        self.configuration = config
        self.microphone = microphone ?? MicrophoneService()
        self.recognizer = recognizer ?? HybridSpeechRecognitionService()
        self.fish = fish
        self.kokoro = kokoro
        self.playback = playback
        refreshCredentialStatus()
    }

    public func refreshCredentialStatus() {
        let source = configuration.fishAPIKeySource
        status.fishKeySource = source.rawValue
    }

    public func refreshMicrophonePermission() async {
        let granted = await microphone.requestPermission()
        status.microphonePermissionGranted = granted
    }

    public func beginListening() async {
        vadTask?.cancel()
        status.lastError = nil
        status.phase = .requestingMicrophone
        status.inputLevel = 0
        interactionStarted = .now
        let micStart = ContinuousClock.now
        do {
            try await microphone.startRecording()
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
        guard status.phase == .listening || status.phase == .requestingMicrophone else { return nil }
        return await finishCaptureAndTranscribe()
    }

    public func cancelListening() async {
        vadTask?.cancel()
        vadTask = nil
        await microphone.cancel()
        if status.phase == .listening || status.phase == .requestingMicrophone || status.phase == .transcribing {
            status.phase = .idle
            status.inputLevel = 0
        }
    }

    public func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speakTask?.cancel()
        speakTask = Task { [weak self] in
            await self?.runSpeak(trimmed)
        }
    }

    public func stopSpeaking() {
        speakTask?.cancel()
        speakTask = nil
        Task { await playback.stop() }
        if status.phase == .speaking {
            status.phase = .idle
        }
    }

    public func markProcessingComplete() {
        if status.phase == .processing { status.phase = .idle }
    }

    // MARK: - VAD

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
                guard await self.isStillListening() else { return }

                let level = await self.microphone.currentLevel()
                await self.publishLevel(level)
                elapsedMsTotal += tick

                if level >= threshold {
                    speechSeen = true
                    speechAccumMs += tick
                    silenceAccumMs = 0
                } else if speechSeen {
                    silenceAccumMs += tick
                }

                let shouldStopForSilence = speechSeen
                    && speechAccumMs >= minSpeech
                    && silenceAccumMs >= silenceLimit
                let shouldStopForMax = elapsedMsTotal >= maxRecord

                if shouldStopForSilence || shouldStopForMax {
                    _ = await self.endListeningAndTranscribeFromVAD()
                    return
                }
            }
        }
    }

    private func isStillListening() -> Bool { status.phase == .listening }

    private func publishLevel(_ level: Float) { status.inputLevel = level }

    private func endListeningAndTranscribeFromVAD() async -> String? {
        vadTask?.cancel()
        vadTask = nil
        guard status.phase == .listening else { return nil }
        let text = await finishCaptureAndTranscribe()
        if let text {
            NotificationCenter.default.post(
                name: .jarvisVoiceTranscriptReady,
                object: nil,
                userInfo: ["transcript": text]
            )
        }
        return text
    }

    private func finishCaptureAndTranscribe() async -> String? {
        status.phase = .transcribing
        status.inputLevel = 0
        let t0 = ContinuousClock.now
        do {
            let wav = try await microphone.stopRecording()
            let text = try await recognizer.transcribe(audioWAV: wav, configuration: configuration)
            status.metrics.transcriptionMs = elapsedMs(since: t0)
            status.lastTranscript = text
            status.phase = .processing
            return text
        } catch let error as VoiceError {
            await microphone.cancel()
            status.phase = .error
            status.lastError = error.localizedDescription
            return nil
        } catch {
            await microphone.cancel()
            status.phase = .error
            status.lastError = "[STT] \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - TTS routing

    /// Primary engine only, then *configured* fallbackTTS.
    /// Does **not** silently cascade to system voice unless fallbackTTS == .system.
    private func runSpeak(_ text: String) async {
        status.phase = .speaking
        status.usingFallback = false
        status.lastError = nil
        status.activeEngine = nil
        refreshCredentialStatus()

        let t0 = ContinuousClock.now
        var firstAudioLogged = false
        let primary = configuration.primaryTTS
        let fallback = configuration.fallbackTTS

        // Preflight Fish key so the failure reason is explicit before any network call.
        if primary == .fishAudio {
            let source = configuration.fishAPIKeySource
            status.fishKeySource = source.rawValue
            if source == .missing {
                JARVISLogger.info("TTS: Fish primary selected but API key missing (env + Keychain)")
            } else {
                JARVISLogger.info("TTS: Fish API key available via \(source.rawValue)")
            }
        }

        do {
            try await speakWithEngine(primary, text: text, t0: t0, firstAudioLogged: &firstAudioLogged)
            status.metrics.speechGenerationMs = elapsedMs(since: t0)
            status.metrics.engineUsed = primary.displayName
            status.activeEngine = primary.displayName
            status.metrics.usedFallback = false
            status.usingFallback = false
            JARVISLogger.info("TTS engine used: \(primary.displayName) (primary)")
        } catch is CancellationError {
            status.phase = .idle
            return
        } catch {
            let primaryError = error.localizedDescription
            JARVISLogger.error("TTS primary \(primary.displayName) failed: \(primaryError)")

            // Only the *configured* fallback — never an implicit third-tier system voice.
            if fallback != primary {
                do {
                    status.usingFallback = true
                    try await speakWithEngine(fallback, text: text, t0: t0, firstAudioLogged: &firstAudioLogged)
                    status.metrics.engineUsed = fallback.displayName
                    status.activeEngine = fallback.displayName
                    status.metrics.usedFallback = true
                    status.lastError = "\(primaryError) → fell back to \(fallback.displayName)"
                    JARVISLogger.info("TTS engine used: \(fallback.displayName) (configured fallback)")
                } catch is CancellationError {
                    status.phase = .idle
                    return
                } catch {
                    status.phase = .error
                    status.lastError = "\(primaryError) | Fallback \(fallback.displayName) failed: \(error.localizedDescription)"
                    status.activeEngine = nil
                    status.metrics.engineUsed = nil
                    JARVISLogger.error("TTS fallback failed: \(error.localizedDescription)")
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
            guard configuration.hasFishAPIKey else {
                throw VoiceError.fishAudioUnauthorized
            }
            var voiceID = configuration.fishVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
            if voiceID.isEmpty { voiceID = JARVISVoiceIDs.fishPrimary }
            var config = configuration
            config.fishVoiceID = voiceID

            let sentences = FishAudioService.splitSentences(text)
            let chunks = sentences.isEmpty ? [text] : sentences
            for chunk in chunks {
                try Task.checkCancellation()
                let (data, mime) = try await fish.synthesize(text: chunk, configuration: config)
                if !firstAudioLogged {
                    status.metrics.timeToFirstAudioMs = elapsedMs(since: t0)
                    firstAudioLogged = true
                }
                try await playback.play(data: data, mimeType: mime)
            }
        case .kokoro:
            let (data, mime) = try await kokoro.synthesize(text: text, configuration: configuration)
            if !firstAudioLogged {
                status.metrics.timeToFirstAudioMs = elapsedMs(since: t0)
                firstAudioLogged = true
            }
            try await playback.play(data: data, mimeType: mime)
        case .system:
            if !firstAudioLogged {
                status.metrics.timeToFirstAudioMs = elapsedMs(since: t0)
                firstAudioLogged = true
            }
            try await playback.playSystemSpeech(text)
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
