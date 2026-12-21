import Foundation
import JARVISCore
import Speech

public protocol SpeechRecognizing: Sendable {
    func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String
}

/// Holds the recognition task so ARC cannot cancel mid-flight.
private final class SpeechTaskBox: @unchecked Sendable {
    var task: SFSpeechRecognitionTask?
}

public struct AppleSpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        guard audioWAV.count > 44 else {
            throw VoiceError.transcriptionFailed("Audio payload too small (\(audioWAV.count) bytes).")
        }

        let status = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        switch status {
        case .authorized:
            break
        case .denied:
            throw VoiceError.transcriptionFailed(
                "Speech Recognition denied. System Settings → Privacy & Security → Speech Recognition → enable J.A.R.V.I.S."
            )
        case .restricted:
            throw VoiceError.transcriptionFailed("Speech Recognition is restricted on this Mac.")
        case .notDetermined:
            throw VoiceError.transcriptionFailed("Speech Recognition permission not determined. Try again after the system prompt.")
        @unknown default:
            throw VoiceError.transcriptionFailed("Speech Recognition not authorized (status \(status.rawValue)).")
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            throw VoiceError.transcriptionFailed("Could not create SFSpeechRecognizer for en-US.")
        }
        guard recognizer.isAvailable else {
            throw VoiceError.transcriptionFailed("SFSpeechRecognizer unavailable (network/on-device). Try again or check Speech Recognition privacy.")
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-stt-\(UUID().uuidString).wav")
        try audioWAV.write(to: url)

        // Prefer on-device when available, but fall back to network recognition if needed.
        do {
            let text = try await runRecognition(
                recognizer: recognizer,
                url: url,
                onDeviceOnly: recognizer.supportsOnDeviceRecognition
            )
            try? FileManager.default.removeItem(at: url)
            return text
        } catch {
            if recognizer.supportsOnDeviceRecognition {
                // Retry without forcing on-device.
                do {
                    let text = try await runRecognition(recognizer: recognizer, url: url, onDeviceOnly: false)
                    try? FileManager.default.removeItem(at: url)
                    return text
                } catch {
                    try? FileManager.default.removeItem(at: url)
                    throw error
                }
            }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private func runRecognition(
        recognizer: SFSpeechRecognizer,
        url: URL,
        onDeviceOnly: Bool
    ) async throws -> String {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = onDeviceOnly

        let box = SpeechTaskBox()

        return try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var settled = false

            func settle(_ body: () -> Void) {
                lock.lock()
                defer { lock.unlock() }
                guard !settled else { return }
                settled = true
                body()
            }

            box.task = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    settle {
                        box.task = nil
                        let ns = error as NSError
                        // Cancelled / no-speech often surfaces as domain errors — map clearly.
                        if ns.domain == "kAFAssistantErrorDomain" || ns.localizedDescription.lowercased().contains("no speech") {
                            continuation.resume(throwing: VoiceError.emptyTranscript)
                        } else {
                            continuation.resume(
                                throwing: VoiceError.transcriptionFailed(error.localizedDescription)
                            )
                        }
                    }
                    return
                }
                guard let result else { return }
                if result.isFinal {
                    settle {
                        box.task = nil
                        let text = result.bestTranscription.formattedString
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if text.isEmpty {
                            continuation.resume(throwing: VoiceError.emptyTranscript)
                        } else {
                            continuation.resume(returning: text)
                        }
                    }
                }
            }

            // Safety timeout so UI never sticks on "Transcribing".
            Task {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                settle {
                    box.task?.cancel()
                    box.task = nil
                    continuation.resume(
                        throwing: VoiceError.transcriptionFailed("Speech recognition timed out after 25s.")
                    )
                }
            }
        }
    }
}

public struct MLXWhisperSpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        guard audioWAV.count > 44 else {
            throw VoiceError.transcriptionFailed("Audio payload too small (\(audioWAV.count) bytes).")
        }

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
        } catch {
            throw VoiceError.transcriptionFailed(
                "MLX Whisper not available (\(cmd)). Install mlx-whisper or switch STT to Apple Speech in Settings."
            )
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                cont.resume()
            }
        }

        if process.terminationStatus != 0 {
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if let alt = try? await runPythonMLX(url: url) {
                return alt
            }
            throw VoiceError.transcriptionFailed(
                err.isEmpty ? "mlx_whisper exit \(process.terminationStatus)" : err
            )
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
        process.arguments = [
            "python3", "-m", "mlx_whisper", url.path,
            "--model", "mlx-community/whisper-large-v3-turbo"
        ]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                cont.resume()
            }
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
        case .appleSpeech:
            do {
                return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch let primary as VoiceError {
                // Empty transcript should not waste time on MLX.
                if case .emptyTranscript = primary { throw primary }
                do {
                    return try await mlx.transcribe(audioWAV: audioWAV, configuration: configuration)
                } catch {
                    // Prefer the clearer Apple / permission error over a missing-module MLX error.
                    throw primary
                }
            } catch {
                do {
                    return try await mlx.transcribe(audioWAV: audioWAV, configuration: configuration)
                } catch {
                    throw VoiceError.transcriptionFailed(error.localizedDescription)
                }
            }
        case .mlxWhisper:
            do {
                return try await mlx.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch let primary as VoiceError {
                if case .emptyTranscript = primary { throw primary }
                return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch {
                return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
            }
        }
    }
}
