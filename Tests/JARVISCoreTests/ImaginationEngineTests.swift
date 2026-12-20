import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func imaginationSimulatesWithoutMutatingRealWorldModel() async throws {
    let model = InMemoryWorldModel()
    let entity = WorldEntity(type: .button, name: "Save", provenance: .observed)
    try await model.upsertEntity(entity)
    let realBefore = await model.snapshot()

    let imagination = ImaginationEngine()
    let outcome = await imagination.simulate(
        action: "Click Save",
        baseSnapshot: realBefore,
        targetEntityName: "Save"
    )

    #expect(outcome.successLikelihood > 0)
    #expect(outcome.hypotheticalSnapshot.entities.contains { $0.provenance == .hypothetical || $0.stateKind == .hypothetical })

    let realAfter = await model.snapshot()
    #expect(realAfter.entities.count == realBefore.entities.count)
    #expect(realAfter.entities.allSatisfy { $0.provenance == .observed })
}

@Test func imaginationRanksBetterOutcomes() async {
    let imagination = ImaginationEngine()
    let snap = WorldSnapshot(entities: [WorldEntity(type: .application, name: "Notes", provenance: .observed)])
    let a = await imagination.simulate(action: "Open Notes", baseSnapshot: snap, targetEntityName: "Notes")
    let b = await imagination.simulate(action: "Open MissingApp", baseSnapshot: snap, targetEntityName: "MissingApp")
    let best = await imagination.comparePredictions(outcomes: [a, b])
    #expect(best?.actionDescription == "Open Notes")
}
