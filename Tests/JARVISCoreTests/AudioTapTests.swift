import AVFoundation
import Foundation
import Testing
@testable import JARVISServices

private typealias TestInputTap = @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void

// AVFAudio owns both objects in production. Create and consume them on the
// calling thread, reusing a buffer to exercise the callback lifetime contract.
private func feedDoubleClap(_ tap: TestInputTap) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
    buffer.frameLength = 512
    let channel = try #require(buffer.floatChannelData?[0])
    for index in 0..<512 { channel[index] = 0 }
    for frame in [0, 512, 16_800, 17_312] {
        channel[0] = (frame == 0 || frame == 16_800) ? 0.9 : 0
        tap(buffer, AVAudioTime(sampleTime: AVAudioFramePosition(frame), atRate: 48_000))
    }
}

@MainActor
private final class WakeCounter {
    var count = 0
    func receive() {
        MainActor.preconditionIsolated()
        count += 1
    }
}

@Test @MainActor func wakeAudioCallbackAcceptsBackgroundBuffersAndReturnsToMainActor() async throws {
    let counter = WakeCounter()
    let session = WakeAudioTap(sensitivity: 1, gap: 0.75) { counter.receive() }
    let tap = session.makeCallback()
    try await Task.detached {
        try feedDoubleClap(tap)
    }.value
    for _ in 0..<100 where counter.count == 0 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(counter.count == 1)
    session.invalidate()
}

@Test @MainActor func stoppedWakeTapDiscardsPendingAndLateEvents() async throws {
    let counter = WakeCounter()
    let session = WakeAudioTap(sensitivity: 1, gap: 0.75) { counter.receive() }
    let tap = session.makeCallback()
    // Queue the notification then stop before the main actor can deliver it.
    try feedDoubleClap(tap)
    session.invalidate()
    try await Task.detached { try feedDoubleClap(tap) }.value
    await Task.yield()
    #expect(counter.count == 0)
}

@Test @MainActor func microphoneTapAcceptsBackgroundBuffersAndIgnoresLateFrames() async throws {
    let store = PCMBufferStore(rate: 48_000)
    let tap = store.makeCallback()
    try await Task.detached { try feedDoubleClap(tap) }.value
    let samples = store.finish()
    #expect(samples.count == 2048)
    #expect(samples.first == 0.9)
    try await Task.detached { try feedDoubleClap(tap) }.value
    #expect(store.snapshot().frames == 0)
}
