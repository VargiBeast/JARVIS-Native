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
            python = "python3"
        }

        let voice = configuration.kokoroVoice.isEmpty ? "bm_george" : configuration.kokoroVoice
        let script = """
        import sys
        text = sys.argv[1]
        voice = sys.argv[2]
        out = sys.argv[3]
        try:
            from mlx_audio.tts.generate import generate_audio
            generate_audio(text=text, model='mlx-community/Kokoro-82M-bf16', voice=voice, file_prefix=out.replace('.wav',''))
            import os, shutil
            if not os.path.exists(out):
                alt = out.replace('.wav', '-1.wav')
                if os.path.exists(alt):
                    shutil.move(alt, out)
            if not os.path.exists(out):
                raise RuntimeError('mlx-audio produced no wav')
        except Exception:
            from kokoro import KPipeline
            import soundfile as sf
            import numpy as np
            lang = 'b' if voice.startswith('b') else 'a'
            pipeline = KPipeline(lang_code=lang)
            chunks = [audio for _, _, audio in pipeline(text, voice=voice, speed=1.0)]
            if not chunks:
                raise RuntimeError('Kokoro returned no audio')
            sf.write(out, np.concatenate(chunks), 24000)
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
            process.waitUntilExit()
        } catch {
            throw VoiceError.kokoroUnavailable("Failed to launch Python (\(python)). Install Kokoro in a venv and set KOKORO_PYTHON.")
        }

        if process.terminationStatus != 0 || !FileManager.default.fileExists(atPath: outURL.path) {
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw VoiceError.kokoroUnavailable(err.isEmpty ? "exit \(process.terminationStatus)" : err)
        }

        let data = try Data(contentsOf: outURL)
        return (data, "audio/wav")
    }
}
