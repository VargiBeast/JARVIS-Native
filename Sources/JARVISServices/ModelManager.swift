import Foundation
import JARVISCore

/// Central model routing over the existing Ollama provider. Never downloads models.
public actor ModelManager {
    private let provider: any ModelProvider
    private var status: ModelManagerStatus
    private var manualOverrides: [ModelRole: String] = [:]
    private let host: String

    public init(provider: any ModelProvider, host: String = "http://localhost:11434") {
        self.provider = provider
        self.host = host
        self.status = ModelManagerStatus()
    }

    public func currentStatus() -> ModelManagerStatus { status }

    public func setOverride(role: ModelRole, model: String?) {
        if let model, !model.isEmpty {
            manualOverrides[role] = model
        } else {
            manualOverrides[role] = nil
        }
    }

    public func refresh() async {
        let probe = ModelConfiguration(host: host, model: "probe")
        let availability = await provider.checkAvailability(configuration: probe)
        let installed = availability.installedModels
        let connected = availability.backendStatus.isConnected

        var routes: [ModelRoute] = []
        for role in ModelRole.allCases {
            if let override = manualOverrides[role] {
                let available = installed.contains(override)
                routes.append(ModelRoute(
                    role: role,
                    selectedModel: available ? override : nil,
                    isAvailable: available,
                    fallbackUsed: false,
                    note: available ? "Manual override" : "Override model not installed"
                ))
                continue
            }

            if let match = role.preferredCandidates.first(where: { installed.contains($0) }) {
                let preferred = role.preferredCandidates.first
                routes.append(ModelRoute(
                    role: role,
                    selectedModel: match,
                    isAvailable: true,
                    fallbackUsed: match != preferred,
                    note: match == preferred ? nil : "Fallback to installed candidate"
                ))
            } else {
                routes.append(ModelRoute(
                    role: role,
                    selectedModel: nil,
                    isAvailable: false,
                    fallbackUsed: false,
                    note: role == .embedding
                        ? "Embeddings optional — continuing without them"
                        : "No installed candidate for \(role.displayName)"
                ))
            }
        }

        status = ModelManagerStatus(
            backendConnected: connected,
            installedModels: installed,
            routes: routes,
            activeReasoningModel: routes.first { $0.role == .reasoning }?.selectedModel,
            activeVisionModel: routes.first { $0.role == .vision }?.selectedModel,
            activeEmbeddingModel: routes.first { $0.role == .embedding }?.selectedModel,
            lastError: availability.errorMessage
        )
    }

    public func configuration(for role: ModelRole) throws -> ModelConfiguration {
        guard let model = status.routes.first(where: { $0.role == role })?.selectedModel else {
            throw EngineError.operationFailed(
                engine: "ModelManager",
                reason: "No available model for role \(role.displayName)."
            )
        }
        return ModelConfiguration(host: host, model: model)
    }
}
