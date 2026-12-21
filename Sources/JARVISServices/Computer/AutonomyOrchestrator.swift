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
        for (id, var progress) in tasks where progress.phase == .executing || progress.phase == .verifying {
            progress.phase = .cancelled
            progress.statusMessage = "Emergency stop"
            progress.updatedAt = .now
            tasks[id] = progress
        }
    }

    public func clearEmergencyStop() { emergencyStop = false }

    public func approve(taskID: UUID, actionIDs: [UUID]? = nil) async {
        guard var task = tasks[taskID] else { return }
        if let actionIDs {
            task.approvedActionIDs.formUnion(actionIDs)
        } else {
            task.approvedActionIDs.formUnion(task.actions.filter(\.requiresApproval).map(\.id))
        }
        task.needsApproval = false
        task.statusMessage = "Approval granted — continuing"
        task.updatedAt = .now
        tasks[taskID] = task
        await continueExecution(taskID: taskID)
    }

    public func cancel(taskID: UUID) {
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
        allowExecution: Bool = false
    ) async -> AutonomyTaskProgress {
        emergencyStop = false
        let t0 = ContinuousClock.now
        var progress = AutonomyTaskProgress(goal: goal, phase: .observing, statusMessage: "Observing…")
        tasks[progress.id] = progress

        let perceptionStart = ContinuousClock.now
        do {
            let snap = try await perception.captureSnapshot(maxElements: 80)
            progress.perception = snap
            progress.metrics.perceptionMs = elapsedMs(since: perceptionStart)
            progress.phase = .understanding
            progress.statusMessage = "Frontmost: \(snap.frontmostAppName ?? "?") — \(snap.elements.count) UI elements"
            tasks[progress.id] = progress

            var entities: [WorldEntity] = []
            if let name = snap.frontmostAppName {
                entities.append(WorldEntity(type: .application, name: name, provenance: .observed, confidence: 0.9))
            }
            if let title = snap.focusedWindowTitle {
                entities.append(WorldEntity(type: .window, name: title, provenance: .observed, confidence: 0.85))
            }
            for el in snap.elements.prefix(20) {
                let type: WorldEntityType
                switch el.role {
                case "AXButton": type = .button
                case "AXTextField", "AXTextArea": type = .textField
                default: type = .uiElement
                }
                entities.append(
                    WorldEntity(
                        type: type,
                        name: el.title ?? el.value ?? el.role,
                        properties: [
                            WorldProperty(key: "role", value: el.role, provenance: .observed)
                        ],
                        provenance: .observed,
                        confidence: 0.7
                    )
                )
            }
            let observation = ObservationRecord(
                stepID: UUID(),
                notes: snap.notes + ["fp=\(snap.contentFingerprint)"],
                observedEntityIDs: entities.map(\.id),
                snapshot: WorldSnapshot(
                    environments: [WorldEnvironment(kind: .macDesktop, name: "macOS Desktop")],
                    entities: entities,
                    label: "perception"
                )
            )
            try? await worldModel.integrateObservation(observation)
        } catch {
            progress.phase = .failed
            progress.statusMessage = error.localizedDescription
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        progress.phase = .imagining
        progress.statusMessage = "Simulating approaches…"
        tasks[progress.id] = progress
        let snapshot = await worldModel.snapshot()
        let simulation = await imagination.simulate(action: goal, baseSnapshot: snapshot)
        progress.simulationLikelihood = simulation.successLikelihood

        let planStart = ContinuousClock.now
        progress.phase = .planning
        progress.statusMessage = "Planning…"
        tasks[progress.id] = progress
        let goalSpec = await planning.understandGoal(goal)
        let plan = await planning.decompose(goalSpec)
        progress.metrics.planningMs = elapsedMs(since: planStart)

        var actions = mapPlanToActions(plan: plan, perception: progress.perception, goal: goal)
        actions = actions.map { SafetyPolicy.classifyAction($0) }
        progress.actions = actions
        progress.plan = plan

        if actions.contains(where: \.requiresApproval) {
            progress.phase = .awaitingApproval
            progress.needsApproval = true
            progress.statusMessage = "Approval required before consequential actions."
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        if !allowExecution {
            progress.phase = .completed
            progress.statusMessage = "Plan ready (\(actions.count) actions). Dry-run only — execution not enabled. Likelihood \(String(format: "%.2f", simulation.successLikelihood))."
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
        if emergencyStop {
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
            if emergencyStop {
                progress.phase = .cancelled
                progress.statusMessage = "Emergency stop"
                tasks[taskID] = progress
                return
            }
            if action.requiresApproval && !progress.approvedActionIDs.contains(action.id) {
                progress.phase = .awaitingApproval
                progress.needsApproval = true
                progress.statusMessage = "Waiting for approval: \(action.description)"
                tasks[taskID] = progress
                return
            }

            progress.statusMessage = "Action \(index + 1)/\(progress.actions.count): \(action.description)"
            tasks[taskID] = progress

            do {
                action = try await executor.execute(action)
                progress.metrics.actionsAttempted += 1
                if !firstActionLogged {
                    progress.metrics.firstActionMs = elapsedMs(since: t0)
                    firstActionLogged = true
                }

                progress.phase = .verifying
                if action.kind == .observe || action.kind == .verify {
                    action.verified = true
                    action.status = .succeeded
                    progress.metrics.actionsVerified += 1
                } else if let newSnap = try? await perception.captureSnapshot(maxElements: 80) {
                    let changed = newSnap.contentFingerprint != progress.perception?.contentFingerprint
                    action.verified = changed
                    action.status = changed ? .succeeded : .unverified
                    if !changed {
                        action.errorMessage = "No UI change detected after action"
                    } else {
                        progress.metrics.actionsVerified += 1
                    }
                    progress.perception = newSnap
                } else {
                    action.verified = false
                    action.status = .unverified
                    action.errorMessage = "Could not re-observe for verification"
                }
            } catch {
                action.status = .failed
                action.errorMessage = error.localizedDescription
                progress.actions[index] = action
                progress.phase = .failed
                progress.statusMessage = "Failed: \(error.localizedDescription)"
                progress.updatedAt = .now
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

    private func mapPlanToActions(
        plan: ExecutionPlan,
        perception: PerceptionSnapshot?,
        goal: String
    ) -> [ComputerAction] {
        var actions: [ComputerAction] = []
        actions.append(ComputerAction(kind: .observe, description: "Observe current UI", expectedOutcome: "Fresh perception"))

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

        let lower = goal.lowercased()
        if let button = perception?.elements.first(where: { el in
            el.role == "AXButton" && el.isEnabled &&
            (el.title.map { lower.contains($0.lowercased()) } ?? false)
        }), let frame = button.frame {
            actions.append(
                ComputerAction(
                    kind: .click,
                    description: "Click '\(button.title ?? "button")'",
                    point: frame.center,
                    elementRole: button.role,
                    elementLabel: button.title,
                    expectedOutcome: "Button activated"
                )
            )
        }

        if lower.contains("type ") || lower.contains("search ") {
            let typed: String
            if let r = lower.range(of: "type ") {
                typed = String(goal[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else if let r = lower.range(of: "search ") {
                typed = String(goal[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else {
                typed = goal
            }
            if let field = perception?.elements.first(where: { $0.role.contains("Text") && $0.isEnabled }),
               let frame = field.frame {
                actions.append(
                    ComputerAction(kind: .click, description: "Focus text field", point: frame.center, expectedOutcome: "Field focused")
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

        actions.append(ComputerAction(kind: .verify, description: "Verify outcome", expectedOutcome: "UI reflects result"))
        return actions
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: .now)
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }
}
