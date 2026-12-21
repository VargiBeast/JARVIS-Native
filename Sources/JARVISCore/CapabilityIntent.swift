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
    private static let computerVerbs = [
        "open", "launch", "start", "quit", "close", "click", "press", "type",
        "scroll", "search", "find", "switch to", "go to", "show me",
        "look at", "what's on", "whats on", "on my screen", "on the screen",
        "move", "drag", "select", "organize", "rename", "create folder"
    ]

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
        let lower = trimmed.lowercased()

        let mentionsScreen = lower.contains("screen") || lower.contains("look at") || lower.contains("what's on") || lower.contains("whats on")
        let hasComputerVerb = computerVerbs.contains { lower.contains($0) }
        let (appName, bundle) = resolveApp(in: lower)

        let lowRiskOpen = appName != nil && (
            lower.hasPrefix("open ") || lower.hasPrefix("launch ") || lower.hasPrefix("start ") ||
            lower.contains(" open ") || lower == "open \(appName!.lowercased())"
        )

        if SafetyPolicy.requiresApproval(for: trimmed) {
            return ClassifiedIntent(
                intent: hasComputerVerb || appName != nil ? .computerControl : .conversation,
                confidence: hasComputerVerb ? 0.85 : 0.55,
                goalSummary: trimmed,
                suggestedAppName: appName,
                suggestedBundleID: bundle,
                isLowRisk: false,
                reason: "Sensitive language detected"
            )
        }

        if mentionsScreen && !hasComputerVerb && appName == nil {
            return ClassifiedIntent(
                intent: .screenObservation,
                confidence: 0.8,
                goalSummary: trimmed,
                isLowRisk: true,
                reason: "Screen observation request"
            )
        }

        if appName != nil || hasComputerVerb {
            return ClassifiedIntent(
                intent: .computerControl,
                confidence: appName != nil ? 0.92 : 0.75,
                goalSummary: trimmed,
                suggestedAppName: appName,
                suggestedBundleID: bundle,
                isLowRisk: lowRiskOpen || (!SafetyPolicy.requiresApproval(for: trimmed) && !lower.contains("delete")),
                reason: appName != nil ? "Application control: \(appName!)" : "Computer interaction verbs"
            )
        }

        return ClassifiedIntent(
            intent: .conversation,
            confidence: 0.7,
            goalSummary: trimmed,
            isLowRisk: true,
            reason: "General conversation"
        )
    }

    public static func resolveApp(in lowercasedText: String) -> (String?, String?) {
        for entry in knownApps {
            for alias in entry.aliases + [entry.name.lowercased()] {
                if lowercasedText.contains(alias) {
                    return (entry.name, entry.bundle)
                }
            }
        }
        // "open <Something>" heuristic — capitalize as display name; bundle unknown
        if lowercasedText.hasPrefix("open ") {
            let rest = String(lowercasedText.dropFirst(5))
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
            if !rest.isEmpty, rest.count < 40, !rest.contains(" the ") {
                let name = rest.split(separator: " ").map { $0.capitalized }.joined(separator: " ")
                return (name, nil)
            }
        }
        return (nil, nil)
    }
}
