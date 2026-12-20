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
    public var candidateStrategyIDs: [UUID]
    public var lastComparison: PredictionComparison?
    public var lastRecovery: RecoveryDecision?
    public var lastSimulationLikelihood: Double?
    public var status: TaskLifecycleState
    public var report: String
    public var retryCount: Int

    public init(
        id: UUID = UUID(),
        goal: GoalSpecification,
        stage: IntelligenceStage = .receivedGoal,
        plan: ExecutionPlan? = nil,
        selectedStrategyID: UUID? = nil,
        candidateStrategyIDs: [UUID] = [],
        lastComparison: PredictionComparison? = nil,
        lastRecovery: RecoveryDecision? = nil,
        lastSimulationLikelihood: Double? = nil,
        status: TaskLifecycleState = .planned,
        report: String = "",
        retryCount: Int = 0
    ) {
        self.id = id
        self.goal = goal
        self.stage = stage
        self.plan = plan
        self.selectedStrategyID = selectedStrategyID
        self.candidateStrategyIDs = candidateStrategyIDs
        self.lastComparison = lastComparison
        self.lastRecovery = lastRecovery
        self.lastSimulationLikelihood = lastSimulationLikelihood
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

    public var sharedWorldModel: InMemoryWorldModel { worldModel }

    public func taskState(id: UUID) -> IntelligenceTaskState? {
        activeTasks[id]
    }

    /// Alias used by tests and callers.
    public func activeTask(id: UUID) -> IntelligenceTaskState? {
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

    /// Full deterministic pipeline. Optional observation stands in for Live View feedback.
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

        task.stage = .imagining
        let simulation = await imagination.simulate(
            action: goal.statement,
            baseSnapshot: snapshot
        )
        task.lastSimulationLikelihood = simulation.successLikelihood
        // Hypothetical snapshot is intentionally NOT written to the real world model.

        task.stage = .planning
        let primaryPlan = await planning.decompose(goal)
        let candidates = buildCandidates(
            goal: goal,
            primaryPlan: primaryPlan,
            simulation: simulation,
            snapshot: snapshot
        )
        task.candidateStrategyIDs = candidates.map(\.id)

        task.stage = .evaluatingStrategies
        let ranking = await strategy.rank(
            candidates: candidates,
            goal: goal,
            simulationLikelihood: simulation.successLikelihood
        )
        let selected = candidates.first { $0.id == ranking.selectedStrategyID } ?? candidates[0]
        task.selectedStrategyID = selected.id
        task.plan = selected.plan

        if selected.plan.steps.contains(where: { $0.requiresConfirmation }) {
            task.stage = .awaitingConfirmation
            task.report = "Plan requires user confirmation before consequential actions. Imagination likelihood \(String(format: \"%.2f\", simulation.successLikelihood))."
            task.status = .planned
            activeTasks[task.id] = task
            return task
        }

        task.stage = .executing
        task.status = .running

        if let observation = simulatedObservation {
            task.stage = .observing
            try await worldModel.integrateObservation(observation)

            let expectedEffects = buildExpectedEffects(
                goal: goal,
                simulation: simulation,
                plan: selected.plan
            )
            let prediction = ActionPrediction(
                stepID: selected.plan.steps.first(where: { $0.kind == .act })?.id ?? UUID(),
                expectedEffects: expectedEffects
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
            } else if decision.shouldRetry {
                task.retryCount += 1
                task.stage = .recovering
                task.status = .planned
                task.report = "Retry allowed (\(task.retryCount)/\(decision.maxRetries)): \(decision.reason)"
            } else if decision.shouldReplan {
                task.stage = .recovering
                task.plan = await planning.replan(from: selected.plan, reason: decision.reason)
                task.status = .planned
                task.report = "Replanned after discrepancy: \(decision.reason)"
            } else if decision.requireUserConfirmation {
                task.stage = .awaitingConfirmation
                task.status = .planned
                task.report = "User confirmation required: \(decision.reason)"
            } else {
                task.stage = .failed
                task.status = .failed
                task.report = "Unable to verify success: \(decision.reason)"
            }
        } else {
            task.stage = .completed
            task.status = .unverified
            task.report = "Plan prepared using \(candidates.count) strategies (selected '\(selected.title)'). No observation supplied — success is not claimed."
        }

        activeTasks[task.id] = task
        return task
    }

    /// Build multiple distinct strategies so ranking is meaningful.
    private func buildCandidates(
        goal: GoalSpecification,
        primaryPlan: ExecutionPlan,
        simulation: SimulationOutcome,
        snapshot: WorldSnapshot
    ) -> [StrategyCandidate] {
        var candidates: [StrategyCandidate] = []

        // 1. Primary direct plan
        candidates.append(
            StrategyCandidate(
                title: "Direct",
                summary: "Direct decomposition of user goal",
                plan: primaryPlan,
                estimatedComplexity: min(1.0, Double(primaryPlan.steps.count) / 8.0),
                reversibility: primaryPlan.steps.allSatisfy(\.isReversible) ? 0.9 : 0.4,
                risk: primaryPlan.steps.contains(where: { !$0.isReversible }) ? 0.55 : 0.25,
                uncertainty: goal.missingInformation.isEmpty ? 0.25 : 0.55,
                requiresPrivilegedActions: primaryPlan.steps.contains(where: { $0.requiresConfirmation })
            )
        )

        // 2. Observe-first cautious plan
        var cautiousSteps: [PlanStep] = [
            PlanStep(
                kind: .observe,
                title: "Re-observe environment",
                detail: "Refresh world model before acting (imagination risk notes considered)",
                expectedOutcome: "Fresh observed snapshot"
            )
        ]
        for step in primaryPlan.steps where step.kind != .observe {
            var s = step
            s.dependsOn = [cautiousSteps[0].id]
            if s.kind == .act {
                s.requiresConfirmation = s.requiresConfirmation || simulation.successLikelihood < 0.4
            }
            cautiousSteps.append(s)
        }
        let cautiousPlan = ExecutionPlan(
            goalID: goal.id,
            title: "Observe-first: \(goal.statement)",
            steps: cautiousSteps,
            status: .planned
        )
        candidates.append(
            StrategyCandidate(
                title: "Observe-first",
                summary: "Reduce uncertainty by observing before acting",
                plan: cautiousPlan,
                estimatedComplexity: min(1.0, Double(cautiousSteps.count) / 8.0 + 0.1),
                reversibility: 0.85,
                risk: 0.15,
                uncertainty: max(0.1, (goal.missingInformation.isEmpty ? 0.2 : 0.4) - 0.1),
                requiresPrivilegedActions: cautiousPlan.steps.contains(where: { $0.requiresConfirmation })
            )
        )

        // 3. Minimal / low-impact alternative when goal looks destructive or simulation is weak
        let lower = goal.statement.lowercased()
        if lower.contains("delete") || lower.contains("remove") || simulation.successLikelihood < 0.45 {
            let minimal = ExecutionPlan(
                goalID: goal.id,
                title: "Minimal safe path",
                steps: [
                    PlanStep(
                        kind: .observe,
                        title: "Confirm target still present",
                        detail: "Imagination reported risks: \(simulation.riskNotes.prefix(2).joined(separator: "; "))",
                        expectedOutcome: "Target confirmed or abort"
                    ),
                    PlanStep(
                        kind: .waitForUser,
                        title: "Confirm consequential action",
                        detail: goal.statement,
                        expectedOutcome: "User approval",
                        requiresConfirmation: true
                    ),
                    PlanStep(
                        kind: .act,
                        title: "Execute only after confirmation",
                        detail: goal.statement,
                        expectedOutcome: goal.desiredOutcome,
                        requiresConfirmation: true,
                        isReversible: !(lower.contains("delete") || lower.contains("remove"))
                    ),
                    PlanStep(
                        kind: .verify,
                        title: "Verify outcome",
                        detail: "Compare observation to expected effects",
                        expectedOutcome: "Verified or recovery"
                    )
                ],
                status: .planned
            )
            candidates.append(
                StrategyCandidate(
                    title: "Confirmation-gated",
                    summary: "Require explicit confirmation for high-risk or low-confidence goals",
                    plan: minimal,
                    estimatedComplexity: 0.45,
                    reversibility: 0.7,
                    risk: 0.2,
                    uncertainty: 0.25,
                    requiresPrivilegedActions: true
                )
            )
        }

        // Annotate primary plan with alternative IDs for traceability
        if var annotated = candidates.first {
            var plan = annotated.plan
            plan.alternativeStrategyIDs = candidates.dropFirst().map(\.id)
            annotated.plan = plan
            candidates[0] = annotated
        }

        return candidates
    }

    private func buildExpectedEffects(
        goal: GoalSpecification,
        simulation: SimulationOutcome,
        plan: ExecutionPlan
    ) -> [PredictedEffect] {
        var effects: [PredictedEffect] = [
            PredictedEffect(description: goal.desiredOutcome, confidence: simulation.successLikelihood)
        ]
        for change in simulation.transition.expectedChanges.prefix(2) {
            effects.append(PredictedEffect(description: change, confidence: max(0.3, simulation.successLikelihood - 0.1)))
        }
        if let act = plan.steps.first(where: { $0.kind == .act }), !act.expectedOutcome.isEmpty {
            effects.append(PredictedEffect(description: act.expectedOutcome, confidence: 0.55))
        }
        return effects
    }
}
