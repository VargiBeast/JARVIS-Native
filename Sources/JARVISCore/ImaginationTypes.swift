import Foundation

public struct SceneObject: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var entityID: UUID?
    public var label: String
    public var role: String
    public var boundsHint: String?
    public var attributes: [String: String]

    public init(
        id: UUID = UUID(),
        entityID: UUID? = nil,
        label: String,
        role: String = "object",
        boundsHint: String? = nil,
        attributes: [String: String] = [:]
    ) {
        self.id = id
        self.entityID = entityID
        self.label = label
        self.role = role
        self.boundsHint = boundsHint
        self.attributes = attributes
    }
}

public struct InternalScene: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var environmentName: String
    public var objects: [SceneObject]
    public var spatialNotes: [String]
    public var uncertaintyNotes: [String]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        environmentName: String,
        objects: [SceneObject] = [],
        spatialNotes: [String] = [],
        uncertaintyNotes: [String] = [],
        createdAt: Date = .now
    ) {
        self.id = id
        self.environmentName = environmentName
        self.objects = objects
        self.spatialNotes = spatialNotes
        self.uncertaintyNotes = uncertaintyNotes
        self.createdAt = createdAt
    }
}

public struct HypotheticalTransition: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var actionDescription: String
    public var affectedObjectIDs: [UUID]
    public var expectedChanges: [String]
    public var possibleFailures: [String]
    public var resultingSceneNotes: [String]

    public init(
        id: UUID = UUID(),
        actionDescription: String,
        affectedObjectIDs: [UUID] = [],
        expectedChanges: [String] = [],
        possibleFailures: [String] = [],
        resultingSceneNotes: [String] = []
    ) {
        self.id = id
        self.actionDescription = actionDescription
        self.affectedObjectIDs = affectedObjectIDs
        self.expectedChanges = expectedChanges
        self.possibleFailures = possibleFailures
        self.resultingSceneNotes = resultingSceneNotes
    }
}

public struct SimulationOutcome: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var actionDescription: String
    public var baseSceneID: UUID
    public var hypotheticalSnapshot: WorldSnapshot
    public var transition: HypotheticalTransition
    public var successLikelihood: Double
    public var riskNotes: [String]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        actionDescription: String,
        baseSceneID: UUID,
        hypotheticalSnapshot: WorldSnapshot,
        transition: HypotheticalTransition,
        successLikelihood: Double,
        riskNotes: [String] = [],
        createdAt: Date = .now
    ) {
        self.id = id
        self.actionDescription = actionDescription
        self.baseSceneID = baseSceneID
        self.hypotheticalSnapshot = hypotheticalSnapshot
        self.transition = transition
        self.successLikelihood = min(max(successLikelihood, 0), 1)
        self.riskNotes = riskNotes
        self.createdAt = createdAt
    }
}
