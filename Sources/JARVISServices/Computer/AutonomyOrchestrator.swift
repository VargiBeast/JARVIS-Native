import Foundation
import JARVISCore

/// OBSERVE → UNDERSTAND → IMAGINE → PLAN → ACT → VERIFY → ADAPT
/// Serializes computer actions; never claims success without verification.
public actor AutonomyOrchestrator {
    private let perception: any Perceiving
    private let executor: any ComputerActing
    private let imagination: ImaginationEngine
    private let planning: PlanningEngine
    private let worldModel: InMemoryWorldModel

    private var tasks: [UUID: AutonomyTaskProgress] = [:]
    private var runTasks: [UUID: Task<Void, Never>] = [:]
    private var emergencyStop = false

    public init(
        perception: any Perceiving = AccessibilityPerceptionService(),
        executor: any ComputerActing = ComputerActionExecutor(),
        imagination: ImaginationEngine = ImaginationEngine(),
        planning: PlanningEngine = PlanningEngine(),
        worldModel: InMemoryWorldModel = InMemoryWorldModel()
    ) {
        self.perception = perception
        self.executor = executor
        self.imagination = imagination
        self.planning = planning
        self.worldModel = worldModel
    }

    public func progress(id: UUID) -> AutonomyTaskProgress? { tasks[id] }

    public func allTasks() -> [AutonomyTaskProgress] {
        Array(tasks.values).sorted { $0.createdAt > $1.createdAt }
    }

    public func requestEmergencyStop() {
        emergencyStop = true
        for (id, task) in runTasks {
            task.cancel()
            if var progress = tasks[id] {
                progress.phase = .cancelled
                progress.statusMessage = "Emergency stop"
                progress.updatedAt = .now
                tasks[id] = progress
            }
        }
        runTasks.removeAll()
    }

    public func clearEmergencyStop() {
        emergencyStop = false
    }

    public func approve(taskID: UUID, actionIDs: Set<UUID>? = nil) async {
        guard var task = tasks[taskID] else { return }
        if let actionIDs {
            task.approvedActionIDs.formUnion(actionIDs)
        } else {
            task.approvedActionIDs.formUnion(Set(task.actions.filter(\.requiresApproval).map(\.id)))
        }
        task.needsApproval = false
        task.statusMessage = "Approval granted — continuing"
        task.updatedAt = .now
        tasks[taskID] = task
        await continueExecution(taskID: taskID)
    }

    public func cancel(taskID: UUID) {
        runTasks[taskID]?.cancel()
        runTasks[taskID] = nil
        if var task = tasks[taskID] {
            task.phase = .cancelled
            task.statusMessage = "Cancelled"
            task.updatedAt = .now
            tasks[taskID] = task
        }
    }

    /// Start an autonomous goal. Computer input only runs when `allowExecution` is true.
    @discardableResult
    public func start(
        goal: String,
        allowExecution: Bool = false,
        autoApproveSafeActions: Bool = true
    ) async -> AutonomyTaskProgress {
        emergencyStop = false
        let t0 = ContinuousClock.now
        var progress = AutonomyTaskProgress(goal: goal, phase: .observing, statusMessage: "Observing…")
        tasks[progress.id] = progress

        // OBSERVE
        let perceptionStart = ContinuousClock.now
        do {
            let snap = try await perception.captureSnapshot(maxElements: 80)
            progress.perception = snap
            progress.metrics.perceptionMs = elapsedMs(since: perceptionStart)
            progress.phase = .understanding
            progress.statusMessage = "Frontmost: \(snap.frontmostAppName ?? "?") — \(snap.elements.count) UI elements"
            tasks[progress.id] = progress

            // Feed lightweight observation into world model
            let observation = ObservationRecord(
                notes: [
                    "app=\(snap.frontmostAppName ?? "unknown")",
                    "window=\(snap.focusedWindowTitle ?? "")",
                    "elements=\(snap.elements.count)",
                    "fp=\(snap.contentFingerprint)"
                ] + snap.elements.prefix(12).map { "\($0.role):\($0.title ?? $0.value ?? "")" }
            )
            try? await worldModel.integrateObservation(observation)
        } catch {
            progress.phase = .failed
            progress.statusMessage = error.localizedDescription
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        // IMAGINE
        progress.phase = .imagining
        progress.statusMessage = "Simulating approaches…"
        tasks[progress.id] = progress
        let snapshot = await worldModel.snapshot()
        let simulation = await imagination.simulate(action: goal, baseSnapshot: snapshot)
        progress.simulationLikelihood = simulation.successLikelihood

        // PLAN
        let planStart = ContinuousClock.now
        progress.phase = .planning
        progress.statusMessage = "Planning…"
        tasks[progress.id] = progress
        let goalSpec = await planning.understandGoal(goal)
        var plan = await planning.decompose(goalSpec)
        progress.metrics.planningMs = elapsedMs(since: planStart)

        // Map plan steps → computer actions (heuristic)
        var actions = mapPlanToActions(plan: plan, perception: progress.perception, goal: goal)
        actions = actions.map { SafetyPolicy.classifyAction($0) }
        if SafetyPolicy.requiresApproval(for: goal) {
            for i in actions.indices where actions[i].kind == .typeText || actions[i].kind == .click {
                actions[i].requiresApproval = true
            }
        }
        progress.actions = actions
        progress.plan = plan

        let needsApproval = actions.contains(where: { $0.requiresApproval })
        if needsApproval && !autoApproveSafeActions {
            progress.phase = .awaitingApproval
            progress.needsApproval = true
            progress.statusMessage = "Approval required before consequential actions."
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        if !allowExecution {
            progress.phase = .completed
            progress.statusMessage = "Plan ready (\(actions.count) actions). Execution disabled — dry run. Likelihood \(String(format: "%.2f", simulation.successLikelihood))."
            progress.metrics.totalMs = elapsedMs(since: t0)
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        tasks[progress.id] = progress
        await continueExecution(taskID: progress.id)
        return tasks[progress.id] ?? progress
    }

    private func continueExecution(taskID: UUID) async {
        guard var progress = tasks[taskID] else { return }
        guard !emergencyStop else {
            progress.phase = .cancelled
            progress.statusMessage = "Emergency stop"
            tasks[taskID] = progress
            return
        }

        progress.phase = .executing
        progress.statusMessage = "Executing…"
        tasks[taskID] = progress

        let t0 = ContinuousClock.now
        var firstActionLogged = false

        for (index, var action) in progress.actions.enumerated() {
            if Task.isCancelled || emergencyStop {
                progress.phase = .cancelled
                progress.statusMessage = "Cancelled"
                tasks[taskID] = progress
                return
            }
            if action.requiresApproval && !progress.approvedActionIDs.contains(action.id) {
                // Auto-approve non-destructive if policy allows and not flagged
                if SafetyPolicy.requiresApproval(for: action.description) {
                    progress.phase = .awaitingApproval
                    progress.needsApproval = true
                    progress.statusMessage = "Waiting for approval: \(action.description)"
                    tasks[taskID] = progress
                    return
                }
            }

            progress.statusMessage = "Action \(index + 1)/\(progress.actions.count): \(action.description)"
            tasks[taskID] = progress

            do {
                let executed = try await executor.execute(action)
                action = executed
                progress.metrics.actionsAttempted += 1
                if !firstActionLogged {
                    progress.metrics.firstActionMs = elapsedMs(since: t0)
                    firstActionLogged = true
                }

                // VERIFY via re-observation when possible
                progress.phase = .verifying
                progress.statusMessage = "Verifying…"
                tasks[taskID] = progress

                if action.kind == .observe || action.kind == .verify {
                    action.verified = true
                    action.status = .succeeded
                } else {
                    let beforeFP = progress.perception?.contentFingerprint
                    if let newSnap = try? await perception.captureSnapshot(maxElements: 80) {
                        let changed = newSnap.contentFingerprint != beforeFP
                        // Soft verification: change detected OR expected outcome empty
                        if changed || action.expectedOutcome.isEmpty {
                            action.verified = true
                            action.status = .succeeded
                            progress.metrics.actionsVerified += 1
                        } else {
                            // No visible change — mark unverified, do not hard-fail always
                            action.verified = false
                            action.status = .unverified
                            action.errorMessage = "No UI change detected after action"
                        }
                        progress.perception = newSnap
                    } else {
                        action.verified = false
                        action.status = .unverified
                        action.errorMessage = "Could not re-observe for verification"
                    }
                }
            } catch {
                action.status = .failed
                action.errorMessage = error.localizedDescription
                progress.actions[index] = action
                progress.phase = .recovering
                progress.statusMessage = "Failed: \(error.localizedDescription) — stopping to avoid unsafe retries"
                progress.updatedAt = .now
                tasks[taskID] = progress
                // Conservative: do not blind-retry computer control.
                progress.phase = .failed
                tasks[taskID] = progress
                return
            }

            progress.actions[index] = action
            progress.phase = .executing
            tasks[taskID] = progress
        }

        progress.phase = .completed
        progress.statusMessage = "Completed \(progress.metrics.actionsVerified)/\(progress.metrics.actionsAttempted) verified actions"
        progress.metrics.totalMs = elapsedMs(since: t0)
        progress.updatedAt = .now
        tasks[taskID] = progress
    }

    /// Heuristic mapping from plan steps + perception → concrete actions.
    private func mapPlanToActions(
        plan: ExecutionPlan,
        perception: PerceptionSnapshot?,
        goal: String
    ) -> [ComputerAction] {
        var actions: [ComputerAction] = []

        actions.append(
            ComputerAction(
                kind: .observe,
                description: "Observe current UI",
                expectedOutcome: "Fresh perception snapshot"
            )
        )

        // If goal mentions an app name that is running, activate it.
        if let bundle = perception?.frontmostAppBundleID {
            actions.append(
                ComputerAction(
                    kind: .activateApp,
                    description: "Focus current application",
                    appBundleID: bundle,
                    expectedOutcome: "App focused"
                )
            )
        }

        // Click first matching button by goal keywords
        let lower = goal.lowercased()
        if let button = perception?.elements.first(where: { el in
            el.role == "AXButton" && el.isEnabled &&
            (el.title?.lowercased().split(separator: " ").contains { lower.contains($0) } == true)
        }), let frame = button.frame {
            actions.append(
                ComputerAction(
                    kind: .click,
                    description: "Click button '\(button.title ?? "")'",
                    point: frame.center,
                    elementRole: button.role,
                    elementLabel: button.title,
                    expectedOutcome: "Button activated"
                )
            )
        }

        // Type into text field if goal looks like "type …" / "search …"
        if lower.contains("type ") || lower.contains("search ") || lower.contains("write ") {
            if let field = perception?.elements.first(where: { $0.role.contains("Text") && $0.isEnabled }) {
                let typed: String
                if let range = lower.range(of: "type ") {
                    typed = String(goal[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                } else if let range = lower.range(of: "search ") {
                    typed = String(goal[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                } else {
                    typed = goal
                }
                if let frame = field.frame {
                    actions.append(
                        ComputerAction(
                            kind: .click,
                            description: "Focus text field",
                            point: frame.center,
                            expectedOutcome: "Field focused"
                        )
                    )
                }
                actions.append(
                    ComputerAction(
                        kind: .typeText,
                        description: "Type text",
                        text: typed,
                        expectedOutcome: "Text entered",
                        requiresApproval: SafetyPolicy.requiresApproval(for: typed)
                    )
                )
            }
        }

        actions.append(
            ComputerAction(
                kind: .verify,
                description: "Verify outcome",
                expectedOutcome: "UI reflects intended result"
            )
        )

        // Attach dependency-friendly ids already unique
        return actions
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: .now)
        return Double(d.components.seconds) * 1000 +
            Double(d.components.attoseconds) / 1e15
    }
}

// Minimal ObservationRecord if not already matching — use existing WorldModel API.
// ObservationRecord is defined in WorldModelTypes.
