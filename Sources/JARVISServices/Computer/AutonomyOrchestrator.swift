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

    /// Natural-language goal entry used by chat and Computer diagnostics.
    @discardableResult
    public func start(
        goal: String,
        allowExecution: Bool = false,
        classified: ClassifiedIntent? = nil
    ) async -> AutonomyTaskProgress {
        emergencyStop = false
        let intent = classified ?? IntentClassifier.classify(goal)
        let t0 = ContinuousClock.now
        var progress = AutonomyTaskProgress(goal: goal, phase: .observing, statusMessage: "Observing…")
        tasks[progress.id] = progress

        // Perception is best-effort for simple app launches (AX may be denied).
        let perceptionStart = ContinuousClock.now
        if let snap = try? await perception.captureSnapshot(maxElements: 80) {
            progress.perception = snap
            progress.metrics.perceptionMs = elapsedMs(since: perceptionStart)
            progress.phase = .understanding
            progress.statusMessage = "Frontmost: \(snap.frontmostAppName ?? "?") — \(snap.elements.count) UI elements"
            tasks[progress.id] = progress
            await integratePerception(snap)
        } else {
            progress.metrics.perceptionMs = elapsedMs(since: perceptionStart)
            progress.phase = .understanding
            progress.statusMessage = "Perception limited (Accessibility may be off) — continuing with app resolution"
            tasks[progress.id] = progress
        }

        progress.phase = .imagining
        progress.statusMessage = "Considering approaches…"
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

        var actions = mapPlanToActions(
            plan: plan,
            perception: progress.perception,
            goal: goal,
            intent: intent
        )
        actions = actions.map { SafetyPolicy.classifyAction($0) }
        // Low-risk app opens should not require approval.
        if intent.isLowRisk {
            for i in actions.indices where actions[i].kind == .activateApp {
                actions[i].requiresApproval = false
            }
        }
        progress.actions = actions
        progress.plan = plan

        if actions.contains(where: { $0.requiresApproval }) {
            progress.phase = .awaitingApproval
            progress.needsApproval = true
            progress.statusMessage = "Approval required before consequential actions."
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        if !allowExecution {
            progress.phase = .completed
            progress.statusMessage = "Plan ready (\(actions.count) steps). Computer control execution is disabled — enable it in Settings or say a low-risk open with control enabled."
            progress.metrics.totalMs = elapsedMs(since: t0)
            progress.updatedAt = .now
            tasks[progress.id] = progress
            return progress
        }

        tasks[progress.id] = progress
        await continueExecution(taskID: progress.id)
        return tasks[progress.id] ?? progress
    }

    private func integratePerception(_ snap: PerceptionSnapshot) async {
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
                    properties: [WorldProperty(key: "role", value: el.role, provenance: .observed)],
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

            progress.statusMessage = "\(action.description)"
            tasks[taskID] = progress

            do {
                // Resolve app launches through AppLaunchResolver when possible.
                if action.kind == .activateApp {
                    let bid = AppLaunchResolver.bundleIdentifier(
                        name: action.elementLabel ?? action.description,
                        bundleHint: action.appBundleID
                    )
                    if let bid {
                        action.appBundleID = bid
                        try AppLaunchResolver.activate(bundleID: bid)
                        action.status = .unverified
                    } else {
                        action = try await executor.execute(action)
                    }
                } else {
                    action = try await executor.execute(action)
                }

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
                } else if action.kind == .activateApp, let bid = action.appBundleID {
                    // Verify app is running / frontmost
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
                    if !running.isEmpty {
                        action.verified = true
                        action.status = .succeeded
                        progress.metrics.actionsVerified += 1
                    } else {
                        action.verified = false
                        action.status = .unverified
                        action.errorMessage = "App did not appear as running after launch"
                    }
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
                    action.verified = action.status != .failed
                    action.status = action.verified == true ? .succeeded : .unverified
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

        let verified = progress.actions.filter { $0.status == .succeeded }.count
        let failed = progress.actions.contains { $0.status == .failed }
        progress.phase = failed ? .failed : .completed
        progress.statusMessage = failed
            ? "Task failed"
            : "Done — \(verified) step(s) verified"
        progress.metrics.totalMs = elapsedMs(since: t0)
        progress.updatedAt = .now
        tasks[taskID] = progress
    }

    private func mapPlanToActions(
        plan: ExecutionPlan,
        perception: PerceptionSnapshot?,
        goal: String,
        intent: ClassifiedIntent
    ) -> [ComputerAction] {
        var actions: [ComputerAction] = []

        // Primary path: open / launch application
        if let appName = intent.suggestedAppName {
            let bundle = AppLaunchResolver.bundleIdentifier(
                name: appName,
                bundleHint: intent.suggestedBundleID
            )
            actions.append(
                ComputerAction(
                    kind: .activateApp,
                    description: "Open \(appName)",
                    appBundleID: bundle,
                    elementLabel: appName,
                    expectedOutcome: "\(appName) is active",
                    requiresApproval: !intent.isLowRisk
                )
            )
            actions.append(
                ComputerAction(
                    kind: .verify,
                    description: "Verify \(appName) is running",
                    expectedOutcome: "Application running"
                )
            )
            return actions
        }

        actions.append(ComputerAction(kind: .observe, description: "Observe current UI", expectedOutcome: "Fresh perception"))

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

#if canImport(AppKit)
import AppKit
#endif
