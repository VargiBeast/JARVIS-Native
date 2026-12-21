import AVFoundation
import Foundation
import JARVISCore

public protocol MicrophoneCapturing: AnyObject, Sendable {
    func requestPermission() async -> Bool
    func startRecording() async throws
    func stopRecording() async throws -> Data
    func cancel() async
}

/// Thread-safe accumulation of native-format PCM buffers captured on the audio I/O thread.
private final class PCMBufferStore: @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [Data] = []
    private(set) var format: AVAudioFormat?
    private var stopped = false

    func configure(format: AVAudioFormat) {
        lock.lock()
        defer { lock.unlock() }
        self.format = format
        chunks.removeAll(keepingCapacity: true)
        stopped = false
    }

    /// Copy PCM bytes out of the real-time buffer. Must not allocate converters or touch files.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped else { return }
        guard let data = Self.copyPCMData(from: buffer) else { return }
        if !data.isEmpty {
            chunks.append(data)
        }
    }

    func finish() -> (format: AVAudioFormat, chunks: [Data])? {
        lock.lock()
        defer { lock.unlock() }
        stopped = true
        guard let format else { return nil }
        let result = (format, chunks)
        chunks = []
        return result
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        stopped = true
        chunks = []
        format = nil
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

/// Records using the device native format in the real-time callback,
/// then converts offline to mono 16 kHz Int16 WAV when recording stops.
public actor MicrophoneService: MicrophoneCapturing {
    private var audioEngine: AVAudioEngine?
    private let store = PCMBufferStore()
    private var isRecording = false
    private let targetSampleRate: Double = 16_000

    public init() {}

    public func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    public func startRecording() async throws {
        guard !isRecording else { return }
        let granted = await requestPermission()
        guard granted else { throw VoiceError.microphonePermissionDenied }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.inputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw VoiceError.microphoneUnavailable
        }

        store.configure(format: inputFormat)
        let store = self.store

        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
            // Real-time path: copy bytes only. No converter, no file I/O.
            store.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            store.reset()
            throw VoiceError.microphoneUnavailable
        }

        audioEngine = engine
        isRecording = true
    }

    public func stopRecording() async throws -> Data {
        guard isRecording else { throw VoiceError.microphoneUnavailable }

        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        isRecording = false

        guard let captured = store.finish() else {
            throw VoiceError.microphoneUnavailable
        }
        guard !captured.chunks.isEmpty else {
            throw VoiceError.transcriptionFailed("No audio captured.")
        }

        return try Self.renderWAV(
            chunks: captured.chunks,
            sourceFormat: captured.format,
            targetSampleRate: targetSampleRate
        )
    }

    public func cancel() async {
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

    private static func renderWAV(
        chunks: [Data],
        sourceFormat: AVAudioFormat,
        targetSampleRate: Double
    ) throws -> Data {
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: true
        ) else {
            throw VoiceError.microphoneUnavailable
        }

        let sourceBuffers = try makeSourceBuffers(chunks: chunks, format: sourceFormat)
        guard !sourceBuffers.isEmpty else {
            throw VoiceError.transcriptionFailed("No audio captured.")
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

        if sourceFormat.sampleRate == targetFormat.sampleRate
            && sourceFormat.channelCount == 1
            && sourceFormat.commonFormat == .pcmFormatInt16
        {
            for buffer in sourceBuffers {
                try file.write(from: buffer)
            }
        } else {
            guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
                throw VoiceError.microphoneUnavailable
            }
            try convert(buffers: sourceBuffers, using: converter, targetFormat: targetFormat, into: file)
        }

        return try Data(contentsOf: url)
    }

    private static func makeSourceBuffers(chunks: [Data], format: AVAudioFormat) throws -> [AVAudioPCMBuffer] {
        let bytesPerFrame = Int(format.streamDescription.pointee.mBytesPerFrame)
        guard bytesPerFrame > 0 else { throw VoiceError.microphoneUnavailable }

        var buffers: [AVAudioPCMBuffer] = []
        for chunk in chunks {
            let frameCount = chunk.count / bytesPerFrame
            guard frameCount > 0 else { continue }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else {
                continue
            }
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
        var inputExhausted = false

        while !inputExhausted {
            let capacity: AVAudioFrameCount = 4096
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
                throw VoiceError.microphoneUnavailable
            }

            var error: NSError?
            let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
                if index >= buffers.count {
                    outStatus.pointee = .endOfStream
                    inputExhausted = true
                    return nil
                }
                let buffer = buffers[index]
                index += 1
                outStatus.pointee = .haveData
                return buffer
            }

            if let error {
                throw VoiceError.transcriptionFailed(error.localizedDescription)
            }

            switch status {
            case .haveData:
                if outBuffer.frameLength > 0 {
                    try file.write(from: outBuffer)
                }
            case .inputRanDry:
                continue
            case .endOfStream:
                if outBuffer.frameLength > 0 {
                    try file.write(from: outBuffer)
                }
                inputExhausted = true
            case .error:
                throw VoiceError.transcriptionFailed("Audio conversion failed.")
            @unknown default:
                inputExhausted = true
            }
        }
    }
}
