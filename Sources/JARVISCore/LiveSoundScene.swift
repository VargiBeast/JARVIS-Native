import Foundation

/// Short-lived on-device evidence. Labels are probabilistic, never commands,
/// identities, emotions or verified facts. Nothing here is saved to disk.
public struct LiveSoundObservation: Equatable, Sendable {
    public let label: String
    public let confidence: Double
    public let observedAt: Double
    public init(label: String, confidence: Double, observedAt: Double) {
        self.label = label
        self.confidence = confidence
        self.observedAt = observedAt
    }
    public var displayLabel: String {
        label.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    }
}

public struct LiveSoundScene: Equatable, Sendable {
    public let available: Bool
    public let observations: [LiveSoundObservation]
    public init(available: Bool, observations: [LiveSoundObservation] = []) {
        self.available = available; self.observations = observations
    }
    public func recent(at now: Double, maximumAge: Double = 8) -> [LiveSoundObservation] {
        let valid = observations.filter {
            !$0.label.isEmpty && $0.label.count <= 80 && $0.confidence.isFinite &&
            $0.confidence >= 0.55 && $0.confidence <= 1 &&
            $0.observedAt.isFinite && now >= $0.observedAt && now - $0.observedAt <= maximumAge
        }.sorted { $0.confidence > $1.confidence }
        var seen = Set<String>()
        return Array(valid.filter { seen.insert($0.label).inserted }.prefix(3))
    }
    public func report(at now: Double) -> String {
        guard available else { return "Local sound recognition is unavailable. I can still listen for speech." }
        let labels = recent(at: now)
        guard !labels.isEmpty else { return "I haven't recognized a sound confidently in the last few seconds." }
        return "My on-device audio classifier recently detected possible " +
            labels.map { "\($0.displayLabel) (\(Int($0.confidence * 100))% confidence)" }.joined(separator: ", ") +
            ". These are sound estimates, not certain identifications."
    }
    public static func isQuestion(_ text: String) -> Bool {
        let value = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return ["what can you hear", "what do you hear", "what sounds can you hear", "what sounds do you hear",
                "what sound do you hear", "describe what you hear", "what did you hear",
                "hva hører du", "hva kan du høre"].contains(value)
    }
}
