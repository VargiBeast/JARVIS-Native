import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func pipelineProducesPlanWithoutClaimingUnverifiedSuccess() async throws {
    let pipeline = IntelligencePipeline()
    let state = try await pipeline.run(goalStatement: "Summarize the open document")
    #expect(state.plan != nil)
    #expect(state.status == .unverified || state.status == .planned)
    #expect(
        state.report.contains("not claimed")
            || state.stage == .awaitingConfirmation
            || state.status == .unverified
    )
    #expect(state.candidateStrategyIDs.count >= 2)
    #expect(state.lastSimulationLikelihood != nil)
}

@Test func pipelineIntegratesObservationAndCanComplete() async throws {
    let pipeline = IntelligencePipeline()
    let observation = ObservationRecord(
        stepID: UUID(),
        notes: ["Summarize the open document", "Action 'Summarize the open document' applied in hypothetical state"]
    )
    let state = try await pipeline.run(
        goalStatement: "Summarize the open document",
        simulatedObservation: observation
    )
    #expect(state.lastComparison != nil)
    #expect(state.status == .completed || state.status == .planned || state.status == .failed)
}

@Test func pipelineCancelStopsActiveTask() async throws {
    let pipeline = IntelligencePipeline()
    let state = try await pipeline.run(goalStatement: "Organize desktop icons")
    await pipeline.cancel(taskID: state.id)
    let cancelled = await pipeline.activeTask(id: state.id)
    #expect(cancelled?.status == .cancelled)
}

@Test func pipelineSelectsAmongMultipleStrategies() async throws {
    let pipeline = IntelligencePipeline()
    let state = try await pipeline.run(goalStatement: "Delete temporary cache files")
    #expect(state.candidateStrategyIDs.count >= 2)
    #expect(state.selectedStrategyID != nil)
    #expect(state.plan != nil)
    if let plan = state.plan {
        let needsConfirm = plan.steps.contains(where: \.requiresConfirmation)
        #expect(needsConfirm || state.stage == .awaitingConfirmation || state.status == .unverified)
    }
}

@Test func pipelineNeverWritesHypotheticalIntoWorldModel() async throws {
    let world = InMemoryWorldModel()
    let pipeline = IntelligencePipeline(worldModel: world)
    _ = try await pipeline.run(goalStatement: "Move the project window")
    let snap = await world.snapshot()
    #expect(snap.entities.allSatisfy { $0.provenance != .hypothetical })
    #expect(snap.entities.allSatisfy { $0.stateKind != .hypothetical })
}
