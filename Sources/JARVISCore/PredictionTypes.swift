import Foundation

public enum ObservationOutcome: String, Codable, Sendable, Equatable {
    case success
    case partialSuccess = "partial_success"
    case unexpectedResult = "unexpected_result"
    case failedAction = "failed_action"
    case insufficientObservation = "insufficient_observation"
    case uncertain
}

public struct PredictedEffect: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var description: String
    public var relatedEntityID: UUID?
    public var confidence: Double

    public init(
        id: UUID = UUID(),
        description: String,
        relatedEntityID: UUID? = nil,
        confidence: Double = 0.5
    ) {
        self.id = id
        self.description = description
        self.relatedEntityID = relatedEntityID
        self.confidence = min(max(confidence, 0), 1)
    }
}

public struct ActionPrediction: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var stepID: UUID
    public var expectedEffects: [PredictedEffect]
    public var expectedSnapshotLabel: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        stepID: UUID,
        expectedEffects: [PredictedEffect] = [],
        expectedSnapshotLabel: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.stepID = stepID
        self.expectedEffects = expectedEffects
        self.expectedSnapshotLabel = expectedSnapshotLabel
        self.createdAt = createdAt
    }
}

public struct ObservationRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var stepID: UUID
    public var notes: [String]
    public var observedEntityIDs: [UUID]
    public var snapshot: WorldSnapshot?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        stepID: UUID,
        notes: [String] = [],
        observedEntityIDs: [UUID] = [],
        snapshot: WorldSnapshot? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.stepID = stepID
        self.notes = notes
        self.observedEntityIDs = observedEntityIDs
        self.snapshot = snapshot
        self.createdAt = createdAt
    }
}

public struct PredictionComparison: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var predictionID: UUID
    public var observationID: UUID
    public var outcome: ObservationOutcome
    public var matchedEffects: [String]
    public var missingEffects: [String]
    public var unexpectedEffects: [String]
    public var notes: [String]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        predictionID: UUID,
        observationID: UUID,
        outcome: ObservationOutcome,
        matchedEffects: [String] = [],
        missingEffects: [String] = [],
        unexpectedEffects: [String] = [],
        notes: [String] = [],
        createdAt: Date = .now
    ) {
        self.id = id
        self.predictionID = predictionID
        self.observationID = observationID
        self.outcome = outcome
        self.matchedEffects = matchedEffects
        self.missingEffects = missingEffects
        self.unexpectedEffects = unexpectedEffects
        self.notes = notes
        self.createdAt = createdAt
    }
}

public struct RecoveryDecision: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var comparisonID: UUID
    public var shouldReplan: Bool
    public var shouldRetry: Bool
    public var retryCount: Int
    public var maxRetries: Int
    public var requireUserConfirmation: Bool
    public var reason: String

    public init(
        id: UUID = UUID(),
        comparisonID: UUID,
        shouldReplan: Bool,
        shouldRetry: Bool,
        retryCount: Int,
        maxRetries: Int = 2,
        requireUserConfirmation: Bool,
        reason: String
    ) {
        self.id = id
        self.comparisonID = comparisonID
        self.shouldReplan = shouldReplan
        self.shouldRetry = shouldRetry && retryCount < maxRetries
        self.retryCount = retryCount
        self.maxRetries = maxRetries
        self.requireUserConfirmation = requireUserConfirmation
        self.reason = reason
    }
}
