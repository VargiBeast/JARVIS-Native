import Foundation
import JARVISCore

/// Deterministic scoring and ranking of strategy candidates.
public actor StrategyEvaluationEngine {
    public init() {}

    public func score(candidate: StrategyCandidate, goal: GoalSpecification, simulationLikelihood: Double? = nil) -> StrategyScore {
        var expectedSuccess = 0.65
        var goalFit = 0.6
        var complexityPenalty = min(1.0, Double(candidate.estimatedSteps) / 12.0)
        var riskPenalty = candidate.risk
        var uncertaintyPenalty = candidate.uncertainty

        if candidate.requiresPrivilegedActions {
            riskPenalty = min(1.0, riskPenalty + 0.2)
        }
        if candidate.plan.steps.contains(where: { $0.requiresConfirmation }) {
            riskPenalty = min(1.0, riskPenalty + 0.08)
        }
        if candidate.plan.steps.contains(where: { $0.isReversible == false }) {
            riskPenalty = min(1.0, riskPenalty + 0.12)
        }
        if !goal.missingInformation.isEmpty {
            uncertaintyPenalty = min(1.0, uncertaintyPenalty + 0.15)
            expectedSuccess = max(0, expectedSuccess - 0.15)
        }
        if let likelihood = simulationLikelihood {
            expectedSuccess = (expectedSuccess * 0.55) + (likelihood * 0.45)
        }

        let goalLower = goal.statement.lowercased()
        let summaryLower = candidate.summary.lowercased()
        if goalLower.split(separator: " ").prefix(4).contains(where: { summaryLower.contains($0) }) {
            goalFit = min(1.0, goalFit + 0.2)
        }
        if candidate.plan.steps.contains(where: { $0.kind == .verify }) {
            expectedSuccess = min(1.0, expectedSuccess + 0.05)
        }
        if candidate.plan.steps.contains(where: { $0.kind == .observe }) {
            uncertaintyPenalty = max(0, uncertaintyPenalty - 0.05)
        }

        expectedSuccess = max(0, min(1, expectedSuccess))
        goalFit = max(0, min(1, goalFit))
        complexityPenalty = max(0, min(1, complexityPenalty))
        riskPenalty = max(0, min(1, riskPenalty))
        uncertaintyPenalty = max(0, min(1, uncertaintyPenalty))

        let total =
            (expectedSuccess * 0.35) +
            (goalFit * 0.30) +
            ((1 - riskPenalty) * 0.18) +
            ((1 - complexityPenalty) * 0.10) +
            ((1 - uncertaintyPenalty) * 0.07)

        var rationale: [String] = [
            "Steps: \(candidate.estimatedSteps)",
            String(format: "Expected success %.2f", expectedSuccess),
            String(format: "Risk penalty %.2f", riskPenalty)
        ]
        if candidate.requiresPrivilegedActions {
            rationale.append("Privileged actions required")
        }
        if let likelihood = simulationLikelihood {
            rationale.append(String(format: "Imagination likelihood %.2f", likelihood))
        }

        return StrategyScore(
            strategyID: candidate.id,
            expectedSuccess: expectedSuccess,
            goalFit: goalFit,
            complexityPenalty: complexityPenalty,
            riskPenalty: riskPenalty,
            uncertaintyPenalty: uncertaintyPenalty,
            total: total,
            rationale: rationale
        )
    }

    public func rank(
        candidates: [StrategyCandidate],
        goal: GoalSpecification,
        simulationLikelihood: Double? = nil
    ) -> StrategyRanking {
        let scores = candidates.map { score(candidate: $0, goal: goal, simulationLikelihood: simulationLikelihood) }
        let ordered = scores.sorted { $0.total > $1.total }
        return StrategyRanking(
            scores: ordered,
            selectedStrategyID: ordered.first?.strategyID
        )
    }
}
