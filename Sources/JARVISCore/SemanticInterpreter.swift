import Foundation

/// Meaning-based first pass for free speech. The live app can refine this with
/// the selected LLM; CI uses this interpreter so understanding stays testable
/// without a model process.
public enum SemanticInterpreter {
    public static func interpret(_ raw: String, focus: ConversationFocus = ConversationFocus()) -> NaturalTurn {
        let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = SpeechNormalizer.normalize(original)
        let lower = normalized.lowercased()
        let words = Set(SpeechNormalizer.tokens(normalized))

        if ConfirmationSpeech.isYes(normalized) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .confirmYes)])
        }
        if ConfirmationSpeech.isNo(normalized) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .confirmNo)])
        }
        if ["stop", "cancel", "emergency stop", "stopp", "avbryt"].contains(lower.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .stop)])
        }

        if let teach = teachTurn(original: original, normalized: normalized, lower: lower, words: words) {
            return teach
        }

        var steps: [AgentStep] = []
        if isCalendar(lower, words) {
            steps.append(.init(tool: .calendar, arguments: ["when": datePhrase(lower) ?? focus.lastDatePhrase ?? "today"]))
        }
        if isMail(lower, words) {
            steps.append(.init(tool: .mail))
        }
        if isWeather(lower, words) {
            steps.append(.init(tool: .weather))
        }
        if isMusic(lower, words) {
            steps.append(.init(tool: .music))
        }
        if isBattery(lower, words) {
            steps.append(.init(tool: .phoneBattery))
        }
        if isSystem(lower, words) {
            steps.append(.init(tool: .system))
        }
        if let app = openAppTarget(lower, words, focus: focus) {
            if app == "?" {
                return NaturalTurn(original: original, normalized: normalized,
                                   clarification: clarificationForOpen(focus))
            }
            steps.append(.init(tool: .openApp, arguments: ["app": app]))
        }
        if let file = fileTarget(lower, words, focus: focus) {
            let irreversible = IrreversibleAction.matches(lower)
            steps.append(.init(tool: .files, arguments: ["query": file, "action": fileAction(lower)], irreversible: irreversible))
        }
        if let command = shellCommand(lower) {
            steps.append(.init(tool: .shell, arguments: ["command": command], irreversible: IrreversibleAction.matches(command)))
        }
        if lower.contains("applescript") || lower.contains("kjør script") || lower.hasPrefix("osascript") {
            steps.append(.init(tool: .appleScript, arguments: ["source": normalized], irreversible: IrreversibleAction.matches(lower)))
        }
        if let shortcut = shortcutName(lower) {
            steps.append(.init(tool: .shortcut, arguments: ["name": shortcut]))
        }
        if let click = clickTarget(lower, focus: focus) {
            steps.append(.init(tool: .axClick, arguments: ["label": click], irreversible: IrreversibleAction.matches(lower)))
        }
        if let typed = typeText(normalized) {
            steps.append(.init(tool: .axType, arguments: ["text": typed], irreversible: IrreversibleAction.matches(typed)))
        }
        if let site = browserTarget(lower) {
            steps.append(.init(tool: .browser, arguments: ["target": site]))
        }
        if isObserve(lower, words) {
            steps.append(.init(tool: .observe))
        }
        if let skill = skillReplayName(lower, words, focus: focus) {
            steps.append(.init(tool: .skillReplay, arguments: ["name": skill, "request": normalized]))
        }

        if steps.isEmpty {
            if isAmbiguousReference(lower, words) {
                return NaturalTurn(original: original, normalized: normalized,
                                   clarification: clarificationForReference(focus))
            }
            return NaturalTurn(original: original, normalized: normalized, isChat: true)
        }
        return NaturalTurn(original: original, normalized: normalized, steps: unique(steps))
    }

    public static func updating(_ focus: ConversationFocus, with turn: NaturalTurn) -> ConversationFocus {
        var next = focus
        next.lastUtterance = turn.normalized
        for step in turn.steps {
            switch step.tool {
            case .openApp: next.lastApp = step.arguments["app"]; next.lastTopic = "app"
            case .calendar: next.lastTopic = "calendar"; next.lastDatePhrase = step.arguments["when"]
            case .mail: next.lastTopic = "mail"
            case .files: next.lastFile = step.arguments["query"]; next.lastTopic = "files"
            case .skillReplay: next.lastSkill = step.arguments["name"]; next.lastTopic = "skill"
            default: break
            }
        }
        return next
    }

    private static func teachTurn(original: String, normalized: String, lower: String, words: Set<String>) -> NaturalTurn? {
        if ["watch what i do", "watch me", "start teach mode", "teach mode", "se hva jeg gjør", "se hva jeg gjor", "følg med", "folg med"].contains(where: { lower.contains($0) }) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .teachStart)])
        }
        if ["stop watching", "that's the skill", "thats the skill", "done teaching", "ferdig", "stopp undervisning"].contains(where: { lower.contains($0) }) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .teachStop)])
        }
        if ["list skills", "my skills", "learned skills", "hvilke skills", "vis skills", "hva har du lært", "hva har du laert"].contains(where: { lower.contains($0) }) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .skillList)])
        }
        if lower.hasPrefix("rename skill ") || lower.hasPrefix("rename ") && lower.contains("skill") {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .skillRename, arguments: ["request": normalized])])
        }
        if lower.contains("delete skill") || lower.contains("forget skill") || lower.contains("slett skill") {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .skillDelete, arguments: ["request": normalized], irreversible: true)])
        }
        if lower.contains("re-teach") || lower.contains("reteach") || lower.contains("teach again") || lower.contains("lær på nytt") {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .skillReteach, arguments: ["request": normalized])])
        }
        return nil
    }

    private static func isCalendar(_ lower: String, _ words: Set<String>) -> Bool {
        let calendarWords = ["calendar", "kalender", "agenda", "schedule", "avtale", "avtaler", "møte", "mote", "møter", "meeting", "meetings", "appointment", "appointments", "events", "event"]
        if calendarWords.contains(where: { words.contains($0) || lower.contains($0) }) { return true }
        let time = datePhrase(lower) != nil
        let ask = ["har jeg noe", "hva skjer", "am i free", "er jeg ledig", "er jeg opptatt", "what's on", "whats on", "anything on", "anything", "do i have", "i have", "har jeg", "ledig i", "opptatt i", "free tomorrow", "free today", "noe"]
        return time && ask.contains(where: { lower.contains($0) })
    }

    private static func isMail(_ lower: String, _ words: Set<String>) -> Bool {
        ["email", "emails", "epost", "e-post", "mail", "inbox", "innboks", "gmail"].contains(where: { words.contains($0) || lower.contains($0) })
            && !IrreversibleAction.matches(lower)
    }

    private static func isWeather(_ lower: String, _ words: Set<String>) -> Bool {
        ["weather", "forecast", "været", "vaeret", "temperatur"].contains(where: { words.contains($0) || lower.contains($0) })
    }

    private static func isMusic(_ lower: String, _ words: Set<String>) -> Bool {
        lower.contains("what's playing") || lower.contains("whats playing") || lower.contains("hva spilles") || lower.contains("now playing")
    }

    private static func isBattery(_ lower: String, _ words: Set<String>) -> Bool {
        (words.contains("battery") || words.contains("batteri") || lower.contains("percent")) &&
            ["phone", "iphone", "mobil", "telefon"].contains(where: { words.contains($0) || lower.contains($0) })
    }

    private static func isSystem(_ lower: String, _ words: Set<String>) -> Bool {
        lower.contains("how is my mac") || lower.contains("hvordan går macen") ||
            (["cpu", "ram", "memory", "minne"].contains(where: words.contains) && ["mac", "system", "maskin"].contains(where: words.contains))
    }

    private static func isObserve(_ lower: String, _ words: Set<String>) -> Bool {
        ["what's on my screen", "whats on my screen", "hva er på skjermen", "hva er pa skjermen", "look at my screen", "se på skjermen", "se pa skjermen", "skjermen"].contains(where: { lower.contains($0) })
    }

    private static func openAppTarget(_ lower: String, _ words: Set<String>, focus: ConversationFocus) -> String? {
        let verbs = ["open ", "launch ", "start ", "åpne ", "apne ", "start opp "]
        for verb in verbs where lower.hasPrefix(verb) || lower.contains(" " + verb) {
            var target = String(lower.split(separator: " ").drop(while: { !["open", "launch", "start", "åpne", "apne"].contains(String($0)) }).dropFirst().joined(separator: " "))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let cut = target.range(of: " and ") { target = String(target[..<cut.lowerBound]) }
            if let cut = target.range(of: " og ") { target = String(target[..<cut.lowerBound]) }
            target = target.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            if ["it", "that", "den", "det", "the other one", "den andre"].contains(target) {
                return resolveReference(target, focus: focus) ?? "?"
            }
            if !target.isEmpty && !["inbox", "calendar", "camera", "settings", "kalender"].contains(target) {
                return target
            }
        }
        if ["open it", "åpne den", "åpne det", "launch it"].contains(lower) {
            return focus.lastApp ?? "?"
        }
        if lower.contains("the other one") || lower.contains("den andre") {
            return focus.candidates.dropFirst().first ?? "?"
        }
        return nil
    }

    private static func fileTarget(_ lower: String, _ words: Set<String>, focus: ConversationFocus) -> String? {
        if lower.contains("find file") || lower.contains("finn fil") || lower.contains("where is") && lower.contains("file") {
            return lower
        }
        if IrreversibleAction.matches(lower) && (lower.contains("file") || lower.contains("fil") || lower.contains("folder") || lower.contains("mappe") || focus.lastFile != nil) {
            return focus.lastFile ?? lower
        }
        if lower.contains("rename") || lower.contains("endre navn") || lower.contains("move ") || lower.contains("flytt ") {
            return focus.lastFile ?? lower
        }
        return nil
    }

    private static func fileAction(_ lower: String) -> String {
        if IrreversibleAction.matches(lower) { return "delete" }
        if lower.contains("rename") || lower.contains("endre navn") { return "rename" }
        if lower.contains("move") || lower.contains("flytt") { return "move" }
        return "find"
    }

    private static func shellCommand(_ lower: String) -> String? {
        for prefix in ["run ", "kjør ", "kjor ", "shell ", "terminal "] where lower.hasPrefix(prefix) {
            return String(lower.dropFirst(prefix.count))
        }
        return nil
    }

    private static func shortcutName(_ lower: String) -> String? {
        for prefix in ["run shortcut ", "kjør snarvei ", "shortcuts "] where lower.hasPrefix(prefix) {
            return String(lower.dropFirst(prefix.count))
        }
        return nil
    }

    private static func clickTarget(_ lower: String, focus: ConversationFocus) -> String? {
        for prefix in ["click ", "press ", "trykk ", "klikk "] where lower.hasPrefix(prefix) {
            let label = String(lower.dropFirst(prefix.count))
            if ["it", "that", "den"].contains(label) { return focus.candidates.first ?? label }
            return label
        }
        return nil
    }

    private static func typeText(_ normalized: String) -> String? {
        let lower = normalized.lowercased()
        for prefix in ["type ", "skriv "] where lower.hasPrefix(prefix) {
            return String(normalized.dropFirst(prefix.count))
        }
        return nil
    }

    private static func browserTarget(_ lower: String) -> String? {
        if lower.contains("search google") || lower.contains("søk på google") || lower.hasPrefix("google ") {
            return lower
        }
        if lower.hasPrefix("go to ") || lower.hasPrefix("gå til ") || lower.hasPrefix("open https") {
            return lower
        }
        return nil
    }

    private static func skillReplayName(_ lower: String, _ words: Set<String>, focus: ConversationFocus) -> String? {
        if lower.contains("invoice") || lower.contains("faktura") { return focus.lastSkill ?? "invoice" }
        if let skill = focus.lastSkill, lower.contains("do the same") || lower.contains("gjør det samme") || lower.contains("same for") {
            return skill
        }
        return nil
    }

    private static func datePhrase(_ lower: String) -> String? {
        let phrases = [
            "tomorrow morning", "i morgen tidlig", "i morgen formiddag",
            "tomorrow", "i morgen", "imorgen", "imorra", "i morra", "morra",
            "today", "i dag", "idag", "tonight", "i kveld",
            "thursday", "torsdag", "friday", "fredag", "monday", "mandag",
            "tuesday", "tirsdag", "wednesday", "onsdag", "saturday", "lørdag", "sunday", "søndag"
        ]
        return phrases.first { lower.contains($0) }
    }

    private static func isAmbiguousReference(_ lower: String, _ words: Set<String>) -> Bool {
        ["open it", "åpne den", "send that to him", "send det til ham", "do the same", "gjør det samme", "the other one", "den andre"].contains(lower)
    }

    private static func resolveReference(_ target: String, focus: ConversationFocus) -> String? {
        if ["the other one", "den andre"].contains(target) { return focus.candidates.dropFirst().first }
        return focus.lastApp ?? focus.lastFile ?? focus.candidates.first
    }

    private static func clarificationForOpen(_ focus: ConversationFocus) -> String {
        if focus.candidates.count >= 2 {
            return "Which one should I open: \(focus.candidates.prefix(3).joined(separator: " or "))?"
        }
        return "What should I open?"
    }

    private static func clarificationForReference(_ focus: ConversationFocus) -> String {
        if focus.candidates.count >= 2 {
            return "Do you mean \(focus.candidates[0]) or \(focus.candidates[1])?"
        }
        return "Which one do you mean?"
    }

    private static func unique(_ steps: [AgentStep]) -> [AgentStep] {
        var seen = Set<String>()
        return steps.filter { seen.insert($0.tool.rawValue + ($0.arguments["app"] ?? "") + ($0.arguments["when"] ?? "")).inserted }
    }
}
