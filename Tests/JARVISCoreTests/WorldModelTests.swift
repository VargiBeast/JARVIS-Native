import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func worldModelStoresEntitiesRelationsAndRejectsHypotheticalWrites() async throws {
    let model = InMemoryWorldModel()
    let env = WorldEnvironment(kind: .macDesktop, name: "Desktop")
    await model.upsertEnvironment(env)

    let app = WorldEntity(type: .application, name: "Finder", environmentID: env.id, provenance: .observed)
    try await model.upsertEntity(app)
    let window = WorldEntity(type: .window, name: "Home", environmentID: env.id, provenance: .observed)
    try await model.upsertEntity(window)
    try await model.upsertRelation(WorldRelation(kind: .contains, fromID: app.id, toID: window.id))

    #expect(await model.entity(id: app.id)?.name == "Finder")
    #expect(await model.relations(from: app.id).count == 1)
    #expect(await model.entities(ofType: .window).count == 1)

    let hypo = WorldEntity(type: .button, name: "Imaginary", provenance: .hypothetical)
    do {
        try await model.upsertEntity(hypo)
        #expect(Bool(false), "Hypothetical entity must be rejected")
    } catch {
        #expect(true)
    }

    await model.recordHistorySnapshot(label: "t1")
    #expect(await model.historySnapshots().count == 1)
}
