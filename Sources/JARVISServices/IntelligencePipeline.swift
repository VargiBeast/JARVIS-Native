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

    public func activeTask(id: UUID) -> IntelligenceTaskState? { activeTasks[id] }

    public func cancel(taskID: UUID) async {
        guard var task = activeTasks[taskID], !task.status.isTerminal else { return }
        if let plan = task.plan {
            task.plan = await planning.cancel(plan)
        }
        task.stage = .cancelled
        task.status = .cancelled
        task.report = "Task cancelled before completion."
        activeTasks[taskID] = task
    }

    /// Run the cognitive pipeline up to plan selection (and optional simulated observation).
    /// Physical computer actions are not executed here — callers must supply observations.
    public func run(
        goalStatement: String,
        simulatedObservation: ObservationRecord? = nil
    ) async throws -> IntelligenceTaskState {
        let goal = await planning.understandGoal(goalStatement)
        var task = IntelligenceTaskState(goal: goal, stage: .understandingContext, status: .running)
        activeTasks[task.id] = task

        task.stage = .updatingWorldModel
        let snapshot = await worldModel.snapshot(label: "pre-task")
        _ = await imagination.constructScene(from: snapshot)

        task.stage = .imagining
        let primary = await imagination.simulate(action: goal.statement, baseSnapshot: snapshot)
        let alternativeAction = "Request clarification before acting: \(goal.statement)"
        let alternative = await imagination.simulate(action: alternativeAction, baseSnapshot: snapshot)

        task.stage = .planning
        let primaryPlan = await planning.decompose(goal)
        var altGoal = goal
        altGoal.statement = alternativeAction
        let altPlan = await planning.decompose(altGoal)

        let candidates = [
            StrategyCandidate(
                title: "Direct approach",
                summary: goal.statement,
                plan: primaryPlan,
                estimatedComplexity: Double(primaryPlan.steps.count) / 10.0,
                reversibility: primaryPlan.steps.allSatisfy(\.
isReversible) ? 0.8 : 0.3,
                risk: primaryPlan.steps.contains(where: \.
requiresConfirmation) ? 0.6 : 0.3,
                uncertainty: goal.missingInformation.isEmpty ? 0.25 : 0.55,
                requiresPrivilegedActions: primaryPlan.steps.contains(where: \.
requiresConfirmation)
            ),
            StrategyCandidate(
                title: "Clarify first",
                summary: alternativeAction,
                plan: altPlan,
                estimatedComplexity: 0.3,
                reversibility: 1.0,
                risk: 0.1,
                uncertainty: 0.2,
                requiresPrivilegedActions: false
            )
        ]

        task.stage = .evaluatingStrategies
        let ranking = strategy.rank(candidates: candidates, goal: goal)
        let selected = candidates.first { $0.id == ranking.selectedStrategyID } ?? candidates[0]
        task.selectedStrategyID = selected.id
        task.plan = selected.plan

        if selected.plan.steps.contains(where: \.
requiresConfirmation) {
            task.stage = .awaitingConfirmation
            task.report = "Plan requires user confirmation before consequential actions."
            task.status = .planned
            activeTasks[task.id] = task
            return task
        }

        task.stage = .executing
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
