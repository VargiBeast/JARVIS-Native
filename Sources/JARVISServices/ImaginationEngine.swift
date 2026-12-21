import Foundation
import JARVISCore

/// Structured mental simulation. Never mutates the real World Model.
public actor ImaginationEngine {
    public init() {}

    public func constructScene(from snapshot: WorldSnapshot, environmentName: String? = nil) -> InternalScene {
        let envName = environmentName
            ?? snapshot.environments.first?.name
            ?? "unknown-environment"

        let objects: [SceneObject] = snapshot.entities.map { entity in
            SceneObject(
                entityID: entity.id,
                label: entity.name,
                role: entity.type.rawValue,
                attributes: Dictionary(entity.properties.map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
            )
        }

        var spatial: [String] = []
        for relation in snapshot.relations {
            let from = snapshot.entities.first { $0.id == relation.fromID }?.name ?? relation.fromID.uuidString
            let to = snapshot.entities.first { $0.id == relation.toID }?.name ?? relation.toID.uuidString
            spatial.append("\(from) \(relation.kind.rawValue) \(to)")
        }

        var uncertainty: [String] = []
        for entity in snapshot.entities where entity.provenance == .unknown || entity.confidence < 0.5 {
            uncertainty.append("Low confidence entity: \(entity.name)")
        }

        return InternalScene(
            environmentName: envName,
            objects: objects,
            spatialNotes: spatial,
            uncertaintyNotes: uncertainty
        )
    }

    public func simulate(
        action: String,
        baseSnapshot: WorldSnapshot,
        targetEntityName: String? = nil
    ) -> SimulationOutcome {
        let scene = constructScene(from: baseSnapshot)
        var hypo = baseSnapshot
        hypo.label = "hypothetical"
        hypo.capturedAt = .now

        // Mark hypothetical copies — do not write back to real model.
        hypo.entities = hypo.entities.map { entity in
            var e = entity
            if let targetEntityName, e.name == targetEntityName {
                e.stateKind = .hypothetical
                e.provenance = .hypothetical
                e.properties.append(
                    WorldProperty(
                        key: "simulated_action",
                        value: action,
                        provenance: .predicted,
                        confidence: 0.6
                    )
                )
            } else if targetEntityName == nil {
                e.stateKind = .hypothetical
                if e.provenance == .observed {
                    e.provenance = .predicted
                }
            }
            return e
        }

        let affected = scene.objects.filter {
            targetEntityName == nil || $0.label == targetEntityName
        }.map(\.id)

        let transition = HypotheticalTransition(
            actionDescription: action,
            affectedObjectIDs: affected,
            expectedChanges: [
                "Action '\(action)' applied in hypothetical state",
                targetEntityName.map { "Primary target: \($0)" } ?? "No explicit target"
            ],
            possibleFailures: [
                "Target missing or not visible",
                "Permission denied",
                "UI state changed before execution"
            ],
            resultingSceneNotes: ["Hypothetical only — not an observation"]
        )

        let likelihood: Double
        if scene.objects.isEmpty {
            likelihood = 0.25
        } else if targetEntityName != nil && !scene.objects.contains(where: { $0.label == targetEntityName }) {
            likelihood = 0.2
        } else {
            likelihood = 0.7
        }

        return SimulationOutcome(
            actionDescription: action,
            baseSceneID: scene.id,
            hypotheticalSnapshot: hypo,
            transition: transition,
            successLikelihood: likelihood,
            riskNotes: transition.possibleFailures
        )
    }

    public func comparePredictions(
        outcomes: [SimulationOutcome]
    ) -> SimulationOutcome? {
        outcomes.max { $0.successLikelihood < $1.successLikelihood }
    }
}

extension ImaginationEngine {
    public enum DesktopChoice: Sendable, Equatable { case alreadySatisfied, act, insufficientEvidence }

    /// Prefer a no-input plan when observation already meets the goal. Reject projections
    /// with another enabled button covering the press point, even for a different label.
    public func evaluateDesktop(_ prediction: DesktopPrediction, from snapshot: PerceptionSnapshot) -> DesktopChoice {
        if prediction.matches(snapshot) { return .alreadySatisfied }
        if case let .disabledButton(_, _, label, frame) = prediction {
            guard DesktopPrediction.button(label: label, in: snapshot) == prediction else { return .insufficientEvidence }
            let point = frame.center
            let covering = snapshot.elements.filter { element in
                guard element.isEnabled, element.role == "AXButton", let box = element.frame else { return false }
                return box.x <= point.x && point.x < box.x + box.width &&
                    box.y <= point.y && point.y < box.y + box.height
            }
            guard covering.count == 1 else { return .insufficientEvidence }
        }
        return prediction.matches(prediction.project(from: snapshot)) ? .act : .insufficientEvidence
    }
}
