import Accelerate
import AVFoundation
import Foundation
import JARVISCore

public struct MicrophoneHealth: Sendable, Equatable {
    public let device: String
    public let sampleRate: Int
    public let channels: Int
    public let frames: Int
    public let secondsSinceBuffer: Double?
    public let running: Bool
}

public protocol MicrophoneCapturing: AnyObject, Sendable {
    func requestPermission() async -> Bool
    func startRecording() async throws
    func stopRecording() async throws -> Data
    func cancel() async
    func currentLevel() async -> Float
    func health() async -> MicrophoneHealth?
    func configureSoundAwareness(_ enabled: Bool) async
    func soundScene() async -> LiveSoundScene?
    func retainIdlePreRoll() async -> Bool
    func peekRecording() async -> Data?
    func roomClip() async -> SoundClip?
}
public extension MicrophoneCapturing {
    func health() async -> MicrophoneHealth? { nil }
    func configureSoundAwareness(_ enabled: Bool) async {}
    func soundScene() async -> LiveSoundScene? { nil }
    func retainIdlePreRoll() async -> Bool { false }
    func peekRecording() async -> Data? { nil }
    func roomClip() async -> SoundClip? { nil }
}

/// Each capture owns its own buffer store; a late callback can never write into a new session.
final class PCMBufferStore: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var active = true
    private var lastRMS: Float = 0
    private var lastBuffer: Double?
    private let maxFrames: Int
    private let preRollFrames: Int
    private let scene: SoundSceneAnalyzer?
    private var totalFrames: Int64 = 0
    private let rolling: Bool
    init(rate: Double, scene: SoundSceneAnalyzer? = nil, rollingSeconds: Double? = nil) {
        rolling = rollingSeconds != nil
        maxFrames = Int(min(rate, 192_000) * (rollingSeconds ?? 65))
        preRollFrames = Int(rate * 1.2)
        self.scene = scene
    }

    // This closure runs on AVFAudio's queue, outside MicrophoneService isolation.
    func makeCallback() -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { @Sendable [self] buffer, _ in append(buffer) }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
        guard frames > 0, channels > 0 else { return }
        let stride = buffer.format.isInterleaved ? channels : 1
        var mono = [Float](repeating: 0, count: frames)
        if let data = buffer.floatChannelData, buffer.format.commonFormat == .pcmFormatFloat32 {
            for f in 0..<frames {
                var sum: Float = 0
                for c in 0..<channels { sum += data[buffer.format.isInterleaved ? 0 : c][f * stride + (buffer.format.isInterleaved ? c : 0)] }
                mono[f] = sum.isFinite ? max(-1, min(1, sum / Float(channels))) : 0
            }
        } else if let data = buffer.int16ChannelData, buffer.format.commonFormat == .pcmFormatInt16 {
            for f in 0..<frames {
                var sum: Float = 0
                for c in 0..<channels { sum += Float(data[buffer.format.isInterleaved ? 0 : c][f * stride + (buffer.format.isInterleaved ? c : 0)]) / 32768 }
                mono[f] = sum / Float(channels)
            }
        } else { return } // no invalid/unknown PCM is accepted
        var rms: Float = 0
        mono.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            vDSP_rmsqv(base, 1, &rms, vDSP_Length(frames))
        }
        lock.lock()
        guard active else { lock.unlock(); return }
        if rolling {
            samples.append(contentsOf: mono)
            // Trim in larger pieces so the audio callback stays cheap.
            if samples.count > maxFrames + maxFrames / 4 { samples.removeFirst(samples.count - maxFrames) }
        } else {
            let remaining = max(0, maxFrames - samples.count)
            samples.append(contentsOf: mono.prefix(remaining))
        }
        let position = totalFrames
        totalFrames += Int64(frames)
        lastRMS = rms
        lastBuffer = ProcessInfo.processInfo.systemUptime
        lock.unlock()
        scene?.submit(mono, position: position)
    }
    func retainIdlePreRoll() {
        lock.lock(); defer { lock.unlock() }
        if samples.count > preRollFrames { samples.removeFirst(samples.count - preRollFrames) }
    }
    func snapshot() -> (level: Float, frames: Int, elapsed: Double?) {
        lock.lock(); defer { lock.unlock() }
        let elapsed = lastBuffer.map { ProcessInfo.processInfo.systemUptime - $0 }
        return ((elapsed ?? 100) < 0.3 ? lastRMS : 0, samples.count, elapsed)
    }
    func finish() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        active = false; let result = samples; samples = []; return result
    }
    func copySamples() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        return samples
    }
}

/// Native input uses the system-selected device and its actual output format.
/// Only the recording lifecycle owns the AVAudioEngine tap.
public actor MicrophoneService: MicrophoneCapturing {
    private var engine: AVAudioEngine?
    private var store: PCMBufferStore?
    private var revision = UUID()
    private var starting = false
    private var format: AVAudioFormat?
    private var awareness = false
    private var scene: SoundSceneAnalyzer?
    private var deviceName = "System default input"
    private var room: PCMBufferStore?
    private var lastRoom: (samples: [Float], rate: Double, at: Date)?
    public init() {}

    /// The last seconds of the room from this voice session, kept in memory only.
    public func roomClip() -> SoundClip? {
        if let room, let format { return SoundClip(samples: room.copySamples(), rate: format.sampleRate) }
        return lastRoom.flatMap { SoundClip(samples: $0.samples, rate: $0.rate, endedAt: $0.at) }
    }

    public func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
    public func configureSoundAwareness(_ enabled: Bool) {
        awareness = enabled
        if !enabled { scene?.stop(); scene = nil; lastRoom = nil }
    }
    public func soundScene() -> LiveSoundScene? {
        guard awareness else { return nil }
        return scene?.snapshot() ?? LiveSoundScene(available: false)
    }
    public func retainIdlePreRoll() -> Bool {
        guard let store else { return false }
        store.retainIdlePreRoll()
        return true
    }
    public func currentLevel() -> Float { store?.snapshot().level ?? 0 }
    public func health() async -> MicrophoneHealth? { healthSnapshot() }

    // Keep the actor-local read synchronous so it cannot accidentally resolve
    // to the protocol's async default implementation or suspend capture startup.
    private func healthSnapshot() -> MicrophoneHealth? {
        guard let store, let format else { return nil }
        let snapshot = store.snapshot()
        return .init(device: deviceName, sampleRate: Int(format.sampleRate), channels: Int(format.channelCount),
                     frames: snapshot.frames, secondsSinceBuffer: snapshot.elapsed, running: engine?.isRunning == true)
    }

    public func startRecording() async throws {
        guard !starting, engine == nil else { throw VoiceError.recordingFailed("An input session is already active.") }
        starting = true
        let session = UUID(); revision = session
        defer { if revision == session { starting = false } }
        DiagnosticLog.shared.record(.microphoneStarting)
        let granted = await requestPermission()
        guard revision == session, !Task.isCancelled else { throw CancellationError() }
        DiagnosticLog.shared.record(.microphonePermission, granted ? .info : .warning, value: granted ? 1 : 0)
        guard granted else { throw VoiceError.microphonePermissionDenied }

        for attempt in 0...1 {
            try Task.checkCancellation()
            guard revision == session else { throw CancellationError() }
            do {
                try configureEngine()
                // Confirm the render callback actually receives supported input frames.
                for _ in 0..<18 {
                    try await Task.sleep(for: .milliseconds(80))
                    guard revision == session else { throw CancellationError() }
                    if let health = healthSnapshot(), health.frames > 0, health.running {
                        DiagnosticLog.shared.record(.microphoneReady, value: health.sampleRate, secondary: health.channels)
                        return
                    }
                }
                DiagnosticLog.shared.record(.microphoneBufferMissing, .warning)
                throw VoiceError.recordingFailed("No valid audio buffers arrived. Select a working input in System Settings → Sound → Input.")
            } catch {
                guard revision == session else { throw CancellationError() }
                cleanup()
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                if attempt == 1 { DiagnosticLog.shared.record(.microphoneError, .error, value: (error as NSError).code); throw error }
                DiagnosticLog.shared.record(.microphoneRetry, .warning)
                try await Task.sleep(for: .milliseconds(180))
            }
        }
    }

    private func configureEngine() throws {
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let actual = input.outputFormat(forBus: 0)
        guard actual.sampleRate.isFinite, (8_000...192_000).contains(actual.sampleRate),
              (1...32).contains(actual.channelCount),
              [.pcmFormatFloat32, .pcmFormatInt16].contains(actual.commonFormat) else {
            throw VoiceError.recordingFailed("No compatible macOS input device (invalid output format).")
        }
        deviceName = AVCaptureDevice.default(for: .audio)?.localizedName ?? "System default input"
        let classifier = awareness ? SoundSceneAnalyzer(sampleRate: actual.sampleRate) : nil
        scene = classifier
        let buffers = PCMBufferStore(rate: actual.sampleRate, scene: classifier)
        let surroundings = awareness ? PCMBufferStore(rate: actual.sampleRate, rollingSeconds: AmbientEar.seconds) : nil
        room = surroundings
        input.installTap(onBus: 0, bufferSize: 1024, format: nil,
                         block: AmbientEar.combine([buffers.makeCallback()] + (surroundings.map { [$0.makeCallback()] } ?? [])))
        engine = audio; store = buffers; format = actual
        do { audio.prepare(); try audio.start() }
        catch { cleanup(); throw VoiceError.recordingFailed("Audio engine did not start: \(error.localizedDescription)") }
    }
    private func cleanup() {
        if let engine { engine.stop(); engine.inputNode.removeTap(onBus: 0); engine.reset() }
        if let room, let format { lastRoom = (room.finish(), format.sampleRate, .now) }
        room = nil
        scene?.stop(); scene = nil
        engine = nil; store = nil; format = nil
    }

    public func cancel() async {
        revision = UUID(); starting = false
        _ = store?.finish(); cleanup()
        DiagnosticLog.shared.record(.microphoneStopped)
    }

    public func peekRecording() async -> Data? {
        guard let store, let format, engine != nil else { return nil }
        let samples = store.copySamples()
        guard samples.count >= Int(format.sampleRate * 0.25) else { return nil }
        return try? Self.convert(samples, sampleRate: format.sampleRate)
    }

    public func stopRecording() async throws -> Data {
        guard let store, let format, engine != nil else { throw VoiceError.microphoneUnavailable }
        revision = UUID(); starting = false
        engine?.stop()
        let samples = store.finish()
        cleanup()
        guard samples.count >= Int(format.sampleRate * 0.08) else {
            throw VoiceError.recordingFailed("Audio capture was too short. Try speaking again.")
        }
        DiagnosticLog.shared.record(.microphoneCaptured, value: samples.count, secondary: Int(format.sampleRate))
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0.0005 else { throw VoiceError.emptyTranscript }
        // AVAudioConverter performs anti-aliased resampling. Construct the RIFF header in memory
        // so a recognizer never reads a still-open AVAudioFile with an unfinished header.
        return try Self.convert(samples, sampleRate: format.sampleRate)
    }

    static func convert(_ samples: [Float], sampleRate: Double) throws -> Data {
        guard let sourceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
              let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw VoiceError.recordingFailed("Cannot configure 16 kHz mono audio conversion.")
        }
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        let gain = min(0.89 / max(peak, 0.0001), 1)
        let input = PCMConversionInput(samples: samples, gain: gain, format: sourceFormat)
        var output: [Int16] = []
        let maxIterations = Int(Double(samples.count) / sampleRate * 16_000 / 4096) + 64
        for _ in 0..<maxIterations {
            try Task.checkCancellation()
            guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 4096) else { break }
            var problem: NSError?
            let result = converter.convert(to: out, error: &problem) { requested, status in
                input.next(requested: requested, status: status)
            }
            if let problem { throw VoiceError.recordingFailed("PCM conversion failed: \(problem.localizedDescription)") }
            if out.frameLength > 0, let channel = out.int16ChannelData?[0] {
                output.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
            }
            if result == .endOfStream { break }
            if result == .error { throw VoiceError.recordingFailed("PCM conversion failed.") }
        }
        let wav = VoiceAudio.wav16(samples: output)
        guard VoiceAudio.validWAV(wav), output.count >= 1280 else { throw VoiceError.recordingFailed("Converted audio is empty or invalid.") }
        return wav
    }
}


// AVAudioConverter owns the synchronous callback. Keep mutable feed state in
// an isolated, lock-protected reference rather than a captured local variable.
private final class PCMConversionInput: @unchecked Sendable {
    private let samples: [Float]
    private let gain: Float
    private let format: AVAudioFormat
    private let lock = NSLock()
    private var offset = 0
    init(samples: [Float], gain: Float, format: AVAudioFormat) {
        self.samples = samples; self.gain = gain; self.format = format
    }
    func next(requested: AVAudioPacketCount, status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        lock.lock(); defer { lock.unlock() }
        guard offset < samples.count else { status.pointee = .endOfStream; return nil }
        let count = min(Int(requested), samples.count - offset)
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channel = buffer.floatChannelData?[0] else { status.pointee = .endOfStream; return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        for i in 0..<count { channel[i] = samples[offset + i] * gain }
        offset += count; status.pointee = .haveData; return buffer
    }
}
