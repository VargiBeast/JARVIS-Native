import AVFoundation
import Foundation
import JARVISCore
import JARVISServices

@MainActor
final class WakeListener {
    private var engine: AVAudioEngine?
    private var tap: WakeAudioTap?
    var running: Bool { engine != nil }
    func start(sensitivity: Double, gap: Double, onWake: @escaping @MainActor @Sendable () -> Void) throws {
        guard engine == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw VoiceError.microphonePermissionDenied }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32 else { throw VoiceError.microphoneUnavailable }
        let session = WakeAudioTap(sensitivity: sensitivity, gap: gap, onWake: onWake)
        input.installTap(onBus: 0, bufferSize: 512, format: nil, block: session.makeCallback())
        do {
            audio.prepare()
            try audio.start()
            tap = session
            engine = audio
        } catch {
            session.invalidate()
            input.removeTap(onBus: 0)
            audio.stop()
            throw error
        }
    }

    func stop() {
        tap?.invalidate()
        tap = nil
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
    }
}
