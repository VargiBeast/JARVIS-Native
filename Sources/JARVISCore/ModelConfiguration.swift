import Foundation

public struct ModelConfiguration: Equatable, Sendable {
    public static let gemini = ModelConfiguration(
        host: "https://generativelanguage.googleapis.com", model: "gemini-3.5-flash-lite"
    )
    /// For drawing, long tasks and second tries. It thinks longer and costs more.
    public static let geminiStrong = ModelConfiguration(host: gemini.host, model: "gemini-3.8-flash")
    public var providerName: String { usesGemini ? "Gemini" : "Ollama" }
    public var displayName: String { self == Self.geminiStrong ? "Gemini 3.8 Flash" : usesGemini ? "Gemini 3.5 Flash-Lite" : model }
    public var usesGemini: Bool { self == Self.gemini || self == Self.geminiStrong }

    public let host: String
    public let model: String

    /// Default local tag. Confirm availability with ollama list.
    public init(host: String = "http://localhost:11434", model: String = "qwen3.5:9b") {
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
    public let numBatch: Int?
    public let numThread: Int?

    public init(
        temperature: Double,
        numPredict: Int,
        numContext: Int,
        numBatch: Int? = nil,
        numThread: Int? = nil
    ) {
        self.temperature = temperature
        self.numPredict = numPredict
        self.numContext = numContext
        self.numBatch = numBatch
        self.numThread = numThread
    }

    enum CodingKeys: String, CodingKey {
        case temperature
        case numPredict = "num_predict"
        case numContext = "num_ctx"
        case numBatch = "num_batch"
        case numThread = "num_thread"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(temperature, forKey: .temperature)
        try container.encode(numPredict, forKey: .numPredict)
        try container.encode(numContext, forKey: .numContext)
        try container.encodeIfPresent(numBatch, forKey: .numBatch)
        try container.encodeIfPresent(numThread, forKey: .numThread)
    }
}

public enum PerformanceProfile: String, CaseIterable, Hashable, Identifiable, Sendable {
    case turbo
    case fast
    case balanced
    case quality

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .turbo: "Turbo"
        case .fast: "Fast"
        case .balanced: "Balanced"
        case .quality: "Quality"
        }
    }

    public var description: String {
        switch self {
        case .turbo: "Minimal context + short replies — default profile."
        case .fast: "Quick replies with a compact context window."
        case .balanced: "Balanced length and context."
        case .quality: "Longer replies and larger context when memory allows."
        }
    }

    /// Tuned for Apple Silicon unified memory (M2 Max 32GB, ~400 GB/s).
    /// Higher num_batch speeds prefill; keep context tight for interactive TTFT.
    public var options: ModelGenerationOptions {
        switch self {
        case .turbo:
            ModelGenerationOptions(temperature: 0.4, numPredict: 192, numContext: 1_024, numBatch: 1_024)
        case .fast:
            ModelGenerationOptions(temperature: 0.5, numPredict: 320, numContext: 2_048, numBatch: 1_024)
        case .balanced:
            ModelGenerationOptions(temperature: 0.6, numPredict: 640, numContext: 4_096, numBatch: 512)
        case .quality:
            ModelGenerationOptions(temperature: 0.5, numPredict: 1_280, numContext: 8_192, numBatch: 512)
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

/// How much a model may think before it answers.
public enum ModelEffort: String, Sendable, Equatable { case minimal, low, medium, high }

/// Which Gemini does the work.
public enum GeminiStrength: String, CaseIterable, Identifiable, Sendable {
    case automatic, strong, light
    public var id: String { rawValue }
    public var title: String { self == .automatic ? "Automatic" : self == .strong ? "Always strong" : "Always light" }
    public static let key = "jarvis.gemini.strength"
    public static func load(_ store: UserDefaults = .standard) -> GeminiStrength { store.string(forKey: key).flatMap(GeminiStrength.init) ?? .automatic }
    public func configuration(hard: Bool) -> ModelConfiguration { self == .strong || self == .automatic && hard ? .geminiStrong : .gemini }
}

public enum ModelOutputFormat: String, Sendable, Equatable { case json }

public struct ModelRequest: Equatable, Sendable {
    public let configuration: ModelConfiguration
    public let messages: [ModelRequestMessage]
    public let options: ModelGenerationOptions
    /// Keep the model resident in memory between turns (Ollama keep_alive).
    public let keepAlive: String
    /// When false, request disables thinking-mode expansion if the model supports it.
    public let think: Bool?
    public let outputFormat: ModelOutputFormat?
    /// Sound for a model that can hear. Ignored by text-only providers.
    public let audioWAV: Data?
    /// Rules that stand apart from the conversation.
    public let system: String?
    /// The shape the answer must have, as JSON Schema text. Used by providers that can enforce it.
    public let schema: String?
    /// A picture for a model that can see.
    public let imagePNG: Data?
    public let effort: ModelEffort?

    public init(
        configuration: ModelConfiguration,
        messages: [ModelRequestMessage],
        options: ModelGenerationOptions,
        keepAlive: String = "24h",
        think: Bool? = false,
        outputFormat: ModelOutputFormat? = nil,
        audioWAV: Data? = nil,
        system: String? = nil,
        schema: String? = nil,
        imagePNG: Data? = nil,
        effort: ModelEffort? = nil
    ) {
        self.configuration = configuration
        self.messages = messages
        self.options = options
        self.keepAlive = keepAlive
        self.think = think
        self.outputFormat = outputFormat
        self.audioWAV = audioWAV
        self.system = system; self.schema = schema; self.imagePNG = imagePNG; self.effort = effort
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
