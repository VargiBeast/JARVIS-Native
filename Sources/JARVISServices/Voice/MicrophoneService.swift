import AVFoundation
import Foundation
import JARVISCore

public protocol MicrophoneCapturing: AnyObject, Sendable {
    func requestPermission() async -> Bool
    func startRecording() async throws
    func stopRecording() async throws -> Data
    func cancel() async
    func currentLevel() async -> Float
}

private final class PCMBufferStore: @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [Data] = []
    private(set) var format: AVAudioFormat?
    private var stopped = false
    private var lastRMS: Float = 0
    private var frameCount: Int = 0

    func configure(format: AVAudioFormat) {
        lock.lock(); defer { lock.unlock() }
        self.format = format
        chunks.removeAll(keepingCapacity: true)
        stopped = false
        lastRMS = 0
        frameCount = 0
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !stopped else { return }
        if let data = Self.copyPCMData(from: buffer), !data.isEmpty {
            chunks.append(data)
            frameCount += Int(buffer.frameLength)
        }
        lastRMS = Self.rms(of: buffer)
    }

    func level() -> Float {
        lock.lock(); defer { lock.unlock() }
        return lastRMS
    }

    func finish() -> (format: AVAudioFormat, chunks: [Data], frames: Int)? {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        guard let format else { return nil }
        let result = (format, chunks, frameCount)
        chunks = []
        return result
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        chunks = []
        format = nil
        lastRMS = 0
        frameCount = 0
    }

    private static func rms(of buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        if buffer.format.commonFormat == .pcmFormatFloat32, let ch = buffer.floatChannelData {
            var sum: Float = 0
            let ptr = ch[0]
            for i in 0..<frames { let s = ptr[i]; sum += s * s }
            return sqrt(sum / Float(frames))
        }
        if buffer.format.commonFormat == .pcmFormatInt16, let ch = buffer.int16ChannelData {
            var sum: Float = 0
            let ptr = ch[0]
            for i in 0..<frames {
                let s = Float(ptr[i]) / 32768.0
                sum += s * s
            }
            return sqrt(sum / Float(frames))
        }
        return 0
    }

    /// Copy as interleaved samples for offline processing.
    private static func copyPCMData(from buffer: AVAudioPCMBuffer) -> Data? {
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return Data() }
        let channelCount = Int(buffer.format.channelCount)
        guard channelCount > 0 else { return nil }
        if buffer.format.commonFormat == .pcmFormatFloat32 {
            guard let channelData = buffer.floatChannelData else { return nil }
            var interleaved = [Float](repeating: 0, count: frameLength * channelCount)
            for frame in 0..<frameLength {
                for channel in 0..<channelCount {
                    interleaved[frame * channelCount + channel] = channelData[channel][frame]
                }
            }
            return interleaved.withUnsafeBytes { Data($0) }
        }
        if buffer.format.commonFormat == .pcmFormatInt16 {
            guard let channelData = buffer.int16ChannelData else { return nil }
            var interleaved = [Int16](repeating: 0, count: frameLength * channelCount)
            for frame in 0..<frameLength {
                for channel in 0..<channelCount {
                    interleaved[frame * channelCount + channel] = channelData[channel][frame]
                }
            }
            return interleaved.withUnsafeBytes { Data($0) }
        }
        let abl = buffer.audioBufferList.pointee
        let audioBuffer = abl.mBuffers
        guard let mData = audioBuffer.mData else { return nil }
        return Data(bytes: mData, count: Int(audioBuffer.mDataByteSize))
    }
}

/// macOS mic capture → clean 16 kHz mono Int16 WAV (peak-limited, no hard clip).
public actor MicrophoneService: MicrophoneCapturing {
    private var audioEngine: AVAudioEngine?
    private let store = PCMBufferStore()
    private var isRecording = false
    private var isStopping = false
    private let targetSampleRate: Double = 16_000
    /// Peak target after normalize (leaves headroom so Int16 never hits ±32768).
    private static let peakTarget: Float = 0.89

    public init() {}

    public func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    public func currentLevel() async -> Float { store.level() }

    public func startRecording() async throws {
        guard !isRecording else { return }
        let granted = await requestPermission()
        guard granted else { throw VoiceError.microphonePermissionDenied }

        if let existing = audioEngine {
            existing.inputNode.removeTap(onBus: 0)
            existing.stop()
            audioEngine = nil
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        engine.prepare()

        var format = input.outputFormat(forBus: 0)
        if format.sampleRate <= 0 || format.channelCount == 0 {
            format = input.inputFormat(forBus: 0)
        }
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceError.recordingFailed(
                "Invalid input format (rate=\(format.sampleRate), channels=\(format.channelCount)). Check System Settings → Sound → Input."
            )
        }

        store.configure(format: format)
        let store = self.store
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            store.append(buffer)
        }

        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            store.reset()
            throw VoiceError.recordingFailed("AVAudioEngine failed to start: \(error.localizedDescription)")
        }

        try? await Task.sleep(nanoseconds: 80_000_000)
        audioEngine = engine
        isRecording = true
        JARVISLogger.info("Mic recording started (\(Int(format.sampleRate)) Hz, \(format.channelCount) ch)")
    }

    public func stopRecording() async throws -> Data {
        guard isRecording, !isStopping else { throw VoiceError.microphoneUnavailable }
        isStopping = true
        defer { isStopping = false }

        try? await Task.sleep(nanoseconds: 80_000_000)

        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        isRecording = false

        guard let captured = store.finish() else {
            throw VoiceError.recordingFailed("No active capture session. Hold the mic and speak.")
        }
        guard !captured.chunks.isEmpty, captured.frames > 0 else {
            throw VoiceError.recordingFailed(
                "No audio buffers captured. Check mic permission and input device."
            )
        }

        do {
            let data = try Self.renderCleanWAV(
                chunks: captured.chunks,
                sourceFormat: captured.format,
                targetSampleRate: targetSampleRate
            )
            if VoiceConfiguration.voiceDebugEnabled {
                try? data.write(to: URL(fileURLWithPath: "/tmp/jarvis-last.wav"))
            }
            JARVISLogger.info("Mic captured \(captured.frames) frames → \(data.count) byte WAV")
            return data
        } catch let error as VoiceError {
            throw error
        } catch {
            throw VoiceError.recordingFailed("Offline WAV render failed: \(error.localizedDescription)")
        }
    }

    public func cancel() async {
        guard !isStopping else { return }
        if isRecording {
            if let engine = audioEngine {
                engine.inputNode.removeTap(onBus: 0)
                engine.stop()
            }
            audioEngine = nil
            isRecording = false
        }
        store.reset()
    }

    // MARK: - Offline render

    /// Flatten → mono float → peak-limit → resample to 16 kHz Int16 PCM WAV.
    private static func renderCleanWAV(
        chunks: [Data],
        sourceFormat: AVAudioFormat,
        targetSampleRate: Double
    ) throws -> Data {
        let channels = Int(sourceFormat.channelCount)
        guard channels > 0 else { throw VoiceError.microphoneUnavailable }

        var mono = flattenToMonoFloat(chunks: chunks, format: sourceFormat)
        guard !mono.isEmpty else {
            throw VoiceError.recordingFailed("Decoded zero mono samples.")
        }

        // Peak-limit with headroom (prevents Int16 hard clip / choppiness).
        var peak: Float = 0
        for s in mono { peak = max(peak, abs(s)) }
        if peak > 1e-6 {
            let gain = min(peakTarget / peak, 1.0) // never boost noise; only attenuate hot peaks
            if gain < 0.999 {
                for i in mono.indices { mono[i] *= gain }
            }
        }

        guard let monoFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sourceFormat.sampleRate,
            channels: 1,
            interleaved: true
        ) else {
            throw VoiceError.microphoneUnavailable
        }
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: true
        ) else {
            throw VoiceError.microphoneUnavailable
        }

        guard let sourceBuffer = AVAudioPCMBuffer(
            pcmFormat: monoFormat,
            frameCapacity: AVAudioFrameCount(mono.count)
        ) else {
            throw VoiceError.recordingFailed("Could not allocate mono source buffer.")
        }
        sourceBuffer.frameLength = AVAudioFrameCount(mono.count)
        if let dst = sourceBuffer.floatChannelData?[0] {
            for i in 0..<mono.count { dst[i] = mono[i] }
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-mic-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try AVAudioFile(
            forWriting: url,
            settings: targetFormat.settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )

        if abs(sourceFormat.sampleRate - targetSampleRate) < 0.5 {
            // Same rate: convert float mono → int16 via converter still (format change).
            guard let converter = AVAudioConverter(from: monoFormat, to: targetFormat) else {
                throw VoiceError.recordingFailed("AVAudioConverter could not be created.")
            }
            try convertSingle(sourceBuffer, using: converter, targetFormat: targetFormat, into: file)
        } else {
            guard let converter = AVAudioConverter(from: monoFormat, to: targetFormat) else {
                throw VoiceError.recordingFailed("AVAudioConverter could not be created.")
            }
            try convertSingle(sourceBuffer, using: converter, targetFormat: targetFormat, into: file)
        }

        let data = try Data(contentsOf: url)
        guard data.count > 44, file.length > 0 else {
            throw VoiceError.recordingFailed("Rendered WAV has 0 frames (\(data.count) bytes).")
        }
        return data
    }

    private static func flattenToMonoFloat(chunks: [Data], format: AVAudioFormat) -> [Float] {
        let channels = Int(format.channelCount)
        var mono: [Float] = []
        mono.reserveCapacity(chunks.reduce(0) { $0 + $1.count / max(1, MemoryLayout<Float>.size) })

        if format.commonFormat == .pcmFormatFloat32 {
            for chunk in chunks {
                chunk.withUnsafeBytes { raw in
                    let count = raw.count / MemoryLayout<Float>.size
                    guard let base = raw.bindMemory(to: Float.self).baseAddress, count > 0 else { return }
                    let frames = count / channels
                    for f in 0..<frames {
                        var sum: Float = 0
                        for c in 0..<channels {
                            sum += base[f * channels + c]
                        }
                        mono.append(sum / Float(channels))
                    }
                }
            }
        } else if format.commonFormat == .pcmFormatInt16 {
            for chunk in chunks {
                chunk.withUnsafeBytes { raw in
                    let count = raw.count / MemoryLayout<Int16>.size
                    guard let base = raw.bindMemory(to: Int16.self).baseAddress, count > 0 else { return }
                    let frames = count / channels
                    for f in 0..<frames {
                        var sum: Float = 0
                        for c in 0..<channels {
                            sum += Float(base[f * channels + c]) / 32768.0
                        }
                        mono.append(sum / Float(channels))
                    }
                }
            }
        }
        return mono
    }

    private static func convertSingle(
        _ source: AVAudioPCMBuffer,
        using converter: AVAudioConverter,
        targetFormat: AVAudioFormat,
        into file: AVAudioFile
    ) throws {
        converter.reset()
        var supplied = false
        var finished = false

        while !finished {
            guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 4096) else {
                throw VoiceError.microphoneUnavailable
            }
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, outStatus in
                if !supplied {
                    supplied = true
                    outStatus.pointee = .haveData
                    return source
                }
                outStatus.pointee = .endOfStream
                return nil
            }
            if let error {
                throw VoiceError.recordingFailed("Converter error: \(error.localizedDescription)")
            }
            if out.frameLength > 0 {
                try file.write(from: out)
            }
            switch status {
            case .haveData:
                continue
            case .inputRanDry:
                continue
            case .endOfStream:
                finished = true
            case .error:
                throw VoiceError.recordingFailed("Audio conversion failed.")
            @unknown default:
                finished = true
            }
        }
    }
}
