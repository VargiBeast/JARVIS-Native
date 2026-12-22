import AVFoundation
import Foundation
import JARVISCore

/// Audio never leaves this engine. The lock protects the small detector state
/// accessed from the audio render callback only; the callback never retains buffers.
private final class ClapAnalyzer: @unchecked Sendable {
    private let lock = NSLock()
    private var detector: ClapDetector
    init(sensitivity: Double, gap: Double) { detector = ClapDetector(sensitivity: sensitivity, maximumGap: gap) }
    func process(_ buffer: AVAudioPCMBuffer) -> Bool {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return false }
        var peak = 0.0, squares = 0.0
        let count = Int(buffer.frameLength)
        for i in 0..<count {
            let v = Double(samples[i * (buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1)])
            peak = max(peak, abs(v)); squares += v * v
        }
        lock.lock(); defer { lock.unlock() }
        return detector.ingest(peak: min(1, peak), rms: min(1, sqrt(squares / Double(count))), at: ProcessInfo.processInfo.systemUptime)
    }
}

@MainActor
final class WakeListener {
    private var engine: AVAudioEngine?
    var running: Bool { engine != nil }
    func start(sensitivity: Double, gap: Double, onWake: @escaping @MainActor @Sendable () -> Void) throws {
        guard engine == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw VoiceError.microphonePermissionDenied }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.microphoneUnavailable }
        let analyzer = ClapAnalyzer(sensitivity: sensitivity, gap: gap)
        input.installTap(onBus: 0, bufferSize: 512, format: nil) { buffer, _ in
            if analyzer.process(buffer) { Task { @MainActor in onWake() } }
        }
        do { audio.prepare(); try audio.start(); engine = audio }
        catch { input.removeTap(onBus: 0); audio.stop(); throw error }
    }
    func stop() {
        guard let engine else { return }
        engine.stop(); engine.inputNode.removeTap(onBus: 0); self.engine = nil
    }
}
