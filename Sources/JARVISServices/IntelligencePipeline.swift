import Foundation
import JARVISCore

public enum IntelligenceStage: String, Codable, Sendable, Equatable {
    case receivedGoal
    case understandingContext
    case updatingWorldModel
    case imagining
    case evaluatingStrategies
    case planning
    case awaitingConfirmation
    case executing
    case observing
    case comparing
    case recovering
    case completed
    case failed
    case cancelled
}

public struct IntelligenceTaskState: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var goal: GoalSpecification
    public var stage: IntelligenceStage
    public var plan: ExecutionPlan?
    public var selectedStrategyID: UUID?
    public var lastComparison: PredictionComparison?
    public var lastRecovery: RecoveryDecision?
    public var status: TaskLifecycleState
    public var report: String
    public var retryCount: Int

    public init(
        id: UUID = UUID(),
        goal: GoalSpecification,
        stage: IntelligenceStage = .receivedGoal,
        plan: ExecutionPlan? = nil,
        selectedStrategyID: UUID? = nil,
        lastComparison: PredictionComparison? = nil,
        lastRecovery: RecoveryDecision? = nil,
        status: TaskLifecycleState = .planned,
        report: String = "",
        retryCount: Int = 0
    ) {
        self.id = id
        self.goal = goal
        self.stage = stage
        self.plan = plan
        self.selectedStrategyID = selectedStrategyID
        self.lastComparison = lastComparison
        self.lastRecovery = lastRecovery
        self.status = status
        self.report = report
        self.retryCount = retryCount
    }
}

/// Coordinates World Model, Imagination, Planning, Strategy Evaluation, and Recovery.
/// Does not claim computer-control success without observation.
public actor IntelligencePipeline {
    private let worldModel: InMemoryWorldModel
    private let imagination: ImaginationEngine
    private let planning: PlanningEngine
    private let strategy: StrategyEvaluationEngine
    private let recovery: PredictionRecoveryEngine

    private var activeTasks: [UUID: IntelligenceTaskState] = [:]

    public init(
        worldModel: InMemoryWorldModel = InMemoryWorldModel(),
        imagination: ImaginationEngine = ImaginationEngine(),
        planning: PlanningEngine = PlanningEngine(),
        strategy: StrategyEvaluationEngine = StrategyEvaluationEngine(),
        recovery: PredictionRecoveryEngine = PredictionRecoveryEngine()
    ) {
        self.worldModel = worldModel
        self.imagination = imagination
        self.planning = planning
        self.strategy = strategy
        self.recovery = recovery
    }

    public func taskState(id: UUID) -> IntelligenceTaskState? {
        activeTasks[id]
    }

    public func cancel(taskID: UUID) async {
        guard var task = activeTasks[taskID] else { return }
        task.stage = .cancelled
        task.status = .cancelled
        if let plan = task.plan {
            task.plan = await planning.cancel(plan)
        }
        task.report = "Cancelled by request"
        activeTasks[taskID] = task
    }

    /// Full deterministic pipeline. Optional simulatedObservation stands in for Live View feedback.
    public func run(
        goalStatement: String,
        contextEntityIDs: [UUID] = [],
        simulatedObservation: ObservationRecord? = nil
    ) async throws -> IntelligenceTaskState {
        let goal = await planning.understandGoal(goalStatement, contextEntityIDs: contextEntityIDs)
        var task = IntelligenceTaskState(goal: goal)
        activeTasks[task.id] = task

        task.stage = .understandingContext
        let snapshot = await worldModel.snapshot()

        task.stage = .updatingWorldModel
        // World model already holds current state; no silent inference promotion.

        task.stage = .imagining
        let simulation = await imagination.simulate(
            action: goal.statement,
            baseSnapshot: snapshot
        )

        let plan = await planning.decompose(goal)
        let candidate = StrategyCandidate(
            name: "Primary plan",
            plan: plan,
            rationale: "Direct decomposition of user goal",
            requiresPrivilegedActions: plan.steps.contains(where: { $0.requiresConfirmation })
        )
        let candidates = [candidate]

        task.stage = .evaluatingStrategies
        let ranking = await strategy.rank(candidates: candidates, goal: goal)
        let selected = candidates.first { $0.id == ranking.selectedStrategyID } ?? candidates[0]
        task.selectedStrategyID = selected.id
        task.plan = selected.plan

        if selected.plan.steps.contains(where: { $0.requiresConfirmation }) {
            task.stage = .awaitingConfirmation
            task.report = "Plan requires user confirmation before consequential actions."
            task.status = .planned
            activeTasks[task.id] = task
            return task
        }

        task.stage = .executing
        // Deterministic boundary: no silent success without observation.
        if let observation = simulatedObservation {
            task.stage = .observing
            try await worldModel.integrateObservation(observation)

            let prediction = ActionPrediction(
                stepID: selected.plan.steps.first(where: { $0.kind == .act })?.id ?? UUID(),
                expectedEffects: [PredictedEffect(description: goal.desiredOutcome, confidence: 0.6)]
            )
            task.stage = .comparing
            let comparison = recovery.compare(prediction: prediction, observation: observation)
            task.lastComparison = comparison
            let decision = recovery.decideRecovery(
                comparison: comparison,
                retryCount: task.retryCount,
                actionWasConsequential: selected.requiresPrivilegedActions
            )
            task.lastRecovery = decision

            if comparison.outcome == .success {
                task.stage = .completed
                task.status = .completed
                task.report = "Goal verified against observation."
            } else if decision.shouldReplan {
                task.stage = .recovering
                task.plan = await planning.replan(from: selected.plan, reason: decision.reason)
                task.status = .planned
                task.report = "Replanned after discrepancy: \(decision.reason)"
            } else {
                task.stage = .failed
                task.status = .failed
                task.report = "Unable to verify success: \(decision.reason)"
            }
        } else {
            task.stage = .completed
            task.status = .unverified
            task.report = "Plan prepared. No observation supplied — success is not claimed."
        }

        activeTasks[task.id] = task
        return task
    }
}
