import AVFoundation
import Foundation
import JARVISCore

public protocol SpeechPlaying: AnyObject, Sendable {
    func play(data: Data, mimeType: String) async throws
    func stop() async
    var isPlaying: Bool { get async }
}

/// Ordered playback queue: items play back-to-back without tearing down the session between chunks.
/// Cancellation aborts the current item and drops the rest of the queue.
public actor SpeechPlaybackService: SpeechPlaying {
    private struct Item {
        let id: UInt64
        let data: Data
        let mimeType: String
        let continuation: CheckedContinuation<Void, Error>
    }

    private var player: AVAudioPlayer?
    private var retainedPlayerDelegate: PlayerDelegate?
    private var queue: [Item] = []
    private var currentItem: Item?
    private var generation: UInt64 = 0
    private var itemCounter: UInt64 = 0
    private var draining = false
    private let synthesizer = AVSpeechSynthesizer()
    private let synthDelegate = SynthDelegate()
    private var playContinuation: CheckedContinuation<Void, Error>?

    public init() {}

    public var isPlaying: Bool {
        if let player, player.isPlaying { return true }
        if currentItem != nil || !queue.isEmpty { return true }
        return synthesizer.isSpeaking
    }

    /// Enqueue audio and wait until this specific item finishes (or is cancelled).
    public func play(data: Data, mimeType: String) async throws {
        itemCounter &+= 1
        let id = itemCounter
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let item = Item(id: id, data: data, mimeType: mimeType, continuation: cont)
            queue.append(item)
            if !draining {
                draining = true
                Task { await self.drainQueue() }
            }
        }
    }

    public func playSystemSpeech(_ text: String, rate: Float = AVSpeechUtteranceDefaultSpeechRate) async throws {
        await stop()
        generation &+= 1
        let current = generation
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.playContinuation = cont
            self.synthDelegate.onFinish = { [weak self] in
                Task { await self?.finishSynth(generation: current) }
            }
            let utterance = AVSpeechUtterance(string: text)
            utterance.rate = rate
            utterance.pitchMultiplier = 0.95
            if let voice = AVSpeechSynthesisVoice(language: "en-GB") {
                utterance.voice = voice
            }
            synthesizer.delegate = synthDelegate
            synthesizer.speak(utterance)
        }
    }

    public func stop() async {
        generation &+= 1
        let pending = queue
        queue.removeAll()
        if let current = currentItem {
            currentItem = nil
            current.continuation.resume(throwing: VoiceError.cancelled)
        }
        for item in pending {
            item.continuation.resume(throwing: VoiceError.cancelled)
        }
        if let cont = playContinuation {
            playContinuation = nil
            cont.resume(throwing: VoiceError.cancelled)
        }
        stopInternal()
        draining = false
    }

    private func drainQueue() async {
        while !queue.isEmpty {
            let item = queue.removeFirst()
            currentItem = item
            do {
                try await playItemNow(item)
                item.continuation.resume()
            } catch {
                item.continuation.resume(throwing: error)
                // On non-cancel failure, fail remaining items so callers don't hang.
                if !(error is CancellationError) && !isCancelledError(error) {
                    let rest = queue
                    queue.removeAll()
                    for r in rest {
                        r.continuation.resume(throwing: error)
                    }
                    currentItem = nil
                    draining = false
                    return
                }
            }
            currentItem = nil
        }
        draining = false
    }

    private func isCancelledError(_ error: Error) -> Bool {
        if let v = error as? VoiceError, v == .cancelled { return true }
        return false
    }

    private func playItemNow(_ item: Item) async throws {
        let ext = item.mimeType.contains("wav") ? "wav" : "mp3"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-play-\(UUID().uuidString).\(ext)")
        try item.data.write(to: url)

        let audioPlayer = try AVAudioPlayer(contentsOf: url)
        audioPlayer.prepareToPlay()
        // Slight volume ramp avoids clicks between chunks without adding silence.
        audioPlayer.volume = 1.0
        player = audioPlayer

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let delegate = PlayerDelegate { [weak self] in
                Task {
                    try? FileManager.default.removeItem(at: url)
                    await self?.notePlayerFinished(itemID: item.id, cont: cont)
                }
            }
            self.retainedPlayerDelegate = delegate
            audioPlayer.delegate = delegate
            if !audioPlayer.play() {
                try? FileManager.default.removeItem(at: url)
                cont.resume(throwing: VoiceError.playbackFailed("AVAudioPlayer failed to start"))
            }
        }
    }

    private func notePlayerFinished(itemID: UInt64, cont: CheckedContinuation<Void, Error>) {
        // Only complete if this is still the active item.
        if currentItem?.id == itemID {
            cont.resume()
        } else {
            // Stopped/cancelled path already resumed.
        }
        player = nil
        retainedPlayerDelegate = nil
    }

    private func finishSynth(generation: UInt64) {
        guard generation == self.generation else { return }
        if let cont = playContinuation {
            playContinuation = nil
            cont.resume()
        }
    }

    private func stopInternal() {
        player?.stop()
        player = nil
        retainedPlayerDelegate = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
        private let onFinish: @Sendable () -> Void
        init(onFinish: @escaping @Sendable () -> Void) { self.onFinish = onFinish }
        nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onFinish() }
        nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { onFinish() }
    }

    private final class SynthDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        var onFinish: (@Sendable () -> Void)?
        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { onFinish?() }
        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { onFinish?() }
    }
}
