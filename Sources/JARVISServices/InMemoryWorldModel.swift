import Foundation
import JARVISCore

/// Thread-safe in-memory World Model. Observed facts stay distinct from predictions.
public actor InMemoryWorldModel {
    private var environments: [UUID: WorldEnvironment] = [:]
    private var entities: [UUID: WorldEntity] = [:]
    private var relations: [UUID: WorldRelation] = [:]
    private var desktopIDs: [String: [UUID]] = [:]

    public func replaceDesktopEntities(_ observed: [WorldEntity], source: String) throws {
        guard observed.allSatisfy({ $0.provenance == .observed }) else {
            throw EngineError.invalidResponse(engine: "Desktop", reason: "Expected observed state")
        }
        for id in desktopIDs[source] ?? [] { removeEntity(id: id) }
        for entity in observed { try upsertEntity(entity) }
        desktopIDs[source] = observed.map(\.id)
    }

    private var history: [WorldSnapshot] = []

    public init() {}

    public func upsertEnvironment(_ environment: WorldEnvironment) {
        var copy = environment
        copy.updatedAt = .now
        environments[copy.id] = copy
    }

    public func upsertEntity(_ entity: WorldEntity) throws {
        guard entity.provenance != .hypothetical else {
            throw EngineError.operationFailed(
                engine: "WorldModel",
                reason: "Hypothetical entities must not be written into the real world model."
            )
        }
        var copy = entity
        copy.updatedAt = .now
        entities[copy.id] = copy
    }

    public func upsertRelation(_ relation: WorldRelation) throws {
        guard relation.provenance != .hypothetical else {
            throw EngineError.operationFailed(
                engine: "WorldModel",
                reason: "Hypothetical relations must not be written into the real world model."
            )
        }
        guard entities[relation.fromID] != nil, entities[relation.toID] != nil else {
            throw EngineError.operationFailed(
                engine: "WorldModel",
                reason: "Both relation endpoints must exist."
            )
        }
        var copy = relation
        copy.updatedAt = .now
        relations[copy.id] = copy
    }

    public func removeEntity(id: UUID) {
        entities[id] = nil
        relations = relations.filter { _, relation in
            relation.fromID != id && relation.toID != id
        }
    }

    public func entity(id: UUID) -> WorldEntity? { entities[id] }

    public func entities(ofType type: WorldEntityType) -> [WorldEntity] {
        entities.values.filter { $0.type == type }.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func relations(from id: UUID) -> [WorldRelation] {
        relations.values.filter { $0.fromID == id }
    }

    public func relations(to id: UUID) -> [WorldRelation] {
        relations.values.filter { $0.toID == id }
    }

    public func snapshot(label: String? = nil) -> WorldSnapshot {
        WorldSnapshot(
            environments: Array(environments.values),
            entities: Array(entities.values),
            relations: Array(relations.values),
            capturedAt: .now,
            label: label
        )
    }

    public func recordHistorySnapshot(label: String? = nil) {
        let snap = snapshot(label: label)
        history.append(snap)
        if history.count > 50 {
            history.removeFirst(history.count - 50)
        }
    }

    public func historySnapshots() -> [WorldSnapshot] { history }

    /// Apply only observed/user-asserted updates from an observation. Predictions are ignored.
    public func integrateObservation(_ observation: ObservationRecord) throws {
        guard let snap = observation.snapshot else { return }
        for environment in snap.environments {
            upsertEnvironment(environment)
        }
        for entity in snap.entities where entity.provenance == .observed || entity.provenance == .userAsserted {
            try upsertEntity(entity)
        }
        for relation in snap.relations where relation.provenance == .observed || relation.provenance == .userAsserted {
            if entities[relation.fromID] != nil && entities[relation.toID] != nil {
                try upsertRelation(relation)
            }
        }
        recordHistorySnapshot(label: "observation-\(observation.id.uuidString.prefix(8))")
    }
}
