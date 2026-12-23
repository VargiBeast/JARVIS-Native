import Foundation

public struct AgentCheckpoint: Equatable, Sendable {
    public var step: AgentStep
    public var undo: AgentStep?
    public var postcondition: String
    public init(step: AgentStep, undo: AgentStep? = nil, postcondition: String) {
        self.step = step; self.undo = undo; self.postcondition = postcondition
    }
}

public enum AgentRecovery {
    public static func undoPlan(completed: [AgentCheckpoint]) -> [AgentStep] {
        completed.reversed().compactMap(\.undo)
    }

    public static func postcondition(for step: AgentStep) -> String {
        switch step.tool {
        case .openApp: return "Frontmost app is \(step.arguments["app"] ?? "the requested app")."
        case .browser: return "The requested page or search is open."
        case .axClick: return "The labeled control was pressed."
        case .axType: return "The requested text was typed."
        case .files: return "The file action finished without touching unrelated paths."
        default: return "The step reported a real result."
        }
    }

    /// Used only when this step is what launched the app. Quitting is polite:
    /// macOS still asks about unsaved work, and windows that were already open
    /// are never closed.
    public static func undo(for step: AgentStep) -> AgentStep? {
        switch step.tool {
        case .openApp:
            return AgentStep(tool: .openApp, arguments: ["app": step.arguments["app"] ?? "", "action": "quit"])
        default:
            return nil
        }
    }

    /// Reversible changes from one request, newest first.
    public static func undoPlan(outcomes: [AgentOutcome]) -> [AgentStep] {
        outcomes.reversed().compactMap { $0.succeeded ? $0.undo : nil }
    }

    public static func checkpoint(_ step: AgentStep) -> AgentCheckpoint {
        AgentCheckpoint(step: step, undo: undo(for: step), postcondition: postcondition(for: step))
    }
}
