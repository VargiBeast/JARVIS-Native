import Foundation

/// An extensible presentation language. The model composes the complete tree,
/// not a topic-specific template. It supplies no Swift, HTML, URLs or actions.
public enum HUDComponent: String, Codable, CaseIterable, Sendable {
    case stack, row, grid, section, text, metric, gauge, ring, list, timeline, table
    case disclosure, bars, line, checklist, flow, divider
}

public enum HUDAccent: String, Codable, Sendable { case cyan, blue, violet, green, amber, neutral }
public struct HUDPlotPoint: Codable, Equatable, Sendable {
    public let label: String
    public let value: Double
}
public struct HUDNode: Codable, Equatable, Sendable {
    public let kind: HUDComponent
    public var title: String?
    public var text: String?
    public var ref: String?
    public var refs: [String]?
    public var children: [HUDNode]?
    public var columns: Int?
    public var accent: HUDAccent?
    public var points: [HUDPlotPoint]?
    public init(_ kind: HUDComponent, title: String? = nil, text: String? = nil, ref: String? = nil,
                refs: [String]? = nil, children: [HUDNode]? = nil, columns: Int? = nil,
                accent: HUDAccent? = nil, points: [HUDPlotPoint]? = nil) {
        self.kind = kind; self.title = title; self.text = text; self.ref = ref
        self.refs = refs; self.children = children; self.columns = columns; self.accent = accent; self.points = points
    }
}

/// Labels, values, detail and fractions are native snapshots. The model can
/// select, order and compose them by ID, but cannot override their content.
public struct HUDSourceFact: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let value: String
    public let detail: String?
    public let fraction: Double?
    public var series: String? = nil
    public var sampledAt: Date? = nil
    public static func collect(_ cards: [HUDPresentation]) -> [Self] {
        var facts: [Self] = []
        for (i, card) in cards.prefix(8).enumerated() {
            let prefix = "s\(i)"
            facts.append(.init(id: prefix + ".summary", label: card.topic.title,
                               value: card.speech, detail: nil, fraction: nil))
            for (j, m) in card.metrics.enumerated() {
                facts.append(.init(id: prefix + ".m\(j)", label: m.label, value: m.value,
                                   detail: card.subtitle, fraction: m.fraction))
            }
            for (j, sample) in card.samples.enumerated() {
                let label = sample.observedAt.formatted(date: .omitted, time: .standard)
                facts.append(.init(id: prefix + ".t\(j)", label: label, value: "\(Int((sample.fraction * 100).rounded()))%",
                                   detail: sample.series, fraction: sample.fraction, series: prefix + "." + sample.series, sampledAt: sample.observedAt))
            }
            for (j, e) in card.entries.enumerated() {
                facts.append(.init(id: prefix + ".e\(j)", label: e.title, value: e.subtitle,
                                   detail: e.detail, fraction: nil))
            }
        }
        return facts
    }
}

public struct HUDDesign: Codable, Equatable, Sendable {
    public let title: String
    public let summary: String?
    public let root: HUDNode

    public init(title: String, summary: String? = nil, root: HUDNode) {
        self.title = title; self.summary = summary; self.root = root
    }

    /// Reject unknown object keys before decoding, and bound depth, node count,
    /// reference cardinality, plot ranges and rendered text. Unknown executable
    /// content cannot become a native view or action.
    public static func decode(_ data: Data, facts: [HUDSourceFact], sourceBound: Bool) -> Self? {
        guard data.count <= 48_000,
              let json = try? JSONSerialization.jsonObject(with: data),
              let top = json as? [String: Any],
              Set(top.keys).isSubset(of: ["title", "summary", "root"]),
              let root = top["root"] as? [String: Any],
              validateJSON(root, depth: 0),
              let design = try? JSONDecoder().decode(Self.self, from: data),
              design.valid(facts: facts, sourceBound: sourceBound) else { return nil }
        return design
    }
    private static func validateJSON(_ object: [String: Any], depth: Int) -> Bool {
        guard depth <= 7, Set(object.keys).isSubset(of: ["kind","title","text","ref","refs","children","columns","accent","points"]) else { return false }
        if let children = object["children"], !(children is NSNull) {
            guard let list = children as? [[String: Any]], list.count <= 16,
                  list.allSatisfy({ validateJSON($0, depth: depth + 1) }) else { return false }
        }
        if let points = object["points"], !(points is NSNull) {
            guard let list = points as? [[String: Any]], list.count <= 24,
                  list.allSatisfy({ Set($0.keys) == ["label", "value"] }) else { return false }
        }
        return true
    }
    public func valid(facts: [HUDSourceFact], sourceBound: Bool) -> Bool {
        guard !title.isEmpty, title.count <= 96, (summary?.count ?? 0) <= 800,
              !sourceBound || (summary == nil && !facts.isEmpty) else { return false }
        let factMap = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var count = 0, textLength = 0, leaves = 0, references = Set<String>()
        func check(_ node: HUDNode, depth: Int) -> Bool {
            count += 1
            textLength += (node.text?.count ?? 0) + (node.title?.count ?? 0)
            guard depth <= 7, count <= 96, textLength <= 12_000, (node.title?.count ?? 0) <= 100,
                  (node.text?.count ?? 0) <= 1800, (node.children?.count ?? 0) <= 16,
                  (node.refs?.count ?? 0) <= 24, (node.points?.count ?? 0) <= 24,
                  node.columns.map({ (1...4).contains($0) }) ?? true else { return false }
            let refs = (node.ref.map { [$0] } ?? []) + (node.refs ?? [])
            guard refs.allSatisfy({ factMap[$0] != nil }), Set(refs).count == refs.count else { return false }
            references.formUnion(refs)
            if sourceBound && (node.text != nil || node.points != nil) { return false }
            if let points = node.points {
                guard !points.isEmpty, points.allSatisfy({ !$0.label.isEmpty && $0.label.count <= 60 && $0.value.isFinite && abs($0.value) <= 1e12 }) else { return false }
            }
            let children = node.children ?? []
            if !refs.isEmpty || node.text != nil || node.points != nil { leaves += 1 }
            switch node.kind {
            case .stack, .row, .grid, .section, .disclosure, .flow:
                guard !children.isEmpty, refs.isEmpty, node.text == nil, node.points == nil else { return false }
            case .text, .metric:
                guard children.isEmpty, node.refs == nil, node.points == nil,
                      (node.ref != nil && node.text == nil) || (!sourceBound && node.ref == nil && !(node.text ?? "").isEmpty) else { return false }
            case .gauge, .ring:
                guard children.isEmpty, refs.count == 1, node.ref != nil,
                      factMap[refs[0]]?.fraction != nil, node.text == nil, node.points == nil else { return false }
            case .list, .timeline, .table, .checklist:
                guard node.ref == nil, node.points == nil, node.text == nil,
                      (!refs.isEmpty && children.isEmpty) || (!sourceBound && refs.isEmpty && !children.isEmpty) else { return false }
            case .bars, .line:
                if sourceBound && node.kind == .line {
                    let samples = refs.compactMap { factMap[$0] }
                    guard samples.count >= 2, let series = samples.first?.series,
                          samples.allSatisfy({ $0.series == series && $0.sampledAt != nil }),
                          zip(samples, samples.dropFirst()).allSatisfy({ ($0.0.sampledAt ?? .distantFuture) < ($0.1.sampledAt ?? .distantPast) }) else { return false }
                }
                guard children.isEmpty, node.ref == nil, node.text == nil,
                      (!refs.isEmpty && node.points == nil && refs.allSatisfy({ factMap[$0]?.fraction != nil })) ||
                      (!sourceBound && refs.isEmpty && node.points != nil) else { return false }
            case .divider:
                guard children.isEmpty, refs.isEmpty, node.points == nil, node.text == nil else { return false }
            }
            return children.allSatisfy { check($0, depth: depth + 1) }
        }
        guard check(root, depth: 0), leaves > 0 else { return false }
        // A connected panel must display at least one fact, not merely headings.
        return !sourceBound || !references.isEmpty
    }
}

public struct DynamicHUDDocument: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let request: String
    public let sourceRequest: String
    public let design: HUDDesign
    public let facts: [HUDSourceFact]
    public let sourceTopics: [AmbientTopic]
    public let speech: String
    public let modelGenerated: Bool
    public let observedAt: Date
    public var sourceBound: Bool { !sourceTopics.isEmpty }
    public init(id: UUID = UUID(), request: String, design: HUDDesign, facts: [HUDSourceFact] = [],
                sourceTopics: [AmbientTopic] = [], speech: String, modelGenerated: Bool, observedAt: Date = .now, sourceRequest: String? = nil) {
        self.id = id; self.request = request; self.sourceRequest = sourceRequest ?? request; self.design = design; self.facts = facts
        self.sourceTopics = sourceTopics; self.speech = speech; self.modelGenerated = modelGenerated; self.observedAt = observedAt
    }
    public var valid: Bool { design.valid(facts: facts, sourceBound: sourceBound) && !speech.isEmpty }
    public func fact(_ id: String?) -> HUDSourceFact? { facts.first { $0.id == id } }

    /// Honest fallback when the model cannot provide a valid design. Generated
    /// programmatically from sources, never a per-topic popup or a fake result.
    public static func fallback(request: String, cards: [HUDPresentation], sourceRequest: String? = nil) -> Self? {
        guard !cards.isEmpty else { return nil }
        let facts = HUDSourceFact.collect(cards)
        let nodes = cards.prefix(8).enumerated().map { i, card -> HUDNode in
            let prefix = "s\(i)"
            var children = [HUDNode(.text, ref: prefix + ".summary")]
            let measured = card.metrics.indices.filter { card.metrics[$0].fraction != nil }
            let plain = card.metrics.indices.filter { card.metrics[$0].fraction == nil }
            if measured.count == 1, let j = measured.first { children.append(HUDNode(.gauge, ref: prefix + ".m\(j)")) }
            else if !measured.isEmpty { children.append(HUDNode(.bars, refs: measured.map { prefix + ".m\($0)" })) }
            if !plain.isEmpty { children.append(HUDNode(.table, refs: plain.map { prefix + ".m\($0)" })) }
            let series = Set(card.samples.map(\.series)).sorted()
            for name in series.prefix(2) {
                let indices = card.samples.indices.filter { card.samples[$0].series == name }
                    .sorted { card.samples[$0].observedAt < card.samples[$1].observedAt }.prefix(24)
                if indices.count >= 2 {
                    children.append(.init(.line, title: name, refs: indices.map { prefix + ".t\($0)" }))
                }
            }
            if !card.entries.isEmpty { children.append(HUDNode(.list, refs: card.entries.indices.prefix(24).map { prefix + ".e\($0)" })) }
            return HUDNode(.section, title: card.topic.title, children: children)
        }
        let design = HUDDesign(title: cards.count == 1 ? cards[0].topic.title : "Context overview", root: .init(.stack, children: nodes))
        let doc = Self(request: request, design: design, facts: facts, sourceTopics: cards.map(\.topic),
                       speech: cards.map(\.speech).joined(separator: "\n\n"), modelGenerated: false, sourceRequest: sourceRequest)
        return doc.valid ? doc : nil
    }
}

/// Visual requests are deliberately separate from computer control. No model
/// design can translate into an automation action or new connector permission.
public enum HUDRequestIntent {
    public static func explicitlyVisual(_ raw: String) -> Bool {
        let t = raw.lowercased().replacingOccurrences(of: "’", with: "'")
        let words = Set(t.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let visual = ["panel","popup","hud","dashboard","chart","graph","diagram","visualize","visualise","infographic","table","timeline","checklist","comparison","widget","scorecard"]
        let verbs = ["show","create","make","generate","display","build","design","give","put","draw","compare","visualize","visualise","bring","render","sketch","turn","plot","open","pop"]
        return (visual.contains(where: words.contains) || t.contains("pop-up") || t.contains("pop up") || t.contains("on my screen")) &&
            (verbs.contains(where: words.contains) || t.contains("in a ") || t.contains("as a ") || t.contains("in an "))
    }
    public static func revision(_ raw: String) -> Bool {
        let t = raw.lowercased()
        let reference = [" it", " that", " this", "the panel", "the card", "the dashboard", "the layout"].contains(where: t.contains)
        let layout = ["rearrange", "redesign", "change", "instead", "make", "turn", "simplify", "add", "show", "compare"].contains(where: t.contains)
        let visual = explicitlyVisual(t) || ["bigger","smaller","more compact","more detailed","different","columns","rows","side by side"].contains(where: t.contains)
        return reference && layout && visual
    }
    /// Broad natural-language hints are used only for read-only requests.
    /// They never run commands or discover unrelated private sources.
    public static func contextTopics(_ raw: String) -> [AmbientTopic] {
        let t = raw.lowercased().replacingOccurrences(of: "’", with: "'")
        let words = Set(t.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        guard !["send","delete","forward","reply","buy","purchase","install","call","ring","remove","cancel","click","type","quit","launch"].contains(where: words.contains), !t.hasPrefix("schedule ") else { return [] }
        let visual = explicitlyVisual(raw)
        if !t.contains("my ") && !t.contains("this mac") && ["explain ", "teach ", "describe how ", "diagram of how "].contains(where: { t.hasPrefix($0) }) { return [] }
        let read = visual || ["show","tell","check","what","whats","how","list","read","summarize","anything","display","give","brief","see","is","are","which"].contains(where: words.contains)
        guard read else { return [] }
        var topics = AmbientIntent.topics(for: raw)
        func add(_ condition: Bool, _ topic: AmbientTopic) {
            if condition && !topics.contains(topic) { topics.append(topic) }
        }
        func has(_ terms: String...) -> Bool { terms.contains(where: words.contains) }
        add(has("iphone","phone","phones","devices","hpne","phne","fone","phon","ipone") && has("battery","charge","charging","power","status","connected","percent","percentage","perceny","precent"), .phoneBattery)
        add(has("inbox","gmail","mail","emails","email","messages") && (visual || t.contains("my ") || t.contains("from school") || t.contains("that email")), .mail)
        add(has("calendar","appointments","appointment","agenda","meetings","meeting") && (visual || t.contains("my ") || t.contains("next ") || has("today","tomorrow")), .calendar)
        add(has("cpu","ram","storage","system","memory","network","performance") &&
            (has("mac","computer","usage","monitor","status","workload") || visual && (has("cpu","ram") || t.contains("my "))), .system)
        add(has("weather","forecast") && (visual || !t.contains("what is weather")), .weather)
        add(t.contains("now playing") || t.contains("current track") || t.contains("current song") || (visual && t.contains("apple music")), .music)
        add(t.contains("your capabilities") || t.contains("what can you do") || t.contains("connected services") || t.contains("your permissions"), .identity)
        add(has("timer") && !t.contains("set ") && !t.contains("start "), .timer)
        return topics
    }
    public static func needsUnconnectedPersonalData(_ raw: String) -> Bool {
        let t = raw.lowercased()
        return ["my bank", "my transactions", "my expenses", "my portfolio", "my grades", "my medical", "my health records",
                "my contacts", "my photos", "my location", "my flight", "my orders", "my reminders", "my files"].contains(where: t.contains)
    }
    public static func requestsFloating(_ raw: String) -> Bool {
        let t = raw.lowercased()
        return ["popup", "pop up", "pop-up", "floating", "overlay", "desktop", "on my screen", "hud"].contains(where: t.contains)
    }
}
