import Foundation

public struct StrategyCandidate: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var title: String
    public var summary: String
    public var plan: ExecutionPlan
    public var estimatedSteps: Int
    public var estimatedComplexity: Double
    public var reversibility: Double
    public var risk: Double
    public var uncertainty: Double
    public var requiresPrivilegedActions: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        summary: String,
        plan: ExecutionPlan,
        estimatedSteps: Int? = nil,
        estimatedComplexity: Double = 0.5,
        reversibility: Double = 0.5,
        risk: Double = 0.3,
        uncertainty: Double = 0.3,
        requiresPrivilegedActions: Bool = false
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.plan = plan
        self.estimatedSteps = estimatedSteps ?? plan.steps.count
        self.estimatedComplexity = min(max(estimatedComplexity, 0), 1)
        self.reversibility = min(max(reversibility, 0), 1)
        self.risk = min(max(risk, 0), 1)
        self.uncertainty = min(max(uncertainty, 0), 1)
        self.requiresPrivilegedActions = requiresPrivilegedActions
    }
}

public struct StrategyScore: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var strategyID: UUID
    public var expectedSuccess: Double
    public var goalFit: Double
    public var complexityPenalty: Double
    public var riskPenalty: Double
    public var uncertaintyPenalty: Double
    public var total: Double
    public var rationale: [String]

    public init(
        id: UUID = UUID(),
        strategyID: UUID,
        expectedSuccess: Double,
        goalFit: Double,
        complexityPenalty: Double,
        riskPenalty: Double,
        uncertaintyPenalty: Double,
        total: Double,
        rationale: [String] = []
    ) {
        self.id = id
        self.strategyID = strategyID
        self.expectedSuccess = expectedSuccess
        self.goalFit = goalFit
        self.complexityPenalty = complexityPenalty
        self.riskPenalty = riskPenalty
        self.uncertaintyPenalty = uncertaintyPenalty
        self.total = total
        self.rationale = rationale
    }
}

public struct StrategyRanking: Codable, Sendable, Equatable {
    public var scores: [StrategyScore]
    public var selectedStrategyID: UUID?

    public init(scores: [StrategyScore] = [], selectedStrategyID: UUID? = nil) {
        self.scores = scores.sorted { $0.total > $1.total }
        self.selectedStrategyID = selectedStrategyID ?? self.scores.first?.strategyID
    }
}
