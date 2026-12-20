import Foundation

public struct ModelConfiguration: Equatable, Sendable {
    public let host: String
    public let model: String

    public init(host: String = "http://localhost:11434", model: String = "qwen3:14b") {
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func validatedBaseURL() throws -> URL {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedHost),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil,
              url.user == nil,
              url.password == nil,
              url.query == nil,
              url.fragment == nil,
              !model.isEmpty else {
            throw EngineError.operationFailed(engine: "Ollama configuration", reason: "Enter a valid HTTP(S) host and model name.")
        }
        return url
    }
}

public enum ModelAvailability: Equatable, Sendable {
    case unknown
    case installed
    case missing
}

public struct ProviderAvailability: Equatable, Sendable {
    public let backendStatus: BackendStatus
    public let installedModels: [String]
    public let errorMessage: String?

    public init(
        backendStatus: BackendStatus,
        installedModels: [String] = [],
        errorMessage: String? = nil
    ) {
        self.backendStatus = backendStatus
        self.installedModels = installedModels
        self.errorMessage = errorMessage
    }

    public func availability(of model: String) -> ModelAvailability {
        guard backendStatus.isConnected else { return .unknown }
        return installedModels.contains(model) ? .installed : .missing
    }
}

public struct ModelGenerationOptions: Codable, Equatable, Sendable {
    public let temperature: Double
    public let numPredict: Int
    public let numContext: Int

    public init(temperature: Double, numPredict: Int, numContext: Int) {
        self.temperature = temperature
        self.numPredict = numPredict
        self.numContext = numContext
    }

    enum CodingKeys: String, CodingKey {
        case temperature
        case numPredict = "num_predict"
        case numContext = "num_ctx"
    }
}

public enum PerformanceProfile: String, CaseIterable, Hashable, Identifiable, Sendable {
    case fast
    case balanced
    case quality

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fast: "Fast"
        case .balanced: "Balanced"
        case .quality: "Quality"
        }
    }

    public var description: String {
        switch self {
        case .fast: "Shorter responses and a smaller context for quicker replies."
        case .balanced: "Balanced response length and context. Recommended default."
        case .quality: "Longer responses and a larger context when supported by the model."
        }
    }

    public var options: ModelGenerationOptions {
        switch self {
        case .fast:
            ModelGenerationOptions(temperature: 0.7, numPredict: 512, numContext: 4_096)
        case .balanced:
            ModelGenerationOptions(temperature: 0.7, numPredict: 1_024, numContext: 8_192)
        case .quality:
            ModelGenerationOptions(temperature: 0.5, numPredict: 2_048, numContext: 16_384)
        }
    }
}

public struct ModelRequestMessage: Equatable, Sendable {
    public let role: ConversationRole
    public let content: String

    public init(role: ConversationRole, content: String) {
        self.role = role
        self.content = content
    }
}

public struct ModelRequest: Equatable, Sendable {
    public let configuration: ModelConfiguration
    public let messages: [ModelRequestMessage]
    public let options: ModelGenerationOptions

    public init(
        configuration: ModelConfiguration,
        messages: [ModelRequestMessage],
        options: ModelGenerationOptions
    ) {
        self.configuration = configuration
        self.messages = messages
        self.options = options
    }
}

public struct ModelResponseChunk: Equatable, Sendable {
    public let content: String
    public let isFinal: Bool
    public let metrics: GenerationMetrics?

    public init(content: String, isFinal: Bool = false, metrics: GenerationMetrics? = nil) {
        self.content = content
        self.isFinal = isFinal
        self.metrics = metrics
    }
}

public struct GenerationMetrics: Equatable, Sendable {
    public let totalDurationNanoseconds: UInt64?
    public let loadDurationNanoseconds: UInt64?
    public let promptEvalCount: Int?
    public let promptEvalDurationNanoseconds: UInt64?
    public let evalCount: Int?
    public let evalDurationNanoseconds: UInt64?

    public init(
        totalDurationNanoseconds: UInt64? = nil,
        loadDurationNanoseconds: UInt64? = nil,
        promptEvalCount: Int? = nil,
        promptEvalDurationNanoseconds: UInt64? = nil,
        evalCount: Int? = nil,
        evalDurationNanoseconds: UInt64? = nil
    ) {
        self.totalDurationNanoseconds = totalDurationNanoseconds
        self.loadDurationNanoseconds = loadDurationNanoseconds
        self.promptEvalCount = promptEvalCount
        self.promptEvalDurationNanoseconds = promptEvalDurationNanoseconds
        self.evalCount = evalCount
        self.evalDurationNanoseconds = evalDurationNanoseconds
    }

    public var totalDurationSeconds: Double? {
        totalDurationNanoseconds.map { Double($0) / 1_000_000_000 }
    }

    public var loadDurationSeconds: Double? {
        loadDurationNanoseconds.map { Double($0) / 1_000_000_000 }
    }

    public var tokensPerSecond: Double? {
        guard let count = evalCount,
              let duration = evalDurationNanoseconds,
              count > 0,
              duration > 0 else {
            return nil
        }
        return Double(count) / (Double(duration) / 1_000_000_000)
    }
}
