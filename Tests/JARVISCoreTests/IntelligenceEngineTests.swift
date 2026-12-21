import Foundation
import JARVISCore
import JARVISServices
import Testing

@Test @MainActor func performanceProfilesProduceDifferentRealOllamaOptions() {
    #expect(ApplicationCore(provider: EngineTestMockModelProvider()).performanceProfile == .turbo)
    #expect(PerformanceProfile.balanced.options == ModelGenerationOptions(
        temperature: 0.6,
        numPredict: 640,
        numContext: 4_096,
        numBatch: 512
    ))
    #expect(PerformanceProfile.fast.options != PerformanceProfile.balanced.options)
    #expect(PerformanceProfile.quality.options != PerformanceProfile.balanced.options)
    #expect(PerformanceProfile.quality.options.numPredict > PerformanceProfile.balanced.options.numPredict)
}

@Test func ollamaConfigurationUsesTheDocumentedDefaultsAndRejectsInvalidHosts() throws {
    let configuration = ModelConfiguration()
    #expect(configuration.host == "http://localhost:11434")
    #expect(configuration.model == "qwen3.5:9b")
    #expect(try configuration.validatedBaseURL().absoluteString == "http://localhost:11434")

    do {
        _ = try ModelConfiguration(host: "file:///tmp", model: "qwen3:14b").validatedBaseURL()
        Issue.record("Non-HTTP Ollama hosts must be rejected.")
    } catch {
        #expect(error is EngineError)
    }

    do {
        _ = try ModelConfiguration(host: "http://localhost:11434", model: " ").validatedBaseURL()
        Issue.record("Empty model names must be rejected.")
    } catch {
        #expect(error is EngineError)
    }
}

@Test func ollamaChatRequestUsesConfiguredModelHistoryAndProfileOptions() throws {
    let request = ModelRequest(
        configuration: ModelConfiguration(host: "http://127.0.0.1:11434", model: "qwen3:14b"),
        messages: [
            ModelRequestMessage(role: .user, content: "Hello"),
            ModelRequestMessage(role: .assistant, content: "Hi")
        ],
        options: PerformanceProfile.fast.options
    )
    let urlRequest = try OllamaProvider.makeChatRequest(request)

    #expect(urlRequest.url?.absoluteString == "http://127.0.0.1:11434/api/chat")
    #expect(urlRequest.httpMethod == "POST")
    #expect(urlRequest.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try #require(urlRequest.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(json["model"] as? String == "qwen3:14b")
    #expect(json["stream"] as? Bool == true)
    let messages = try #require(json["messages"] as? [[String: String]])
    #expect(messages.count == 2)
    #expect(messages[0]["role"] == "user")
    #expect(messages[0]["content"] == "Hello")
    let options = try #require(json["options"] as? [String: Any])
    #expect(options["num_predict"] as? Int == PerformanceProfile.fast.options.numPredict)
    #expect(options["num_ctx"] as? Int == PerformanceProfile.fast.options.numContext)
    #expect(options["temperature"] as? Double == PerformanceProfile.fast.options.temperature)
}

@Test func ollamaNDJSONDecoderHandlesPartialFinalAndMalformedLines() throws {
    let partial = try OllamaProvider.decodeStreamLine(
        #"{"message":{"role":"assistant","content":"Hello"},"done":false}"#
    )
    #expect(partial.content == "Hello")
    #expect(partial.isFinal == false)

    let final = try OllamaProvider.decodeStreamLine(
        #"{"message":{"role":"assistant","content":"!"},"done":true,"total_duration":2000000000,"load_duration":500000000,"eval_count":100,"eval_duration":1000000000}"#
    )
    #expect(final.content == "!")
    #expect(final.isFinal)
    #expect(final.metrics?.tokensPerSecond == 100)
    #expect(final.metrics?.loadDurationSeconds == 0.5)

    do {
        _ = try OllamaProvider.decodeStreamLine(#"{"message":{"content":"partial"}"#)
        Issue.record("Malformed NDJSON should be rejected.")
    } catch {
        #expect(error is OllamaProviderError)
    }

    do {
        _ = try OllamaProvider.decodeStreamLine(#"{"error":"model not found"}"#)
        Issue.record("Ollama error payload should be surfaced.")
    } catch let error as OllamaProviderError {
        #expect(error.localizedDescription.contains("model not found"))
    }
}

@Test func providerAvailabilityDistinguishesConnectivityAndMissingModels() {
    let connected = ProviderAvailability(
        backendStatus: .connected,
        installedModels: ["qwen3.5:9b"]
    )
    #expect(connected.availability(of: "qwen3.5:9b") == .installed)
    #expect(connected.availability(of: "qwen3:8b") == .missing)

    let disconnected = ProviderAvailability(
        backendStatus: .disconnected,
        installedModels: ["qwen3.5:9b"],
        errorMessage: "Connection refused"
    )
    #expect(disconnected.availability(of: "qwen3.5:9b") == .unknown)
    #expect(disconnected.errorMessage == "Connection refused")
}

@Test func ollamaAvailabilityCheckMapsReachableMissingAndUnreachableStates() async {
    let session = makeStubbedSession()
    defer { session.invalidateAndCancel() }
    let provider = OllamaProvider(session: session)

    let reachable = await provider.checkAvailability(
        configuration: ModelConfiguration(host: "http://ollama.test:11434")
    )
    #expect(reachable.backendStatus == .connected)
    #expect(reachable.availability(of: "qwen3:14b") == .installed)
    #expect(reachable.availability(of: "missing:latest") == .missing)

    let unreachable = await provider.checkAvailability(
        configuration: ModelConfiguration(host: "http://offline.test:11434")
    )
    #expect(unreachable.backendStatus == .disconnected)
    #expect(unreachable.errorMessage != nil)

    let invalidResponse = await provider.checkAvailability(
        configuration: ModelConfiguration(host: "http://invalid-response.test:11434")
    )
    #expect(invalidResponse.backendStatus == .unavailable)
    #expect(invalidResponse.errorMessage != nil)
}

@Test @MainActor func applicationCoreStreamsConversationAndPreservesMessageIdentity() async throws {
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider)
    await core.refreshAvailability()

    let originalConversationID = core.activeConversationID
    core.sendMessage("  Explain streaming.  ")
    #expect(await waitFor { await provider.requestCount == 1 })
    let request = await provider.firstRequest
    #expect(request?.configuration.model == "qwen3.5:9b")
    #expect(request?.options == PerformanceProfile.turbo.options)
    await provider.yield(ModelResponseChunk(content: "A stream "))
    await provider.yield(ModelResponseChunk(content: "arrives in parts."))
    await provider.yield(ModelResponseChunk(content: "", isFinal: true))
    await provider.finish(at: 0)
    #expect(await waitFor { !core.isGenerating })

    core.performanceProfile = .quality
    core.sendMessage("Give me one example.")
    #expect(await waitFor { await provider.requestCount == 2 })
    let followUpRequest = await provider.request(at: 1)
    #expect(followUpRequest?.messages.map(\.role) == [.user, .assistant, .user])
    #expect(followUpRequest?.options == PerformanceProfile.quality.options)
    await provider.yield(ModelResponseChunk(content: "For example: a flowing river."), at: 1)
    await provider.yield(ModelResponseChunk(content: "", isFinal: true), at: 1)
    await provider.finish(at: 1)
    #expect(await waitFor { !core.isGenerating })

    let conversation = try #require(core.activeConversation)
    #expect(conversation.id == originalConversationID)
    #expect(conversation.messages.count == 4)
    #expect(conversation.messages[0].role == .user)
    #expect(conversation.messages[0].content == "Explain streaming.")
    #expect(conversation.messages[1].role == .assistant)
    #expect(conversation.messages[1].content == "A stream arrives in parts.")
    #expect(conversation.messages[1].status == .complete)
    #expect(conversation.messages[2].content == "Give me one example.")
    #expect(conversation.messages[3].content == "For example: a flowing river.")
    #expect(conversation.messages[0].id != conversation.messages[1].id)
    #expect(core.assistantState == .idle)

    core.sendMessage("  ")
    #expect(core.activeConversation?.messages.count == 4)
    core.createConversation()
    #expect(core.activeConversationID != originalConversationID)
    #expect(core.activeConversation?.messages.isEmpty == true)
    #expect(core.conversations.count == 2)
}

@Test @MainActor func stopCancelsGenerationAndKeepsPartialOutputHonest() async {
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider)
    await core.refreshAvailability()
    core.sendMessage("Write a long answer.")
    #expect(await waitFor { await provider.requestCount == 1 })
    await provider.yield(ModelResponseChunk(content: "Partial answer"))
    #expect(await waitFor {
        core.activeConversation?.messages.last?.content == "Partial answer"
    })

    core.stopGeneration()
    await provider.yield(ModelResponseChunk(content: " must not appear"))
    await provider.finish()
    #expect(await waitFor { !core.isGenerating && core.activeConversation?.messages.last?.status == .cancelled })
    #expect(core.assistantState == .idle)
    #expect(core.activeConversation?.messages.last?.content == "Partial answer")
}

@Test @MainActor func supersededGenerationCannotChangeTheCurrentConversationTurn() async throws {
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider)
    await core.refreshAvailability()

    core.sendMessage("First request")
    #expect(await waitFor { await provider.requestCount == 1 })
    await provider.yield(ModelResponseChunk(content: "Old partial"), at: 0)
    #expect(await waitFor {
        core.activeConversation?.messages.last?.content == "Old partial"
    })

    core.sendMessage("Second request")
    #expect(await waitFor { await provider.requestCount == 2 })
    await provider.yield(ModelResponseChunk(content: "New response"), at: 1)
    await provider.yield(ModelResponseChunk(content: "", isFinal: true), at: 1)
    await provider.finish(at: 1)
    #expect(await waitFor { !core.isGenerating })
    await provider.yield(ModelResponseChunk(content: " stale content"), at: 0)
    await provider.finish(at: 0)

    #expect(await waitFor { core.activeConversation?.messages.dropFirst().first?.status == .cancelled })
    let messages = try #require(core.activeConversation?.messages)
    #expect(messages.map(\.role) == [.user, .assistant, .user, .assistant])
    #expect(messages[1].status == .cancelled)
    #expect(messages[1].content == "Old partial")
    #expect(messages[3].content == "New response")
    #expect(messages[3].content.contains("stale") == false)
}

@Test @MainActor func applicationCoreReportsProviderErrorsAndMissingModels() async {
    let unavailableProvider = EngineTestMockModelProvider(
        availability: ProviderAvailability(
            backendStatus: .connected,
            installedModels: []
        )
    )
    let core = ApplicationCore(provider: unavailableProvider)
    await core.refreshAvailability()
    #expect(core.modelAvailability == .missing)

    core.sendMessage("Use the configured model.")
    #expect(await waitFor { !core.isGenerating && core.activeConversation?.messages.last?.status == .failed })
    #expect(core.assistantState == .error)
    #expect(core.lastError?.contains("not installed") == true)
    #expect(await unavailableProvider.requestCount == 0)

    let failingProvider = EngineTestMockModelProvider()
    let failingCore = ApplicationCore(provider: failingProvider)
    await failingCore.refreshAvailability()
    failingCore.sendMessage("Test an error.")
    #expect(await waitFor { await failingProvider.requestCount == 1 })
    await failingProvider.fail(URLError(.cannotConnectToHost))
    #expect(await waitFor { !failingCore.isGenerating })
    #expect(failingCore.assistantState == .error)
    #expect(failingCore.backendStatus == .disconnected)
    #expect(failingCore.lastError != nil)
    #expect(failingCore.activeConversation?.messages.last?.status == .failed)
}

@Test @MainActor func emptyModelResponseIsReportedAsFailure() async {
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider)
    await core.refreshAvailability()
    core.sendMessage("Return an answer.")
    #expect(await waitFor { await provider.requestCount == 1 })
    await provider.yield(ModelResponseChunk(content: "", isFinal: true))
    await provider.finish()

    #expect(await waitFor { !core.isGenerating && core.activeConversation?.messages.last?.status != .streaming })
    #expect(core.assistantState == .error)
    #expect(core.activeConversation?.messages.last?.content.isEmpty == true)
    #expect(core.activeConversation?.messages.last?.status == .failed)
    #expect(core.lastError?.contains("empty response") == true)
}

@MainActor
private func waitFor(
    _ condition: @MainActor () async -> Bool
) async -> Bool {
    for _ in 0..<150 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

private actor EngineTestMockModelProvider: ModelProvider {
    private let availability: ProviderAvailability
    private var continuations: [AsyncThrowingStream<ModelResponseChunk, any Error>.Continuation] = []
    private(set) var requests: [ModelRequest] = []

    init(
        availability: ProviderAvailability = ProviderAvailability(
            backendStatus: .connected,
            installedModels: ["qwen3.5:9b"]
        )
    ) {
        self.availability = availability
    }

    var requestCount: Int { requests.count }
    var firstRequest: ModelRequest? { requests.first }
    func request(at index: Int) -> ModelRequest? {
        requests.indices.contains(index) ? requests[index] : nil
    }

    func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability {
        availability
    }

    func streamChat(
        _ request: ModelRequest
    ) async -> AsyncThrowingStream<ModelResponseChunk, any Error> {
        requests.append(request)
        let (stream, continuation) = AsyncThrowingStream<ModelResponseChunk, any Error>.makeStream()
        continuations.append(continuation)
        return stream
    }

    func yield(_ chunk: ModelResponseChunk, at index: Int = 0) {
        guard continuations.indices.contains(index) else { return }
        continuations[index].yield(chunk)
    }

    func fail(_ error: any Error, at index: Int = 0) {
        guard continuations.indices.contains(index) else { return }
        continuations[index].finish(throwing: error)
    }

    func finish(at index: Int = 0) {
        guard continuations.indices.contains(index) else { return }
        continuations[index].finish()
    }
}

private func makeStubbedSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubbedOllamaURLProtocol.self]
    return URLSession(configuration: configuration)
}

private final class StubbedOllamaURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(".test") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: OllamaProviderError.invalidResponse)
            return
        }
        if url.host == "offline.test" {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }

        let body = url.host == "invalid-response.test"
            ? Data("not json".utf8)
            : Data(#"{"models":[{"name":"qwen3:14b"}]}"#.utf8)
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        ) else {
            client?.urlProtocol(self, didFailWithError: OllamaProviderError.invalidResponse)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Test @MainActor func whitespaceAndSilentEOFNeverCompleteAnEmptyTurn() async {
    for text in ["", "  \n"] {
        let provider = EngineTestMockModelProvider()
        let core = ApplicationCore(provider: provider)
        core.sendMessage("Hello")
        #expect(await waitFor { await provider.requestCount == 1 })
        await provider.yield(ModelResponseChunk(content: text))
        await provider.finish()
        #expect(await waitFor { !core.isGenerating })
        #expect(core.activeConversation?.messages.last?.content == "")
        #expect(core.activeConversation?.messages.last?.status == .failed)
        #expect(core.lastError?.contains("empty response") == true)
    }
}

@Test @MainActor func partialTransportFailurePreservesTextAndInvalidatesHealth() async {
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider)
    await core.refreshAvailability()
    core.sendMessage("Hello")
    #expect(await waitFor { await provider.requestCount == 1 })
    await provider.yield(ModelResponseChunk(content: "Part"))
    await provider.fail(URLError(.networkConnectionLost))
    #expect(await waitFor { !core.isGenerating })
    #expect(core.providerAvailability.backendStatus == .disconnected)
    #expect(core.modelAvailability == .unknown)
    #expect(core.activeConversation?.messages.last?.content == "Part")
    #expect(core.activeConversation?.messages.last?.errorMessage != nil)
}

@Test @MainActor func generationPersistsFinalMetricsAcrossRestart() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("chat.sqlite")
    let store = SQLiteMemoryStore(databaseURL: url)
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider, memoryEngine: store)
    await core.initializeMemory()
    core.sendMessage("Hello")
    #expect(await waitFor { await provider.requestCount == 1 })
    await provider.yield(ModelResponseChunk(content: "Hello there", isFinal: true,
        metrics: GenerationMetrics(loadDurationNanoseconds: 500_000_000,
                                   evalCount: 8, evalDurationNanoseconds: 2_000_000_000)))
    #expect(await waitFor { !core.isGenerating })
    await core.flushMemoryWrites()
    #expect(core.memoryError == nil)
    await store.close()
    let reopened = SQLiteMemoryStore(databaseURL: url)
    try await reopened.initialize()
    let conversations = try await reopened.loadConversations()
    let message = try #require(conversations.first?.messages.last)
    #expect(message.status == .complete)
    #expect(message.content == "Hello there")
    #expect(message.tokensPerSecond == 4)
    #expect(message.modelLoadDurationSeconds == 0.5)
    #expect((message.responseDurationSeconds ?? 0) > 0)
    #expect(message.timeToFirstTokenSeconds != nil)
    await reopened.close()
}

@Test @MainActor func approvedRecallIsSessionScopedAndRevokedOnEdit() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("notes.sqlite")
    let store = SQLiteMemoryStore(databaseURL: url)
    let provider = EngineTestMockModelProvider()
    let core = ApplicationCore(provider: provider, memoryEngine: store)
    await core.initializeMemory()
    await core.createMemory(title: "Coffee", content: "Decaf")
    var note = try #require(core.memories.first)
    core.setRecall(note.id, enabled: true)
    core.sendMessage("Coffee order?")
    #expect(await waitFor { await provider.requestCount == 1 })
    let request = await provider.firstRequest
    #expect(request?.messages.last?.content.contains("Decaf") == true)
    #expect(core.recalledTitles == ["Coffee"])
    core.stopGeneration()
    note.content = "Espresso"
    await core.updateMemory(note)
    #expect(core.approvedNotes.isEmpty)
    core.setRecall(note.id, enabled: true)
    await core.flushMemoryWrites()
    await store.close()
    let next = ApplicationCore(provider: provider, memoryEngine: SQLiteMemoryStore(databaseURL: url))
    await next.initializeMemory()
    #expect(next.memories.first?.content == "Espresso")
    #expect(next.approvedNotes.isEmpty)
    #expect(next.activeConversation?.messages.last?.status == .cancelled)
}
