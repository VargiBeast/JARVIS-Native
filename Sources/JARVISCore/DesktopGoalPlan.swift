import Foundation

/// Bounded, inert model output. No scripts, shell, arbitrary keystrokes or network APIs.
public struct DesktopGoalPlan: Codable, Sendable {
    public struct Step: Codable, Sendable {
        public enum Kind: String, Codable, Sendable { case openApp, openSite, searchWeb, searchVideo, draw }
        public let kind: Kind
        public let target: String
        public var paths: [DrawingPath]? = nil
        public init(kind: Kind, target: String, paths: [DrawingPath]? = nil) {
            self.kind = kind; self.target = target; self.paths = paths
        }
        public var description: String {
            switch kind {
            case .openApp: "Open " + target
            case .openSite: "Open " + target
            case .searchWeb: "Search Google for " + target
            case .searchVideo: "Search YouTube for " + target
            case .draw: "Draw " + target + " in the browser"
            }
        }
    }
    public struct DrawingPath: Codable, Sendable {
        public let d: String
        public let fill: String
        public let stroke: String
        public let width: Double
        public var valid: Bool {
            // SVG path geometry only, no markup, URL references, CSS or events.
            !d.isEmpty && d.count <= 900 && d.range(of: #"^[Mm][MmLlHhVvCcSsQqTtAaZz0-9., +\-]+$"#, options: .regularExpression) != nil &&
            [fill, stroke].allSatisfy { $0 == "none" || $0.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil } &&
            width.isFinite && (0...18).contains(width)
        }
    }
    public let steps: [Step]
    public var clarification: String?
    public init(steps: [Step], clarification: String? = nil) { self.steps = steps; self.clarification = clarification }

    public static func permitsPlanning(_ goal: String) -> Bool {
        let words = Set(goal.lowercased().split { !$0.isLetter }.map(String.init))
        return !SafetyPolicy.requiresApproval(for: goal) &&
            words.isDisjoint(with: ["send","call","ring","upload","submit","install","download","execute","run","transfer","checkout","login","sign","subscribe","order","rename","delete","erase","post","quit","close","password"])
    }
    public func valid(for goal: String) -> Bool {
        guard Self.permitsPlanning(goal), steps.count <= 5,
              (clarification?.count ?? 0) <= 300 else { return false }
        if steps.isEmpty { return clarification?.isEmpty == false }
        guard clarification == nil || clarification == "" else { return false }
        return steps.allSatisfy { step in
            !step.target.isEmpty && step.target.count <= 400 &&
            !step.target.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) &&
            (step.kind == .draw ? (step.paths.map { (1...55).contains($0.count) && $0.allSatisfy(\.valid) } ?? false) : step.paths == nil) &&
            (step.kind != .openSite || Self.siteURL(step.target, goal: goal) != nil) &&
            (step.kind != .openApp || { let intent = IntentClassifier.classify("Open " + step.target); return intent.isLowRisk && intent.suggestedBundleID != nil }())
        }
    }
    public static func decode(_ data: Data, goal: String) -> Self? {
        guard data.count <= 64_000, let plan = try? JSONDecoder().decode(Self.self, from: data), plan.valid(for: goal) else { return nil }
        return plan
    }

    public static func siteURL(_ target: String, goal: String) -> URL? {
        let name = target.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let known = ["google":"www.google.com", "youtube":"www.youtube.com", "wikipedia":"www.wikipedia.org",
                     "gmail":"mail.google.com", "github":"github.com", "canvas":"canvas.apps.chrome",
                     "google canvas":"canvas.apps.chrome", "google maps":"maps.google.com"]
        if let host = known[name] { return URL(string: "https://" + host) }
        let candidate = name.hasPrefix("https://") ? name : "https://" + name
        guard let components = URLComponents(string: candidate), components.scheme == "https",
              let host = components.host, host.contains("."), components.port == nil,
              components.user == nil, components.password == nil, components.query == nil, components.fragment == nil,
              (components.path.isEmpty || components.path == "/"),
              host.range(of: #"^[a-z0-9-]+(?:\.[a-z0-9-]+)+\.[a-z]{2,}$|^[a-z0-9-]+\.[a-z]{2,}$"#, options: .regularExpression) != nil,
              !host.hasSuffix(".local"), !host.hasSuffix(".internal"),
              goal.lowercased().contains(host) else { return nil }
        return components.url
    }
    public static func searchURL(_ query: String, video: Bool) -> URL? {
        var url = URLComponents()
        url.scheme = "https"; url.host = video ? "www.youtube.com" : "www.google.com"
        url.path = video ? "/results" : "/search"
        url.queryItems = [.init(name: video ? "search_query" : "q", value: query)]
        return url.url
    }
    /// A reliable fast path for direct search requests, even if the model is offline.
    /// Complex goals use the model rather than stretching this parser.
    public static func direct(_ goal: String) -> Self? {
        guard permitsPlanning(goal) else { return nil }
        let cleaned = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        guard !lower.contains(" then "), !lower.contains(" and draw "), !lower.contains(" and open "), !lower.contains(" and sketch "), !lower.contains(" and create ") else { return nil }
        let video = lower.contains("youtube") || lower.contains("youtbe") || lower.contains("youtub")
        let patterns = ["search for ", "search ", "look up ", "find videos about ", "find videos of "]
        for marker in patterns {
            guard let range = lower.range(of: marker) else { continue }
            let prefix = lower[..<range.lowerBound]
            guard prefix.isEmpty || prefix.contains("google") || video || prefix == "please " || prefix == "can you " else { continue }
            var query = String(cleaned.dropFirst(lower.distance(from: lower.startIndex, to: range.upperBound))).trimmingCharacters(in: .whitespacesAndNewlines)
            query = query.replacingOccurrences(of: #"^(?:the (?:web|internet)|online|google|youtube) for "#, with: "", options: [.regularExpression, .caseInsensitive])
            // "Search my email for the dentist" is about the user's own things. It must never be sent to Google.
            guard query.range(of: #"^(?:through |in )?(?:my|mine|our|this|the (?:mail|email|inbox|calendar|notes|files?|page|document))\b"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
            guard !query.isEmpty, !query.lowercased().contains(" and "), !query.lowercased().contains(" on youtube"), !query.lowercased().contains(" on google") else { continue }
            let plan = Self(steps: [.init(kind: video ? .searchVideo : .searchWeb, target: query)])
            if plan.valid(for: goal) { return plan }
        }
        for prefix in ["open ", "go to ", "navigate to ", "take me to "] where lower.hasPrefix(prefix) {
            let target = String(cleaned.dropFirst(prefix.count))
            let corrected = ["youtbe", "youtub"].contains(target.lowercased()) ? "youtube" : target
            if siteURL(corrected, goal: goal) != nil { return Self(steps: [.init(kind: .openSite, target: corrected)]) }
        }
        return nil
    }
    /// Explicit multi-step goals can be validated without waiting for the model.
    /// All steps must qualify before the first launch; an ambiguous clause falls
    /// back to the semantic planner instead of running a partial sequence.
    public static func directSequence(_ goal: String) -> Self? {
        guard permitsPlanning(goal) else { return nil }
        let clauses = goal.replacingOccurrences(of: #"(?i)\s+(?:and then|then)\s+"#, with: " | ", options: .regularExpression)
        let parts = clauses.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard (2...5).contains(parts.count) else { return nil }
        var steps: [Step] = []
        for part in parts {
            if let direct = direct(part), direct.steps.count == 1 {
                steps.append(direct.steps[0]); continue
            }
            let intent = IntentClassifier.classify(part)
            guard intent.intent == .computerControl, intent.isLowRisk, intent.suggestedBundleID != nil,
                  let app = intent.suggestedAppName else { return nil }
            steps.append(.init(kind: .openApp, target: app))
        }
        let result = Self(steps: steps)
        return result.valid(for: goal) ? result : nil
    }
    public static func drawingHTML(_ paths: [DrawingPath]) -> String? {
        guard (1...55).contains(paths.count), paths.allSatisfy(\.valid) else { return nil }
        let shapes = paths.map { "<path d=\"\($0.d)\" fill=\"\($0.fill)\" stroke=\"\($0.stroke)\" stroke-width=\"\($0.width)\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>" }.joined()
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'"><title>JARVIS drawing</title>
        <style>body{margin:0;background:#111927;color:#d7e9ff;font:16px system-ui;display:grid;place-items:center;min-height:100vh}main{width:min(85vw,800px)}svg{width:100%;background:#fff;border-radius:24px;box-shadow:0 20px 80px #0008}p{opacity:.7}</style></head>
        <body><main><p>JARVIS · Original AI drawing</p><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 600">\(shapes)</svg></main></body></html>
        """
    }
}
