import JARVISCore

public protocol ModelProvider: Sendable {
    func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability
    func streamChat(
        _ request: ModelRequest
    ) async -> AsyncThrowingStream<ModelResponseChunk, any Error>
}
