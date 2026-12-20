import Foundation
import JARVISCore

public struct StrategyEvaluationEngine: Sendable {
    public init() {}

    public func score(_ candidate: StrategyCandidate, goal: GoalSpecification) -> StrategyScore {
        let stepCount = max(candidate.estimatedSteps, 1)
        let complexityPenalty = min(Double(stepCount) / 12.0, 1.0) * 0.35
        let riskPenalty = candidate.risk * 0.4
        let uncertaintyPenalty = candidate.uncertainty * 0.25
        let privilegedPenalty = candidate.requiresPrivilegedActions ? 0.15 : 0

        let goalTokens = Set(goal.statement.lowercased().split { !$0.isLetter })
        let summaryTokens = Set(candidate.summary.lowercased().split { !$0.isLetter })
        let overlap = goalTokens.isEmpty ? 0.5 : Double(goalTokens.intersection(summaryTokens).count) / Double(goalTokens.count)
        let goalFit = min(max(overlap, 0.2), 1.0)

        let expectedSuccess = max(0, 1.0 - riskPenalty - uncertaintyPenalty - (candidate.requiresPrivilegedActions ? 0.1 : 0))
        let total = expectedSuccess * 0.4
            + goalFit * 0.3
            + candidate.reversibility * 0.15
            - complexityPenalty
            - riskPenalty * 0.5
            - uncertaintyPenalty
            - privilegedPenalty

        var rationale: [String] = [
            String(format: "Goal fit %.2f", goalFit),
            String(format: "Expected success %.2f", expectedSuccess),
            String(format: "Complexity penalty %.2f", complexityPenalty)
        ]
        if candidate.requiresPrivilegedActions {
            rationale.append("Privileged actions required")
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

    public func rank(candidates: [StrategyCandidate], goal: GoalSpecification) -> StrategyRanking {
        let scores = candidates.map { score($0, goal: goal) }
        return StrategyRanking(scores: scores)
    }
}
