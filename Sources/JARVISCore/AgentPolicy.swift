import Foundation

/// Result of one Mac tool. Callers must not infer success from wording.
public struct AgentOutcome: Equatable, Sendable {
    public var message: String
    public var succeeded: Bool
    /// Present only when this exact change can be reversed.
    public var undo: AgentStep?
    public init(_ message: String, succeeded: Bool = true, undo: AgentStep? = nil) {
        self.message = message; self.succeeded = succeeded; self.undo = undo
    }
}

public extension AgentTool {
    /// These tools act on the Mac, so they obey the computer-control switch,
    /// preview mode and the emergency stop.
    var controlsMac: Bool {
        switch self {
        case .openApp, .files, .shell, .appleScript, .shortcut, .axClick, .axType, .browser, .skillReplay, .undo, .key, .draw: return true
        default: return false
        }
    }
}

enum TextPattern {
    /// Capture groups of the first match, or nil. A missing optional group is "".
    static func captures(_ pattern: String, in text: String) -> [String]? {
        guard let regex = Self.regex(pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
    /// Every sentence is checked against the same patterns, so each is built only once.
    private static let built = Built()
    private final class Built: @unchecked Sendable {
        private let lock = NSLock()
        private var known: [String: NSRegularExpression] = [:]
        func regex(_ pattern: String) -> NSRegularExpression? {
            lock.lock(); defer { lock.unlock() }
            if let found = known[pattern] { return found }
            let made = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            if known.count >= 300 { known = [:] }
            known[pattern] = made
            return made
        }
    }
    static func regex(_ pattern: String) -> NSRegularExpression? { built.regex(pattern) }
    static func seconds(_ amount: String, unit: String) -> Int? {
        guard let n = Int(amount), n > 0 else { return nil }
        let unit = unit.lowercased()
        if unit.hasPrefix("s") { return n }
        if unit.hasPrefix("m") { return n * 60 }
        if unit.hasPrefix("h") || unit.hasPrefix("t") { return n * 3600 }
        if unit.hasPrefix("d") { return n * 86_400 }
        return nil
    }
    /// "Hey Jarvis, could you please open Notes" starts at "open".
    static func withoutAddress(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let match = captures(#"^(?:(?:hey|hi|hei|ok|okay|okei)[, ]+(?!jarvis[.!? ]*$)|jarvis[,.!: ]+|please[, ]+|can you |could you |kan du |kunne du |vær så snill(?: og| å)?[, ]+)(?=\S)"#, in: text) {
            text = String(text.dropFirst(match[0].count))
        }
        return text
    }
    static func withoutPoliteness(_ raw: String) -> String {
        let marks = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?"))
        var text = withoutAddress(raw).trimmingCharacters(in: marks)
        while let match = captures(#"(?<=\S)[, ]+(?:please|thanks|thank you|takk|er du snill|vær så snill|jarvis)$"#, in: text) {
            text = String(text.dropLast(match[0].count)).trimmingCharacters(in: marks)
        }
        return text
    }
}

/// Shell commands run without a spoken yes only when they plainly just read.
public enum ShellPolicy {
    private static let readers: Set<String> = ["ls", "pwd", "date", "whoami", "uptime", "df", "du", "wc", "which", "sw_vers", "uname", "cal", "ps"]
    public static func isReadOnly(_ command: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.rangeOfCharacter(from: CharacterSet(charactersIn: ";|&<>`$(){}\\\n\r")) == nil,
              let first = trimmed.split(separator: " ").first else { return false }
        // `date` can also set the clock, so it is accepted only on its own or with a format.
        if first == "date" { return trimmed == "date" || trimmed.hasPrefix("date +") }
        return readers.contains(String(first))
    }
}

/// Turns a spoken destination into an address or a web search.
public enum BrowserTarget {
    public static func url(for raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["search google for ", "search google ", "søk på google etter ", "søk på google ", "google ", "go to ", "gå til ", "open "]
            where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)); break
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains(" ") {
            let lower = text.lowercased()
            if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
                guard let url = URL(string: text), url.host?.isEmpty == false else { return nil }
                return url
            }
            if lower.range(of: #"^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(/\S*)?$"#, options: .regularExpression) != nil {
                return URL(string: "https://" + text)
            }
        }
        return DesktopGoalPlan.searchURL(text, video: false)
    }
}

/// Extracts file names without treating a whole sentence as a name.
public enum FileReference {
    public static func name(in raw: String) -> String? {
        if let quoted = TextPattern.captures("[\"“”]([^\"“”]{1,200})[\"“”]", in: raw) { return quoted[1] }
        if let path = TextPattern.captures(#"(?:^|\s)((?:~|/)[^\s]+)"#, in: raw) { return path[1] }
        if let file = TextPattern.captures(#"(?:^|\s)([^\s/"]+\.[A-Za-z][A-Za-z0-9]{0,7})(?:[\s?!,.]|$)"#, in: raw) { return file[1] }
        return nil
    }
    /// "rename a.txt to b.txt" / "endre navn på a.txt til b.txt"
    public static func rename(in raw: String) -> (from: String, to: String)? {
        guard let parts = TextPattern.captures(#"^(?:rename|endre navn på)\s+(?:the file\s+|filen\s+)?(.+?)\s+(?:to|til)\s+(.+?)[.!?]?$"#, in: raw) else { return nil }
        func clean(_ value: String) -> String { value.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”")) }
        let from = clean(parts[1]), to = clean(parts[2])
        guard !from.isEmpty, PersonalJob.safeFilename(to) else { return nil }
        return (from, to)
    }
}

public enum TimerRequest {
    /// "set a timer for 5 minutes", "sett en timer på 10 minutter", "5 minute timer"
    public static func seconds(in raw: String) -> Int? {
        let text = TextPattern.withoutPoliteness(raw)
        let verb = "(?:(?:set|start|make|give me|sett|sett på|lag|gi meg)(?: up)? )?"
        let patterns = [
            "^" + verb + "(?:(?:a|an|the|en|ny|new) )*(?:timer|countdown|nedtelling)(?: (?:for|of|på|til))? (" + SpokenDuration.pattern + ")$",
            "^" + verb + "(" + SpokenDuration.pattern + ") (?:timer|countdown|nedtelling)$",
            "^" + verb + "(?:a|an|en) (" + SpokenDuration.pattern + ") (?:timer|countdown|nedtelling)$"
        ]
        for pattern in patterns {
            if let match = TextPattern.captures(pattern, in: text), let value = SpokenDuration.seconds(match[1]) {
                return value <= 86_400 ? value : nil
            }
        }
        return nil
    }
    public static func isCancel(_ raw: String) -> Bool {
        TextPattern.captures("^(?:cancel|stop|end|turn off|stopp|avbryt|avslutt|slå av|skru av) (?:(?:the|my|min) )?(?:timer|timeren|countdown|nedtellingen|nedtelling)$", in: TextPattern.withoutPoliteness(raw)) != nil
    }
    /// "How long is left on the timer?"
    public static func isQuestion(_ raw: String) -> Bool {
        let text = TextPattern.withoutPoliteness(raw)
        return text.count <= 80 && text.rangeOfCharacter(from: .decimalDigits) == nil
            && TextPattern.captures("\\b(?:timer|timeren|countdown|nedtelling(?:en)?)\\b", in: text) != nil
            && TextPattern.captures("\\b(?:how long|how much|time left|remaining|hvor lenge|hvor mye|hvor lang tid)\\b", in: text) != nil
            && TextPattern.captures("\\b(?:left|remaining|igjen)\\b", in: text) != nil
    }
}

/// Requests with their own exact handler. Free-speech interpretation must not
/// intercept them because they happen to mention mail, a meeting or "start".
public enum ExplicitCommand {
    public static func matches(_ raw: String) -> Bool {
        if PersonalWorkIntent.parse(raw) != nil || TimerRequest.seconds(in: raw) != nil { return true }
        if WorkspaceIntent.parse(raw, hasPanel: false) != nil { return true }
        let lower = TextPattern.withoutPoliteness(raw).lowercased()
        if ["share screen", "open live view", "start screen sharing", "open camera", "show camera", "start camera"
            ].contains(lower) || TimerRequest.isCancel(raw) || TimerRequest.isQuestion(raw) { return true }
        if ["find file ", "find a file named ", "find files named ", "search my documents for ",
            "draw ", "sketch ", "illustrate ", "tegn "].contains(where: { lower.hasPrefix($0) }) { return true }
        if lower.contains(" and draw ") || lower.contains(" og tegn ") { return true }
        if HUDRequestIntent.explicitlyVisual(raw) { return true }
        // Site and search goals have a verified planner; plain app launches do not need it.
        return DesktopGoalPlan.direct(raw)?.steps.contains { $0.kind != .openApp } == true
    }
}

public enum SkillRequest {
    public static func rename(in raw: String) -> (from: String, to: String)? {
        guard let parts = TextPattern.captures(#"^rename (?:the )?(?:skill )?["“]?(.+?)["”]?(?: skill)? to ["“]?(.+?)["”]?$"#, in: TextPattern.withoutPoliteness(raw)),
              parts[2].count <= 60 else { return nil }
        return (parts[1], parts[2])
    }
    public static func deletion(in raw: String) -> String? {
        TextPattern.captures(#"(?:delete|forget|slett) (?:the )?skill(?:en)? ["“]?(.+?)["”]?$"#, in: TextPattern.withoutPoliteness(raw))?[1]
    }
}
