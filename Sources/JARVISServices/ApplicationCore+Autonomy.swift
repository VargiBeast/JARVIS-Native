import Foundation
import JARVISCore

extension ApplicationCore {
    private static var _orchestrator: AutonomyOrchestrator?
    private static var _orchestratorLock = NSLock()

    /// Shared orchestrator (lazy). Uses the same world model as Live View when possible.
    @MainActor
    func autonomyOrchestrator() -> AutonomyOrchestrator {
        // Prefer a process-wide instance so ComputerView and other callers share task state.
        Self._orchestratorLock.lock()
        defer { Self._orchestratorLock.unlock() }
        if let existing = Self._orchestrator {
            return existing
        }
        let orch = AutonomyOrchestrator()
        Self._orchestrator = orch
        return orch
    }

    @MainActor
    public func runAutonomy(goal: String, allowExecution: Bool) async {
        let orch = autonomyOrchestrator()
        let progress = await orch.start(goal: goal, allowExecution: allowExecution)
        autonomyProgress = progress
    }

    @MainActor
    public func approveAutonomy() async {
        guard let id = autonomyProgress?.id else { return }
        let orch = autonomyOrchestrator()
        await orch.approve(taskID: id)
        autonomyProgress = await orch.progress(id: id)
    }

    @MainActor
    public func emergencyStopAutonomy() async {
        let orch = autonomyOrchestrator()
        await orch.requestEmergencyStop()
        if let id = autonomyProgress?.id {
            autonomyProgress = await orch.progress(id: id)
        }
    }

    @MainActor
    public func refreshAutonomyProgress() async {
        guard let id = autonomyProgress?.id else { return }
        let orch = autonomyOrchestrator()
        autonomyProgress = await orch.progress(id: id)
    }
}
