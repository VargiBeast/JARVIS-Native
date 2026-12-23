import Foundation

public enum AwarenessCategory: String, Codable, Sendable, CaseIterable {
    case calendar, mail, screen, system, phone, activity
}

public enum AwarenessReply: String, Codable, Sendable {
    case yes, no, notNow
}

public struct AwarenessEvent: Equatable, Sendable {
    public var id: String
    public var title: String
    public var startsAt: Date
    public var endsAt: Date?
    public init(id: String, title: String, startsAt: Date, endsAt: Date? = nil) {
        self.id = id; self.title = title; self.startsAt = startsAt; self.endsAt = endsAt
    }
}

public struct AwarenessSnapshot: Equatable, Sendable {
    public var now: Date
    public var events: [AwarenessEvent]
    public var unreadImportantMail: Int
    public var frontmostApp: String?
    public var frontmostWindow: String?
    public var memoryUsedFraction: Double?
    public var heaviestApp: String?
    public var diskFreeFraction: Double?
    public var phoneBatteryPercent: Int?
    public var repeatedFailure: String?
    public var repeatedFailureCount: Int
    public var inMeeting: Bool
    public var focusActive: Bool
    public var screenSharing: Bool
    public var quietHours: Bool
    public var userBusy: Bool

    public init(
        now: Date = .now,
        events: [AwarenessEvent] = [],
        unreadImportantMail: Int = 0,
        frontmostApp: String? = nil,
        frontmostWindow: String? = nil,
        memoryUsedFraction: Double? = nil,
        heaviestApp: String? = nil,
        diskFreeFraction: Double? = nil,
        phoneBatteryPercent: Int? = nil,
        repeatedFailure: String? = nil,
        repeatedFailureCount: Int = 0,
        inMeeting: Bool = false,
        focusActive: Bool = false,
        screenSharing: Bool = false,
        quietHours: Bool = false,
        userBusy: Bool = false
    ) {
        self.now = now
        self.events = events
        self.unreadImportantMail = unreadImportantMail
        self.frontmostApp = frontmostApp
        self.frontmostWindow = frontmostWindow
        self.memoryUsedFraction = memoryUsedFraction
        self.heaviestApp = heaviestApp
        self.diskFreeFraction = diskFreeFraction
        self.phoneBatteryPercent = phoneBatteryPercent
        self.repeatedFailure = repeatedFailure
        self.repeatedFailureCount = repeatedFailureCount
        self.inMeeting = inMeeting
        self.focusActive = focusActive
        self.screenSharing = screenSharing
        self.quietHours = quietHours
        self.userBusy = userBusy
    }
}

public struct AwarenessOffer: Equatable, Sendable, Identifiable {
    public var id: String
    public var category: AwarenessCategory
    public var speech: String
    public var reason: String
    public var action: String
    public var arguments: [String: String]
    public init(id: String, category: AwarenessCategory, speech: String, reason: String, action: String, arguments: [String: String] = [:]) {
        self.id = id; self.category = category; self.speech = speech; self.reason = reason; self.action = action; self.arguments = arguments
    }
}

public struct AwarenessPreferences: Equatable, Codable, Sendable {
    public var enabled: Bool
    public var categories: [String: Bool]
    public var minimumInterval: TimeInterval
    public var hourlyLimit: Int
    public init(enabled: Bool = true, categories: [String: Bool] = [:], minimumInterval: TimeInterval = 480, hourlyLimit: Int = 4) {
        self.enabled = enabled
        self.categories = categories
        self.minimumInterval = minimumInterval
        self.hourlyLimit = hourlyLimit
    }
    public func allows(_ category: AwarenessCategory) -> Bool {
        enabled && (categories[category.rawValue] ?? true)
    }
}

public struct AwarenessLearning: Equatable, Codable, Sendable {
    public var scores: [String: Double]
    public var snoozedUntil: Date?
    public init(scores: [String: Double] = [:], snoozedUntil: Date? = nil) {
        self.scores = scores
        self.snoozedUntil = snoozedUntil
    }
    public func score(for category: AwarenessCategory) -> Double { scores[category.rawValue] ?? 0.55 }
    public mutating func record(_ reply: AwarenessReply, category: AwarenessCategory, now: Date = .now) {
        let current = score(for: category)
        switch reply {
        case .yes: scores[category.rawValue] = min(1, current + 0.12)
        case .no: scores[category.rawValue] = max(0.05, current - 0.18)
        case .notNow:
            scores[category.rawValue] = max(0.1, current - 0.06)
            snoozedUntil = now.addingTimeInterval(45 * 60)
        }
    }
}

public struct AwarenessObservation: Equatable, Codable, Sendable, Identifiable {
    public var id: String
    public var at: Date
    public var category: AwarenessCategory
    public var summary: String
    public var spoke: Bool
    public var reason: String
    public init(id: String = UUID().uuidString, at: Date = .now, category: AwarenessCategory, summary: String, spoke: Bool, reason: String) {
        self.id = id; self.at = at; self.category = category; self.summary = summary; self.spoke = spoke; self.reason = reason
    }
}

/// Decides whether JARVIS should speak unprompted. Rules stay local and
/// deterministic so CI can prove quiet conditions, rate limits and learning.
public enum AwarenessEngine {
    public static let repeatInterval: TimeInterval = 3 * 60 * 60
    /// A late "yes" must not trigger an offer the user has forgotten.
    public static let replyWindow: TimeInterval = 5 * 60

    public static func quietReason(_ snapshot: AwarenessSnapshot, learning: AwarenessLearning, preferences: AwarenessPreferences) -> String? {
        if !preferences.enabled { return "Awareness is off." }
        if snapshot.quietHours { return "Quiet hours." }
        if snapshot.inMeeting { return "A meeting is in progress." }
        if snapshot.focusActive { return "Focus is on." }
        if snapshot.screenSharing { return "Screen sharing or presenting." }
        if snapshot.userBusy { return "The user is already talking with JARVIS." }
        if let until = learning.snoozedUntil, until > snapshot.now { return "Snoozed after not now." }
        return nil
    }

    public static func rateLimited(now: Date, lastSpoke: Date?, spokenInLastHour: Int, preferences: AwarenessPreferences) -> String? {
        if spokenInLastHour >= preferences.hourlyLimit { return "Hourly interruption limit reached." }
        if let lastSpoke, now.timeIntervalSince(lastSpoke) < preferences.minimumInterval { return "Waiting before the next interruption." }
        return nil
    }

    public static func propose(_ snapshot: AwarenessSnapshot, learning: AwarenessLearning, preferences: AwarenessPreferences,
                               recentOffers: [String: Date] = [:]) -> AwarenessOffer? {
        let candidates = candidates(snapshot).filter { offer in
            // The same condition is offered once, then left alone for a while.
            if let last = recentOffers[offer.id], snapshot.now.timeIntervalSince(last) < repeatInterval { return false }
            return preferences.allows(offer.category) && learning.score(for: offer.category) >= 0.28
        }
        return candidates.max { learning.score(for: $0.category) < learning.score(for: $1.category) }
    }

    public static func candidates(_ snapshot: AwarenessSnapshot) -> [AwarenessOffer] {
        var offers: [AwarenessOffer] = []
        let presentationApps = ["keynote", "powerpoint", "preview", "pages"]
        for event in snapshot.events {
            let minutes = event.startsAt.timeIntervalSince(snapshot.now) / 60
            guard (0...12).contains(minutes) else { continue }
            let front = (snapshot.frontmostApp ?? "").lowercased()
            let window = (snapshot.frontmostWindow ?? "").lowercased()
            let looksLikeDeck = presentationApps.contains(where: { front.contains($0) }) || window.contains("presentation") || window.contains(event.title.lowercased())
            let title = event.title.lowercased()
            let needsDeck = ["presentation", "presentasjon", "pitch", "demo", "keynote"].contains { title.contains($0) }
            if !needsDeck {
                offers.append(.init(
                    id: "meeting-\(event.id)",
                    category: .calendar,
                    speech: "Your meeting \(event.title) starts in \(max(1, Int(minutes.rounded()))) minutes — want a quick brief?",
                    reason: "Calendar event starts within 12 minutes.",
                    action: "meetingBrief",
                    arguments: ["event": event.title]
                ))
            } else if !looksLikeDeck {
                offers.append(.init(
                    id: "meeting-\(event.id)",
                    category: .calendar,
                    speech: "Your meeting \(event.title) starts in \(max(1, Int(minutes.rounded()))) minutes — open Keynote?",
                    reason: "Calendar event starts within 12 minutes and the frontmost app is not a presentation.",
                    action: "openApp",
                    arguments: ["app": "Keynote", "event": event.title]
                ))
            }
        }
        if snapshot.repeatedFailureCount >= 5, let failure = snapshot.repeatedFailure, !failure.isEmpty {
            offers.append(.init(
                id: "failure-\(failure)",
                category: .activity,
                speech: "You've hit the same error \(snapshot.repeatedFailureCount) times — want me to look?",
                reason: "The same failure repeated at least five times.",
                action: "chat",
                arguments: ["prompt": "Look at this repeated error and suggest a fix: \(failure)"]
            ))
        }
        if let memory = snapshot.memoryUsedFraction, memory >= 0.90 {
                        offers.append(.init(
                id: "memory",
                category: .system,
                speech: "This Mac is at \(Int((memory * 100).rounded()))% memory\(snapshot.heaviestApp.map { ", mostly " + $0 } ?? "") — open Activity Monitor?",
                reason: "Memory use is at least 90%.",
                action: "openApp",
                arguments: ["app": "Activity Monitor"]
            ))
        }
        if let disk = snapshot.diskFreeFraction, disk <= 0.08 {
            offers.append(.init(
                id: "disk",
                category: .system,
                speech: "The disk is almost full — open Storage settings?",
                reason: "Free disk space is 8% or less.",
                action: "storage"
            ))
        }
        if snapshot.unreadImportantMail >= 3 {
            offers.append(.init(
                id: "mail",
                category: .mail,
                speech: "You have \(snapshot.unreadImportantMail) unread important messages — open the inbox?",
                reason: "Several important or starred messages are unread.",
                action: "mail"
            ))
        }
        if let battery = snapshot.phoneBatteryPercent, battery <= 15 {
            offers.append(.init(
                id: "phone",
                category: .phone,
                speech: "Your iPhone is at \(battery)% — remind you in 15 minutes to charge it?",
                reason: "The paired iPhone reported a low battery.",
                action: "chargeReminder"
            ))
        }
        return offers
    }

    public static func reply(from raw: String) -> AwarenessReply? {
        let text = SpeechNormalizer.normalize(raw).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        if ["not now", "later", "ikke nå", "ikke na", "ikke nu"].contains(text) { return .notNow }
        if ConfirmationSpeech.isYes(text) { return .yes }
        if ConfirmationSpeech.isNo(text) { return .no }
        return nil
    }
}
