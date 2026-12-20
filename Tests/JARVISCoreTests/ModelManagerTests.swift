import Foundation
import Testing
import JARVISCore
import JARVISServices

struct MockModelProvider: ModelProvider {
    var models: [String]
    var connected: Bool

    func checkAvailability(configuration: ModelConfiguration) async -> ProviderAvailability {
        ProviderAvailability(
            backendStatus: connected ? .connected : .disconnected,
            installedModels: models
        )
    }

    func streamChat(_ request: ModelRequest) async -> AsyncThrowingStream<ModelResponseChunk, any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

@Test func modelManagerSelectsPreferredInstalledModelsAndRespectsOverride() async {
    let provider = MockModelProvider(
        models: ["qwen3:14b", "qwen3-vl:4b", "nomic-embed-text:latest"],
        connected: true
    )
    let manager = ModelManager(provider: provider)
    await manager.refresh()
    let status = await manager.currentStatus()
    #expect(status.backendConnected)
    #expect(status.activeReasoningModel == "qwen3:14b")
    #expect(status.activeVisionModel == "qwen3-vl:4b")
    #expect(status.activeEmbeddingModel == "nomic-embed-text:latest")

    await manager.setOverride(role: .reasoning, model: "missing-model")
    await manager.refresh()
    let after = await manager.currentStatus()
    #expect(after.routes.first { $0.role == .reasoning }?.isAvailable == false)
}

@Test func modelManagerHandlesUnavailableOllama() async {
    let manager = ModelManager(provider: MockModelProvider(models: [], connected: false))
    await manager.refresh()
    let status = await manager.currentStatus()
    #expect(status.backendConnected == false)
    #expect(status.activeReasoningModel == nil)
}
