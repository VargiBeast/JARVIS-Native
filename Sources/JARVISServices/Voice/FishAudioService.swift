import Foundation
import JARVISCore

public protocol TextToSpeechSynthesizing: Sendable {
    func synthesize(text: String, configuration: VoiceConfiguration) async throws -> (Data, String)
}

/// Fish Audio S3 Pro via POST /v1/tts (HTTP).
/// Voice: reference_id (default JARVIS voice 05b36da8574341d0803391491850db20).
public actor FishAudioService: TextToSpeechSynthesizing {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func synthesize(text: String, configuration: VoiceConfiguration) async throws -> (Data, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw VoiceError.fishAudioFailed("Empty text") }
        guard let apiKey = configuration.fishAPIKey else { throw VoiceError.fishAudioUnauthorized }

        let base = configuration.fishBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/v1/tts") else {
            throw VoiceError.fishAudioFailed("Invalid Fish Audio base URL")
        }

        var voiceID = configuration.fishVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        if voiceID.isEmpty {
            voiceID = JARVISVoiceIDs.fishPrimary
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.fishModel, forHTTPHeaderField: "model")
        request.timeoutInterval = 120

        var body: [String: Any] = [
            "text": trimmed,
            "format": "mp3",
            "latency": configuration.latencyMode,
            "normalize": true,
            "chunk_length": 200,
            "reference_id": voiceID
        ]
        if abs(configuration.speechRate - 1.0) > 0.01 {
            body["prosody"] = ["speed": configuration.speechRate]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw VoiceError.fishAudioFailed("Invalid response")
        }
        switch http.statusCode {
        case 200...299:
            guard !data.isEmpty else { throw VoiceError.fishAudioFailed("Empty audio body") }
            return (data, "audio/mpeg")
        case 401, 403:
            throw VoiceError.fishAudioUnauthorized
        case 429:
            throw VoiceError.fishAudioRateLimited
        default:
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw VoiceError.fishAudioFailed("HTTP \(http.statusCode): \(message)")
        }
    }

    public static func splitSentences(_ text: String) -> [String] {
        let trimmedAll = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else { return [] }
        var parts: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if character == "." || character == "!" || character == "?" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { parts.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }
}
