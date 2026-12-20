import Foundation

/// Logical model roles for multi-model routing. Does not download models.
public enum ModelRole: String, Codable, Sendable, Equatable, CaseIterable {
    case reasoning
    case vision
    case embedding

    public var preferredCandidates: [String] {
        switch self {
        case .reasoning:
            ["qwen3.5:9b", "qwen3:14b", "qwen3:8b", "qwen2.5:14b", "qwen2.5:7b"]
        case .vision:
            ["qwen3-vl:4b-instruct", "qwen3-vl:4b", "qwen2.5vl:7b", "llava:7b"]
        case .embedding:
            ["nomic-embed-text:latest", "nomic-embed-text", "mxbai-embed-large"]
        }
    }

    public var displayName: String {
        switch self {
        case .reasoning: "Reasoning / Chat"
        case .vision: "Vision"
        case .embedding: "Embeddings"
        }
    }
}

public struct ModelRoute: Codable, Sendable, Equatable {
    public var role: ModelRole
    public var selectedModel: String?
    public var isAvailable: Bool
    public var fallbackUsed: Bool
    public var note: String?

    public init(
        role: ModelRole,
        selectedModel: String? = nil,
        isAvailable: Bool = false,
        fallbackUsed: Bool = false,
        note: String? = nil
    ) {
        self.role = role
        self.selectedModel = selectedModel
        self.isAvailable = isAvailable
        self.fallbackUsed = fallbackUsed
        self.note = note
    }
}

public struct ModelManagerStatus: Codable, Sendable, Equatable {
    public var backendConnected: Bool
    public var installedModels: [String]
    public var routes: [ModelRoute]
    public var activeReasoningModel: String?
    public var activeVisionModel: String?
    public var activeEmbeddingModel: String?
    public var lastError: String?

    public init(
        backendConnected: Bool = false,
        installedModels: [String] = [],
        routes: [ModelRoute] = [],
        activeReasoningModel: String? = nil,
        activeVisionModel: String? = nil,
        activeEmbeddingModel: String? = nil,
        lastError: String? = nil
    ) {
        self.backendConnected = backendConnected
        self.installedModels = installedModels
        self.routes = routes
        self.activeReasoningModel = activeReasoningModel
        self.activeVisionModel = activeVisionModel
        self.activeEmbeddingModel = activeEmbeddingModel
        self.lastError = lastError
    }
}
