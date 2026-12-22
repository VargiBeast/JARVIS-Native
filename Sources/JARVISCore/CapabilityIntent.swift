import Foundation

/// High-level intent classification for the unified assistant.
public enum CapabilityIntent: String, Codable, Sendable, Equatable {
    case conversation
    case computerControl
    case screenObservation
    case mixed
}

public struct ClassifiedIntent: Codable, Sendable, Equatable {
    public var intent: CapabilityIntent
    public var confidence: Double
    public var goalSummary: String
    public var suggestedAppName: String?
    public var suggestedBundleID: String?
    public var isLowRisk: Bool
    public var reason: String

    public init(
        intent: CapabilityIntent,
        confidence: Double,
        goalSummary: String,
        suggestedAppName: String? = nil,
        suggestedBundleID: String? = nil,
        isLowRisk: Bool = true,
        reason: String = ""
    ) {
        self.intent = intent
        self.confidence = min(max(confidence, 0), 1)
        self.goalSummary = goalSummary
        self.suggestedAppName = suggestedAppName
        self.suggestedBundleID = suggestedBundleID
        self.isLowRisk = isLowRisk
        self.reason = reason
    }
}

/// Deterministic first-pass classifier. LLM can refine later; this routes clearly actionable requests
/// without requiring a separate Computer UI.
public enum IntentClassifier {
    private static let knownApps: [(name: String, bundle: String, aliases: [String])] = [
        ("Google Chrome", "com.google.Chrome", ["chrome", "google chrome"]),
        ("Safari", "com.apple.Safari", ["safari"]),
        ("Firefox", "org.mozilla.firefox", ["firefox"]),
        ("Mail", "com.apple.mail", ["mail", "email"]),
        ("Messages", "com.apple.MobileSMS", ["messages", "imessage"]),
        ("Music", "com.apple.Music", ["music", "apple music"]),
        ("Spotify", "com.spotify.client", ["spotify"]),
        ("Logic Pro", "com.apple.logic10", ["logic", "logic pro"]),
        ("Final Cut Pro", "com.apple.FinalCut", ["final cut", "final cut pro"]),
        ("Xcode", "com.apple.dt.Xcode", ["xcode"]),
        ("Terminal", "com.apple.Terminal", ["terminal"]),
        ("Finder", "com.apple.finder", ["finder"]),
        ("Notes", "com.apple.Notes", ["notes"]),
        ("Calendar", "com.apple.iCal", ["calendar"]),
        ("System Settings", "com.apple.systempreferences", ["system settings", "settings", "preferences"]),
        ("Visual Studio Code", "com.microsoft.VSCode", ["vscode", "vs code", "code"]),
        ("Slack", "com.tinyspeck.slackmacgap", ["slack"]),
        ("Discord", "com.hnc.Discord", ["discord"]),
        ("Calculator", "com.apple.calculator", ["calculator"]),
        ("TextEdit", "com.apple.TextEdit", ["textedit", "text edit"])
    ]

    public static func classify(_ text: String) -> ClassifiedIntent {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var command = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        for prefix in ["jarvis ", "can you ", "could you ", "would you ", "please ", "i want you to ", "i need you to "] where command.hasPrefix(prefix) {
            command.removeFirst(prefix.count)
        }
        if command.hasSuffix(" please") { command.removeLast(7) }
        for prefix in ["open ", "launch ", "start ", "switch to ", "bring up ", "pull up "] where command.hasPrefix(prefix) {
            let target = String(command.dropFirst(prefix.count))
            let (knownApp, knownBundle) = resolveApp(in: target)
            let knownExact = knownApps.contains { $0.bundle == knownBundle && $0.aliases.contains(target) }
            let discovered = knownExact || target.contains(" and ") || SafetyPolicy.requiresApproval(for: command) ? nil : InstalledApps.resolveInstalled(target)
            let app = discovered?.name ?? knownApp, bundle = discovered?.bundleID ?? knownBundle
            let exact = knownExact || discovered != nil
            return ClassifiedIntent(intent: .computerControl, confidence: exact ? 1 : 0.6,
                goalSummary: command, suggestedAppName: app, suggestedBundleID: bundle,
                isLowRisk: exact && !SafetyPolicy.requiresApproval(for: command),
                reason: exact ? "Application activation" : "Ambiguous or compound goal")
        }
        if command.hasPrefix("click ") || command.hasPrefix("press ") {
            return ClassifiedIntent(intent: .computerControl, confidence: 0.9,
                goalSummary: command, isLowRisk: false, reason: "Button requires review")
        }
        if ["look at my screen", "look at what's on my screen", "what's on my screen",
            "whats on my screen", "what is on my screen", "describe my screen",
            "show my screen", "read my screen"].contains(command) {
            return ClassifiedIntent(intent: .screenObservation, confidence: 1,
                goalSummary: command, reason: "Accessibility summary")
        }
        let sensitive = SafetyPolicy.requiresApproval(for: trimmed)
        let goalVerbs = ["go to ", "navigate to ", "take me to ", "search ", "look up ", "find videos ", "find a website ", "find a drawing ", "show me videos ", "draw ", "sketch ", "visit "]
        if goalVerbs.contains(where: { command.hasPrefix($0) }) {
            return ClassifiedIntent(intent: .computerControl, confidence: 0.8, goalSummary: command,
                isLowRisk: false, reason: "Understand and plan the requested outcome")
        }
        let unsupported = ["delete ", "remove ", "send ", "type ", "quit ", "close ", "scroll ",
            "drag ", "rename ", "create folder "].contains { command.hasPrefix($0) }
        return ClassifiedIntent(intent: unsupported ? .computerControl : .conversation,
            confidence: 0.8, goalSummary: trimmed, isLowRisk: !sensitive && !unsupported,
            reason: unsupported ? "No verified tool available" : "General conversation")
    }

    public static func resolveApp(in lowercasedText: String) -> (String?, String?) {
        let target = lowercasedText.hasPrefix("open ") ? String(lowercasedText.dropFirst(5)) : lowercasedText
        for entry in knownApps where entry.aliases.contains(where: { target == $0 || target.hasPrefix($0 + " and ") }) {
            return (entry.name, entry.bundle)
        }
        return (nil, nil)
    }
}

public enum CompoundDesktopRequest {
    /// Only exact, non-consequential app activations qualify for an automatic
    /// multi-step sequence. All clauses must validate before the first launch.
    public static func commands(for raw: String) -> [String]? {
        var text = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["can you ", "could you ", "would you ", "please "] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        guard ["open ", "launch ", "switch to "].contains(where: { text.hasPrefix($0) }),
              !SafetyPolicy.requiresApproval(for: text) else { return nil }
        let normalized = text.replacingOccurrences(of: " and then ", with: " | ").replacingOccurrences(of: ", then ", with: " | ")
            .replacingOccurrences(of: " then ", with: " | ").replacingOccurrences(of: " and ", with: " | ")
        let parts = normalized.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard (2...4).contains(parts.count) else { return nil }
        let commands = parts.map { clause in
            ["open ", "launch ", "switch to "].contains(where: { clause.hasPrefix($0) }) ? clause : "open " + clause
        }
        guard commands.allSatisfy({ command in
            let classified = IntentClassifier.classify(command)
            return classified.intent == .computerControl && classified.isLowRisk && classified.suggestedBundleID != nil
        }) else { return nil }
        return commands
    }
}
