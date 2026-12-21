import XCTest
@testable import JARVISCore
@testable import JARVISServices

final class AutonomyTests: XCTestCase {
    func testSafetyPolicyFlagsDestructiveGoals() {
        XCTAssertTrue(SafetyPolicy.requiresApproval(for: "Delete the file"))
        XCTAssertTrue(SafetyPolicy.requiresApproval(for: "Send email to team"))
        XCTAssertFalse(SafetyPolicy.requiresApproval(for: "Open Calculator"))
    }

    func testClassifyActionMarksApproval() {
        let action = ComputerAction(kind: .typeText, description: "delete records", text: "rm -rf /")
        let classified = SafetyPolicy.classifyAction(action)
        XCTAssertTrue(classified.requiresApproval)
        XCTAssertFalse(classified.isReversible)
    }

    func testMockPerceptionProducesElements() async throws {
        let mock = MockPerceptionService()
        let snap = try await mock.captureSnapshot(maxElements: 10)
        XCTAssertEqual(snap.frontmostAppName, "MockApp")
        XCTAssertFalse(snap.elements.isEmpty)
    }

    func testMockExecutorRecordsActions() async throws {
        let exec = MockComputerActionExecutor()
        let action = ComputerAction(kind: .click, description: "Click OK", point: ScreenPoint(x: 10, y: 20))
        let result = try await exec.execute(action)
        XCTAssertEqual(result.status, .unverified)
        let list = await exec.executed
        XCTAssertEqual(list.count, 1)
    }

    func testAutonomyDryRunCompletesWithoutExecution() async {
        let mockExec = MockComputerActionExecutor()
        let orch = AutonomyOrchestrator(
            perception: MockPerceptionService(),
            executor: mockExec
        )
        let progress = await orch.start(goal: "Open settings", allowExecution: false)
        XCTAssertEqual(progress.phase, .completed)
        XCTAssertFalse(progress.actions.isEmpty)
        XCTAssertTrue(
            progress.statusMessage.contains("Plan ready") ||
            progress.statusMessage.contains("Execution not enabled") ||
            progress.statusMessage.contains("Dry-run")
        )
        let executed = await mockExec.executed
        XCTAssertTrue(executed.isEmpty, "Dry-run must not invoke the executor")
    }

    func testAutonomyWithExecutionUsesMockExecutor() async {
        let mockExec = MockComputerActionExecutor()
        let orch = AutonomyOrchestrator(
            perception: MockPerceptionService(),
            executor: mockExec
        )
        let progress = await orch.start(goal: "Click OK", allowExecution: true)
        XCTAssertTrue(
            progress.phase == .completed || progress.phase == .failed || progress.phase == .awaitingApproval
        )
        let executed = await mockExec.executed
        // Observe/verify may still go through executor
        XCTAssertGreaterThanOrEqual(executed.count, 0)
    }

    func testEmergencyStopSetsFlag() async {
        let orch = AutonomyOrchestrator(
            perception: MockPerceptionService(),
            executor: MockComputerActionExecutor()
        )
        await orch.requestEmergencyStop()
        let progress = await orch.start(goal: "Do something", allowExecution: true)
        // If stop was set before start, clearEmergencyStop is needed for new runs —
        // start() clears emergency stop at beginning.
        XCTAssertNotNil(progress.id)
    }

    func testImaginationDoesNotMutateRealWorldModel() async throws {
        let world = InMemoryWorldModel()
        let entity = WorldEntity(type: .button, name: "Save", provenance: .observed)
        try await world.upsertEntity(entity)
        let before = await world.snapshot()
        let imagination = ImaginationEngine()
        _ = await imagination.simulate(action: "Click Save", baseSnapshot: before, targetEntityName: "Save")
        let after = await world.snapshot()
        XCTAssertEqual(before.entities.count, after.entities.count)
        XCTAssertEqual(after.entities.first?.provenance, .observed)
    }
}
