import Foundation
import JARVISCore

public struct GeminiProvider: ModelProvider, SceneAnalyzing {
    public init() {}

    private struct Failure: LocalizedError {
        let message: String
        var status = 0
        var errorDescription: String? { message }
    }

    private func request(method: String, model: String = ModelConfiguration.gemini.model, body: Data? = nil) throws -> URLRequest {
        guard let key = GeminiCredentialStore.key() else {
            throw Failure(message: "Add your Gemini API key in Settings → AI Provider.")
        }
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
            request.httpBody = body
        }
        return request
    }

    private func validate(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw Failure(message: "Invalid Gemini API response.")
        }
        switch status {
        case 200..<300: return
        case 400, 401, 403: throw Failure(message: "Gemini rejected the request. Check your API key and project access.", status: status)
        case 429: throw Failure(message: "Gemini quota or rate limit reached. Retry later or switch to Ollama.", status: status)
        default: throw Failure(message: "Gemini API returned HTTP \(status).", status: status)
        }
    }

    public func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability {
        do {
            let (_, response) = try await URLSession.shared.data(for: request(method: "GET", model: configuration.usesGemini ? configuration.model : ModelConfiguration.gemini.model), delegate: NoRedirect())
            try validate(response)
            return ProviderAvailability(backendStatus: .connected, installedModels: [configuration.model])
        } catch {
            return ProviderAvailability(backendStatus: .disconnected, errorMessage: error.localizedDescription)
        }
    }

    /// The body is text because a schema must keep the order of its fields.
    static func body(_ request: ModelRequest, model: ModelConfiguration, schema: Bool) throws -> Data {
        let lastUser = request.messages.lastIndex { $0.role == .user }
        let contents = request.messages.enumerated().map { index, message -> [String: Any] in
            var parts: [[String: Any]] = [["text": message.content]]
            if index == lastUser {
                if let audio = request.audioWAV, audio.count <= 8_000_000 { parts.append(["inlineData": ["mimeType": "audio/wav", "data": audio.base64EncodedString()]]) }
                if let image = request.imagePNG, image.count <= 8_000_000 { parts.append(["inlineData": ["mimeType": "image/png", "data": image.base64EncodedString()]]) }
            }
            return ["role": message.role == .user ? "user" : "model", "parts": parts]
        }
        // The strong model has no minimal level.
        let effort = request.effort ?? .minimal, level = model == .geminiStrong && effort == .minimal ? ModelEffort.low : effort
        // Thinking counts as output, so it gets room of its own.
        let thinking: [ModelEffort: Int] = [.minimal: model == .geminiStrong ? 2000 : 0, .low: 2000, .medium: 6000, .high: 12_000]
        var generation: [String: Any] = ["maxOutputTokens": request.options.numPredict + (thinking[level] ?? 0), "thinkingConfig": ["thinkingLevel": level.rawValue.uppercased()]]
        if request.outputFormat == .json { generation["responseMimeType"] = "application/json" }
        let slot = "JARVIS_SCHEMA_SLOT"
        let shape = schema ? request.schema : nil
        if shape != nil { generation["responseJsonSchema"] = slot }
        var object: [String: Any] = ["contents": contents, "generationConfig": generation]
        if let system = request.system { object["systemInstruction"] = ["parts": [["text": system]]] }
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let shape else { return data }
        // Only the field itself is replaced, never the same words inside a message.
        return Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"responseJsonSchema\":\"\(slot)\"", with: "\"responseJsonSchema\":" + shape).utf8)
    }

    /// The order to try: as asked, without the strict shape if Gemini refuses it, then the light model when the strong one is full or not open to this key.
    static func next(after status: Int, model: ModelConfiguration, schema: Bool) -> (ModelConfiguration, Bool)? {
        if status == 400 && schema { return (model, false) }
        if [403, 404, 429, 500, 503].contains(status) && model == .geminiStrong { return (.gemini, schema) }
        return nil
    }

    private func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelResponseChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var model = request.configuration.usesGemini ? request.configuration : .gemini, schema = request.schema != nil
                while true {
                    var sent = false
                    do {
                        let call = try self.request(method: "POST", model: model.model, body: Self.body(request, model: model, schema: schema))
                        for try await chunk in stream(call) { sent = true; continuation.yield(chunk) }
                        continuation.finish(); return
                    } catch {
                        guard !sent, !Task.isCancelled, let failure = error as? Failure, let other = Self.next(after: failure.status, model: model, schema: schema) else {
                            continuation.finish(throwing: error); return
                        }
                        (model, schema) = other
                    }
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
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

    public func streamChat(_ request: ModelRequest) async -> AsyncThrowingStream<ModelResponseChunk, Error> { stream(request) }

    public func answer(image: Data, question: String, history: String, route: VisionRoute) async throws -> String {
        guard route.allowRemote else { throw Failure(message: "Allow Gemini camera requests for this session first.") }
        let parts: [[String: Any]] = [
            ["text": "Prior turns for this still:\n\(history)\nRequest: \(question)"],
            ["inlineData": ["mimeType": "image/jpeg", "data": image.base64EncodedString()]]
        ]
        let apiRequest = try request(method: "POST", body: JSONSerialization.data(withJSONObject: [
            "systemInstruction": ["parts": [["text": OllamaProvider.cameraPolicy]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["thinkingConfig": ["thinkingLevel": "LOW"]]
        ]))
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
