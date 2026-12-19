import Foundation

/// Lightweight native Ollama HTTP client.
/// Talks to the local Ollama server (default http://localhost:11434).
/// Supports non-streaming and streaming chat.
actor OllamaClient {

    struct ChatMessage: Codable, Sendable {
        let role: String   // "system" | "user" | "assistant"
        let content: String
    }

    struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
    }

    struct ChatResponseChunk: Codable {
        struct Message: Codable {
            let role: String
            let content: String
        }
        let message: Message?
        let done: Bool
        let error: String?
    }

    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = URL(string: "http://127.0.0.1:11434")!) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
    }

    /// Quick connectivity check. Returns true if the server answers /api/tags.
    func isAvailable() async -> Bool {
        let url = baseURL.appendingPathComponent("api/tags")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 3
        do {
            let (_, response) = try await session.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    /// Streaming chat. Yields content deltas as they arrive.
    func streamChat(
        model: String,
        messages: [ChatMessage]
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let url = baseURL.appendingPathComponent("api/chat")
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                    let body = ChatRequest(model: model, messages: messages, stream: true)
                    request.httpBody = try JSONEncoder().encode(body)

                    let (bytes, response) = try await session.bytes(for: request)

                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                        throw OllamaError.httpError(status)
                    }

                    for try await line in bytes.lines {
                        guard !line.isEmpty else { continue }
                        guard let data = line.data(using: .utf8) else { continue }

                        let chunk = try JSONDecoder().decode(ChatResponseChunk.self, from: data)

                        if let error = chunk.error {
                            throw OllamaError.serverError(error)
                        }

                        if let content = chunk.message?.content, !content.isEmpty {
                            continuation.yield(content)
                        }

                        if chunk.done {
                            continuation.finish()
                            return
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

enum OllamaError: LocalizedError {
    case httpError(Int)
    case serverError(String)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .httpError(let code): return "Ollama HTTP error: \(code)"
        case .serverError(let msg): return "Ollama: \(msg)"
        case .decodingFailed: return "Failed to decode Ollama response"
        }
    }
}
