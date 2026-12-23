import Foundation

public enum WorkspaceKind: String, Codable, CaseIterable, Sendable {
    case mail, calendar
    public var title: String { self == .mail ? "Recent emails" : "Upcoming events" }
}

public enum WorkspaceIntent: Equatable, Sendable {
    case show(WorkspaceKind)
    case unread
    case allMail
    case refresh
    case close
    case enlarge
    case select(Int)
    case callOwner

    /// Narrow, local intent routing. Unknown or destructive requests are never
    /// converted into workspace actions by substring matches.
    public static func parse(_ raw: String, hasPanel: Bool) -> Self? {
        let value = raw.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
        let text = value.hasPrefix("jarvis ") ? String(value.dropFirst(7)) : value
        if ["call my phone", "call me", "ring my phone", "ring me", "please call me", "could you call me", "can you call me", "call me please", "give me a call", "call my mobile", "call my iphone", "call me on my phone", "call me now"].contains(text) { return .callOwner }
        let verbs = ["show ", "open ", "display ", "put up ", "pull up ", "bring up "]
        for verb in verbs where text.hasPrefix(verb) {
            let object = String(text.dropFirst(verb.count))
            if ["my recent emails", "recent emails", "my emails", "my mails", "my mail", "my inbox", "inbox", "emails", "gmail", "my gmail", "google mail"].contains(object) { return .show(.mail) }
            if ["my calendar", "calendar", "my upcoming events", "upcoming events", "my schedule", "my agenda"].contains(object) { return .show(.calendar) }
        }
        guard hasPanel else { return nil }
        if ["only unread", "show unread", "show only unread", "only unread emails"].contains(text) { return .unread }
        if ["show all", "show all emails", "all emails"].contains(text) { return .allMail }
        if ["refresh", "refresh this", "refresh that panel", "refresh panel"].contains(text) { return .refresh }
        if ["close panel", "close that panel", "close this panel", "close it"].contains(text) { return .close }
        if ["make it bigger", "make that panel bigger", "enlarge panel"].contains(text) { return .enlarge }
        for (index, ordinal) in ["first", "second", "third", "fourth", "fifth"].enumerated() {
            if ["open the \(ordinal) email", "show the \(ordinal) email", "select the \(ordinal) email"].contains(text) { return .select(index) }
        }
        return nil
    }
}

/// Provider data is displayed as inert text; it cannot declare actions.
public struct WorkspaceRow: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let detail: String
    public let unread: Bool
    public let sender: String?
    public let date: Date?
    public let category: String?
    public let preview: String?
    public let important: Bool?
    public let end: Date?
    public init(id: String, title: String, subtitle: String, detail: String, unread: Bool = false, sender: String? = nil, date: Date? = nil, category: String? = nil, preview: String? = nil, important: Bool? = nil, end: Date? = nil) {
        self.id = id; self.title = title; self.subtitle = subtitle; self.detail = detail; self.unread = unread
        self.sender = sender; self.date = date; self.category = category; self.preview = preview; self.important = important; self.end = end
    }
}
