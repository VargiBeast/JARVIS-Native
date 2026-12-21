import Foundation
import JARVISCore
import Speech

public protocol SpeechRecognizing: Sendable {
    func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String
}

public struct AppleSpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        let status = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard status == .authorized else {
            throw VoiceError.transcriptionFailed("Speech recognition not authorized.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            throw VoiceError.transcriptionFailed("SFSpeechRecognizer unavailable.")
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-stt-\(UUID().uuidString).wav")
        try audioWAV.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = true

        return try await withCheckedThrowingContinuation { continuation in
            recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    continuation.resume(throwing: VoiceError.transcriptionFailed(error.localizedDescription))
                    return
                }
                guard let result, result.isFinal else { return }
                let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    continuation.resume(throwing: VoiceError.emptyTranscript)
                } else {
                    continuation.resume(returning: text)
                }
            }
        }
    }
}

public struct MLXWhisperSpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-mlx-\(UUID().uuidString).wav")
        try audioWAV.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let cmd = configuration.mlxWhisperCommand
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [cmd, url.path, "--model", "mlx-community/whisper-large-v3-turbo", "--output-format", "txt"]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw VoiceError.transcriptionFailed("MLX Whisper not available (\(cmd)). Install mlx-whisper or switch STT to Apple Speech.")
        }

        if process.terminationStatus != 0 {
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if let alt = try? await runPythonMLX(url: url) {
                return alt
            }
            throw VoiceError.transcriptionFailed(err.isEmpty ? "mlx_whisper exit \(process.terminationStatus)" : err)
        }

        let txtURL = url.deletingPathExtension().appendingPathExtension("txt")
        if let text = try? String(contentsOf: txtURL, encoding: .utf8) {
            try? FileManager.default.removeItem(at: txtURL)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { throw VoiceError.emptyTranscript }
            return trimmed
        }

        let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if out.isEmpty { throw VoiceError.emptyTranscript }
        return out
    }

    private func runPythonMLX(url: URL) async throws -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-m", "mlx_whisper", url.path, "--model", "mlx-community/whisper-large-v3-turbo"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let txtURL = url.deletingPathExtension().appendingPathExtension("txt")
        if let text = try? String(contentsOf: txtURL, encoding: .utf8) {
            try? FileManager.default.removeItem(at: txtURL)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (out?.isEmpty == false) ? out : nil
    }
}

public struct HybridSpeechRecognitionService: SpeechRecognizing {
    private let mlx = MLXWhisperSpeechRecognitionService()
    private let apple = AppleSpeechRecognitionService()

    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        switch configuration.primarySTT {
        case .mlxWhisper:
            do {
                return try await mlx.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch {
                return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
            }
        case .appleSpeech:
            return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
        }
    }
}
