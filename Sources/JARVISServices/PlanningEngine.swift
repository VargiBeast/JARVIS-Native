import Foundation
import JARVISCore

public actor PlanningEngine {
    public init() {}

    public func understandGoal(_ statement: String, contextEntityIDs: [UUID] = []) -> GoalSpecification {
        let trimmed = statement.trimmingCharacters(in: .whitespacesAndNewlines)
        var missing: [String] = []
        let lower = trimmed.lowercased()
        if lower.contains("file") && !lower.contains("/") {
            missing.append("Exact file path unknown")
        }
        if lower.contains("window") || lower.contains("app") {
            missing.append("Target application/window not confirmed")
        }

        var criteria = ["User-stated outcome is achieved"]
        if lower.contains("open") { criteria.append("Target is visible/active") }
        if lower.contains("save") { criteria.append("Content persisted") }

        return GoalSpecification(
            statement: trimmed,
            desiredOutcome: trimmed,
            constraints: ["Respect macOS permissions", "Prefer reversible actions"],
            completionCriteria: criteria,
            missingInformation: missing,
            relatedEntityIDs: contextEntityIDs
        )
    }

    public func decompose(_ goal: GoalSpecification) -> ExecutionPlan {
        var steps: [PlanStep] = []

        let observe = PlanStep(
            kind: .observe,
            title: "Observe environment",
            detail: "Capture relevant entities and state before acting",
            expectedOutcome: "Current world snapshot available"
        )
        steps.append(observe)

        if !goal.missingInformation.isEmpty {
            let clarify = PlanStep(
                kind: .waitForUser,
                title: "Resolve missing information",
                detail: goal.missingInformation.joined(separator: "; "),
                dependsOn: [observe.id],
                expectedOutcome: "Required information obtained",
                requiresConfirmation: true
            )
            steps.append(clarify)
        }

        let planStep = PlanStep(
            kind: .reason,
            title: "Formulate action plan",
            detail: goal.desiredOutcome,
            dependsOn: [steps.last!.id],
            expectedOutcome: "Typed plan ready"
        )
        steps.append(planStep)

        let act = PlanStep(
            kind: .act,
            title: "Execute primary action",
            detail: goal.statement,
            dependsOn: [planStep.id],
            preconditions: goal.missingInformation.isEmpty
                ? []
                : [PlanPrecondition(description: "Missing information resolved", isSatisfied: false)],
            expectedOutcome: goal.desiredOutcome,
            requiresConfirmation: goal.statement.lowercased().contains("delete")
                || goal.statement.lowercased().contains("send")
                || goal.statement.lowercased().contains("purchase"),
            isReversible: !(goal.statement.lowercased().contains("delete"))
        )
        steps.append(act)

        let verify = PlanStep(
            kind: .verify,
            title: "Verify outcome",
            detail: "Compare observation against expected outcome",
            dependsOn: [act.id],
            expectedOutcome: "Prediction matched or recovery triggered"
        )
        steps.append(verify)

        return ExecutionPlan(
            goalID: goal.id,
            title: "Plan for: \(goal.statement)",
            steps: steps,
            status: .planned
        )
    }

    public func replan(from plan: ExecutionPlan, reason: String) -> ExecutionPlan {
        var next = ExecutionPlan(
            id: UUID(),
            goalID: plan.goalID,
            title: plan.title,
            steps: plan.steps,
            alternativeStrategyIDs: plan.alternativeStrategyIDs,
            status: .planned,
            createdAt: plan.createdAt,
            updatedAt: .now
        )
        next.title = "Replan (\(reason)): \(plan.title)"
        next.steps = plan.steps.map { step in
            var s = step
            if s.status == .failed || s.status == .running {
                s.status = .pending
            }
            return s
        }
        let recovery = PlanStep(
            kind: .observe,
            title: "Re-observe after failure",
            detail: reason,
            expectedOutcome: "Fresh snapshot after discrepancy"
        )
        next.steps.insert(recovery, at: 0)
        // Re-link first original step dependency optionally left as-is for inspection.
        return next
    }

    public func cancel(_ plan: ExecutionPlan) -> ExecutionPlan {
        var cancelled = plan
        cancelled.status = .cancelled
        cancelled.updatedAt = .now
        cancelled.steps = cancelled.steps.map { step in
            var s = step
            if s.status == .pending || s.status == .ready || s.status == .running {
                s.status = .cancelled
            }
            return s
        }
        return cancelled
    }
}

extension PlanningEngine {
    func desktopPlan(_ goal: GoalSpecification, action: ComputerAction, needsInput: Bool) -> ExecutionPlan {
        let observation = PlanStep(kind: .observe, title: "Inspect desktop", status: .succeeded)
        var steps = [observation]
        if needsInput {
            steps.append(PlanStep(kind: .act, title: action.description, dependsOn: [observation.id],
                                  expectedOutcome: action.expectedOutcome, requiresConfirmation: action.requiresApproval,
                                  isReversible: action.isReversible))
        }
        steps.append(PlanStep(kind: .verify, title: action.expectedOutcome,
                              dependsOn: [steps.last?.id ?? observation.id]))
        return ExecutionPlan(goalID: goal.id, title: action.description, steps: steps)
    }

    func reviewAfterMismatch(_ plan: ExecutionPlan, action: ComputerAction) -> ExecutionPlan {
        let inspect = PlanStep(kind: .observe, title: "Inspect the current window without repeating input")
        let ask = PlanStep(kind: .waitForUser, title: "Confirm the observed outcome",
                           detail: action.expectedOutcome, dependsOn: [inspect.id], requiresConfirmation: true)
        return ExecutionPlan(goalID: plan.goalID, title: "Review unverified outcome",
                             steps: [inspect, ask], status: .unverified)
    }
}
