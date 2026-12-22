import AVFoundation
import Foundation
import JARVISCore

public protocol SpeechPlaying: AnyObject, Sendable {
    func play(data: Data, mimeType: String) async throws
    func stop() async
    var isPlaying: Bool { get async }
}

/// Ordered playback queue: consecutive chunks play with minimal gap.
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
    private var activePlayCont: CheckedContinuation<Void, Error>?
    private var itemCounter: UInt64 = 0
    private var draining = false
    private var cancelled = false
    private let synthesizer = AVSpeechSynthesizer()
    private var synthDelegate: SynthDelegate?
    private var playContinuation: CheckedContinuation<Void, Error>?
    private var generation: UInt64 = 0

    public init() {}

    public var isPlaying: Bool {
        if let player, player.isPlaying { return true }
        if currentItem != nil || !queue.isEmpty { return true }
        return synthesizer.isSpeaking
    }

    public func currentLevel() -> Float {
        guard let player, player.isPlaying else { return 0 }
        player.updateMeters()
        let db = player.averagePower(forChannel: 0)
        return min(1, max(0, pow(10, db / 20)))
    }

    public func play(data: Data, mimeType: String) async throws {
        try Task.checkCancellation()
        if cancelled {
            // Allow new speak sessions after a prior stop.
            cancelled = false
        }
        itemCounter &+= 1
        let id = itemCounter
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.append(Item(id: id, data: data, mimeType: mimeType, continuation: cont))
            if !draining {
                draining = true
                let session = generation
                Task { await self.drainQueue(session: session) }
            }
        }
    }

    public func playSystemSpeech(_ text: String, rate: Float = AVSpeechUtteranceDefaultSpeechRate) async throws {
        try Task.checkCancellation()
        await stop()
        try Task.checkCancellation()
        cancelled = false
        generation &+= 1
        let current = generation
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.playContinuation = cont
            self.synthDelegate = SynthDelegate { [weak self] in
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
        cancelled = true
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
        if let cont = activePlayCont {
            activePlayCont = nil
            cont.resume(throwing: VoiceError.cancelled)
        }
        if let cont = playContinuation {
            playContinuation = nil
            cont.resume(throwing: VoiceError.cancelled)
        }
        player?.stop()
        player = nil
        retainedPlayerDelegate = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        draining = false
    }

    private func drainQueue(session: UInt64) async {
        guard session == generation else { return }
        while !queue.isEmpty && !cancelled {
            let item = queue.removeFirst()
            currentItem = item
            do {
                try await playItemNow(item)
                guard session == generation, currentItem?.id == item.id else { return }
                if !cancelled {
                    item.continuation.resume()
                }
            } catch {
                guard session == generation, currentItem?.id == item.id else { return }
                if !cancelled {
                    item.continuation.resume(throwing: error)
                }
                if !isCancel(error) {
                    let rest = queue
                    queue.removeAll()
                    for r in rest { r.continuation.resume(throwing: error) }
                    currentItem = nil
                    draining = false
                    return
                }
            }
            currentItem = nil
        }
        draining = false
    }

    private func isCancel(_ error: Error) -> Bool {
        if let v = error as? VoiceError, v == .cancelled { return true }
        return error is CancellationError
    }

    private func playItemNow(_ item: Item) async throws {
        let audioPlayer = try AVAudioPlayer(data: item.data)
        audioPlayer.isMeteringEnabled = true
        audioPlayer.prepareToPlay()
        audioPlayer.volume = 1.0
        player = audioPlayer

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.activePlayCont = cont
            let expectedID = item.id
            let delegate = PlayerDelegate { [weak self] success in
                Task {
                    await self?.finishPlayer(expectedID: expectedID, success: success)
                }
            }
            self.retainedPlayerDelegate = delegate
            audioPlayer.delegate = delegate
            if !audioPlayer.play() {
                self.activePlayCont = nil
                self.player = nil
                self.retainedPlayerDelegate = nil
                cont.resume(throwing: VoiceError.playbackFailed("AVAudioPlayer failed to start"))
            }
        }
    }

    private func finishPlayer(expectedID: UInt64, success: Bool) {
        guard currentItem?.id == expectedID else { return }
        if let cont = activePlayCont {
            activePlayCont = nil
            if success { cont.resume() }
            else { cont.resume(throwing: VoiceError.playbackFailed("Audio decode failed")) }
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

    private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
        private let onFinish: @Sendable (Bool) -> Void
        nonisolated init(onFinish: @escaping @Sendable (Bool) -> Void) { self.onFinish = onFinish }
        nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onFinish(flag) }
        nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { onFinish(false) }
    }

    private final class SynthDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        let onFinish: @Sendable () -> Void
        init(onFinish: @escaping @Sendable () -> Void) { self.onFinish = onFinish }
        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { onFinish() }
        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { onFinish() }
    }
}
