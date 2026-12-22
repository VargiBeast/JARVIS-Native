import Foundation

/// Pure local detection: two short, high-crest impulses, separated by quiet.
public struct ClapDetector: Sendable {
    public var sensitivity: Double
    public var maximumGap: TimeInterval
    private var noise = 0.008
    private var first: TimeInterval?
    private var onset: TimeInterval?
    private var lastTrigger = -Double.infinity
    private var lastTime = -Double.infinity
    public init(sensitivity: Double = 0.65, maximumGap: TimeInterval = 0.75) {
        self.sensitivity = sensitivity
        self.maximumGap = maximumGap
    }

    public mutating func reset() { first = nil; onset = nil; lastTime = -.infinity; lastTrigger = -.infinity; noise = 0.008 }

    public mutating func ingest(peak: Double, rms: Double, at time: TimeInterval) -> Bool {
        guard time.isFinite, peak.isFinite, rms.isFinite, (0...1).contains(peak), (0...1).contains(rms), peak >= rms else { return false }
        if time < lastTime { reset() }
        lastTime = time
        let gap = min(1.2, max(0.35, maximumGap))
        if let first, time - first > gap + 0.18 { self.first = nil }
        let threshold = max(0.07, noise * 6, 0.32 - min(1, max(0, sensitivity)) * 0.22)
        let impulse = peak >= threshold && peak >= rms * 2.5
        if let start = onset {
            if time - start > 0.14 { first = nil; if !impulse && rms < threshold * 0.6 { onset = nil }; return false }
            if !impulse && rms < threshold * 0.6 {
                onset = nil
                guard time - lastTrigger >= 2 else { first = nil; return false }
                if let first, (0.15...gap).contains(start - first) {
                    self.first = nil; lastTrigger = time; return true
                }
                first = start
            }
        } else if impulse { onset = time }
        else { noise = 0.98 * noise + 0.02 * min(rms, 0.06) }
        return false
    }
}

public enum AmbientTopic: String, Codable, CaseIterable, Sendable {
    case phoneBattery, mail, calendar, system, weather, music, identity, task, briefing, files, timer
    public var title: String {
        switch self {
        case .phoneBattery: "Connected phone"
        case .mail: "Inbox briefing"
        case .calendar: "Agenda"
        case .system: "System monitor"
        case .weather: "Weather"
        case .music: "Now playing"
        case .identity: "Assistant capabilities"
        case .task: "Current activity"
        case .briefing: "Morning briefing"
        case .files: "File results"
        case .timer: "Timer"
        }
    }
    public var symbol: String {
        switch self {
        case .phoneBattery: "iphone"
        case .mail: "envelope"
        case .calendar: "calendar"
        case .system: "cpu"
        case .weather: "cloud.sun"
        case .music: "music.note"
        case .identity: "waveform.circle"
        case .task: "checklist"
        case .briefing: "sunrise"
        case .files: "folder"
        case .timer: "timer"
        }
    }
}

/// Closed read-only contextual vocabulary, with compound requests and ordinary
/// phrasing. Non-contextual and consequential goals stay in the existing planner.
public enum AmbientIntent {
    public static func topics(for raw: String) -> [AmbientTopic] {
        let t = raw.lowercased().replacingOccurrences(of: "’", with: "'")
        let words = Set(t.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let action = ["send", "delete", "forward", "reply", "buy", "purchase", "install", "call", "ring", "remove", "cancel", "create", "click", "type", "quit", "close", "launch"]
        guard !action.contains(where: words.contains), !t.hasPrefix("schedule ") else { return [] }
        if t.contains("morning briefing") || t.contains("good morning") && words.isSubset(of: ["good","morning","jarvis","boss"]) { return [.briefing] }
        var output: [AmbientTopic] = []
        func any(_ values: String...) -> Bool { values.contains(where: words.contains) }
        func add(_ condition: Bool, _ topic: AmbientTopic) { if condition { output.append(topic) } }
        let request = any("show","tell","what","whats","how","summarize","check","display","give","bring","pull","list","read","status","see","is","are","anything","open","battery","weather")
        guard request, !t.hasPrefix("explain "), !t.hasPrefix("define "), !t.contains("how do i "), !t.contains("how can i ") else { return [] }
        add(any("phone","iphone","hpne","phne","fone","phon","ipone") && any("battery","charging","connected","charge","percent","percentage","perceny","precent"), .phoneBattery)
        add(any("emails","email","inbox","mail","gmail") && (any("recent","latest","unread","important","summarize","inbox","emails") || t.contains("my mail")), .mail)
        add(any("calendar","agenda","appointment","appointments","events","schedule") && !t.contains("open calendar"), .calendar)
        add(any("cpu","ram","memory","storage","network","performance") && any("mac","system","computer","usage","status","performing") || t.contains("system monitor") || t.contains("how is my mac"), .system)
        add(any("weather","temperature","forecast") && !t.contains("explain"), .weather)
        add(t.contains("playing") && !t.contains("play music") || t.contains("current song"), .music)
        add(t.contains("who are you") || t.contains("what can you do") || t.contains("are you online") || t.contains("can you see my screen") || t.contains("your capabilities"), .identity)
        add(t.contains("what are you doing") || t.contains("task progress") || t.contains("why couldn't you"), .task)
        return output
    }
}

public struct HUDMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: String { label }
    public let label: String
    public let value: String
    public let fraction: Double?
    public init(_ label: String, _ value: String, fraction: Double? = nil) {
        self.label = label; self.value = value; self.fraction = fraction
    }
    public var valid: Bool {
        !label.isEmpty && label.count <= 90 && value.count <= 180 &&
        (fraction.map { $0.isFinite && (0...1).contains($0) } ?? true)
    }
}

public struct HUDEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let detail: String
    public init(id: String, title: String, subtitle: String = "", detail: String = "") {
        self.id = id; self.title = title; self.subtitle = subtitle; self.detail = detail
    }
    public var valid: Bool { !id.isEmpty && id.count <= 512 && !title.isEmpty && title.count <= 400 && subtitle.count <= 600 && detail.count <= 3000 }
}

/// A presentation is data, never code or an executable action. All displayed and
/// spoken values originate from the same snapshot.
public enum HUDLayout: String, Codable, Sendable, CaseIterable {
    case balanced, compact, focus
}
public struct HUDLayoutProposal: Codable, Sendable {
    public let layout: HUDLayout
    public let emphasizedMetric: String?
    public func validated(for metrics: [HUDMetric]) -> Bool {
        emphasizedMetric.map { label in metrics.contains { $0.label == label } } ?? true
    }
}

public struct HUDTimeSample: Codable, Sendable, Equatable {
    public let series: String
    public let observedAt: Date
    public let fraction: Double
    public init(series: String, observedAt: Date, fraction: Double) { self.series = series; self.observedAt = observedAt; self.fraction = fraction }
    public var valid: Bool { !series.isEmpty && series.count <= 60 && observedAt.timeIntervalSince1970.isFinite && fraction.isFinite && (0...1).contains(fraction) }
}

public struct HUDPresentation: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let topic: AmbientTopic
    public let subtitle: String
    public let speech: String
    public let metrics: [HUDMetric]
    public let entries: [HUDEntry]
    public let observedAt: Date
    public let unavailable: Bool
    public let layout: HUDLayout
    public let samples: [HUDTimeSample]
    public init(topic: AmbientTopic, subtitle: String = "", speech: String, metrics: [HUDMetric] = [], entries: [HUDEntry] = [], observedAt: Date = .now, unavailable: Bool = false, layout: HUDLayout = .balanced, samples: [HUDTimeSample] = []) {
        id = UUID(); self.topic = topic; self.subtitle = subtitle; self.speech = speech
        self.metrics = metrics; self.entries = entries; self.observedAt = observedAt; self.unavailable = unavailable; self.layout = layout; self.samples = samples
    }
    public var valid: Bool {
        subtitle.count <= 500 && !speech.isEmpty && speech.count <= 4000 && metrics.count <= 12 && entries.count <= 30 &&
        Set(metrics.map(\.id)).count == metrics.count && Set(entries.map(\.id)).count == entries.count &&
        metrics.allSatisfy(\.valid) && entries.allSatisfy(\.valid) && samples.count <= 30 && samples.allSatisfy(\.valid) && observedAt.timeIntervalSince1970.isFinite
    }
    public func applying(_ proposal: HUDLayoutProposal) -> Self {
        guard proposal.validated(for: metrics) else { return self }
        var arranged = metrics
        if let label = proposal.emphasizedMetric, let index = arranged.firstIndex(where: { $0.label == label }) {
            arranged.insert(arranged.remove(at: index), at: 0)
        }
        return .init(topic: topic, subtitle: subtitle, speech: speech, metrics: arranged, entries: entries, observedAt: observedAt, unavailable: unavailable, layout: proposal.layout, samples: samples)
    }
    public static func unavailable(_ topic: AmbientTopic, _ reason: String) -> Self {
        .init(topic: topic, subtitle: "Unavailable", speech: String(reason.prefix(4000)), unavailable: true)
    }
}

public struct PhoneBatterySnapshot: Codable, Sendable, Equatable {
    public let deviceID: UUID
    public let deviceName: String
    public let percent: Int
    public let charging: Bool
    public let observedAt: Date
    public init(deviceID: UUID, deviceName: String, percent: Int, charging: Bool, observedAt: Date = .now) {
        self.deviceID = deviceID; self.deviceName = deviceName; self.percent = percent
        self.charging = charging; self.observedAt = observedAt
    }
    public var validReading: Bool {
        (0...100).contains(percent) && !deviceName.isEmpty && deviceName.count <= 100 && observedAt.timeIntervalSince1970.isFinite
    }
    public func isCurrent(at date: Date = .now) -> Bool {
        validReading && (-5...45).contains(date.timeIntervalSince(observedAt))
    }
    public func presentation(at date: Date = .now, forceStale: Bool = false) -> HUDPresentation {
        guard validReading else { return .unavailable(.phoneBattery, "No authenticated phone battery report.") }
        let current = !forceStale && isCurrent(at: date)
        let state = charging ? "Charging" : "Not charging"
        let stamp = observedAt.formatted(date: .abbreviated, time: .standard)
        let speech = current
            ? "\(deviceName) is at \(percent) percent and is \(state.lowercased()). Last confirmed at \(stamp)."
            : "Last known reading for \(deviceName): \(percent) percent, \(state.lowercased()), reported \(stamp). This reading is stale, not a current battery level."
        return .init(topic: .phoneBattery, subtitle: current ? deviceName : "Last known · stale", speech: speech,
                     metrics: [.init(current ? "Battery" : "Last known battery", "\(percent)%", fraction: current ? Double(percent) / 100 : nil),
                               .init(current ? "Power" : "Last known power", state), .init("Last report", stamp),
                               .init("Freshness", current ? "Current" : "Stale")],
                     observedAt: observedAt, unavailable: !current)
    }

}

public struct QuietHours: Sendable {
    public var start: Int
    public var end: Int
    public init(start: Int, end: Int) { self.start = start; self.end = end }
    public func contains(hour: Int) -> Bool {
        guard (0..<24).contains(start), (0..<24).contains(end), (0..<24).contains(hour), start != end else { return false }
        return start < end ? (start..<end).contains(hour) : hour >= start || hour < end
    }
}
