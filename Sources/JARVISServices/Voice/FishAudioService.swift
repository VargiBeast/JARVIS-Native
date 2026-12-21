import Foundation
import JARVISCore

public protocol TextToSpeechSynthesizing: Sendable {
    func synthesize(text: String, configuration: VoiceConfiguration) async throws -> (Data, String)
}

/// Fish Audio TTS via POST /v1/tts.
/// The configured account determines availability and cost.
public actor FishAudioService: TextToSpeechSynthesizing {
    private let session: URLSession

    public static let recommendedFreeModel = "s3-pro-free"
    public static let recommendedPaidModel = "s3-pro"

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func synthesize(text: String, configuration: VoiceConfiguration) async throws -> (Data, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw VoiceError.fishAudioFailed("Empty text") }
        guard let apiKey = configuration.fishAPIKey else { throw VoiceError.fishAudioUnauthorized }

        let base = configuration.fishBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard base == "https://api.fish.audio", let url = URL(string: "\(base)/v1/tts") else {
            throw VoiceError.fishAudioFailed("Invalid Fish Audio base URL")
        }

        var voiceID = configuration.fishVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        if voiceID.isEmpty {
            voiceID = JARVISVoiceIDs.fishPrimary
        }

        // Normalize legacy free model id → current free tier.
        var model = configuration.fishModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.isEmpty || model == "s2.1-pro-free" {
            model = Self.recommendedFreeModel
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(model, forHTTPHeaderField: "model")
        request.timeoutInterval = 120

        var body: [String: Any] = [
            "text": trimmed,
            "format": "mp3",
            "normalize": true,
            "chunk_length": 300,
            "reference_id": voiceID
        ]
        // Official docs: on s3-pro-free, latency "low" is accepted but runs as balanced.
        // Prefer balanced for continuity; still send when configured.
        if !configuration.latencyMode.isEmpty {
            body["latency"] = configuration.latencyMode
        }
        if abs(configuration.speechRate - 1.0) > 0.01 {
            body["prosody"] = ["speed": configuration.speechRate]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse else {
            throw VoiceError.fishAudioFailed("Invalid response")
        }
        switch http.statusCode {
        case 200...299:
            guard !data.isEmpty else { throw VoiceError.fishAudioFailed("Empty audio body") }
            if let type = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(), type.contains("json") || type.contains("text/") {
                throw VoiceError.fishAudioFailed("Server returned text instead of audio")
            }
            return (data, "audio/mpeg")
        case 401, 403:
            throw VoiceError.fishAudioUnauthorized
        case 402: throw VoiceError.fishAudioFailed("HTTP 402 · Insufficient credit")
        case 429: throw VoiceError.fishAudioRateLimited
        default: throw VoiceError.fishAudioFailed("HTTP \(http.statusCode)")
        }
    }

    /// Split on `.` / `!` / `?`, then merge short sentences into larger chunks
    /// to reduce network boundaries (smoother continuous speech).
    public static func splitSentences(_ text: String, maxChunkCharacters: Int = 420) -> [String] {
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

        guard maxChunkCharacters > 0 else { return parts }

        var merged: [String] = []
        var buffer = ""
        for part in parts {
            if buffer.isEmpty {
                buffer = part
            } else if buffer.count + 1 + part.count <= maxChunkCharacters {
                buffer += " " + part
            } else {
                merged.append(buffer)
                buffer = part
            }
        }
        if !buffer.isEmpty { merged.append(buffer) }
        return merged.flatMap { segment -> [String] in
            var remaining = segment[...]
            var bounded: [String] = []
            while !remaining.isEmpty {
                let piece = remaining.prefix(maxChunkCharacters)
                bounded.append(String(piece))
                remaining = remaining[piece.endIndex...]
            }
            return bounded
        }
    }
}
