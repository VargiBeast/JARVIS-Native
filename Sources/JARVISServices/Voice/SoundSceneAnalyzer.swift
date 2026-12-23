import AVFoundation
import Foundation
import SoundAnalysis
import JARVISCore

/// A dedicated, bounded analysis queue keeps Core ML off the input callback.
/// Only the explicitly opened microphone session can feed it.
final class SoundSceneAnalyzer: NSObject, SNResultsObserving, @unchecked Sendable {
    private let queue = DispatchQueue(label: "jarvis.live-sound-analysis", qos: .utility)
    private let slots = DispatchSemaphore(value: 12)
    private let lock = NSLock()
    private let format: AVAudioFormat
    private let analyzer: SNAudioStreamAnalyzer
    private var active = true
    private var available = false
    private var recent: [LiveSoundObservation] = []

    init?(sampleRate: Double) {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: sampleRate, channels: 1, interleaved: false) else { return nil }
        self.format = format
        analyzer = SNAudioStreamAnalyzer(format: format)
        super.init()
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.overlapFactor = 0.5
            try analyzer.add(request, withObserver: self)
            available = true
        } catch { return nil }
    }

    func submit(_ samples: [Float], position: Int64) {
        lock.lock()
        let accepting = active && available
        lock.unlock()
        guard accepting, slots.wait(timeout: .now()) == .success else { return }
        queue.async { [self] in
            defer { slots.signal() }
            lock.lock()
            let usable = active && available
            lock.unlock()
            guard usable, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData?[0] else { return }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { source in
                if let base = source.baseAddress { channel.update(from: base, count: source.count) }
            }
            analyzer.analyze(buffer, atAudioFramePosition: position)
        }
    }

    func snapshot() -> LiveSoundScene {
        lock.lock(); defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        recent.removeAll { now - $0.observedAt > 8 }
        return .init(available: active && available, observations: recent)
    }

    func stop() {
        lock.lock(); active = false; recent.removeAll(); lock.unlock()
        queue.async { [self] in analyzer.removeAllRequests() }
    }

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let labels = result.classifications.prefix(3).filter { $0.confidence >= 0.55 }
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        recent.removeAll { now - $0.observedAt > 8 }
        for item in labels {
            recent.removeAll { $0.label == item.identifier }
            recent.append(.init(label: item.identifier, confidence: item.confidence, observedAt: now))
        }
        if recent.count > 12 { recent.removeFirst(recent.count - 12) }
    }

    func request(_ request: any SNRequest, didFailWithError error: any Error) {
        lock.lock(); available = false; recent.removeAll(); lock.unlock()
    }
    func requestDidComplete(_ request: any SNRequest) {}
}
