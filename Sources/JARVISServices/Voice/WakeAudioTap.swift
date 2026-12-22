import AVFoundation
import Foundation
import JARVISCore

/// One detector per engine session. AVFAudio can call the tap on its own
/// service queue. Only a confirmed wake event crosses to the main actor.
package final class WakeAudioTap: @unchecked Sendable {
    private let lock = NSLock()
    private var detector: ClapDetector
    private var active = true
    private let onWake: @MainActor @Sendable () -> Void

    package init(sensitivity: Double, gap: Double, onWake: @escaping @MainActor @Sendable () -> Void) {
        detector = ClapDetector(sensitivity: sensitivity, maximumGap: gap)
        self.onWake = onWake
    }

    // Define the closure outside WakeListener's MainActor context. Never
    // transfer an AVAudioPCMBuffer to another task or hold it past the tap.
    package func makeCallback() -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { @Sendable [self] buffer, time in
            guard process(buffer, time: time) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isActive else { return }
                self.onWake()
            }
        }
    }

    @MainActor package func invalidate() {
        lock.lock()
        active = false
        lock.unlock()
    }

    private var isActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return active
    }

    private func process(_ buffer: AVAudioPCMBuffer, time: AVAudioTime) -> Bool {
        let count = Int(buffer.frameLength)
        guard count > 0, buffer.format.channelCount > 0,
              let samples = buffer.floatChannelData?[0] else { return false }
        let stride = Int(buffer.stride)
        guard stride > 0 else { return false }
        var peak = 0.0, squares = 0.0
        for i in 0..<count {
            let value = Double(samples[i * stride])
            guard value.isFinite else { return false }
            peak = max(peak, abs(value))
            squares += value * value
        }
        // Use audio time so delayed callbacks still reflect the actual clap gap.
        let instant = time.isSampleTimeValid && time.sampleRate > 0
            ? Double(time.sampleTime) / time.sampleRate : ProcessInfo.processInfo.systemUptime
        lock.lock(); defer { lock.unlock() }
        guard active else { return false }
        return detector.ingest(peak: min(1, peak), rms: min(1, sqrt(squares / Double(count))), at: instant)
    }
}
