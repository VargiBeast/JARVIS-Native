import Foundation
import JARVISCore

public struct GeminiProvider: ModelProvider, SceneAnalyzing {
    public init() {}

    private struct Failure: LocalizedError {
        let message: String
        var status = 0
        /// Seconds Gemini asked to wait. Negative when waiting does not help today.
        var pause: Double?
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

    private func validate(_ response: URLResponse, body: Data = Data()) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw Failure(message: "Invalid Gemini API response.")
        }
        guard !(200..<300).contains(status) else { return }
        let problem = Self.problem(status: status, body: body)
        throw Failure(message: problem.text, status: status, pause: problem.pause)
    }

    /// Says what is wrong and what helps, from Gemini's own answer.
    static func problem(status: Int, body: Data) -> (text: String, pause: Double?) {
        let json = try? JSONSerialization.jsonObject(with: body)
        let error = ((json as? [String: Any]) ?? (json as? [[String: Any]])?.first)?["error"] as? [String: Any]
        let said = String(((error?["message"] as? String) ?? "").prefix(160)), details = (error?["details"] as? [[String: Any]]) ?? []
        switch status {
        case 400 where said.localizedCaseInsensitiveContains("api key"), 401:
            return ("Gemini does not accept your API key. Paste a new one in Settings → AI Provider.", nil)
        case 400: return ("Gemini could not read the request." + (said.isEmpty ? "" : " It said: " + said), nil)
        case 403: return ("Your Gemini key is not allowed to do this. Check that the Gemini API is turned on for its project.", nil)
        case 404: return ("This Gemini model is not open to your key. Choose another under Settings → AI Provider.", nil)
        case 429:
            let quotas = details.flatMap { ($0["violations"] as? [[String: Any]]) ?? [] }.compactMap { $0["quotaId"] as? String }
            if quotas.contains(where: { $0.contains("PerDay") }) { return ("Today's Gemini quota is used up. Wait until tomorrow, or choose a local model in Settings.", -1) }
            let wait = details.compactMap { ($0["retryDelay"] as? String).flatMap { Double($0.replacingOccurrences(of: "s", with: "")) } }.first
            return ("Gemini wants a short break" + (wait.map { ", about \(Int($0.rounded(.up))) seconds" } ?? "") + ". Too many requests in a row.", wait)
        default: return ("Gemini is overloaded or down right now (\(status)). Try again in a moment.", nil)
        }
    }

    /// Seconds before the next try, or nil when trying again won't help.
    static func pause(after status: Int, asked: Double?, attempt: Int) -> Double? {
        guard attempt < 3 else { return nil }
        switch status {
        case 429:
            guard let asked else { return Double(attempt) * 2 }
            return asked >= 0 && asked <= 12 ? asked + 0.3 : nil
        case 500, 502, 503, 504: return Double(attempt) * 1.2
        // The connection dropped before Gemini answered.
        case 0: return Double(attempt) * 0.6
        default: return nil
        }
    }

    /// One connection for every call. Building a new one each time costs a round of handshakes before the first word.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 120
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration)
    }()

    public func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability {
        do {
            let (body, response) = try await Self.session.data(for: request(method: "GET", model: configuration.usesGemini ? configuration.model : ModelConfiguration.gemini.model), delegate: NoRedirect())
            try validate(response, body: body)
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
                var model = request.configuration.usesGemini ? request.configuration : .gemini, schema = request.schema != nil, attempt = 1
                while true {
                    var sent = false
                    do {
                        let call = try self.request(method: "POST", model: model.model, body: Self.body(request, model: model, schema: schema))
                        for try await chunk in stream(call) { sent = true; continuation.yield(chunk) }
                        continuation.finish(); return
                    } catch {
                        let failure = error as? Failure
                        let dropped = (error as? URLError).map { [URLError.Code.networkConnectionLost, .cannotConnectToHost, .secureConnectionFailed].contains($0.code) } ?? false
                        guard !sent, !Task.isCancelled, failure != nil || dropped else { continuation.finish(throwing: error); return }
                        if let failure, let other = Self.next(after: failure.status, model: model, schema: schema) { (model, schema) = other; continue }
                        guard dropped || (failure?.status ?? 0) > 0, let wait = Self.pause(after: failure?.status ?? 0, asked: failure?.pause, attempt: attempt) else {
                            continuation.finish(throwing: error); return
                        }
                        attempt += 1
                        do { try await Task.sleep(for: .seconds(wait)) } catch { continuation.finish(throwing: error); return }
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
                    let (bytes, response) = try await Self.session.bytes(for: request, delegate: NoRedirect())
                    if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                        var body = Data()
                        for try await byte in bytes { body.append(byte); if body.count >= 16_000 { break } }
                        try validate(response, body: body)
                    }
                    try validate(response)
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let data = Data(line.dropFirst(5).utf8)
                        let event = try JSONDecoder().decode(Event.self, from: data)
                        if event.error != nil || event.promptFeedback?.blockReason != nil {
                            throw Failure(message: event.promptFeedback?.blockReason != nil ? "Gemini declined to answer this one." : "Gemini had a problem in the middle of the answer. Try again.")
                        }
                        guard let candidate = event.candidates?.first else { continue }
                        let final = candidate.finishReason != nil
                        if let reason = candidate.finishReason, !["STOP", "MAX_TOKENS"].contains(reason) {
                            throw Failure(message: ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII"].contains(reason) ? "Gemini declined to answer this one." : "Gemini stopped before it was finished. Try again.")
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
