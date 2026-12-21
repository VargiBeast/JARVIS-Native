import Foundation
import Testing
import JARVISCore
import JARVISServices

private let button = UIElementSnapshot(role: "AXButton", title: "Apply",
    frame: CGRectCodable(x: 20, y: 40, width: 60, height: 30))
private let desktop = PerceptionSnapshot(frontmostAppBundleID: "test.app",
    focusedWindowTitle: "Preferences", elements: [button])

private actor SequencePerception: Perceiving {
    var frames: [PerceptionSnapshot]
    init(_ frames: [PerceptionSnapshot]) { self.frames = frames }
    nonisolated func isAccessibilityTrusted() -> Bool { true }
    func captureSnapshot(maxElements: Int) async throws -> PerceptionSnapshot {
        guard !frames.isEmpty else { throw ComputerControlError.accessibilityDenied }
        return frames.removeFirst()
    }
}

@Test func appMentionsAndNegationsDoNotLaunchAnything() {
    for prompt in ["Don't open Chrome", "Explain Swift code", "How do I open Settings?", "Email etiquette", "Compare Safari and Firefox"] {
        #expect(IntentClassifier.classify(prompt).intent == .conversation)
    }
    #expect(!IntentClassifier.classify("Open Chrome and delete history").isLowRisk)
    #expect(IntentClassifier.classify("Could you please open Chrome?").isLowRisk)
}

@Test func spatialProjectionRequiresSameWindowAndExactFrame() throws {
    let target = try #require(DesktopPrediction.button(label: "apply", in: desktop))
    var future = target.project(from: desktop)
    #expect(target.matches(future))
    #expect(desktop.elements[0].isEnabled)
    future.focusedWindowTitle = "Unrelated"
    #expect(!target.matches(future))
    var ambiguous = desktop
    ambiguous.elements.append(button)
    #expect(DesktopPrediction.button(label: "Apply", in: ambiguous) == nil)
}

@Test func dryRunCannotBeApprovedOrReplayed() async {
    let executor = MockComputerActionExecutor()
    let orch = AutonomyOrchestrator(perception: MockPerceptionService(snapshot: desktop), executor: executor)
    let task = await orch.start(goal: "Click Apply")
    #expect(!task.needsApproval)
    await orch.approve(taskID: task.id)
    #expect(await executor.executed.isEmpty)
}

@Test func staleApprovalBlocksInput() async {
    let executor = MockComputerActionExecutor()
    var moved = desktop
    moved.elements[0].frame?.x += 10
    let orch = AutonomyOrchestrator(perception: SequencePerception([desktop, moved]), executor: executor)
    let task = await orch.start(goal: "Click Apply", allowExecution: true)
    #expect(task.needsApproval)
    await orch.approve(taskID: task.id)
    #expect(await orch.progress(id: task.id)?.phase == .failed)
    #expect(await executor.executed.isEmpty)
}

@Test func observationRetryNeverRepeatsInput() async throws {
    let target = try #require(DesktopPrediction.button(label: "Apply", in: desktop))
    let executor = MockComputerActionExecutor()
    let frames = SequencePerception([desktop, desktop, desktop, target.project(from: desktop)])
    let orch = AutonomyOrchestrator(perception: frames, executor: executor)
    let task = await orch.start(goal: "Click Apply", allowExecution: true)
    await orch.approve(taskID: task.id)
    await orch.approve(taskID: task.id)
    #expect(await orch.progress(id: task.id)?.metrics.actionsVerified == 1)
    #expect(await executor.executed.count == 1)
}

@Test func emergencyStopLatchesAndInvalidatesReview() async {
    let executor = MockComputerActionExecutor()
    let orch = AutonomyOrchestrator(perception: MockPerceptionService(snapshot: desktop), executor: executor)
    let task = await orch.start(goal: "Click Apply", allowExecution: true)
    await orch.requestEmergencyStop()
    await orch.approve(taskID: task.id)
    let next = await orch.start(goal: "Open Chrome", allowExecution: true)
    #expect(next.phase == .cancelled)
    #expect(await executor.executed.isEmpty)
}

@Test func unsupportedGoalsCannotReportSuccess() async {
    let orch = AutonomyOrchestrator(perception: MockPerceptionService(), executor: MockComputerActionExecutor())
    let result = await orch.start(goal: "Delete all files", allowExecution: true)
    #expect(result.phase == .failed)
    #expect(result.metrics.actionsAttempted == 0)
}
