import Foundation

public struct FocusSession: Equatable, Sendable {
    public var topic: String
    public var workApps: Set<String>
    public var startedAt: Date
    public var endsAt: Date
    public private(set) var held: [String] = []
    public private(set) var drifts = 0
    private var awaySince: Date?
    private var lastNudge: Date?

    public init(topic: String, workApps: Set<String>, minutes: Int, now: Date) {
        self.topic = topic; self.workApps = workApps; startedAt = now
        endsAt = now.addingTimeInterval(Double(min(480, max(1, minutes))) * 60)
    }

    public mutating func hold(_ text: String) {
        guard !held.contains(text) else { return }
        held.append(text)
        if held.count > 20 { held.removeFirst() }
    }

    /// True when it is time for one gentle reminder.
    public mutating func shouldNudge(bundleID: String, title: String, now: Date) -> Bool {
        guard FocusPolicy.isDistraction(bundleID: bundleID, title: title, session: self) else { awaySince = nil; return false }
        let since = awaySince ?? now
        awaySince = since
        guard now.timeIntervalSince(since) >= 45, lastNudge.map({ now.timeIntervalSince($0) >= 300 }) ?? true else { return false }
        lastNudge = now; drifts += 1
        return true
    }

    public func report(_ now: Date) -> String {
        let minutes = max(1, Int(now.timeIntervalSince(startedAt) / 60))
        var text = "\(minutes) minute\(minutes == 1 ? "" : "s") on \(topic). " + (drifts == 0 ? "You stayed on it." : "You drifted off \(drifts == 1 ? "once" : "\(drifts) times").")
        if !held.isEmpty { text += "\n\nWhile you worked:\n" + held.map { "• " + $0 }.joined(separator: "\n") }
        return text
    }
}

public enum FocusPolicy {
    private static let sites = ["youtube", "instagram", "tiktok", "reddit", "netflix", "twitch", "facebook", "snapchat", "hbo max", "viaplay", "disney+", "prime video", "9gag"]
    private static let apps = ["discord", "steam", "epicgames", "battle.net", "minecraft", "roblox", "com.apple.tv", "tiktok", "netflix"]

    /// Only well-known distractions count. Anything else might be part of the work.
    public static func isDistraction(bundleID: String, title: String, session: FocusSession) -> Bool {
        let bundle = bundleID.lowercased(), title = title.lowercased(), topic = session.topic.lowercased()
        let words = topic.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 4 }
        if words.contains(where: title.contains) { return false }
        if let site = sites.first(where: title.contains) { return !topic.contains(site) }
        if title.hasSuffix("/ x") || title.contains(" on x: ") { return !words.contains("twitter") }
        guard let app = apps.first(where: bundle.contains) else { return false }
        return !session.workApps.contains(bundleID) && !topic.contains(app)
    }
}
