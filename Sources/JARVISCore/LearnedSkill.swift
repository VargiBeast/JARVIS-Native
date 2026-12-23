import Foundation

public struct SkillStep: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var intent: String
    public var appBundleID: String?
    public var appName: String?
    public var elementRole: String?
    public var elementLabel: String?
    public var typedText: String?
    public var filePath: String?
    public var narration: String?
    public var fallbackPoint: ScreenPoint?

    public init(
        id: UUID = UUID(),
        intent: String,
        appBundleID: String? = nil,
        appName: String? = nil,
        elementRole: String? = nil,
        elementLabel: String? = nil,
        typedText: String? = nil,
        filePath: String? = nil,
        narration: String? = nil,
        fallbackPoint: ScreenPoint? = nil
    ) {
        self.id = id
        self.intent = intent
        self.appBundleID = appBundleID
        self.appName = appName
        self.elementRole = elementRole
        self.elementLabel = elementLabel
        self.typedText = typedText
        self.filePath = filePath
        self.narration = narration
        self.fallbackPoint = fallbackPoint
    }
}

public struct LearnedSkill: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var summary: String
    public var parameters: [String]
    public var steps: [SkillStep]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String,
        parameters: [String] = [],
        steps: [SkillStep] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.parameters = parameters
        self.steps = steps
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func adapted(request: String) -> LearnedSkill {
        var copy = self
        let month = Self.month(in: request)
        copy.steps = steps.map { step in
            var next = step
            if let month {
                next.filePath = step.filePath?.replacingOccurrences(of: #"\b(january|february|march|april|may|june|july|august|september|october|november|december|januar|februar|mars|april|mai|juni|juli|august|september|oktober|november|desember)\b"#, with: month, options: [.regularExpression, .caseInsensitive])
                next.typedText = step.typedText?.replacingOccurrences(of: #"\b(january|february|march|april|may|june|july|august|september|october|november|december|januar|februar|mars|april|mai|juni|juli|august|september|oktober|november|desember)\b"#, with: month, options: [.regularExpression, .caseInsensitive])
            }
            return next
        }
        return copy
    }

    public static func month(in request: String) -> String? {
        let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
                      "januar", "februar", "mars", "mai", "juni", "juli", "oktober", "desember"]
        let lower = request.lowercased()
        return months.first { lower.contains($0) }
    }

    public static func suggestedName(from narration: String, steps: [SkillStep]) -> String {
        let text = SpeechNormalizer.normalize(narration)
        if text.lowercased().contains("invoice") || text.lowercased().contains("faktura") { return "File invoice" }
        if let app = steps.compactMap(\.appName).first { return "Work in \(app)" }
        return text.isEmpty ? "Learned skill" : String(text.prefix(42))
    }
}
