import AVFoundation
import Foundation
import JARVISCore

public protocol SpeechPlaying: AnyObject, Sendable {
    func play(data: Data, mimeType: String) async throws
    func stop() async
    var isPlaying: Bool { get async }
}

public actor SpeechPlaybackService: SpeechPlaying {
    private var player: AVAudioPlayer?
    private var playContinuation: CheckedContinuation<Void, Error>?
    private var generation: UInt64 = 0
    private let synthesizer = AVSpeechSynthesizer()
    private let synthDelegate = SynthDelegate()
    private var retainedPlayerDelegate: PlayerDelegate?

    public init() { synthDelegate.owner = self }

    public var isPlaying: Bool {
        if let player, player.isPlaying { return true }
        return synthesizer.isSpeaking
    }

    public func play(data: Data, mimeType: String) async throws {
        stopInternal()
        generation &+= 1
        let current = generation
        let ext = mimeType.contains("wav") ? "wav" : "mp3"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-play-\(UUID().uuidString).\(ext)")
        try data.write(to: url)
        let audioPlayer = try AVAudioPlayer(contentsOf: url)
        audioPlayer.prepareToPlay()
        player = audioPlayer
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.playContinuation = cont
            let delegate = PlayerDelegate { [weak self] in
                Task { await self?.finishPlay(generation: current, url: url) }
            }
            self.retainedPlayerDelegate = delegate
            audioPlayer.delegate = delegate
            if !audioPlayer.play() {
                cont.resume(throwing: VoiceError.playbackFailed("AVAudioPlayer failed to start"))
                self.playContinuation = nil
            }
        }
    }

    public func playSystemSpeech(_ text: String, rate: Float = AVSpeechUtteranceDefaultSpeechRate) async throws {
        stopInternal()
        generation &+= 1
        let current = generation
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.playContinuation = cont
            self.synthDelegate.finishHandler = { [weak self] in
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
        stopInternal()
        if let cont = playContinuation {
            playContinuation = nil
            cont.resume(throwing: VoiceError.cancelled)
        }
    }

    private func finishPlay(generation: UInt64, url: URL) {
        try? FileManager.default.removeItem(at: url)
        guard generation == self.generation else { return }
        if let cont = playContinuation {
            playContinuation = nil
            cont.resume()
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
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onFinish() }
        func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { onFinish() }
    }

    private final class SynthDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        weak var owner: SpeechPlaybackService?
        var finishHandler: (() -> Void)?
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { finishHandler?() }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { finishHandler?() }
    }
}
