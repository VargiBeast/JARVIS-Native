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
    case undo
    case catchUp
    case clipboard
    case key
    case draw
    case webRead
    case wait
    case listen
    case recall
    case focus
    case council
    case forge
    case useTool
    case remind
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

    /// One plain request the local interpreter fully understood. Running it
    /// directly avoids a model round trip before every simple command.
    public var isConfident: Bool {
        guard clarification == nil, !isChat, steps.count == 1, let step = steps.first, !step.irreversible else { return false }
        let lower = " " + normalized.lowercased() + " "
        guard ![" and ", " og ", " then ", " så ", " after ", " etter ", ","].contains(where: { lower.contains($0) }) else { return false }
        switch step.tool {
        case .calendar, .mail, .weather, .music, .phoneBattery, .system, .clipboard:
            // A longer sentence may only mention the word, so the model reads it.
            return normalized.split(separator: " ").count <= 6 && !Self.wantsMore(lower)
        case .teachStart, .teachStop, .skillList, .undo, .catchUp:
            return true
        case .openApp:
            let words = (step.arguments["app"] ?? "").split(separator: " ").map(String.init)
            // "Don't open Safari" and "how do I open Safari" are not orders to open it.
            guard TextPattern.captures("^(?:open|launch|start|start opp|åpne|apne) ", in: TextPattern.withoutPoliteness(normalized)) != nil else { return false }
            return (1...3).contains(words.count) && Set(words).isDisjoint(with: ["my", "the", "that", "this", "a", "an", "i", "min", "mitt", "en", "et", "den", "det", "for", "with", "med"])
        default: return false
        }
    }
}

extension NaturalTurn {
    /// "Write an email" and "what is a meeting" mention mail and meetings, but showing the inbox or the calendar is no answer.
    static func wantsMore(_ text: String) -> Bool {
        TextPattern.captures(#"\b(?:write|draft|compose|reply|respond|create|add|make|book|plan|move|change|reschedule|cancel|clear|empty|explain|define|means?|meaning|why|not|don't|dont|never|does|works?|better|best|should|skriv|skrive|svar|lag|lage|opprett|legg|flytt|endre|avlys|tøm|forklar|betyr|hvorfor|ikke|aldri|virker|fungerer|bør|koker|boil|boils)\b"#, in: text) != nil
            || TextPattern.captures(#"^\s*(?:schedule|set up|sett opp|planlegg)\b|\b(?:what is|what's|whats|hva er) (?:a|an|en|et)\b"#, in: text) != nil
    }
}

public enum ConfirmationSpeech {
    private static func plain(_ raw: String) -> String {
        SpeechNormalizer.normalize(TextPattern.withoutPoliteness(raw)).lowercased().replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
    }
    public static func isYes(_ raw: String) -> Bool {
        return ["yes", "yeah", "yep", "yup", "ok", "okay", "do it", "yes do it", "go ahead", "yes go ahead", "go for it", "confirm", "sure", "of course", "absolutely",
                "ja", "jepp", "joda", "ja gjør det", "gjør det", "kjør", "kjør på", "greit", "det er greit", "okey", "ja greit", "selvfølgelig", "klart det"].contains(plain(raw))
    }

    public static func isNo(_ raw: String) -> Bool {
        return ["no", "nope", "nah", "no way", "cancel", "stop", "don't", "do not", "don't do it", "never mind", "nevermind", "forget it", "leave it",
                "nei", "ikke", "avbryt", "stopp", "ikke gjør det", "nei ikke gjør det", "glem det", "la være"].contains(plain(raw))
    }
}

public enum IrreversibleAction {
    // Whole words only: "information" is not "format" and "playing" is not "pay".
    private static let pattern = [
        #"\b(?:delet(?:e|es|ed|ing)|remov(?:e|es|ed|ing)|trash|overwrit(?:e|es|ing)|eras(?:e|es|ing)|uninstall)\b"#,
        #"\b(?:slett\w*|fjern\w*|overskriv\w*|avinstaller\w*)\b"#,
        #"\b(?:purchas(?:e|ing)|buy|pay|checkout|betal\w*|kjøp\w*)\b"#,
        #"\bsend(?:er|e)?\b(?:\W+\w+){0,4}?\W+(?:e-?mails?|e-?post\w*|mail\w*|messages?|melding\w*|sms|text|reply|svar\w*)\b"#,
        #"\b(?:format|formater)\b(?:\W+\w+){0,2}?\W+(?:disk\w*|drive|volume)\b"#,
        #"\b(?:rm|rmdir|mkfs|diskutil|sudo|killall|shutdown|reboot)\b\s+\S"#,
        #"\bdrop\s+table\b"#
    ].joined(separator: "|")
    public static func matches(_ text: String) -> Bool {
        SpeechNormalizer.normalize(text).range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
