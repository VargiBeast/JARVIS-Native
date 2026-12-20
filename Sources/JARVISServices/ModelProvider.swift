import JARVISCore

public protocol ModelProvider: Sendable {
    func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability
    func streamChat(
        _ request: ModelRequest
    ) async -> AsyncThrowingStream<ModelResponseChunk, any Error>
    /// Best-effort model preload. Default is a no-op for non-Ollama providers.
    func warm(configuration: ModelConfiguration, keepAlive: String) async
}

public extension ModelProvider {
    func warm(configuration: ModelConfiguration, keepAlive: String = "30m") async {}
}
