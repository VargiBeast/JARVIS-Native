import Foundation

public enum AgentTool: String, Codable, Sendable, CaseIterable {
    case calendar
    case mail
    case weather
    case music
    case phoneBattery
    case system
    case openApp
    case files
    case shell
    case appleScript
    case shortcut
    case axClick
    case axType
    case browser
    case observe
    case skillReplay
    case teachStart
    case teachStop
    case skillList
    case skillRename
    case skillDelete
    case skillReteach
    case confirmYes
    case confirmNo
    case stop
    case chat
}

public struct AgentStep: Codable, Equatable, Sendable {
    public var tool: AgentTool
    public var arguments: [String: String]
    public var irreversible: Bool

    public init(tool: AgentTool, arguments: [String: String] = [:], irreversible: Bool = false) {
        self.tool = tool
        self.arguments = arguments
        self.irreversible = irreversible
    }
}

public struct NaturalTurn: Equatable, Sendable {
    public var original: String
    public var normalized: String
    public var steps: [AgentStep]
    public var clarification: String?
    public var isChat: Bool

    public init(original: String, normalized: String, steps: [AgentStep] = [], clarification: String? = nil, isChat: Bool = false) {
        self.original = original
        self.normalized = normalized
        self.steps = steps
        self.clarification = clarification
        self.isChat = isChat
    }

    public var needsConfirmation: Bool { steps.contains(where: \.irreversible) }
}

public enum ConfirmationSpeech {
    public static func isYes(_ raw: String) -> Bool {
        let text = SpeechNormalizer.normalize(raw).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        return ["yes", "yeah", "yep", "ok", "okay", "do it", "go ahead", "confirm",
                "ja", "jepp", "gjør det", "kjør", "greit", "okey"].contains(text)
    }

    public static func isNo(_ raw: String) -> Bool {
        let text = SpeechNormalizer.normalize(raw).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        return ["no", "nope", "cancel", "stop", "don't", "do not",
                "nei", "ikke", "avbryt"].contains(text)
    }
}

public enum IrreversibleAction {
    public static func matches(_ text: String) -> Bool {
        let lower = SpeechNormalizer.normalize(text).lowercased()
        let needles = [
            "delete", "remove", "trash", "overwrite", "erase", "slett", "fjern",
            "send email", "send mail", "send message", "send melding", "send epost",
            "send e-post", "purchase", "buy", "pay", "checkout", "betal", "kjøp",
            "empty trash", "format", "rm -rf", "drop table"
        ]
        return needles.contains { lower.contains($0) }
    }
}
