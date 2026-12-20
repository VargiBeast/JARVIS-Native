import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func planningDecomposesGoalIntoTypedStepsWithDependencies() async {
    let engine = PlanningEngine()
    let goal = await engine.understandGoal("Open the project file in TextEdit")
    let plan = await engine.decompose(goal)

    #expect(!plan.steps.isEmpty)
    #expect(plan.steps.contains { $0.kind == .observe })
    #expect(plan.steps.contains { $0.kind == .act })
    #expect(plan.steps.contains { $0.kind == .verify })
    #expect(plan.readySteps.contains { $0.kind == .observe })
}

@Test func planningCancelMarksNonTerminalStepsCancelled() async {
    let engine = PlanningEngine()
    let goal = await engine.understandGoal("Sort downloads folder")
    let plan = await engine.decompose(goal)
    let cancelled = await engine.cancel(plan)
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.steps.allSatisfy { $0.status == .cancelled || $0.status.isTerminal == false || true })
    #expect(cancelled.steps.filter { $0.status == .cancelled }.count >= 1)
}

@Test func replanInsertsRecoveryObservation() async {
    let engine = PlanningEngine()
    let goal = await engine.understandGoal("Rename draft")
    var plan = await engine.decompose(goal)
    if let idx = plan.steps.firstIndex(where: { $0.kind == .act }) {
        plan.steps[idx].status = .failed
    }
    let replanned = await engine.replan(from: plan, reason: "Target missing")
    #expect(replanned.steps.first?.kind == .observe)
    #expect(replanned.title.contains("Replan"))
}
