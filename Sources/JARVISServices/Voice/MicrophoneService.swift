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

/// macOS mic capture: tap on input node using hardware outputFormat, offline 16 kHz mono WAV.
public actor MicrophoneService: MicrophoneCapturing {
    private var audioEngine: AVAudioEngine?
    private let store = PCMBufferStore()
    private var isRecording = false
    private var isStopping = false
    private let targetSampleRate: Double = 16_000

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

        // Tear down any stale engine first.
        if let existing = audioEngine {
            existing.inputNode.removeTap(onBus: 0)
            existing.stop()
            audioEngine = nil
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode

        // On macOS the reliable tap format is the node's outputFormat (hardware stream).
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

        // Remove any previous tap defensively.
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            store.append(buffer)
        }

        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            store.reset()
            throw VoiceError.recordingFailed("AVAudioEngine failed to start: \(error.localizedDescription)")
        }

        // Brief settle so the first buffers arrive before VAD samples silence.
        try? await Task.sleep(nanoseconds: 80_000_000)

        audioEngine = engine
        isRecording = true
        JARVISLogger.info("Mic recording started (\(Int(format.sampleRate)) Hz, \(format.channelCount) ch)")
    }

    public func stopRecording() async throws -> Data {
        guard isRecording, !isStopping else { throw VoiceError.microphoneUnavailable }
        isStopping = true
        defer { isStopping = false }

        // Allow a couple of buffers after the user releases the button.
        try? await Task.sleep(nanoseconds: 60_000_000)

        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        isRecording = false

        guard let captured = store.finish() else {
            throw VoiceError.recordingFailed("No active capture session. Hold/press mic again and speak.")
        }
        guard !captured.chunks.isEmpty, captured.frames > 0 else {
            throw VoiceError.recordingFailed(
                "No audio buffers captured. Check mic permission, input device, and that the app is not muted."
            )
        }

        do {
            let data = try Self.renderWAV(
                chunks: captured.chunks,
                sourceFormat: captured.format,
                targetSampleRate: targetSampleRate
            )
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

    private static func renderWAV(chunks: [Data], sourceFormat: AVAudioFormat, targetSampleRate: Double) throws -> Data {
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: true
        ) else {
            throw VoiceError.microphoneUnavailable
        }

        print("[STT FMT] src:", sourceFormat, "chunks:", chunks.count)
        let sourceBuffers = try makeSourceBuffers(chunks: chunks, format: sourceFormat)
        guard !sourceBuffers.isEmpty else {
            throw VoiceError.recordingFailed("Decoded zero source buffers.")
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-mic-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        let writtenFrames: AVAudioFramePosition
        do {
            let file = try AVAudioFile(
                forWriting: url,
                settings: targetFormat.settings,
                commonFormat: .pcmFormatInt16,
                interleaved: true
            )

            if sourceFormat.sampleRate == targetFormat.sampleRate
                && sourceFormat.channelCount == 1
                && sourceFormat.commonFormat == .pcmFormatInt16
            {
                for buffer in sourceBuffers { try file.write(from: buffer) }
            } else {
                guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
                    throw VoiceError.recordingFailed("AVAudioConverter could not be created.")
                }
                try convert(buffers: sourceBuffers, using: converter, targetFormat: targetFormat, into: file)
            }
            writtenFrames = file.length
        }

        let data = try Data(contentsOf: url)
        guard data.count > 44, writtenFrames > 0 else {
            throw VoiceError.recordingFailed("Rendered WAV has 0 frames (\(data.count) bytes).")
        }
        return data
    }

    private static func makeSourceBuffers(chunks: [Data], format: AVAudioFormat) throws -> [AVAudioPCMBuffer] {
        let bytesPerFrame = Int(format.streamDescription.pointee.mBytesPerFrame)
        guard bytesPerFrame > 0 else { throw VoiceError.microphoneUnavailable }
        var buffers: [AVAudioPCMBuffer] = []
        for chunk in chunks {
            let frameCount = chunk.count / bytesPerFrame
            guard frameCount > 0 else { continue }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else { continue }
            buffer.frameLength = AVAudioFrameCount(frameCount)
            if format.commonFormat == .pcmFormatFloat32, let dst = buffer.floatChannelData {
                chunk.withUnsafeBytes { raw in
                    guard let base = raw.bindMemory(to: Float.self).baseAddress else { return }
                    let channels = Int(format.channelCount)
                    for frame in 0..<frameCount {
                        for channel in 0..<channels {
                            dst[channel][frame] = base[frame * channels + channel]
                        }
                    }
                }
            } else if format.commonFormat == .pcmFormatInt16, let dst = buffer.int16ChannelData {
                chunk.withUnsafeBytes { raw in
                    guard let base = raw.bindMemory(to: Int16.self).baseAddress else { return }
                    let channels = Int(format.channelCount)
                    for frame in 0..<frameCount {
                        for channel in 0..<channels {
                            dst[channel][frame] = base[frame * channels + channel]
                        }
                    }
                }
            } else if let mData = buffer.audioBufferList.pointee.mBuffers.mData {
                chunk.copyBytes(
                    to: mData.assumingMemoryBound(to: UInt8.self),
                    count: min(chunk.count, Int(buffer.audioBufferList.pointee.mBuffers.mDataByteSize))
                )
            }
            buffers.append(buffer)
        }
        return buffers
    }

    private static func convert(
        buffers: [AVAudioPCMBuffer],
        using converter: AVAudioConverter,
        targetFormat: AVAudioFormat,
        into file: AVAudioFile
    ) throws {
        var index = 0
        var finished = false
        converter.reset()

        while !finished {
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 4096) else {
                throw VoiceError.microphoneUnavailable
            }
            var error: NSError?
            var suppliedThisCall = false
            let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
                if suppliedThisCall {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                guard index < buffers.count else {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                suppliedThisCall = true
                let buffer = buffers[index]
                index += 1
                outStatus.pointee = .haveData
                return buffer
            }
            if let error {
                throw VoiceError.recordingFailed("Converter error: \(error.localizedDescription)")
            }
            if outBuffer.frameLength > 0 {
                try file.write(from: outBuffer)
            }
            switch status {
            case .haveData:
                continue
            case .inputRanDry:
                if index >= buffers.count {
                    finished = true
                }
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
