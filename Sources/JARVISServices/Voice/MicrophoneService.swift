import AVFoundation
import Foundation
import JARVISCore

public protocol MicrophoneCapturing: AnyObject, Sendable {
    func requestPermission() async -> Bool
    func startRecording() async throws
    func stopRecording() async throws -> Data
    func cancel() async
}

/// Records mono 16 kHz PCM WAV from the default input device (push-to-talk).
public actor MicrophoneService: MicrophoneCapturing {
    private var audioEngine: AVAudioEngine?
    private var outputFile: AVAudioFile?
    private var tempURL: URL?
    private var isRecording = false
    private let sampleRate: Double = 16_000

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
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw VoiceError.microphoneUnavailable
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-mic-\(UUID().uuidString).wav")
        tempURL = url

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        outputFile = file

        guard let converterFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: true
        ) else {
            throw VoiceError.microphoneUnavailable
        }

        let converter = AVAudioConverter(from: inputFormat, to: converterFormat)
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
            guard let converter else { return }
            let ratio = converterFormat.sampleRate / inputFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: converterFormat, frameCapacity: capacity) else { return }
            var error: NSError?
            var consumed = false
            let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }
            if status != .error, outBuffer.frameLength > 0 {
                try? file.write(from: outBuffer)
            }
        }

        engine.prepare()
        try engine.start()
        audioEngine = engine
        isRecording = true
    }

    public func stopRecording() async throws -> Data {
        guard isRecording else { throw VoiceError.microphoneUnavailable }
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        outputFile = nil
        isRecording = false

        guard let url = tempURL else { throw VoiceError.microphoneUnavailable }
        defer {
            try? FileManager.default.removeItem(at: url)
            tempURL = nil
        }
        return try Data(contentsOf: url)
    }

    public func cancel() async {
        if isRecording {
            audioEngine?.inputNode.removeTap(onBus: 0)
            audioEngine?.stop()
            audioEngine = nil
            outputFile = nil
            isRecording = false
        }
        if let url = tempURL {
            try? FileManager.default.removeItem(at: url)
            tempURL = nil
        }
    }
}
