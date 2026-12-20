import Foundation

/// Provenance of a world-model fact. Predictions must never be treated as observations.
public enum KnowledgeProvenance: String, Codable, Sendable, Equatable {
    case observed
    case inferred
    case predicted
    case hypothetical
    case unknown
    case userAsserted
}

public enum WorldEntityType: String, Codable, Sendable, Equatable, CaseIterable {
    case application
    case window
    case uiElement
    case button
    case textField
    case menu
    case file
    case folder
    case website
    case document
    case task
    case environment
    case other
}

public enum WorldEnvironmentKind: String, Codable, Sendable, Equatable {
    case macDesktop
    case application
    case window
    case browser
    case fileSystem
    case other
}

public enum EntityRelationKind: String, Codable, Sendable, Equatable {
    case contains
    case belongsTo
    case locatedInside
    case connectedTo
    case dependsOn
    case interactsWith
    case parentOf
    case childOf
}

public enum WorldStateKind: String, Codable, Sendable, Equatable {
    case current
    case previous
    case desired
    case predicted
    case unknown
    case hypothetical
}

public struct WorldProperty: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var key: String
    public var value: String
    public var provenance: KnowledgeProvenance
    public var confidence: Double
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        key: String,
        value: String,
        provenance: KnowledgeProvenance = .observed,
        confidence: Double = 1.0,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.key = key
        self.value = value
        self.provenance = provenance
        self.confidence = min(max(confidence, 0), 1)
        self.updatedAt = updatedAt
    }
}

public struct WorldEntity: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var type: WorldEntityType
    public var name: String
    public var properties: [WorldProperty]
    public var stateKind: WorldStateKind
    public var environmentID: UUID?
    public var createdAt: Date
    public var updatedAt: Date
    public var provenance: KnowledgeProvenance
    public var confidence: Double

    public init(
        id: UUID = UUID(),
        type: WorldEntityType,
        name: String,
        properties: [WorldProperty] = [],
        stateKind: WorldStateKind = .current,
        environmentID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        provenance: KnowledgeProvenance = .observed,
        confidence: Double = 1.0
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.properties = properties
        self.stateKind = stateKind
        self.environmentID = environmentID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.provenance = provenance
        self.confidence = min(max(confidence, 0), 1)
    }
}

public struct WorldRelation: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var kind: EntityRelationKind
    public var fromID: UUID
    public var toID: UUID
    public var provenance: KnowledgeProvenance
    public var confidence: Double
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        kind: EntityRelationKind,
        fromID: UUID,
        toID: UUID,
        provenance: KnowledgeProvenance = .observed,
        confidence: Double = 1.0,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.kind = kind
        self.fromID = fromID
        self.toID = toID
        self.provenance = provenance
        self.confidence = min(max(confidence, 0), 1)
        self.updatedAt = updatedAt
    }
}

public struct WorldEnvironment: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var kind: WorldEnvironmentKind
    public var name: String
    public var metadata: [String: String]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        kind: WorldEnvironmentKind,
        name: String,
        metadata: [String: String] = [:],
        updatedAt: Date = .now
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.metadata = metadata
        self.updatedAt = updatedAt
    }
}

public struct WorldSnapshot: Codable, Sendable, Equatable {
    public var environments: [WorldEnvironment]
    public var entities: [WorldEntity]
    public var relations: [WorldRelation]
    public var capturedAt: Date
    public var label: String?

    public init(
        environments: [WorldEnvironment] = [],
        entities: [WorldEntity] = [],
        relations: [WorldRelation] = [],
        capturedAt: Date = .now,
        label: String? = nil
    ) {
        self.environments = environments
        self.entities = entities
        self.relations = relations
        self.capturedAt = capturedAt
        self.label = label
    }
}
