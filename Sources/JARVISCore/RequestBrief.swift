import Foundation

/// What a request is about, read by code before any model sees it. The model may be wrong about how to do a job,
/// but it can no longer be wrong about which job it is, or claim it is done when nothing happened.
public struct RequestBrief: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case draw, redraw, lookUp, act, open }
    public enum Place: Codable, Equatable, Sendable {
        /// In JARVIS's own window.
        case here
        /// JARVIS's canvas in a browser, by bundle identifier when one was named.
        case browser(String?)
        /// With the mouse on a drawing website.
        case site(String)
    }
    public var kind: Kind
    public var subject: String?
    public var place = Place.here
    /// The browser the user named, by bundle identifier.
    public var browser: String?
    public var colors: [String] = []
    public var style: String?
    /// Nothing else was asked for, so no model has to plan it.
    public var alone = false
    public init(kind: Kind, subject: String? = nil) { self.kind = kind; self.subject = subject }

    // MARK: Reading

    private static let browsers = ["chrome": "com.google.Chrome", "safari": "com.apple.Safari", "firefox": "org.mozilla.firefox", "edge": "com.microsoft.edgemac", "brave": "com.brave.Browser"]
    private static let verbs = #"(?:draw|drw|darw|sketch|doodle|illustrate|paint|tegne|tegner|tegn|skisser|skissere)"#
    private static let articles = #"(?:(?:me|us|meg|oss)\s+)?(?:(?:a|an|the|some|my|en|et|ei|ett|noen|min|mitt)\s+)?"#
    private static let pictures = #"(?:drawing|sketch|picture|illustration|painting|image|tegning|skisse|bilde|illustrasjon)"#
    private static let pronouns: Set<String> = ["it", "that", "this", "one", "him", "her", "them", "den", "det", "dette", "ham", "henne", "dem", "something", "noe"]
    /// "Draw a conclusion" is not a drawing.
    private static let sayings = #"\b(?:draw|drew|drawing)\s+(?:a\s+|an\s+|the\s+|any\s+|some\s+|your\s+|my\s+)?(?:conclusions?|attention|blank|comparison|parallels?|inspiration|line\s+(?:between|at|somewhere)|cards?|lots|straws|money|cash|power|water|breath|curtains?|crowd|from|up|near|close)\b"#

    private static func has(_ pattern: String, _ text: String) -> Bool { TextPattern.captures(pattern, in: text) != nil }

    public static func read(_ raw: String, afterDrawing: Bool = false) -> RequestBrief? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard !text.isEmpty, text.count <= 2000 else { return nil }
        if let drawing = drawing(text, afterDrawing: afterDrawing) { return drawing }
        let plain = TextPattern.withoutPoliteness(text), lower = plain.lowercased()
        if needsFreshFacts(lower) { return RequestBrief(kind: .lookUp) }
        if has(#"^(?:open|launch|start up|go to|visit|bring up|åpne|start opp|gå til|besøk)\s+\S"#, lower) { return RequestBrief(kind: .open) }
        if has(#"^(?:click|press|tap|scroll|play|pause|close|quit|turn (?:on|off|up|down)|mute|unmute|rename|move|copy|trash|delete|type|fill in|sign in|download|install|trykk|klikk|bla|spill|lukk|avslutt|skru (?:av|på|opp|ned)|flytt|kopier|slett|fyll ut|last ned)\b"#, lower) { return RequestBrief(kind: .act) }
        if has(#"^(?:write|put|add|skriv|legg)\b.*\b(?:in|into|to|i|inn i|til)\s+(?:the\s+|my\s+|a\s+)?(?:notes?|notater|textedit|word|pages|document|dokument(?:et)?|field|feltet|search|søkefeltet|message|meldingen)\b"#, lower) { return RequestBrief(kind: .act) }
        return nil
    }

    /// "Update yourself" is about JARVIS, not about other apps.
    public static func asksForUpdate(_ command: String) -> Bool {
        has(#"^(?:(?:please|can you|kan du|jarvis)[, ]+)*(?:check for (?:an? )?(?:new )?(?:updates?|version)|(?:update|upgrade) (?:jarvis|yourself|the app|this app)|(?:is there|are there) (?:an? |any )?(?:new )?(?:updates?|version)(?: (?:of|for) (?:jarvis|you))?|oppdater (?:jarvis|deg(?: selv)?|appen)|(?:se|sjekk) etter oppdatering(?:er)?|(?:er|finnes) det (?:en |noen )?(?:ny )?(?:oppdatering(?:er)?|versjon))(?: please)?$"#, command)
    }

    private static func drawing(_ text: String, afterDrawing: Bool) -> RequestBrief? {
        let lower = text.lowercased()
        // Questions about drawing are answered, not drawn. "Can you draw" is a request.
        if has(#"^(?:how|why|what|who|when|where|which|is|are|does|did|hvordan|hvorfor|hva|hvem|når|hvor|hvilken|hvilke|er)\b"#, lower) && !has(#"^(?:how about|what about|what if)\b"#, lower) { return nil }
        if has(#"\b(?:do not|don't|dont|stop|ikke)\s+(?:\w+\s+)?"# + verbs + #"\b"#, lower) || has(sayings, lower) { return nil }
        if has(#"\bi\s+(?:need|have|had|love|like|want|hate|am|was|might|will)\s+(?:going\s+)?(?:to\s+)?(?:draw|paint|sketch)"#, lower) || has(#"\bpaint\s+(?:the|my|our)\s+(?:wall|walls|room|house|fence|kitchen|car|nails)\b"#, lower) { return nil }

        var found: String?, before = ""
        let direct = "\\b" + verbs + #"\s+(?:(?:and|og)\s+(?:make|draw|lag|tegn)\s+)?"# + articles + #"(.+)$"#
        let made = #"\b(?:make|create|generate|give|show|do|lag|lage|gi|vis)\s+"# + articles + #"(?:\w+\s+){0,2}?"# + pictures + #"\s+(?:of|with|showing|av|med|som viser)\s+"# + articles + #"(.+)$"#
        for pattern in [direct, made] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let whole = Range(match.range, in: text), let part = Range(match.range(at: 1), in: text) else { continue }
            found = String(text[part]); before = text[..<whole.lowerBound].lowercased(); break
        }
        guard var subject = found else {
            guard afterDrawing, text.count <= 160, !has(#"\b(?:list|calendar|mail|reminder|timer|volume|note|notes|song|music|kalender|liste|volum|notat|musikk)\b"#, lower),
                  has(#"^(?:(?:no|nei|nah|ok|okay|yes|ja|now|nå|and|og|but|men|please)[, ]+)*(?:make (?:it|him|her|the|them)|add|give (?:it|him|her|them)|remove|change|try again|again|once more|redo|bigger|smaller|more|less|put|gjør (?:den|det|han|hun)|legg til|gi (?:den|det|ham|henne)|fjern|endre|prøv igjen|igjen|en gang til|større|mindre|mer|sett)\b"#, lower) else { return nil }
            var brief = RequestBrief(kind: .redraw); brief.colors = colors(in: lower); brief.alone = true
            return brief
        }
        let after = subject
        for stop in [#"\s*[,.!?;]?\s+(?:and then|and|then|og så|og|så|deretter)\s+(?:send|email|mail|save|open|post|show|share|print|tell|play|set|put it|close|lagre|åpne|del|vis|skriv ut|fortell|spill|lukk)\b.*$"#,
                     #"\s+(?:in|on|with|using|inside|i|på|med)\s+(?:the\s+|a\s+|an\s+|my\s+|en\s+|et\s+)?(?:new\s+)?(?:google\s+)?(?:chrome|safari|firefox|edge|brave|browser|nettleser(?:en)?|web\s*site|website|site|web|nettside|nettsted|internet|nettet|canvas|excalidraw|jspaint|kleki)\b.*$"#,
                     #"\s+(?:in|on|at|using|på)\s+(?:https?://)?[a-z0-9-]+(?:\.[a-z0-9-]+)+\S*.*$"#,
                     #"[,.!?; ]+(?:please|for me|thanks|thank you|takk|for meg|vær så snill|er du snill)[.! ]*$"#] {
            subject = subject.replacingOccurrences(of: stop, with: "", options: [.regularExpression, .caseInsensitive])
        }
        subject = subject.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?;:\"“”'"))
        guard subject.count >= 2 else { return nil }
        var brief = RequestBrief(kind: .draw)
        let known = !pronouns.contains(subject.lowercased())
        brief.subject = known ? String(subject.prefix(400)) : nil
        if !known && afterDrawing { brief.kind = .redraw }
        brief.colors = colors(in: subject.lowercased())
        brief.style = ["realistic", "cartoon", "simple", "detailed", "minimal", "cute", "scary", "pixel", "anime", "realistisk", "tegneserie", "enkel", "detaljert", "søt", "skummel"].first { has("\\b" + $0 + "\\b", lower) }
        brief.place = place(in: lower)
        brief.browser = browsers.first { has("\\b" + $0.key + "\\b", lower) }?.value
        // Something else was asked for too, so the planner puts the parts together.
        let rest = has(#"\b(?:and|then|og|så|deretter)\s+(?:send|email|mail|save|post|share|print|tell|play|set|close|lagre|del|skriv ut|fortell|spill|lukk)\b"#, after)
        let other = has(#"\b(?:mail|email|calendar|weather|remind|timer|play|search|message|file|kalender|vær(?:et)?|påminn|spill|søk|melding|fil)\b"#, before)
        brief.alone = !rest && !other && (known || afterDrawing)
        return brief
    }

    private static func place(in lower: String) -> Place {
        // Only a site the user sends JARVIS to. "A logo like youtube.com" is not a place to draw.
        if let match = TextPattern.captures(#"\b(?:on|at|in|using|open|visit|to|på|i|til|åpne)\s+(?:https?://)?((?:[a-z0-9-]+\.)+(?:com|app|io|org|net|chrome|no|dev|art|me))\b"#, in: lower) { return .site(match[1]) }
        for (name, host) in [("excalidraw", "excalidraw.com"), ("jspaint", "jspaint.app"), ("js paint", "jspaint.app"), ("kleki", "kleki.com"), ("chrome canvas", "canvas.apps.chrome"), ("google canvas", "canvas.apps.chrome")] where lower.contains(name) { return .site(host) }
        if has(#"\b(?:web\s*site|website|site|nettside|nettsted)\b"#, lower) { return .site("excalidraw.com") }
        for (name, bundle) in browsers where has("\\b" + name + "\\b", lower) { return .browser(bundle) }
        return has(#"\b(?:browser|nettleser|nettleseren|google)\b"#, lower) ? .browser(nil) : .here
    }

    private static let colorNames: [(String, String)] = [("red", "red"), ("rød", "red"), ("rødt", "red"), ("røde", "red"), ("blue", "blue"), ("blå", "blue"), ("blått", "blue"), ("green", "green"), ("grønn", "green"), ("grønt", "green"), ("yellow", "yellow"), ("gul", "yellow"), ("gult", "yellow"), ("orange", "orange"), ("oransje", "orange"), ("purple", "purple"), ("lilla", "purple"), ("pink", "pink"), ("rosa", "pink"), ("black", "black"), ("svart", "black"), ("white", "white"), ("hvit", "white"), ("hvitt", "white"), ("brown", "brown"), ("brun", "brown"), ("brunt", "brown"), ("grey", "gray"), ("gray", "gray"), ("grå", "gray")]
    static func colors(in lower: String) -> [String] {
        var seen: [String] = []
        for (word, name) in colorNames where !seen.contains(name) && has("\\b" + word + "\\b", lower) { seen.append(name) }
        return seen
    }

    /// Prices, news, results and office holders change. An answer from memory would be a guess.
    private static func needsFreshFacts(_ lower: String) -> Bool {
        if has(#"\b(?:my|mine|min|mitt|mine|our|vår|calendar|kalender|mail|inbox|innboks|battery|batteri|weather|vær|været|music|musikk|playing|time is it|klokka|clipboard|utklipp|timer|reminder|you|du)\b"#, lower) { return false }
        if has(#"^(?:look up|google|search (?:for|the web)|find out|slå opp|søk (?:etter|opp)|finn ut)\b"#, lower) { return true }
        guard has(#"^(?:who|what|when|where|which|how (?:much|many|old)|is|are|did|does|has|have|hvem|hva|når|hvor|hvilken|hvilket|er|har)\b"#, lower) || lower.hasSuffix("?") else { return false }
        return has(#"\b(?:latest|newest|current|currently|right now|today|tonight|yesterday|this (?:week|month|year)|price|cost|costs|stock|score|won|news|release date|released|opening hours|open now|president|prime minister|ceo|nyeste|siste|nå|i dag|i kveld|i går|pris|koster|vant|nyheter|åpningstid\w*|statsminister|202[5-9])\b"#, lower)
    }

    /// One line for the model, so it starts from the same understanding.
    public var line: String {
        switch kind {
        case .draw: return "make a picture" + (subject.map { " of “\($0)”" } ?? "") + ". The draw tool is required."
        case .redraw: return "change the picture that was just drawn. The draw tool is required."
        case .lookUp: return "answer with facts from now. Look them up."
        case .act: return "do something on the Mac."
        case .open: return "open an app or a page. If the user also wants something done there, continue after it opened."
        }
    }

    public func isMet(by did: Set<String>) -> Bool {
        switch kind {
        case .draw, .redraw: return did.contains(AgentTool.draw.rawValue)
        case .lookUp: return !did.isDisjoint(with: Self.sources)
        case .act, .open: return !did.isEmpty
        }
    }
    private static let sources: Set<String> = ["webRead", "browser", "weather", "council", "useTool", "calendar", "mail", "recall", "system"]

    // MARK: Holding the model to it

    /// What the model has to be told before its decision counts. Nil when the decision fits the job.
    public func objection(to decision: AgentDecision, did: Set<String>, lastFailed: Bool, tried: Bool) -> String? {
        let drew = did.contains(AgentTool.draw.rawValue)
        switch decision.mode {
        case .chat where !tried:
            switch kind {
            case .draw, .redraw: return "The user wants a picture. Use the draw tool\(subject.map { " with subject “\($0)”" } ?? ". Take the subject from the conversation")."
            case .lookUp: return "This needs facts from now, and your memory is old. Use webRead with good search words first."
            case .act, .open: return "The user asked you to do this on the Mac, not to talk about it. Use act with the right tool."
            }
        case .done, .chat:
            if lastFailed { return "The last step failed, so it is not done. Try another way, or use stuck and say exactly what failed." }
            switch kind {
            case .draw, .redraw: return drew ? nil : "Nothing has been drawn yet. Use the draw tool. Opening a page or searching is not a drawing."
            case .lookUp: return did.isDisjoint(with: Self.sources) ? "You have not looked anything up yet. Use webRead first and answer from what it says." : nil
            case .act, .open: return did.isEmpty ? "Nothing has been done yet. Do it first, or use stuck and say what is in the way." : nil
            }
        case .stuck where !tried:
            return "You have not tried anything yet. Try the most likely tool first. If the target is on the screen, use observe."
        case .ask where !tried && (kind == .draw || kind == .open) && subject != nil:
            return "It is clear enough. Make a sensible choice and do it."
        default: return nil
        }
    }
}

public extension AgentTool {
    /// Arguments that must be there. A step without them would only fail on the Mac.
    var requiredArguments: [String] {
        switch self {
        case .openApp: return ["app"]
        case .browser, .webRead: return ["target"]
        case .axClick: return ["label"]
        case .axType: return ["text"]
        case .key: return ["key"]
        case .draw: return ["subject"]
        case .files: return ["query"]
        case .shell: return ["command"]
        case .appleScript: return ["source"]
        case .shortcut, .useTool: return ["name"]
        case .forge: return ["name", "code", "tests"]
        case .remind: return ["text"]
        default: return []
        }
    }
    func missing(in arguments: [String: String]) -> [String] {
        requiredArguments.filter { (arguments[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// The exact shape Gemini must answer in. The API enforces it, so a wrong tool name or a sentence instead of a step can't come back.
public enum AgentSchema {
    private static let arguments: [(String, String)] = [
        ("app", "openApp"), ("target", "browser or webRead: address or search words"), ("label", "axClick: exact text from the screen"), ("text", "axType. remind: what to say"), ("at", "remind: YYYY-MM-DD HH:MM"), ("city", "weather"),
        ("key", "key: return, tab, escape, space, up, down, left, right"), ("subject", "draw: what the picture shows"), ("details", "draw: colors, mood, surroundings"),
        ("place", "draw: here, browser or a website"), ("query", "files or recall"), ("action", "files: find, rename, delete. focus: start, stop, status"),
        ("name", "files, forge, useTool, shortcut or skillReplay"), ("command", "shell"), ("source", "listen: room or mac. appleScript: the script"), ("day", "recall or weather"),
        ("topic", "focus"), ("minutes", "focus, wait or remind"), ("question", "council"), ("input", "useTool or forge"), ("purpose", "forge"), ("code", "forge"), ("tests", "forge: a JSON array as text"), ("use", "forge")]
    /// Written as text because the order of the fields matters: the mode comes first.
    public static let decision: String = {
        let tools = AgentTool.allCases.filter(\.offeredToModel).map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        let fields = arguments.map { "\"\($0.0)\":{\"type\":\"string\",\"description\":\"\($0.1)\"}" }.joined(separator: ",")
        return "{\"type\":\"object\",\"properties\":{\"mode\":{\"type\":\"string\",\"enum\":[\"chat\",\"act\",\"ask\",\"done\",\"stuck\",\"mission\"]},\"say\":{\"type\":\"string\"},\"actions\":{\"type\":\"array\",\"maxItems\":6,\"items\":{\"type\":\"object\",\"properties\":{\"tool\":{\"type\":\"string\",\"enum\":[\(tools)]},\"arguments\":{\"type\":\"object\",\"properties\":{\(fields)}},\"irreversible\":{\"type\":\"boolean\"}},\"required\":[\"tool\",\"arguments\"]}},\"finish\":{\"type\":\"boolean\"}},\"required\":[\"mode\",\"say\"]}"
    }()
}

/// One description of what JARVIS can do, built from what is really switched on, so talking and doing never disagree.
public enum JarvisAbilities {
    public static func text(control: Bool, seesScreen: Bool, tools: [String] = []) -> String {
        """
        You are JARVIS, the user's assistant living on their Mac. This is what the app around you can really do:
        - open apps and websites, press buttons, type and press keys (\(control ? "on" : "off now; the user turns on Computer control")), run commands and shortcuts, find and rename files. It asks before anything risky.
        - draw pictures: it plans the shapes, looks at the result, improves it and shows it. It can also draw with the mouse on a drawing website.
        - set timers and reminders (“remind me at 5 to call mom”), and tell the weather for any place
        - look things up on the web, read mail and calendar, music, battery, clipboard
        - see the window in front (\(seesScreen ? "allowed" : "asks the user first")), find what was on the screen earlier, listen to a sound when asked
        - work on missions in the background, hold a focus session, ask several models at once, write small tools of its own\(tools.isEmpty ? "" : "; own tools: " + tools.prefix(12).joined(separator: ", "))
        Right now you are only talking. Never say you did, opened, sent or drew something in this reply, because nothing is done from here. If the user wants something done, tell them to say it as a request, such as “draw a dog” or “open Notes”.
        Your knowledge has a date. For news, prices or who holds a job, say it may be old and offer to look it up.
        """
    }
}
