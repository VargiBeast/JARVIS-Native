import AVFoundation
import Foundation
import JARVISCore
import ScreenCaptureKit

/// A short stretch of sound held in memory. It is never written to disk.
public struct SoundClip: Sendable {
    public let wav: Data
    public let sense: SoundSense?
    public let endedAt: Date

    init?(samples: [Float], rate: Double, endedAt: Date = .now) {
        guard let wav = try? MicrophoneService.convert(samples, sampleRate: rate) else { return nil }
        self.wav = wav; sense = SoundSense.measure(samples, rate: rate); self.endedAt = endedAt
    }
}

/// The always-on listener: sound labels plus the last twenty seconds, overwritten as it goes.
public final class AmbientEar: @unchecked Sendable {
    static let seconds = 20.0
    private let rate: Double
    private let analyzer: SoundSceneAnalyzer?
    private let store: PCMBufferStore

    public init(sampleRate: Double) {
        rate = sampleRate
        analyzer = SoundSceneAnalyzer(sampleRate: sampleRate)
        store = PCMBufferStore(rate: sampleRate, scene: analyzer, rollingSeconds: Self.seconds)
    }
    public func makeCallback() -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void { store.makeCallback() }
    public func scene() -> LiveSoundScene { analyzer?.snapshot() ?? LiveSoundScene(available: false) }
    public func clip() -> SoundClip? { SoundClip(samples: store.copySamples(), rate: rate) }
    public func stop() { analyzer?.stop(); _ = store.finish() }
    func accept(_ buffer: AVAudioPCMBuffer) { makeCallback()(buffer, AVAudioTime(hostTime: 0)) }

    /// Feeds one input tap to several listeners. Built outside any actor because AVFAudio calls it on its own queue.
    public static func combine(_ blocks: [@Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void]) -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { @Sendable buffer, time in for block in blocks { block(buffer, time) } }
    }
}

/// Sound from other apps on this Mac. Needs Screen Recording permission; JARVIS's own voice is left out.
public final class SystemAudioEar: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "jarvis.system-audio", qos: .utility)
    private let ear = AmbientEar(sampleRate: 48_000)
    private var stream: SCStream?

    public override init() { super.init() }

    public func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else { throw VoiceError.recordingFailed("No display is available for Mac sound.") }
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 1
        // Only sound is used, so the required picture is as small and rare as possible.
        configuration.width = 2; configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 60, timescale: 1)
        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }
    public func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        ear.stop()
    }
    public func clip() -> SoundClip? { ear.clip() }
    public func scene() -> LiveSoundScene { ear.scene() }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let description = sampleBuffer.formatDescription,
              let format = AVAudioFormat(cmAudioFormatDescription: description) as AVAudioFormat? else { return }
        try? sampleBuffer.withAudioBufferList { list, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list.unsafePointer) else { return }
            ear.accept(buffer)
        }
    }
}

/// Listens for the user while JARVIS talks, with the Mac's echo cancellation so it doesn't hear itself.
@MainActor public final class BargeInMonitor {
    private var engine: AVAudioEngine?
    private var task: Task<Void, Never>?
    public init() {}

    public func start(_ onSpeech: @escaping @MainActor () -> Void) {
        guard engine == nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        // Without echo cancellation JARVIS would interrupt itself, so there is no fallback.
        guard (try? input.setVoiceProcessingEnabled(true)) != nil else { return }
        input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        let store = PCMBufferStore(rate: format.sampleRate, rollingSeconds: 1)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: store.makeCallback())
        audio.prepare()
        do { try audio.start() } catch { input.removeTap(onBus: 0); return }
        engine = audio
        task = Task { [weak self] in
            var detector = BargeInDetector()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
                guard detector.ingest(level: Double(store.snapshot().level), seconds: 0.04) else { continue }
                guard let self, self.engine != nil else { return }
                self.stop()
                onSpeech()
                return
            }
        }
    }
    public func stop() {
        task?.cancel(); task = nil
        guard let engine else { return }
        self.engine = nil
        engine.stop(); engine.inputNode.removeTap(onBus: 0)
    }
}
