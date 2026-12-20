import Combine
import Foundation
import JARVISCore

@MainActor
public final class ApplicationCore: ObservableObject {
    @Published public private(set) var conversations: [Conversation] = []
    @Published public private(set) var activeConversationID: UUID?
    @Published public private(set) var isGenerating = false
    @Published public private(set) var memoryError: String?
    @Published public private(set) var availabilityGeneration = 0

    private let memoryEngine: MemoryEngine
    private let ollamaClient: OllamaClient

    public init(memoryEngine: MemoryEngine, ollamaClient: OllamaClient = OllamaClient()) {
        self.memoryEngine = memoryEngine
        self.ollamaClient = ollamaClient
    }

    public func bootstrap() async {
        do {
            try await memoryEngine.initialize()
            conversations = try await memoryEngine.loadConversations()
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func loadWorkingContext() async -> [String: String] {
        do {
            let context = try await memoryEngine.loadWorkingContext()
            memoryError = nil
            return context
        } catch {
            memoryError = error.localizedDescription
            return [:]
        }
    }

    public func setWorkingContext(key: String, value: String) async {
        do {
            try await memoryEngine.setWorkingContext(key: key, value: value)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func clearWorkingContext(key: String? = nil) async {
        do {
            try await memoryEngine.clearWorkingContext(key: key)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func refreshAvailability() async {
        availabilityGeneration += 1
        let currentCheck = availabilityGeneration
        _ = currentCheck
    }
}
