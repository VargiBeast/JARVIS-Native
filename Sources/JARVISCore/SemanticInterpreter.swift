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
        if StopSpeech.isStop(normalized) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .stop)])
        }

        let command = TextPattern.withoutPoliteness(lower)
        if ["undo", "undo that", "undo it", "undo the last action", "angre", "angre det", "angre det siste"].contains(command) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .undo)])
        }
        if ["catch me up", "what did i miss", "what have i missed", "hva har jeg gått glipp av", "hva gikk jeg glipp av", "oppdater meg"].contains(command) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .catchUp)])
        }
        if lower.contains("clipboard") || lower.contains("utklippstavle") || lower.contains("what i copied") || lower.contains("det jeg kopierte") {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .clipboard)])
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
        if let rename = FileReference.rename(in: normalized) {
            steps.append(.init(tool: .files, arguments: ["query": rename.from, "action": "rename", "name": rename.to]))
        } else if let file = fileTarget(normalized, lower, focus: focus) {
            let irreversible = IrreversibleAction.matches(lower)
            steps.append(.init(tool: .files, arguments: ["query": file, "action": fileAction(lower)], irreversible: irreversible))
        }
        if let command = shellCommand(normalized) {
            steps.append(.init(tool: .shell, arguments: ["command": command], irreversible: !ShellPolicy.isReadOnly(command)))
        }
        if let source = appleScriptSource(normalized) {
            steps.append(.init(tool: .appleScript, arguments: ["source": source], irreversible: true))
        }
        if let shortcut = shortcutName(normalized) {
            steps.append(.init(tool: .shortcut, arguments: ["name": shortcut]))
        }
        if let click = clickTarget(lower, focus: focus) {
            steps.append(.init(tool: .axClick, arguments: ["label": click], irreversible: IrreversibleAction.matches(lower)))
        }
        if let typed = typeText(normalized) {
            steps.append(.init(tool: .axType, arguments: ["text": typed], irreversible: IrreversibleAction.matches(typed)))
        }
        if let site = browserTarget(normalized) {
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
        // Whole phrases only. "Watch Mean Girls" is a film, and "improve my skills" is not a list.
        let command = TextPattern.withoutPoliteness(lower)
        if ["watch me", "teach mode", "start teach mode", "følg med", "folg med", "følg med nå"].contains(command)
            || ["watch what i do", "watch what i'm doing", "se hva jeg gjør", "se hva jeg gjor"].contains(where: { command.hasPrefix($0) }) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .teachStart)])
        }
        if ["stop watching", "stop watching me", "that's the skill", "thats the skill", "done teaching", "i'm done teaching", "stopp undervisning", "ferdig", "jeg er ferdig", "i'm done", "im done"].contains(command) {
            return NaturalTurn(original: original, normalized: normalized, steps: [.init(tool: .teachStop)])
        }
        if TextPattern.captures("^(?:(?:list|show|vis)(?: me)?(?: all)?(?: the| my| your| mine)?(?: learned)? skills|(?:my|learned|your) skills|(?:which|what|hvilke) skills(?: (?:do you have|do you know|have you learned|har du(?: lært)?|kan du))?|hva har du l(?:æ|ae)rt(?: deg)?)$", in: command) != nil {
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
        // Word starts cover Norwegian endings without matching "prevent" or "remote".
        let stems = ["calendar", "kalender", "agenda", "schedule", "avtale", "møte", "meeting", "appointment"]
        if words.contains(where: { word in stems.contains { word.hasPrefix($0) } }) { return true }
        if !words.isDisjoint(with: ["event", "events", "mote"]) { return true }
        let time = datePhrase(lower) != nil
        let ask = ["har jeg noe", "hva skjer", "am i free", "er jeg ledig", "er jeg opptatt", "what's on", "whats on", "anything on", "anything", "do i have", "i have", "har jeg", "ledig i", "opptatt i", "free tomorrow", "free today", "noe"]
        return time && ask.contains(where: { lower.contains($0) })
    }

    private static func isMail(_ lower: String, _ words: Set<String>) -> Bool {
        // "Mailchimp" is not the inbox.
        let named = words.contains { word in ["mail", "mails", "mailen", "mailene", "mailer"].contains(word) || ["email", "epost", "inbox", "innboks", "gmail"].contains { word.hasPrefix($0) } }
        return (named || lower.contains("e-post")) && !IrreversibleAction.matches(lower)
    }

    private static func isWeather(_ lower: String, _ words: Set<String>) -> Bool {
        ["weather", "forecast", "været", "vaeret", "værmeldingen"].contains(where: { words.contains($0) || lower.contains($0) })
            || lower.contains("temperatur") && ["ute", "outside", "today", "tomorrow", "i dag", "i morgen", "nå", "now"].contains { TextPattern.captures("\\b" + $0 + "\\b", in: lower) != nil }
            || TextPattern.captures(#"\b(?:will it|is it going to|kommer det til å|blir det) (?:rain|snow|regne?|snø|sol)\b"#, in: lower) != nil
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
            target = TextPattern.withoutPoliteness(target)
            if ["it", "that", "den", "det", "the other one", "den andre"].contains(target) {
                return resolveReference(target, focus: focus) ?? "?"
            }
            if target.hasPrefix("http://") || target.hasPrefix("https://") { return nil }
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

    private static func fileTarget(_ normalized: String, _ lower: String, focus: ConversationFocus) -> String? {
        let named = FileReference.name(in: normalized)
        if lower.contains("find file") || lower.contains("finn fil") || lower.contains("where is") && lower.contains("file") {
            return named ?? TextPattern.captures(#"(?:find file|finn fil(?:en)?)(?: named| called| som heter)?\s+(.+)$"#, in: normalized)?[1] ?? lower
        }
        if IrreversibleAction.matches(lower) && (lower.contains("file") || lower.contains("fil") || lower.contains("folder") || lower.contains("mappe") || focus.lastFile != nil || named != nil) {
            return named ?? focus.lastFile ?? lower
        }
        if lower.hasPrefix("rename ") || lower.hasPrefix("endre navn") || lower.hasPrefix("move ") || lower.hasPrefix("flytt ") {
            return named ?? focus.lastFile ?? lower
        }
        return nil
    }

    private static func fileAction(_ lower: String) -> String {
        if IrreversibleAction.matches(lower) { return "delete" }
        if lower.contains("rename") || lower.contains("endre navn") { return "rename" }
        if lower.contains("move") || lower.contains("flytt") { return "move" }
        return "find"
    }

    private static func shellCommand(_ text: String) -> String? {
        for prefix in ["shell ", "terminal ", "run command ", "kjør kommando "] where text.lowercased().hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count))
        }
        // "run ls -la" is a command; "run the backup" and "run my routine" are not.
        let tools: Set<String> = ["ls", "pwd", "date", "whoami", "uptime", "df", "du", "ps", "git", "brew", "python3", "node", "npm", "swift", "make", "open", "ping", "curl", "rm", "mv", "cp", "mkdir", "touch", "killall", "sudo"]
        for prefix in ["run ", "kjør "] where text.lowercased().hasPrefix(prefix) {
            let command = String(text.dropFirst(prefix.count))
            if let first = command.split(separator: " ").first, tools.contains(first.lowercased()) { return command }
        }
        return nil
    }

    private static func appleScriptSource(_ text: String) -> String? {
        for prefix in ["run applescript ", "kjør applescript ", "osascript "] where text.lowercased().hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count))
        }
        return nil
    }

    private static func shortcutName(_ text: String) -> String? {
        for prefix in ["run shortcut ", "run the shortcut ", "kjør snarvei ", "kjør snarveien ", "shortcuts "] where text.lowercased().hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count))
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

    private static func browserTarget(_ text: String) -> String? {
        let lower = text.lowercased()
        let search = lower.contains("search google") || lower.contains("søk på google") || lower.hasPrefix("google ")
        let visit = ["go to ", "gå til ", "open https://", "open http://"].contains { lower.hasPrefix($0) }
        return search || visit ? text : nil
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
