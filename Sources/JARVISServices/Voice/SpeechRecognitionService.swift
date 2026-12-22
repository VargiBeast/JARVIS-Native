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
        guard VoiceAudio.validWAV(audioWAV) else {
            throw VoiceError.transcriptionFailed("Audio payload too small (\(audioWAV.count) bytes).")
        }

        let configured = expandPath(configuration.whisperCLIPath)
        let candidates = [configured] + (configured == "/opt/homebrew/bin/whisper-cli" ? ["/usr/local/bin/whisper-cli", "/opt/homebrew/bin/whisper-cpp", "/usr/local/bin/whisper-cpp"] : [])
        let cli = candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? configured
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

        let lang = configuration.whisperLanguage.isEmpty ? "auto" : configuration.whisperLanguage
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        // -nt / --no-timestamps; -l language; -m model; -f file
        process.arguments = [
            "-m", model,
            "-f", wavURL.path,
            "-l", lang,
            "--no-timestamps"
        ]
        let outData = try await VoiceProcess.run(process)
        guard process.terminationStatus == 0 else {
            throw VoiceError.transcriptionFailed("whisper-cli exit \(process.terminationStatus)")
        }
        let text = parseWhisperOutput(String(decoding: outData, as: UTF8.self))
        if text.isEmpty { throw VoiceError.emptyTranscript }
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

    private var continuation: CheckedContinuation<String, Error>?

    func install(_ continuation: CheckedContinuation<String, Error>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !_settled else { return false }
        self.continuation = continuation
        return true
    }

    func attach(_ task: SFSpeechRecognitionTask) {
        lock.lock()
        if _settled { lock.unlock(); task.cancel(); return }
        _task = task
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        guard !_settled else { lock.unlock(); return }
        _settled = true
        let pending = continuation
        let running = _task
        continuation = nil
        _task = nil
        lock.unlock()
        running?.cancel()
        pending?.resume(throwing: CancellationError())
    }

    func markSettled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if _settled { return false }
        _settled = true
        _task = nil
        continuation = nil
        return true
    }
}

public struct AppleSpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        guard VoiceAudio.validWAV(audioWAV) else {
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

        try Task.checkCancellation()
        let lang = configuration.whisperLanguage.lowercased()
        let locales: [Locale]
        switch lang {
        case "", "auto": locales = [Locale.autoupdatingCurrent, Locale(identifier: "en-US"), Locale(identifier: "en-GB")]
        case "no", "nb": locales = [Locale(identifier: "nb-NO"), Locale(identifier: "nn-NO")]
        case "nn": locales = [Locale(identifier: "nn-NO"), Locale(identifier: "nb-NO")]
        case "en": locales = [Locale(identifier: "en-US"), Locale(identifier: "en-GB")]
        default: locales = [Locale(identifier: lang)]
        }
        let supported = SFSpeechRecognizer.supportedLocales()
        let preferred = locales.flatMap { locale in
            [locale] + supported.filter { $0.language.languageCode == locale.language.languageCode }
        }
        var used = Set<String>()
        var lastFailure: String?
        for locale in preferred where used.insert(locale.identifier).inserted {
            try Task.checkCancellation()
            guard let recognizer = SFSpeechRecognizer(locale: locale),
                  recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { continue }
            do { return try await runWithRecognizer(recognizer, audioWAV: audioWAV) }
            catch is CancellationError { throw CancellationError() }
            catch VoiceError.emptyTranscript { throw VoiceError.emptyTranscript }
            catch {
                lastFailure = error.localizedDescription
                // Try at most two available on-device locales. Never enable server recognition.
                if used.count >= 2 { break }
            }
        }
        throw VoiceError.transcriptionFailed(lastFailure ?? "No available on-device speech recognition for the selected language. Try English or install a local Whisper model.")
    }

    private func runWithRecognizer(_ recognizer: SFSpeechRecognizer, audioWAV: Data) async throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-stt-\(UUID().uuidString).wav")
        try audioWAV.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        guard recognizer.supportsOnDeviceRecognition else {
            throw VoiceError.transcriptionFailed("On-device recognition unavailable for this locale.")
        }
        return try await runRecognition(recognizer: recognizer, url: url, onDeviceOnly: true)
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

        return try await withTaskCancellationHandler {
            return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                guard box.install(continuation) else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let task = recognizerBox.recognizer.recognitionTask(with: request) { result, error in
                    if let error {
                        guard box.markSettled() else { return }
                        let ns = error as NSError
                        let msg = error.localizedDescription.lowercased()
                        if msg.contains("no speech") || msg.contains("no match")
                            || (ns.domain == "kAFAssistantErrorDomain" && ns.code == 1110) {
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
                        let transcript = result.bestTranscription.formattedString
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if transcript.isEmpty {
                            continuation.resume(throwing: VoiceError.emptyTranscript)
                        } else {
                            continuation.resume(returning: transcript)
                        }
                    }
                }
                box.attach(task)
            }
        } onCancel: { box.cancel() }
    }
}

// MARK: - MLX Whisper (optional)

public struct MLXWhisperSpeechRecognitionService: SpeechRecognizing {
    public init() {}

    public func transcribe(audioWAV: Data, configuration: VoiceConfiguration) async throws -> String {
        guard VoiceAudio.validWAV(audioWAV) else {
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
        process.currentDirectoryURL = url.deletingLastPathComponent()
        let txtURL = url.deletingPathExtension().appendingPathExtension("txt")
        defer { try? FileManager.default.removeItem(at: txtURL) }
        _ = try await VoiceProcess.run(process)
        if process.terminationStatus != 0 {
            throw VoiceError.transcriptionFailed("mlx_whisper exit \(process.terminationStatus)")
        }
        let out = try String(contentsOf: txtURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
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
        let order: [STTEngineKind]
        switch configuration.primarySTT {
        case .whisperCLI: order = [.whisperCLI, .appleSpeech]
        case .appleSpeech: order = [.appleSpeech, .whisperCLI]
        case .mlxWhisper: order = [.mlxWhisper, .whisperCLI, .appleSpeech]
        }
        var failures: [String] = []
        var noSpeech = false
        for (index, engine) in order.enumerated() {
            try Task.checkCancellation()
            if index > 0 { DiagnosticLog.shared.record(.recognitionRetry, .warning) }
            let service: any SpeechRecognizing
            switch engine {
            case .whisperCLI: service = whisper; DiagnosticLog.shared.record(.recognitionWhisper)
            case .appleSpeech: service = apple; DiagnosticLog.shared.record(.recognitionApple)
            case .mlxWhisper: service = mlx; DiagnosticLog.shared.record(.recognitionMLX)
            }
            do { return try await service.transcribe(audioWAV: audioWAV, configuration: configuration) }
            catch is CancellationError { throw CancellationError() }
            catch VoiceError.emptyTranscript { noSpeech = true }
            catch {
                try Task.checkCancellation()
                failures.append(engine.displayName + ": " + error.localizedDescription)
                DiagnosticLog.shared.record(.recognitionError, .warning, value: (error as NSError).code)
            }
        }
        if noSpeech && failures.isEmpty { throw VoiceError.emptyTranscript }
        throw VoiceError.transcriptionFailed((noSpeech ? "No speech recognized. " : "") + failures.joined(separator: " | "))
    }
}
