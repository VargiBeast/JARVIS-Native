import Foundation
import JARVISCore

/// Deterministic scoring and ranking of strategy candidates.
public actor StrategyEvaluationEngine {
    public init() {}

    public func score(candidate: StrategyCandidate, goal: GoalSpecification) -> StrategyScore {
        var feasibility = 0.7
        var risk = 0.3
        var cost = 0.4
        var alignment = 0.6

        let stepCount = Double(candidate.plan.steps.count)
        cost = min(1.0, stepCount / 10.0)

        if candidate.requiresPrivilegedActions {
            risk += 0.25
        }
        if candidate.plan.steps.contains(where: { $0.requiresConfirmation }) {
            risk += 0.1
            feasibility -= 0.05
        }
        if candidate.plan.steps.contains(where: { $0.isReversible == false }) {
            risk += 0.15
        }

        let goalLower = goal.statement.lowercased()
        if goalLower.contains("delete") || goalLower.contains("remove") {
            if candidate.plan.steps.contains(where: { $0.kind == .act }) {
                alignment += 0.15
            }
        }
        if !goal.missingInformation.isEmpty {
            feasibility -= 0.2
        }

        feasibility = max(0, min(1, feasibility))
        risk = max(0, min(1, risk))
        cost = max(0, min(1, cost))
        alignment = max(0, min(1, alignment))

        // Higher is better: reward feasibility & alignment, penalize risk & cost.
        let overall = (feasibility * 0.35) + (alignment * 0.35) + ((1 - risk) * 0.2) + ((1 - cost) * 0.1)

        return StrategyScore(
            strategyID: candidate.id,
            feasibility: feasibility,
            risk: risk,
            estimatedCost: cost,
            goalAlignment: alignment,
            overall: overall,
            notes: [
                "Steps: \(candidate.plan.steps.count)",
                candidate.requiresPrivilegedActions ? "Privileged actions required" : "No privileged actions"
            ]
        )
    }

    public func rank(candidates: [StrategyCandidate], goal: GoalSpecification) -> StrategyRanking {
        let scores = candidates.map { score(candidate: $0, goal: goal) }
        let ordered = scores.sorted { $0.overall > $1.overall }
        return StrategyRanking(
            scores: ordered,
            selectedStrategyID: ordered.first?.strategyID,
            rationale: ordered.first.map { "Selected highest overall score \(String(format: \"%.2f\", $0.overall))" } ?? "No candidates"
        )
    }
}
