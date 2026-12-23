import Foundation

/// Turns messy spoken text into a stable utterance the interpreter can read.
/// Fillers, false starts and mid-sentence repairs are resolved here so later
/// stages see the intended request rather than the raw transcript.
public enum SpeechNormalizer {
    private static let fillers = [
        "uh", "um", "uhm", "ah", "eh", "øh", "öh", "hmm", "mm",
        "liksom", "altså", "altsaa", "på en måte", "you know", "i mean",
        "kind of", "sort of", "basically", "actually wait"
    ]

    public static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        text = text.replacingOccurrences(of: "’", with: "'")
        text = repairSelfCorrection(text)
        text = stripFillers(text)
        text = collapseWhitespace(text)
        return text
    }

    public static func tokens(_ raw: String) -> [String] {
        normalize(raw).lowercased()
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// "open Safari, no, Chrome" / "åpne Safari, nei, Chrome" keeps the repair.
    public static func repairSelfCorrection(_ raw: String) -> String {
        let markers = [
            ", no, ", " no, ", ", nei, ", " nei, ", ", wait, ", " wait, ",
            ", sorry, ", " sorry, ", ", rather, ", " rather ",
            ", I mean, ", " I mean, ", ", jeg mente, ", " jeg mente "
        ]
        var text = raw
        for marker in markers {
            if let range = text.range(of: marker, options: [.caseInsensitive, .backwards]) {
                let repaired = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !repaired.isEmpty else { continue }
                let head = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let verbs = ["open", "launch", "start", "åpne", "apne", "click", "press", "type", "skriv"]
                let headWords = head.lowercased().split(separator: " ").map(String.init)
                if let verb = verbs.first(where: { headWords.contains($0) }),
                   !verbs.contains(where: { repaired.lowercased().hasPrefix($0 + " ") || repaired.lowercased() == $0 }) {
                    text = verb + " " + repaired
                } else {
                    text = repaired
                }
            }
        }
        return text
    }

    private static func stripFillers(_ raw: String) -> String {
        // Keep the original capitals: they matter in typed text and file names.
        var text = " " + raw + " "
        for filler in fillers.sorted(by: { $0.count > $1.count }) {
            text = text.replacingOccurrences(of: " \(filler) ", with: " ", options: .caseInsensitive)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collapseWhitespace(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Short-lived references from the current conversation so "open it" and
/// "do the same for Thursday" can resolve without repeating the noun.
public struct ConversationFocus: Equatable, Sendable {
    public var lastApp: String?
    public var lastFile: String?
    public var lastPerson: String?
    public var lastDatePhrase: String?
    public var lastSkill: String?
    public var lastTopic: String?
    public var lastUtterance: String?
    public var candidates: [String]

    public init(
        lastApp: String? = nil,
        lastFile: String? = nil,
        lastPerson: String? = nil,
        lastDatePhrase: String? = nil,
        lastSkill: String? = nil,
        lastTopic: String? = nil,
        lastUtterance: String? = nil,
        candidates: [String] = []
    ) {
        self.lastApp = lastApp
        self.lastFile = lastFile
        self.lastPerson = lastPerson
        self.lastDatePhrase = lastDatePhrase
        self.lastSkill = lastSkill
        self.lastTopic = lastTopic
        self.lastUtterance = lastUtterance
        self.candidates = candidates
    }
}
