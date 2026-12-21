import Foundation
import JARVISCore

/// Local Kokoro TTS via isolated Python (mlx-audio or kokoro package).
public actor KokoroService: TextToSpeechSynthesizing {
    public init() {}

    public func synthesize(text: String, configuration: VoiceConfiguration) async throws -> (Data, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw VoiceError.kokoroUnavailable("Empty text") }

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("jarvis-kokoro-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let python: String
        if !configuration.kokoroPythonPath.isEmpty {
            python = configuration.kokoroPythonPath
        } else if let env = ProcessInfo.processInfo.environment["KOKORO_PYTHON"], !env.isEmpty {
            python = env
        } else {
            python = resolvePython()
        }

        // Fast preflight: is this Python even executable?
        if python != "python3", !FileManager.default.isExecutableFile(atPath: python) {
            throw VoiceError.kokoroUnavailable(
                "Python not found at \(python). Create a venv and set KOKORO_PYTHON. See docs/VOICE.md."
            )
        }

        let voice = configuration.kokoroVoice.isEmpty ? "bm_george" : configuration.kokoroVoice
        let script = """
        import sys, os, shutil
        text = sys.stdin.read()
        voice = sys.argv[1]
        out = sys.argv[2]
        errors = []
        try:
            from mlx_audio.tts.generate import generate_audio
            prefix = out[:-4] if out.endswith('.wav') else out
            generate_audio(text=text, model='mlx-community/Kokoro-82M-bf16', voice=voice, file_prefix=prefix)
            if not os.path.exists(out):
                alt = prefix + '-1.wav'
                if os.path.exists(alt):
                    shutil.move(alt, out)
            if not os.path.exists(out):
                raise RuntimeError('mlx-audio produced no wav at ' + out)
            sys.exit(0)
        except Exception as e:
            errors.append('mlx-audio: ' + str(e))
        try:
            from kokoro import KPipeline
            import soundfile as sf
            import numpy as np
            lang = 'b' if voice.startswith('b') else 'a'
            pipeline = KPipeline(lang_code=lang)
            chunks = [audio for _, _, audio in pipeline(text, voice=voice, speed=1.0)]
            if not chunks:
                raise RuntimeError('Kokoro returned no audio')
            sf.write(out, np.concatenate(chunks), 24000)
            sys.exit(0)
        except Exception as e:
            errors.append('kokoro: ' + str(e))
        sys.exit(1)
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [python, "-c", script, voice, outURL.path]
        _ = try await VoiceProcess.run(process, input: Data(trimmed.utf8))
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: outURL.path) else {
            throw VoiceError.kokoroUnavailable("Check local Python environment and cached Kokoro weights.")
        }

        let data = try Data(contentsOf: outURL)
        guard !data.isEmpty else {
            throw VoiceError.kokoroUnavailable("Empty WAV from Kokoro")
        }
        return (data, "audio/wav")
    }

    private func resolvePython() -> String {
        let candidates = [
            NSHomeDirectory() + "/.venv/jarvis-kokoro/bin/python",
            NSHomeDirectory() + "/jarvis-kokoro/bin/python",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "python3"
        ]
        for path in candidates {
            if path == "python3" { return path }
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return "python3"
    }
}
