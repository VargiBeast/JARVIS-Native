import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func strategyEvaluationPrefersSaferSimplerPlan() {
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
    let ranking = StrategyEvaluationEngine().rank(candidates: candidates, goal: goal)
    #expect(ranking.selectedStrategyID == candidates[0].id)
}
