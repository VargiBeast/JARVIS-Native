import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import JARVISCore

public enum OllamaProviderError: LocalizedError, Equatable, Sendable {
    case invalidResponse
    case httpStatus(Int, String)
    case modelMissing(String)
    case malformedStream(String)
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Ollama returned an invalid response."
        case .httpStatus(let status, let detail):
            "Ollama returned HTTP \(status): \(detail)"
        case .modelMissing(let model):
            "The Ollama model “\(model)” is not installed."
        case .malformedStream(let detail):
            "Ollama returned malformed streaming data: \(detail)"
        case .server(let message):
            message
        }
    }
}

public struct OllamaProvider: ModelProvider {
    let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability {
        do {
            let baseURL = try configuration.validatedBaseURL()
            var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
            request.httpMethod = "GET"
            request.timeoutInterval = 5
            request.cachePolicy = .reloadIgnoringLocalCacheData

            let (data, response) = try await session.data(for: request, delegate: NoRedirect())
            guard let response = response as? HTTPURLResponse else {
                throw OllamaProviderError.invalidResponse
            }
            guard (200..<300).contains(response.statusCode) else {
                throw OllamaProviderError.httpStatus(response.statusCode, "Unable to list local models.")
            }

            let tags: OllamaTagsResponse
            do {
                tags = try JSONDecoder().decode(OllamaTagsResponse.self, from: data)
            } catch {
                throw OllamaProviderError.invalidResponse
            }
            return ProviderAvailability(
                backendStatus: .connected,
                installedModels: tags.models.filter {
                    $0.remoteHost == nil && !$0.name.lowercased().contains("cloud")
                }.map(\.name)
            )
        } catch is CancellationError {
            return ProviderAvailability(backendStatus: .unavailable, errorMessage: "Availability check cancelled.")
        } catch let error as OllamaProviderError {
            return ProviderAvailability(
                backendStatus: .unavailable,
                errorMessage: error.localizedDescription
            )
        } catch {
            return ProviderAvailability(
                backendStatus: .disconnected,
                errorMessage: error.localizedDescription
            )
        }
    }

    /// Asks a local model that accepts sound, such as gemma4:e2b, about a clip. Nothing leaves this Mac.
    public func hear(_ wav: Data, question: String, configuration: ModelConfiguration) async throws -> String {
        guard configuration.isLocalEndpoint else { throw OllamaProviderError.server("The hearing model must run on this Mac.") }
        var request = URLRequest(url: try configuration.validatedBaseURL().appendingPathComponent("v1/chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content: [[String: Any]] = [["type": "text", "text": question],
                                        ["type": "input_audio", "input_audio": ["data": wav.base64EncodedString(), "format": "wav"]]]
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": configuration.model, "max_tokens": 400, "messages": [["role": "user", "content": content]]])
        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw OllamaProviderError.invalidResponse }
        guard (200..<300).contains(status) else {
            throw OllamaProviderError.httpStatus(status, "The model “\(configuration.model)” could not listen. It may not accept sound.")
        }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let message = ((object?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        guard let message, !message.isEmpty else { throw OllamaProviderError.invalidResponse }
        return String(message.prefix(3000))
    }

    /// Preload / warm the model so the first interactive token is not blocked by load.
    public func warm(configuration: ModelConfiguration, keepAlive: String = "30m") async {
        do {
            let baseURL = try configuration.validatedBaseURL()
            var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 120
            let body = OllamaChatRequest(
                model: configuration.model,
                messages: [OllamaChatRequest.Message(role: "user", content: "ping")],
                stream: false,
                keepAlive: keepAlive,
                think: false,
                options: ModelGenerationOptions(temperature: 0, numPredict: 1, numContext: 512, numBatch: 256)
            )
            request.httpBody = try JSONEncoder().encode(body)
            _ = try await session.data(for: request, delegate: NoRedirect())
        } catch {
            // Warm-up is best-effort; interactive path still works cold.
        }
    }

    public func streamChat(
        _ request: ModelRequest
    ) async -> AsyncThrowingStream<ModelResponseChunk, any Error> {
        do {
            let urlRequest = try Self.makeChatRequest(request)
            return AsyncThrowingStream { continuation in
                let session = self.session
                let task = Task {
                    do {
                        let (bytes, response) = try await session.bytes(for: urlRequest, delegate: NoRedirect())
                        guard let response = response as? HTTPURLResponse else {
                            throw OllamaProviderError.invalidResponse
                        }
                        guard (200..<300).contains(response.statusCode) else {
                            if response.statusCode == 404 {
                                throw OllamaProviderError.modelMissing(request.configuration.model)
                            }
                            throw OllamaProviderError.httpStatus(
                                response.statusCode,
                                "Chat request failed."
                            )
                        }

                        var receivedFinalChunk = false
                        for try await line in bytes.lines {
                            try Task.checkCancellation()
                            guard !line.isEmpty else { continue }
                            let chunk = try Self.decodeStreamLine(line)
                            if !chunk.content.isEmpty || chunk.isFinal {
                                continuation.yield(chunk)
                            }
                            if chunk.isFinal {
                                receivedFinalChunk = true
                                break
                            }
                        }
                        guard receivedFinalChunk else {
                            throw OllamaProviderError.malformedStream("The stream ended before Ollama marked it complete.")
                        }
                        continuation.finish()
                    } catch is CancellationError {
                        continuation.finish(throwing: CancellationError())
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { @Sendable _ in task.cancel() }
            }
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }

    public static func makeChatRequest(_ request: ModelRequest) throws -> URLRequest {
        let baseURL = try request.configuration.validatedBaseURL()
        let endpoint = baseURL.appendingPathComponent("api/chat")
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = 300

        let body = OllamaChatRequest(
            model: request.configuration.model,
            messages: (request.system.map { [OllamaChatRequest.Message(role: "system", content: $0)] } ?? []) + request.messages.map {
                OllamaChatRequest.Message(role: $0.role.rawValue, content: $0.content)
            },
            stream: true,
            keepAlive: request.keepAlive,
            think: request.think,
            options: request.options,
            format: request.outputFormat?.rawValue
        )
        urlRequest.httpBody = try JSONEncoder().encode(body)
        return urlRequest
    }

    public static func decodeStreamLine(_ line: String) throws -> ModelResponseChunk {
        guard let data = line.data(using: .utf8) else {
            throw OllamaProviderError.malformedStream("The chunk was not valid UTF-8.")
        }
        let response: OllamaChatResponse
        do {
            response = try JSONDecoder().decode(OllamaChatResponse.self, from: data)
        } catch {
            throw OllamaProviderError.malformedStream(error.localizedDescription)
        }
        if let message = response.error {
            throw OllamaProviderError.server(message)
        }
        let metrics = response.done ? GenerationMetrics(
            totalDurationNanoseconds: response.totalDurationNanoseconds ?? response.totalDuration,
            loadDurationNanoseconds: response.loadDurationNanoseconds ?? response.loadDuration,
            promptEvalCount: response.promptEvalCount,
            promptEvalDurationNanoseconds: response.promptEvalDurationNanoseconds ?? response.promptEvalDuration,
            evalCount: response.evalCount,
            evalDurationNanoseconds: response.evalDurationNanoseconds ?? response.evalDuration
        ) : nil
        return ModelResponseChunk(
            content: response.message?.content ?? "",
            isFinal: response.done,
            metrics: metrics
        )
    }
}

private struct OllamaTagsResponse: Decodable {
    struct Model: Decodable {
        let name: String
        let remoteHost: String?
        enum CodingKeys: String, CodingKey {
            case name
            case remoteHost = "remote_host"
        }
    }
    let models: [Model]
}

private struct OllamaChatRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }
    let model: String
    let messages: [Message]
    let stream: Bool
    let keepAlive: String
    let think: Bool?
    let options: ModelGenerationOptions
    var format: String? = nil

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case stream
        case keepAlive = "keep_alive"
        case think
        case options
        case format
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(messages, forKey: .messages)
        try container.encode(stream, forKey: .stream)
        try container.encode(keepAlive, forKey: .keepAlive)
        try container.encodeIfPresent(think, forKey: .think)
        try container.encode(options, forKey: .options)
        try container.encodeIfPresent(format, forKey: .format)
    }
}

private struct OllamaChatResponse: Decodable {
    struct Message: Decodable {
        let content: String?
    }
    let message: Message?
    let done: Bool
    let error: String?
    let totalDuration: UInt64?
    let loadDuration: UInt64?
    let promptEvalCount: Int?
    let promptEvalDuration: UInt64?
    let evalCount: Int?
    let evalDuration: UInt64?
    let totalDurationNanoseconds: UInt64?
    let loadDurationNanoseconds: UInt64?
    let promptEvalDurationNanoseconds: UInt64?
    let evalDurationNanoseconds: UInt64?

    enum CodingKeys: String, CodingKey {
        case message
        case done
        case error
        case totalDuration = "total_duration"
        case loadDuration = "load_duration"
        case promptEvalCount = "prompt_eval_count"
        case promptEvalDuration = "prompt_eval_duration"
        case evalCount = "eval_count"
        case evalDuration = "eval_duration"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        message = try values.decodeIfPresent(Message.self, forKey: .message)
        done = try values.decodeIfPresent(Bool.self, forKey: .done) ?? false
        error = try values.decodeIfPresent(String.self, forKey: .error)
        totalDuration = try values.decodeIfPresent(UInt64.self, forKey: .totalDuration)
        loadDuration = try values.decodeIfPresent(UInt64.self, forKey: .loadDuration)
        promptEvalCount = try values.decodeIfPresent(Int.self, forKey: .promptEvalCount)
        promptEvalDuration = try values.decodeIfPresent(UInt64.self, forKey: .promptEvalDuration)
        evalCount = try values.decodeIfPresent(Int.self, forKey: .evalCount)
        evalDuration = try values.decodeIfPresent(UInt64.self, forKey: .evalDuration)
        totalDurationNanoseconds = totalDuration
        loadDurationNanoseconds = loadDuration
        promptEvalDurationNanoseconds = promptEvalDuration
        evalDurationNanoseconds = evalDuration
    }
}
