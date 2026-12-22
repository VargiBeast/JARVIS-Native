import AppKit
import Foundation
import JARVISCore

struct AuthorizedDesktopAction: Sendable {
    let action: ComputerAction
    fileprivate init(_ action: ComputerAction) { self.action = action }
}

/// OBSERVE → UNDERSTAND → IMAGINE → PLAN → ACT → VERIFY → ADAPT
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
            var properties = [WorldProperty(key: "role", value: el.role, provenance: .observed)]
            if let rect = el.frame {
                properties.append(WorldProperty(key: "bounds", value: "\(rect.x),\(rect.y),\(rect.width),\(rect.height)", provenance: .observed))
            }
            entities.append(WorldEntity(
                type: type,
                name: el.title ?? el.role,
                properties: properties,
                provenance: .observed,
                confidence: 0.7
            ))
        }
        try? await worldModel.replaceDesktopEntities(entities, source: "accessibility")
        await worldModel.recordHistorySnapshot(label: "accessibility")
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: .now)
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }
    private var pending: (id: UUID, prediction: DesktopPrediction, deadline: ContinuousClock.Instant)?
    private var activeID: UUID?

    public func requestEmergencyStop() {
        emergencyStop = true
        if let activeID { cancel(taskID: activeID) }
    }

    public func clearEmergencyStop() { emergencyStop = false }

    public func cancel(taskID: UUID) {
        guard activeID == taskID, var task = tasks[taskID] else { return }
        _ = finish(&task, .cancelled, "Stopped. No further actions will be attempted.")
    }

    private func finish(_ task: inout AutonomyTaskProgress, _ phase: AutonomyPhase,
                        _ message: String) -> AutonomyTaskProgress {
        task.phase = phase
        if var plan = task.plan {
            if phase == .cancelled { plan.status = .cancelled }
            if phase == .failed && task.metrics.actionsAttempted == 0 { plan.status = .failed }
            if phase == .completed && task.metrics.actionsVerified > 0 { plan.status = .completed }
            task.plan = plan
        }
        task.statusMessage = message
        task.updatedAt = .now
        task.needsApproval = false
        tasks[task.id] = task
        if activeID == task.id { activeID = nil; pending = nil }
        return task
    }

    private func check(_ id: UUID) throws {
        guard !Task.isCancelled, !emergencyStop, activeID == id else { throw CancellationError() }
    }

    public func approve(taskID: UUID, actionIDs: [UUID]? = nil) async {
        guard let permit = pending, permit.id == taskID, activeID == taskID,
              var task = tasks[taskID], task.phase == .awaitingApproval,
              let action = task.actions.first, actionIDs?.contains(action.id) ?? true else { return }
        pending = nil
        guard ContinuousClock.now < permit.deadline else {
            _ = finish(&task, .failed, "Approval expired. Observe the target again.")
            return
        }
        task.approvedActionIDs.insert(action.id)
        task.needsApproval = false
        _ = await execute(task, prediction: permit.prediction, start: .now)
    }

    @discardableResult
    public func start(goal: String, allowExecution: Bool = false,
                      classified: ClassifiedIntent? = nil) async -> AutonomyTaskProgress {
        // Reclassify the original text at the trust boundary, including model proposals.
        let intent = IntentClassifier.classify(goal)
        let start = ContinuousClock.now
        var task = AutonomyTaskProgress(goal: goal, phase: .observing, statusMessage: "Observing…")
        guard !emergencyStop, !Task.isCancelled else {
            return finish(&task, .cancelled, "Computer control stopped. Reset in Computer.")
        }
        if let activeID { cancel(taskID: activeID) }
        for old in allTasks().dropFirst(29) { tasks[old.id] = nil }
        activeID = task.id
        tasks[task.id] = task
        do {
            let launch = intent.isLowRisk && intent.suggestedBundleID != nil
            let observing = intent.intent == .screenObservation
            let pressing = intent.goalSummary.hasPrefix("click ") || intent.goalSummary.hasPrefix("press ")
            guard launch || observing || pressing else {
                return finish(&task, .failed, "This request needs a tool I cannot safely execute yet. No actions were sent.")
            }
            if launch, perception is AccessibilityPerceptionService {
                // Opening an app requires no inspection of the currently focused window.
                task.perception = PerceptionSnapshot(frontmostAppBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            } else {
                task.perception = try await perception.captureSnapshot(maxElements: 80)
                try check(task.id)
                if let snapshot = task.perception { await integratePerception(snapshot) }
            }
            try check(task.id)
            task.metrics.perceptionMs = elapsedMs(since: start)
            let planStart = ContinuousClock.now
            let prediction: DesktopPrediction
            var action: ComputerAction
            if launch, let bundle = intent.suggestedBundleID, let app = intent.suggestedAppName {
                prediction = .foreground(bundle: bundle)
                action = ComputerAction(kind: .activateApp, description: "Open \(app)", appBundleID: bundle,
                    elementLabel: app, expectedOutcome: "\(app) is frontmost")
            } else if observing {
                prediction = .observation
                action = ComputerAction(kind: .observe, description: "Read Accessibility summary",
                                        expectedOutcome: "Fresh desktop snapshot")
            } else {
                let label = String(intent.goalSummary.dropFirst(6))
                guard let snapshot = task.perception, let target = DesktopPrediction.button(label: label, in: snapshot),
                      case let .disabledButton(bundle, window, title, frame) = target else {
                    return finish(&task, .failed, "No unique enabled button with a known window and frame. Refocus and retry.")
                }
                prediction = target
                action = ComputerAction(kind: .click, description: "Press “\(title)” in \(bundle) · \(window)",
                    point: frame.center, appBundleID: bundle, elementRole: "AXButton", elementLabel: title,
                    expectedOutcome: "The same button becomes disabled", requiresApproval: true)
            }
            action = SafetyPolicy.classifyAction(action)
            task.actions = [action]
            task.phase = .imagining
            tasks[task.id] = task
            let world = await worldModel.snapshot()
            let simulation = await imagination.simulate(action: action.description, baseSnapshot: world,
                                                       targetEntityName: action.elementLabel)
            task.simulationLikelihood = simulation.successLikelihood
            let source = task.perception ?? PerceptionSnapshot()
            let choice = await imagination.evaluateDesktop(prediction, from: source)
            try check(task.id)
            guard choice != .insufficientEvidence else {
                return finish(&task, .failed, "Insufficient evidence for this plan.")
            }
            let spec = await planning.understandGoal(goal)
            task.plan = await planning.desktopPlan(spec, action: action, needsInput: choice == .act)
            try check(task.id)
            task.metrics.planningMs = elapsedMs(since: planStart)
            if launch && choice == .alreadySatisfied && allowExecution {
                task.actions[0].verified = true
                task.actions[0].status = .succeeded
                task.metrics.actionsVerified = 1
                task.metrics.totalMs = elapsedMs(since: start)
                return finish(&task, .completed, "Already frontmost. No input sent.")
            }
            if observing, let snapshot = task.perception {
                task.actions[0].verified = true
                task.actions[0].status = .succeeded
                task.metrics.actionsVerified = 1
                task.metrics.totalMs = elapsedMs(since: start)
                var seen = Set<String>()
                let labels = snapshot.elements.compactMap { element -> String? in
                    let label = (element.title ?? element.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return !label.isEmpty && seen.insert(label).inserted ? String(label.prefix(100)) : nil
                }.prefix(8).joined(separator: ", ")
                let app = snapshot.frontmostAppName ?? "an unidentified app"
                let window = snapshot.focusedWindowTitle.map { " The active window is “\($0)”." } ?? ""
                let description = "You're looking at \(app)."+window+(labels.isEmpty ? "" : "\nVisible accessibility labels include: "+labels+".")
                return finish(&task, .completed, description + "\nThis is an accessibility summary, not a pixel-level screenshot.")
            }
            guard allowExecution else {
                return finish(&task, .completed, "Plan ready. Execution not enabled. \(action.description)")
            }
            if action.requiresApproval {
                task.phase = .awaitingApproval
                task.needsApproval = true
                task.statusMessage = "\(action.description). Approval expires in 30 seconds."
                pending = (task.id, prediction, ContinuousClock.now.advanced(by: .seconds(30)))
                tasks[task.id] = task
                return task
            }
            return await execute(task, prediction: prediction, start: start)
        } catch is CancellationError {
            return finish(&task, .cancelled, "Stopped.")
        } catch {
            return finish(&task, .failed, error.localizedDescription)
        }
    }

    private func execute(_ initial: AutonomyTaskProgress, prediction: DesktopPrediction,
                         start: ContinuousClock.Instant) async -> AutonomyTaskProgress {
        var task = initial
        var action = task.actions[0]
        task.phase = .executing
        tasks[task.id] = task
        do {
            try check(task.id)
            if action.requiresApproval {
                guard task.approvedActionIDs.contains(action.id) else {
                    throw ComputerControlError.needsApproval(action.description)
                }
                let fresh = try await perception.captureSnapshot(maxElements: 80)
                let decision = await imagination.evaluateDesktop(prediction, from: fresh)
                try check(task.id)
                guard decision == .act, let label = action.elementLabel,
                      DesktopPrediction.button(label: label, in: fresh) == prediction else {
                    throw ComputerControlError.verificationFailed("Target changed. Replan and approve the new target.")
                }
            }
            try check(task.id)
            action.status = .running
            task.metrics.actionsAttempted = 1
            task.metrics.firstActionMs = elapsedMs(since: start)
            if let real = executor as? ComputerActionExecutor {
                action = try await real.executeAuthorized(AuthorizedDesktopAction(action))
            } else {
                action = try await executor.execute(action)
            }
            try check(task.id)
            guard action.status != .failed && action.status != .blockedBySafety else {
                throw ComputerControlError.executionFailed(action.errorMessage ?? "Action rejected")
            }
            // Retry observations only. Replaying an input could duplicate a side effect.
            for delay in [100, 250, 500, 900] {
                task.phase = delay == 100 ? .verifying : .recovering
                tasks[task.id] = task
                try await Task.sleep(for: .milliseconds(delay))
                try check(task.id)
                let observed: PerceptionSnapshot
                if action.kind == .activateApp, perception is AccessibilityPerceptionService {
                    observed = PerceptionSnapshot(frontmostAppBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
                } else {
                    guard let snap = try? await perception.captureSnapshot(maxElements: 80) else { continue }
                    observed = snap
                }
                try check(task.id)
                task.perception = observed
                guard prediction.matches(observed) else { continue }
                await integratePerception(observed)
                try check(task.id)
                action.status = .succeeded
                action.verified = true
                task.actions[0] = action
                task.metrics.actionsVerified = 1
                task.metrics.totalMs = elapsedMs(since: start)
                return finish(&task, .completed, action.expectedOutcome)
            }
            try check(task.id)
            if let plan = task.plan {
                task.plan = await planning.reviewAfterMismatch(plan, action: action)
                try check(task.id)
            }
            throw ComputerControlError.verificationFailed("Input sent once. Could not confirm that \(action.expectedOutcome). Check before retrying.")
        } catch is CancellationError {
            return finish(&task, .cancelled, "Stopped. Check any input already sent.")
        } catch {
            if activeID != task.id { return finish(&task, .cancelled, "Stopped.") }
            action.status = task.metrics.actionsAttempted == 0 || action.status != .unverified ? .failed : .unverified
            action.verified = false
            action.errorMessage = error.localizedDescription
            task.actions[0] = action
            task.metrics.totalMs = elapsedMs(since: start)
            return finish(&task, .failed, error.localizedDescription)
        }
    }
}
