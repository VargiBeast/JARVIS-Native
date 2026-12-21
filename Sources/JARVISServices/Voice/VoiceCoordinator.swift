import Foundation
import JARVISCore

/// Orchestrates mic → STT → (caller sends to Ollama) → TTS → playback.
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
    private var interactionStarted: ContinuousClock.Instant?

    public init(
        configuration: VoiceConfiguration = .fromEnvironment(),
        microphone: (any MicrophoneCapturing)? = nil,
        recognizer: (any SpeechRecognizing)? = nil,
        fish: FishAudioService = FishAudioService(),
        kokoro: KokoroService = KokoroService(),
        playback: SpeechPlaybackService = SpeechPlaybackService()
    ) {
        self.configuration = configuration
        self.microphone = microphone ?? MicrophoneService()
        self.recognizer = recognizer ?? HybridSpeechRecognitionService()
        self.fish = fish
        self.kokoro = kokoro
        self.playback = playback
    }

    public func refreshMicrophonePermission() async {
        let granted = await microphone.requestPermission()
        status.microphonePermissionGranted = granted
    }

    public func beginListening() async {
        status.lastError = nil
        status.phase = .requestingMicrophone
        interactionStarted = .now
        let micStart = ContinuousClock.now
        do {
            try await microphone.startRecording()
            status.metrics.microphoneStartMs = elapsedMs(since: micStart)
            status.phase = .listening
        } catch let error as VoiceError {
            status.phase = .error
            status.lastError = error.localizedDescription
            if case .microphonePermissionDenied = error {
                status.microphonePermissionGranted = false
            }
        } catch {
            status.phase = .error
            status.lastError = error.localizedDescription
        }
    }

    public func endListeningAndTranscribe() async -> String? {
        guard status.phase == .listening else { return nil }
        status.phase = .transcribing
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
            status.lastError = error.localizedDescription
            return nil
        }
    }

    public func cancelListening() async {
        await microphone.cancel()
        if status.phase == .listening || status.phase == .requestingMicrophone {
            status.phase = .idle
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

    private func runSpeak(_ text: String) async {
        status.phase = .speaking
        status.usingFallback = false
        status.lastError = nil
        let t0 = ContinuousClock.now
        var firstAudioLogged = false

        do {
            try await speakWithEngine(configuration.primaryTTS, text: text, t0: t0, firstAudioLogged: &firstAudioLogged)
            status.metrics.speechGenerationMs = elapsedMs(since: t0)
            status.metrics.engineUsed = configuration.primaryTTS.displayName
        } catch is CancellationError {
            status.phase = .idle
            return
        } catch {
            let fallback = configuration.fallbackTTS
            if fallback != configuration.primaryTTS {
                do {
                    status.usingFallback = true
                    try await speakWithEngine(fallback, text: text, t0: t0, firstAudioLogged: &firstAudioLogged)
                    status.metrics.engineUsed = fallback.displayName
                    status.metrics.usedFallback = true
                } catch {
                    do {
                        try await playback.playSystemSpeech(text)
                        status.metrics.engineUsed = TTSEngineKind.system.displayName
                        status.metrics.usedFallback = true
                    } catch {
                        status.phase = .error
                        status.lastError = error.localizedDescription
                        return
                    }
                }
            } else {
                do {
                    try await playback.playSystemSpeech(text)
                    status.metrics.engineUsed = TTSEngineKind.system.displayName
                    status.metrics.usedFallback = true
                } catch {
                    status.phase = .error
                    status.lastError = error.localizedDescription
                    return
                }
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
        switch engine {
        case .fishAudio:
            let sentences = FishAudioService.splitSentences(text)
            let chunks = sentences.isEmpty ? [text] : sentences
            for chunk in chunks {
                try Task.checkCancellation()
                let (data, mime) = try await fish.synthesize(text: chunk, configuration: configuration)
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
