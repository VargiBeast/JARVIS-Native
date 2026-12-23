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

    public static func undo(for step: AgentStep) -> AgentStep? {
        switch step.tool {
        case .openApp:
            return AgentStep(tool: .appleScript, arguments: ["source": "tell application \"System Events\" to keystroke \"w\" using command down"])
        case .browser:
            return AgentStep(tool: .appleScript, arguments: ["source": "tell application \"System Events\" to keystroke \"[\" using command down"])
        default:
            return nil
        }
    }

    public static func checkpoint(_ step: AgentStep) -> AgentCheckpoint {
        AgentCheckpoint(step: step, undo: undo(for: step), postcondition: postcondition(for: step))
    }
}
