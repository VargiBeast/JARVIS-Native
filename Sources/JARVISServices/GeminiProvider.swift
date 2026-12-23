import Foundation
import JARVISCore

public struct GeminiProvider: ModelProvider, SceneAnalyzing {
    public init() {}

    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func request(method: String, body: [String: Any]? = nil) throws -> URLRequest {
        guard let key = GeminiCredentialStore.key() else {
            throw Failure(message: "Add your Gemini API key in Settings → AI Provider.")
        }
        let model = ModelConfiguration.gemini.model
        var url = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model)")!
        if method == "POST" {
            url.path += ":streamGenerateContent"
            url.queryItems = [URLQueryItem(name: "alt", value: "sse")]
        }
        var request = URLRequest(url: url.url!, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func validate(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw Failure(message: "Invalid Gemini API response.")
        }
        switch status {
        case 200..<300: return
        case 400, 401, 403: throw Failure(message: "Gemini rejected the request. Check your API key and project access.")
        case 429: throw Failure(message: "Gemini quota or rate limit reached. Retry later or switch to Ollama.")
        default: throw Failure(message: "Gemini API returned HTTP \(status).")
        }
    }

    public func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability {
        do {
            let (_, response) = try await URLSession.shared.data(for: request(method: "GET"), delegate: NoRedirect())
            try validate(response)
            return ProviderAvailability(backendStatus: .connected, installedModels: [configuration.model])
        } catch {
            return ProviderAvailability(backendStatus: .disconnected, errorMessage: error.localizedDescription)
        }
    }

    private func stream(_ request: URLRequest) -> AsyncThrowingStream<ModelResponseChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let configuration = URLSessionConfiguration.ephemeral
                    configuration.timeoutIntervalForResource = 120
                    let session = URLSession(configuration: configuration)
                    defer { session.invalidateAndCancel() }
                    let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
                    try validate(response)
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let data = Data(line.dropFirst(5).utf8)
                        let event = try JSONDecoder().decode(Event.self, from: data)
                        if event.error != nil || event.promptFeedback?.blockReason != nil {
                            throw Failure(message: "Gemini could not process this request.")
                        }
                        guard let candidate = event.candidates?.first else { continue }
                        let final = candidate.finishReason != nil
                        if let reason = candidate.finishReason, !["STOP", "MAX_TOKENS"].contains(reason) {
                            throw Failure(message: "Gemini stopped without a usable completion.")
                        }
                        let text = candidate.content?.parts?.filter { $0.thought != true }
                            .compactMap(\.text).joined() ?? ""
                        if final || !text.isEmpty {
                            continuation.yield(ModelResponseChunk(content: text, isFinal: final))
                        }
                        if final {
                            continuation.finish()
                            return
                        }
                    }
                    throw Failure(message: "Gemini stream ended before completion.")
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    public func streamChat(_ request: ModelRequest) async -> AsyncThrowingStream<ModelResponseChunk, Error> {
        do {
            let lastUser = request.messages.lastIndex { $0.role == .user }
            let contents = request.messages.enumerated().map { index, message -> [String: Any] in
                var parts: [[String: Any]] = [["text": message.content]]
                if index == lastUser, let audio = request.audioWAV, audio.count <= 8_000_000 {
                    parts.append(["inlineData": ["mimeType": "audio/wav", "data": audio.base64EncodedString()]])
                }
                return ["role": message.role == .user ? "user" : "model", "parts": parts]
            }
            var generationConfig: [String: Any] = ["maxOutputTokens": request.options.numPredict,
                                                   "thinkingConfig": ["thinkingLevel": "MINIMAL"]]
            if request.outputFormat == .json { generationConfig["responseMimeType"] = "application/json" }
            return stream(try self.request(method: "POST", body: [
                "contents": contents, "generationConfig": generationConfig
            ]))
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }

    public func answer(image: Data, question: String, history: String, route: VisionRoute) async throws -> String {
        guard route.allowRemote else { throw Failure(message: "Allow Gemini camera requests for this session first.") }
        let parts: [[String: Any]] = [
            ["text": "Prior turns for this still:\n\(history)\nRequest: \(question)"],
            ["inlineData": ["mimeType": "image/jpeg", "data": image.base64EncodedString()]]
        ]
        let apiRequest = try request(method: "POST", body: [
            "systemInstruction": ["parts": [["text": OllamaProvider.cameraPolicy]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["thinkingConfig": ["thinkingLevel": "MINIMAL"]]
        ])
        var answer = ""
        for try await chunk in stream(apiRequest) { answer += chunk.content }
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure(message: "Gemini returned no answer.")
        }
        return answer
    }

    private struct Event: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                    let thought: Bool?
                }
                let parts: [Part]?
            }
            let content: Content?
            let finishReason: String?
        }
        struct Feedback: Decodable { let blockReason: String? }
        struct APIError: Decodable { let code: Int? }
        let candidates: [Candidate]?
        let promptFeedback: Feedback?
        let error: APIError?
    }
}
