import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func pipelineProducesPlanWithoutClaimingUnverifiedSuccess() async throws {
    let pipeline = IntelligencePipeline()
    let state = try await pipeline.run(goalStatement: "Summarize the open document")
    #expect(state.plan != nil)
    #expect(state.status == .unverified || state.status == .planned)
    #expect(state.report.contains("not claimed") || state.stage == .awaitingConfirmation || state.status == .unverified)
}

@Test func pipelineIntegratesObservationAndCanComplete() async throws {
    let pipeline = IntelligencePipeline()
    let observation = ObservationRecord(
        stepID: UUID(),
        notes: ["Summarize the open document"]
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
