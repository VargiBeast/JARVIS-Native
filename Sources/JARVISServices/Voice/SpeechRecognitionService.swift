import Foundation
import JARVISCore
import Speech

public protocol SpeechRecognizing: Sendable {
    func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String
}

// MARK: - Whisper.cpp CLI (primary)

/// Local STT via whisper-cli (whisper.cpp). Defaults:
/// `/opt/homebrew/bin/whisper-cli` + `~/.local/share/whisper/ggml-small.bin`, `-l no`.
public struct WhisperCLISpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        guard audioWAV.count > 44 else {
            throw VoiceError.transcriptionFailed("Audio payload too small (\(audioWAV.count) bytes).")
        }

        let cli = expandPath(configuration.whisperCLIPath)
        let model = expandPath(configuration.whisperModelPath)
        guard FileManager.default.isExecutableFile(atPath: cli) else {
            throw VoiceError.transcriptionFailed(
                "whisper-cli not found at \(cli). Install whisper.cpp or set WHISPER_CLI."
            )
        }
        guard FileManager.default.fileExists(atPath: model) else {
            throw VoiceError.transcriptionFailed(
                "Whisper model not found at \(model). Set WHISPER_MODEL to your ggml-*.bin path."
            )
        }

        let wavURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-whisper-\(UUID().uuidString).wav")
        try audioWAV.write(to: wavURL)
        defer { try? FileManager.default.removeItem(at: wavURL) }

        if VoiceConfiguration.voiceDebugEnabled {
            try? audioWAV.write(to: URL(fileURLWithPath: "/tmp/jarvis-last.wav"))
        }

        let lang = configuration.whisperLanguage.isEmpty ? "no" : configuration.whisperLanguage
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        // -nt / --no-timestamps; -l language; -m model; -f file
        process.arguments = [
            "-m", model,
            "-f", wavURL.path,
            "-l", lang,
            "--no-timestamps"
        ]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            throw VoiceError.transcriptionFailed("Failed to launch whisper-cli: \(error.localizedDescription)")
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                cont.resume()
            }
        }

        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        let outText = String(data: outData, encoding: .utf8) ?? ""
        let errText = String(data: errData, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 {
            let msg = errText.trimmingCharacters(in: .whitespacesAndNewlines)
            throw VoiceError.transcriptionFailed(
                msg.isEmpty ? "whisper-cli exit \(process.terminationStatus)" : msg
            )
        }

        let text = parseWhisperOutput(outText)
        if text.isEmpty {
            // Some builds print only to stderr progress + empty transcript.
            let alt = parseWhisperOutput(errText)
            if alt.isEmpty { throw VoiceError.emptyTranscript }
            return alt
        }
        return text
    }

    private func expandPath(_ path: String) -> String {
        if path.hasPrefix("~") {
            return (path as NSString).expandingTildeInPath
        }
        return path
    }

    /// whisper-cli prints progress lines; keep spoken text lines only.
    private func parseWhisperOutput(_ raw: String) -> String {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var kept: [String] = []
        for line in lines {
            let lower = line.lowercased()
            // Drop typical whisper.cpp log noise.
            if lower.hasPrefix("whisper_") { continue }
            if lower.hasPrefix("system_info") { continue }
            if lower.contains("processing") && lower.contains("mem") { continue }
            if lower.hasPrefix("main:") { continue }
            if lower.hasPrefix("ggml_") { continue }
            if lower.hasPrefix("log_") { continue }
            if lower.contains("total time") { continue }
            if lower.contains("load time") { continue }
            // Strip leading timestamps like [00:00:00.000 --> 00:00:01.000] if present.
            if line.hasPrefix("[") , let close = line.firstIndex(of: "]") {
                let rest = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { kept.append(String(rest)) }
                continue
            }
            kept.append(line)
        }
        return kept.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Apple Speech (fallback)

private final class SpeechTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _task: SFSpeechRecognitionTask?
    private var _settled = false

    var task: SFSpeechRecognitionTask? {
        get { lock.lock(); defer { lock.unlock() }; return _task }
        set { lock.lock(); _task = newValue; lock.unlock() }
    }

    func markSettled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if _settled { return false }
        _settled = true
        return true
    }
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
        case .authorized: break
        case .denied:
            throw VoiceError.transcriptionFailed(
                "Speech Recognition denied. System Settings → Privacy & Security → Speech Recognition."
            )
        case .restricted:
            throw VoiceError.transcriptionFailed("Speech Recognition is restricted on this Mac.")
        case .notDetermined:
            throw VoiceError.transcriptionFailed("Speech Recognition permission not determined.")
        @unknown default:
            throw VoiceError.transcriptionFailed("Speech Recognition not authorized.")
        }

        // Prefer user locale, fall back en-US.
        let primaryLocale = Locale.autoupdatingCurrent
        guard let recognizer = SFSpeechRecognizer(locale: primaryLocale), recognizer.isAvailable else {
            guard let fallback = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), fallback.isAvailable else {
                throw VoiceError.transcriptionFailed("SFSpeechRecognizer unavailable.")
            }
            return try await runWithRecognizer(fallback, audioWAV: audioWAV)
        }
        return try await runWithRecognizer(recognizer, audioWAV: audioWAV)
    }

    private func runWithRecognizer(_ recognizer: SFSpeechRecognizer, audioWAV: Data) async throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-stt-\(UUID().uuidString).wav")
        try audioWAV.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            return try await runRecognition(
                recognizer: recognizer,
                url: url,
                onDeviceOnly: recognizer.supportsOnDeviceRecognition
            )
        } catch VoiceError.emptyTranscript {
            throw VoiceError.emptyTranscript
        } catch {
            if recognizer.supportsOnDeviceRecognition {
                if let text = try? await runRecognition(recognizer: recognizer, url: url, onDeviceOnly: false) {
                    return text
                }
            }
            throw error
        }
    }

    private final class UncheckedRecognizerBox: @unchecked Sendable {
        let recognizer: SFSpeechRecognizer
        init(_ recognizer: SFSpeechRecognizer) { self.recognizer = recognizer }
    }

    private func runRecognition(
        recognizer: SFSpeechRecognizer,
        url: URL,
        onDeviceOnly: Bool
    ) async throws -> String {
        let box = UncheckedRecognizerBox(recognizer)
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                try await Self.recognizeOnce(recognizerBox: box, url: url, onDeviceOnly: onDeviceOnly)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 25_000_000_000)
                throw VoiceError.transcriptionFailed("Speech recognition timed out after 25s.")
            }
            let value = try await group.next()!
            group.cancelAll()
            return value
        }
    }

    private static func recognizeOnce(
        recognizerBox: UncheckedRecognizerBox,
        url: URL,
        onDeviceOnly: Bool
    ) async throws -> String {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = onDeviceOnly
        let box = SpeechTaskBox()

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            box.task = recognizerBox.recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    guard box.markSettled() else { return }
                    box.task = nil
                    let ns = error as NSError
                    let msg = error.localizedDescription.lowercased()
                    if msg.contains("no speech") || msg.contains("no match")
                        || (ns.domain == "kAFAssistantErrorDomain" && (ns.code == 1110 || ns.code == 203)) {
                        continuation.resume(throwing: VoiceError.emptyTranscript)
                    } else {
                        continuation.resume(
                            throwing: VoiceError.transcriptionFailed(error.localizedDescription)
                        )
                    }
                    return
                }
                if let result, result.isFinal {
                    guard box.markSettled() else { return }
                    box.task = nil
                    let transcript = result.bestTranscription.formattedString
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if transcript.isEmpty {
                        continuation.resume(throwing: VoiceError.emptyTranscript)
                    } else {
                        continuation.resume(returning: transcript)
                    }
                }
            }
        }
    }
}

// MARK: - MLX Whisper (optional)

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
        do { try process.run() } catch {
            throw VoiceError.transcriptionFailed("MLX Whisper not available (\(cmd)).")
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                cont.resume()
            }
        }
        if process.terminationStatus != 0 {
            throw VoiceError.transcriptionFailed("mlx_whisper exit \(process.terminationStatus)")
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
}

// MARK: - Hybrid router

public struct HybridSpeechRecognitionService: SpeechRecognizing {
    private let whisper = WhisperCLISpeechRecognitionService()
    private let apple = AppleSpeechRecognitionService()
    private let mlx = MLXWhisperSpeechRecognitionService()

    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        switch configuration.primarySTT {
        case .whisperCLI:
            do {
                return try await whisper.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch VoiceError.emptyTranscript {
                throw VoiceError.emptyTranscript
            } catch {
                JARVISLogger.info("Whisper CLI failed, falling back to Apple Speech: \(error.localizedDescription)")
                return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
            }
        case .appleSpeech:
            do {
                return try await apple.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch VoiceError.emptyTranscript {
                throw VoiceError.emptyTranscript
            } catch {
                return try await whisper.transcribe(audioWAV: audioWAV, configuration: configuration)
            }
        case .mlxWhisper:
            do {
                return try await mlx.transcribe(audioWAV: audioWAV, configuration: configuration)
            } catch VoiceError.emptyTranscript {
                throw VoiceError.emptyTranscript
            } catch {
                return try await whisper.transcribe(audioWAV: audioWAV, configuration: configuration)
            }
        }
    }
}
