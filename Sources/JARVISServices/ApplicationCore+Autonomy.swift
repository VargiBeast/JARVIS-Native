import Foundation
import JARVISCore

// MARK: - Shared autonomy handle

extension ApplicationCore {
    private static let orchestratorLock = NSLock()
    private static var _orchestrator: AutonomyOrchestrator?

    /// Process-wide orchestrator so chat and Computer diagnostics share task state.
    public func sharedAutonomyOrchestrator() -> AutonomyOrchestrator {
        Self.orchestratorLock.lock()
        defer { Self.orchestratorLock.unlock() }
        if let existing = Self._orchestrator { return existing }
        let orch = AutonomyOrchestrator()
        Self._orchestrator = orch
        return orch
    }

    /// Preference: when true, low-risk computer actions may execute from chat.
    /// Stored in UserDefaults; default true after user has used the app (first-run still respects safety).
    public var computerControlEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: "jarvis.computerControlEnabled") == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: "jarvis.computerControlEnabled")
        }
        set { UserDefaults.standard.set(newValue, forKey: "jarvis.computerControlEnabled") }
    }
}

// MARK: - Natural language response helpers

enum AutonomyChatPresenter {
    static func progressLine(_ phase: AutonomyPhase, detail: String) -> String {
        switch phase {
        case .observing: return "Observing your Mac…"
        case .understanding: return "Understanding the request…"
        case .imagining: return "Considering how to do this…"
        case .planning: return "Planning steps…"
        case .awaitingApproval: return "I need your approval before continuing.\n\n\(detail)"
        case .executing: return detail.isEmpty ? "Working on it…" : detail
        case .verifying: return "Checking the result…"
        case .recovering: return "Adjusting approach…"
        case .completed: return detail
        case .failed: return "I couldn't complete that. \(detail)"
        case .cancelled: return "Stopped."
        case .idle: return detail
        }
    }

    static func finalMessage(for progress: AutonomyTaskProgress, intent: ClassifiedIntent) -> String {
        switch progress.phase {
        case .completed:
            if let app = intent.suggestedAppName {
                let verified = progress.actions.contains { $0.kind == .activateApp && $0.status == .succeeded }
                if verified {
                    return "Opened **\(app)**."
                }
                if progress.actions.contains(where: { $0.kind == .activateApp }) {
                    return "I tried to open **\(app)**. \(progress.statusMessage)"
                }
            }
            let steps = progress.actions.map { "• \($0.description) — \($0.status.rawValue)" }.joined(separator: "\n")
            return "Done.\n\n\(steps)"
        case .awaitingApproval:
            return "This needs your approval before I continue:\n\n\(progress.statusMessage)\n\nReply **approve** to continue, or **cancel** to stop."
        case .failed:
            return "I couldn't finish that.\n\n\(progress.statusMessage)"
        case .cancelled:
            return "Stopped."
        default:
            return progress.statusMessage
        }
    }
}
