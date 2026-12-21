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
        text = sys.argv[1]
        voice = sys.argv[2]
        out = sys.argv[3]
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
        sys.stderr.write(
            'Kokoro unavailable. Install into a dedicated venv:\n'
            '  python3 -m venv ~/.venv/jarvis-kokoro\n'
            '  source ~/.venv/jarvis-kokoro/bin/activate\n'
            '  pip install kokoro soundfile numpy\n'
            '  export KOKORO_PYTHON=$HOME/.venv/jarvis-kokoro/bin/python\n'
            'Errors: ' + '; '.join(errors)
        )
        sys.exit(1)
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [python, "-c", script, trimmed, voice, outURL.path]
        var env = ProcessInfo.processInfo.environment
        env["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        process.environment = env
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()

        do {
            try process.run()
        } catch {
            throw VoiceError.kokoroUnavailable(
                "Failed to launch \(python). Create a venv, install kokoro or mlx-audio, set KOKORO_PYTHON."
            )
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                cont.resume()
            }
        }

        if process.terminationStatus != 0 || !FileManager.default.fileExists(atPath: outURL.path) {
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let trimmedErr = err.trimmingCharacters(in: .whitespacesAndNewlines)
            throw VoiceError.kokoroUnavailable(
                trimmedErr.isEmpty
                    ? "exit \(process.terminationStatus). Install: pip install kokoro soundfile numpy && export KOKORO_PYTHON=…"
                    : trimmedErr
            )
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
