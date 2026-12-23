import AVFoundation
import Foundation
import JARVISCore
import JARVISServices

@MainActor
final class WakeListener {
    private var engine: AVAudioEngine?
    private var tap: WakeAudioTap?
    private(set) var ear: AmbientEar?
    private(set) var lastClip: SoundClip?
    var running: Bool { engine != nil }
    func clip() -> SoundClip? { ear?.clip() ?? lastClip }
    func forgetSound() { lastClip = nil }
    func start(sensitivity: Double, gap: Double, claps: Bool = true, hears: Bool = false, onWake: @escaping @MainActor @Sendable () -> Void) throws {
        guard engine == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw VoiceError.microphonePermissionDenied }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32 else { throw VoiceError.microphoneUnavailable }
        let session = WakeAudioTap(sensitivity: sensitivity, gap: gap, onWake: onWake)
        let listener = hears ? AmbientEar(sampleRate: format.sampleRate) : nil
        let blocks = (claps ? [session.makeCallback()] : []) + (listener.map { [$0.makeCallback()] } ?? [])
        input.installTap(onBus: 0, bufferSize: 512, format: nil, block: AmbientEar.combine(blocks))
        do {
            audio.prepare()
            try audio.start()
            tap = session
            engine = audio
            ear = listener
        } catch {
            session.invalidate(); listener?.stop()
            input.removeTap(onBus: 0)
            audio.stop()
            throw error
        }
    }

    func stop() {
        tap?.invalidate()
        tap = nil
        // JARVIS closes this tap to answer, so "what was that?" needs the clip from just before.
        if let ear { lastClip = ear.clip(); ear.stop() }
        ear = nil
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
    }
}
