import Foundation

/// A goal JARVIS keeps working on in the background.
public struct Mission: Codable, Identifiable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case proposed, running, waiting, needsApproval, asking, done, failed, stopped }
    public let id: UUID
    public var goal: String
    public var plan: String
    public let createdAt: Date
    public var updatedAt: Date
    public var status: Status
    public var state: AgentRunState

    public init(goal: String, plan: String, state: AgentRunState, status: Status = .proposed, now: Date = .now) {
        id = UUID(); self.goal = goal; self.plan = plan; createdAt = now; updatedAt = now
        self.status = status; self.state = state
    }
    public var isActive: Bool { [.running, .waiting].contains(status) }
    public var isFinished: Bool { [.done, .failed, .stopped].contains(status) }

    public mutating func apply(_ result: AgentRunState, now: Date = .now) {
        state = result; updatedAt = now
        switch result.status {
        case .running: status = .running
        case .sleeping: status = .waiting
        case .needsApproval: status = .needsApproval
        case .asking: status = .asking
        case .done, .chat, .mission: status = .done
        case .failed, .unavailable: status = .failed
        case .cancelled: break
        }
    }
}

public enum MissionPolicy {
    /// Missions run while the user works, so they never touch the screen, mouse or keyboard.
    public static func allows(_ tool: AgentTool) -> Bool {
        switch tool {
        case .webRead, .wait, .calendar, .mail, .weather, .music, .phoneBattery, .system, .catchUp, .files, .shell, .skillList, .remind: return true
        default: return false
        }
    }
}

/// Addresses the web reader may open. Local machines and private networks are refused.
public enum WebAddress {
    public static func isPublic(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), host.contains("."), !host.contains(":") else { return false }
        if host.hasSuffix(".local") || host.hasSuffix(".internal") || host.hasSuffix(".localhost") || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") { return false }
        // Any purely numeric host is an IP address; public sites have names.
        return host.contains(where: \.isLetter)
    }

    public static func target(_ raw: String) -> URL? {
        guard let url = BrowserTarget.url(for: raw) else { return nil }
        guard url.host == "www.google.com", url.path == "/search",
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value else { return url }
        // A plain HTML results page the reader can understand.
        var search = URLComponents(string: "https://html.duckduckgo.com/html/")
        search?.queryItems = [.init(name: "q", value: query)]
        return search?.url
    }
}

public enum WebText {
    public static func extract(html: String, limit: Int = 8000) -> String {
        func replace(_ text: String, _ pattern: String, _ value: String) -> String {
            text.replacingOccurrences(of: pattern, with: value, options: [.regularExpression, .caseInsensitive])
        }
        var text = replace(html, #"<!--[\s\S]*?-->"#, " ")
        for tag in ["script", "style", "noscript", "svg", "template"] { text = replace(text, "<\(tag)\\b[\\s\\S]*?</\(tag)>", " ") }
        text = links(text)
        text = replace(text, #"</(p|div|li|h[1-6]|tr|section|article)>|<br\s*/?>"#, "\n")
        text = replace(text, #"<[^>]{0,2000}>"#, " ")
        for (entity, value) in ["&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&lt;": "<", "&gt;": ">", "&amp;": "&"] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        text = replace(text, #"[ \t\r]+"#, " ")
        text = replace(text, #"\s*\n\s*"#, "\n")
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
    }

    /// Keeps useful addresses beside their words so the model can open the next page.
    private static func links(_ html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<a\b[^>]{0,1500}?href="([^"]{1,1200})"[^>]{0,1500}>([\s\S]{0,600}?)</a>"#, options: .caseInsensitive) else { return html }
        var result = "", position = html.startIndex, count = 0
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let whole = Range(match.range, in: html), let href = Range(match.range(at: 1), in: html), let words = Range(match.range(at: 2), in: html) else { continue }
            result += html[position..<whole.lowerBound]
            position = whole.upperBound
            var address = html[href].replacingOccurrences(of: "&amp;", with: "&")
            if address.contains("duckduckgo.com/l/"),
               let real = URLComponents(string: address.hasPrefix("//") ? "https:" + address : address)?.queryItems?.first(where: { $0.name == "uddg" })?.value { address = real }
            result += html[words]
            if address.hasPrefix("https://"), address.count < 300, count < 40 { result += " (\(address)) "; count += 1 }
        }
        return result + html[position...]
    }
}
