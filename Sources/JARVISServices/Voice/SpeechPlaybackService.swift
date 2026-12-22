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
    private var renderer: SystemSpeechRender?
    private var audioStarted = false
    public func hasStartedAudio() -> Bool { audioStarted }
    private var generation: UInt64 = 0

    public init() {}

    public var isPlaying: Bool {
        if let player, player.isPlaying { return true }
        if currentItem != nil || !queue.isEmpty { return true }
        return renderer != nil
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

    /// Render Apple's speech into PCM first, then play it through the same actual
    /// metered audio path as Kokoro/Fish. No synthetic speaking amplitude.
    public func playSystemSpeech(_ text: String, rate: Float = AVSpeechUtteranceDefaultSpeechRate) async throws {
        try Task.checkCancellation()
        let previouslyStarted = audioStarted
        await stop()
        audioStarted = previouslyStarted
        try Task.checkCancellation()
        let token = generation
        let render = SystemSpeechRender()
        renderer = render
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
        utterance.pitchMultiplier = 0.95
        if let voice = AVSpeechSynthesisVoice(language: "en-GB") { utterance.voice = voice }
        let timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            await self?.expireRender(token)
        }
        let data: Data
        do {
            data = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { cont in
                    guard render.attach(cont) else { cont.resume(throwing: CancellationError()); return }
                    synthesizer.write(utterance) { @Sendable buffer in render.receive(buffer) }
                }
            } onCancel: { render.fail(CancellationError()) }
        } catch {
            timeout.cancel()
            if token == generation { renderer = nil; synthesizer.stopSpeaking(at: .immediate) }
            throw error
        }
        timeout.cancel()
        guard token == generation, !Task.isCancelled else { throw CancellationError() }
        renderer = nil
        try await play(data: data, mimeType: "audio/x-caf")
    }
    private func expireRender(_ token: UInt64) {
        guard generation == token, let renderer else { return }
        renderer.fail(VoiceError.playbackFailed("System speech rendering timed out."))
        synthesizer.stopSpeaking(at: .immediate)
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
        renderer?.fail(CancellationError()); renderer = nil
        audioStarted = false
        DiagnosticLog.shared.record(.playbackStopped)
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

        let duration = max(5, audioPlayer.duration + 5)
        let itemID = item.id
        let watchdog = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            await self?.finishPlayer(expectedID: itemID, success: false)
        }
        defer { watchdog.cancel() }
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
            } else {
                audioStarted = true
                DiagnosticLog.shared.record(.playbackStarted, value: Int(audioPlayer.duration * 1000))
            }
        }
    }

    private func finishPlayer(expectedID: UInt64, success: Bool) {
        guard currentItem?.id == expectedID else { return }
        if let cont = activePlayCont {
            activePlayCont = nil
            if success { DiagnosticLog.shared.record(.playbackFinished); cont.resume() }
            else { DiagnosticLog.shared.record(.playbackError, .error); cont.resume(throwing: VoiceError.playbackFailed("Audio decode failed or playback timed out")) }
        }
        player?.stop()
        player = nil
        retainedPlayerDelegate = nil
    }

    private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
        private let onFinish: @Sendable (Bool) -> Void
        nonisolated init(onFinish: @escaping @Sendable (Bool) -> Void) { self.onFinish = onFinish }
        nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onFinish(flag) }
        nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { onFinish(false) }
    }

}

/// Owns one bounded temporary CAF, and closes the writer before reading it.
/// Apple's callback delivers an empty PCM buffer at completion.
private final class SystemSpeechRender: @unchecked Sendable {
    private let lock = NSLock()
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("jarvis-system-\(UUID()).caf")
    private var file: AVAudioFile?
    private var continuation: CheckedContinuation<Data, Error>?
    private var settled = false
    private var frames: Int64 = 0
    func attach(_ cont: CheckedContinuation<Data, Error>) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !settled else { return false }
        continuation = cont; return true
    }
    func receive(_ buffer: AVAudioBuffer) {
        lock.lock()
        guard !settled else { lock.unlock(); return }
        guard let pcm = buffer as? AVAudioPCMBuffer else {
            lock.unlock(); fail(VoiceError.playbackFailed("System voice returned an invalid buffer.")); return
        }
        if pcm.frameLength == 0 {
            settled = true
            let cont = continuation; continuation = nil; file = nil
            let count = frames
            lock.unlock()
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                guard count > 0 else { throw VoiceError.playbackFailed("System voice generated no audio.") }
                let data = try Data(contentsOf: url)
                cont?.resume(returning: data)
            } catch { cont?.resume(throwing: error) }
            return
        }
        do {
            if file == nil { file = try AVAudioFile(forWriting: url, settings: pcm.format.settings, commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved) }
            frames += Int64(pcm.frameLength)
            guard frames <= 12_000_000 else { throw VoiceError.playbackFailed("System speech exceeded the audio limit.") }
            try file?.write(from: pcm)
            lock.unlock()
        } catch { lock.unlock(); fail(error) }
    }
    func fail(_ error: any Error) {
        lock.lock()
        guard !settled else { lock.unlock(); return }
        settled = true; file = nil; let cont = continuation; continuation = nil
        lock.unlock()
        try? FileManager.default.removeItem(at: url)
        cont?.resume(throwing: error)
    }
}
