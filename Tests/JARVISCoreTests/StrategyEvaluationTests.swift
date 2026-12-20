import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func strategyEvaluationPrefersSaferSimplerPlan() async {
    let goal = GoalSpecification(statement: "Create a note titled Ideas")
    let simplePlan = ExecutionPlan(goalID: goal.id, title: "Simple", steps: [
        PlanStep(kind: .act, title: "Create note", isReversible: true)
    ])
    let riskyPlan = ExecutionPlan(goalID: goal.id, title: "Risky", steps: [
        PlanStep(kind: .act, title: "Delete all notes", requiresConfirmation: true, isReversible: false),
        PlanStep(kind: .act, title: "Create note", isReversible: true)
    ])
    let candidates = [
        StrategyCandidate(title: "Simple", summary: "Create a note titled Ideas", plan: simplePlan, risk: 0.1, uncertainty: 0.1),
        StrategyCandidate(title: "Risky", summary: "Delete then create", plan: riskyPlan, risk: 0.9, uncertainty: 0.4, requiresPrivilegedActions: true)
    ]
    let engine = StrategyEvaluationEngine()
    let ranking = await engine.rank(candidates: candidates, goal: goal)
    #expect(ranking.selectedStrategyID == candidates[0].id)
    #expect((ranking.scores.first?.total ?? 0) >= (ranking.scores.last?.total ?? 0))
}

@Test func strategyEvaluationUsesSimulationLikelihood() async {
    let goal = GoalSpecification(statement: "Open Notes")
    let plan = ExecutionPlan(goalID: goal.id, title: "Open", steps: [
        PlanStep(kind: .observe, title: "Observe"),
        PlanStep(kind: .act, title: "Open Notes")
    ])
    let candidate = StrategyCandidate(title: "Open", summary: "Open Notes", plan: plan, risk: 0.2, uncertainty: 0.3)
    let engine = StrategyEvaluationEngine()
    let low = await engine.score(candidate: candidate, goal: goal, simulationLikelihood: 0.15)
    let high = await engine.score(candidate: candidate, goal: goal, simulationLikelihood: 0.9)
    #expect(high.expectedSuccess > low.expectedSuccess)
    #expect(high.total > low.total)
}
