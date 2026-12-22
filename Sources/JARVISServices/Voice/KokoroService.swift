import Foundation
import JARVISCore

/// Local, offline synthesis through an explicitly provisioned Python environment.
/// The worker reports only fixed stage codes (not raw exceptions or spoken text).
public actor KokoroService: TextToSpeechSynthesizing {
    public init() {}
    public func synthesize(text: String, configuration: VoiceConfiguration) async throws -> (Data, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 8_000 else { throw VoiceError.kokoroUnavailable("Text is empty or exceeds the local speech chunk limit.") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jarvis-kokoro-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let outURL = dir.appendingPathComponent("speech.wav")
        let python = resolvePython(configured: configuration.kokoroPythonPath)
        guard FileManager.default.isExecutableFile(atPath: python) else {
            throw VoiceError.kokoroUnavailable("No local Kokoro Python environment. Run scripts/setup-kokoro.sh, then choose its Python in Settings.")
        }
        let voice = configuration.kokoroVoice.isEmpty ? "bm_george" : configuration.kokoroVoice
        guard voice.range(of: #"^[a-z]{2}_[a-z0-9_]{1,40}$"#, options: .regularExpression) != nil else {
            throw VoiceError.kokoroUnavailable("Invalid voice ID. Use a Kokoro preset such as bm_george.")
        }
        let rate = configuration.speechRate.isFinite ? min(1.5, max(0.65, configuration.speechRate)) : 1
        let script = """
        import sys
        text = sys.stdin.read()
        voice, out, speed = sys.argv[1], sys.argv[2], float(sys.argv[3])
        lang = voice[0]
        errors = []
        try:
            import numpy as np
            import soundfile as sf
        except Exception:
            print("JARVIS_KOKORO:dependencies")
            sys.exit(1)
        def write(chunks):
            audio = np.concatenate([np.asarray(c, dtype=np.float32).reshape(-1) for c in chunks])
            if audio.size < 2400 or not np.isfinite(audio).all() or np.max(np.abs(audio)) < 0.0001:
                raise ValueError("empty")
            sf.write(out, np.clip(audio, -0.95, 0.95), 24000, subtype="PCM_16", format="WAV")
        try:
            from kokoro import KPipeline
            try:
                pipeline = KPipeline(lang_code=lang)
                chunks = []
                for result in pipeline(text, voice=voice, speed=speed):
                    a = result.audio if hasattr(result, "audio") else result[2]
                    if a is not None:
                        chunks.append(a.detach().cpu().numpy() if hasattr(a, "detach") else a)
                write(chunks)
                print("JARVIS_KOKORO:ok")
                sys.exit(0)
            except Exception:
                errors.append("kokoro_model_voice_or_phonemizer")
        except ImportError:
            errors.append("kokoro_package")
        try:
            from mlx_audio.tts.utils import load_model
            model = load_model("mlx-community/Kokoro-82M-bf16")
            chunks = [r.audio for r in model.generate(text=text, voice=voice, speed=speed, lang_code=lang)]
            write(chunks)
            print("JARVIS_KOKORO:ok")
            sys.exit(0)
        except ImportError:
            errors.append("mlx_package")
        except Exception:
            errors.append("mlx_model_voice_or_phonemizer")
        print("JARVIS_KOKORO:" + ",".join(errors))
        sys.exit(1)
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-c", script, voice, outURL.path, String(rate)]
        DiagnosticLog.shared.record(.kokoroLoading)
        let result: Data
        do { result = try await VoiceProcess.run(process, input: Data(trimmed.utf8), timeout: .seconds(90)) }
        catch is CancellationError { throw CancellationError() }
        catch { DiagnosticLog.shared.record(.kokoroError, .error); throw VoiceError.kokoroUnavailable("Local helper did not finish. Check the Python environment and cached weights.") }
        guard process.terminationStatus == 0 else {
            DiagnosticLog.shared.record(.kokoroError, .error, value: Int(process.terminationStatus))
            let code = String(decoding: result, as: UTF8.self).split(separator: "\n").last { $0.hasPrefix("JARVIS_KOKORO:") } ?? ""
            let known = ["dependencies","kokoro_model_voice_or_phonemizer","kokoro_package","mlx_package","mlx_model_voice_or_phonemizer"]
            let reasons = known.filter { code.contains($0) }
            throw VoiceError.kokoroUnavailable("Local synthesis failed (" + (reasons.isEmpty ? "helper exit \(process.terminationStatus)" : reasons.joined(separator: ", ")) + "). Run setup-kokoro.sh to install and cache the model/voice. No network download is attempted during synthesis.")
        }
        let data = try Data(contentsOf: outURL)
        guard VoiceAudio.validWAV(data) else { DiagnosticLog.shared.record(.kokoroError, .error); throw VoiceError.kokoroUnavailable("Kokoro did not produce valid PCM WAV audio.") }
        DiagnosticLog.shared.record(.kokoroGenerated, value: data.count)
        return (data, "audio/wav")
    }
    private func resolvePython(configured: String) -> String {
        let explicit = configured.isEmpty ? ProcessInfo.processInfo.environment["KOKORO_PYTHON"] ?? "" : configured
        if !explicit.isEmpty { return (explicit as NSString).expandingTildeInPath }
        let candidates = [NSHomeDirectory() + "/.venv/jarvis-kokoro/bin/python",
                          NSHomeDirectory() + "/jarvis-kokoro/bin/python",
                          "/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? candidates[0]
    }
}
