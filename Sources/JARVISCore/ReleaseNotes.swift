import Foundation

/// What a version brings, taken from the release text. It is shown as plain words, never as links or pictures.
public struct ReleaseNotes: Equatable, Sendable, Codable, Identifiable {
    public struct Line: Equatable, Sendable, Codable {
        public enum Kind: String, Codable, Sendable { case heading, bullet, text }
        public var kind: Kind, text: String
        public init(kind: Kind, text: String) { self.kind = kind; self.text = text }
    }
    public var version: String
    public var title: String
    public var lines: [Line]
    public var id: String { version }
    public init(version: String, title: String, lines: [Line]) { self.version = version; self.title = title; self.lines = lines }

    public init(version: String, body: String) {
        var title = "", lines: [Line] = [], code = false
        for raw in body.prefix(12_000).split(whereSeparator: \.isNewline) {
            var text = raw.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("```") { code.toggle(); continue }
            if code || text.isEmpty { continue }
            // How the build was signed and where the files are is for the release page.
            let lower = text.lowercased()
            if lower.contains("designated requirement") || lower.contains("notarized") || lower.hasPrefix("**full changelog") || lower.contains("sha256") { continue }
            var kind = Line.Kind.text
            if text.hasPrefix("#") {
                text = text.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                if title.isEmpty, lower.contains(version) {
                    title = text.split(separator: ":", maxSplits: 1).dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                    continue
                }
                kind = .heading
            } else if let mark = text.range(of: #"^(?:[-*+]|\d+\.)\s+"#, options: .regularExpression) { text.removeSubrange(mark); kind = .bullet }
            // Pictures go away, links keep their words.
            text = text.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: #"<[^>]*>|https?://\S+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            lines.append(Line(kind: kind, text: String(text.prefix(500))))
            if lines.count == 40 { break }
        }
        self.init(version: version, title: String(title.prefix(80)), lines: lines)
    }
}

/// Why an update did not go through, as the install helper reports it.
public enum UpdateFailure: String, Sendable {
    case quit, running, damaged, replace, launch
    public var message: String {
        switch self {
        case .quit: "JARVIS couldn't close itself, so the update was not installed."
        case .running: "Another copy of JARVIS was open. Close it and try again."
        case .damaged: "The downloaded version didn't pass its safety check, so it was not installed."
        case .replace: "The new version couldn't be put in place. Check that you may change the Applications folder."
        case .launch: "The new version didn't start, so I put the old one back."
        }
    }
    public static func read(_ arguments: [String]) -> UpdateFailure? {
        guard let index = arguments.firstIndex(of: "--jarvis-update-failed"), index + 1 < arguments.count else { return nil }
        return UpdateFailure(rawValue: arguments[index + 1])
    }
}

/// Turns the bytes that have arrived into a calm speed and time left.
public struct TransferPace: Equatable, Sendable {
    public private(set) var done: Int64 = 0, total: Int64 = 0
    public private(set) var speed = 0.0
    private var last: (at: Double, bytes: Int64)?
    public init() {}
    public static func == (a: Self, b: Self) -> Bool { a.done == b.done && a.total == b.total && a.speed == b.speed }
    public mutating func note(_ bytes: Int64, of total: Int64, at time: Double) {
        self.total = total
        // A retry may start again from an earlier place.
        if bytes < done { last = nil }
        done = bytes
        guard let before = last else { last = (time, bytes); return }
        let passed = time - before.at
        guard passed >= 0.5 else { return }
        let now = Double(bytes - before.bytes) / passed
        speed = speed == 0 ? now : speed * 0.7 + now * 0.3
        last = (time, bytes)
    }
    public var share: Double { total > 0 ? min(1, max(0, Double(done) / Double(total))) : 0 }
    public var secondsLeft: Double? { speed > 1000 && done < total ? Double(total - done) / speed : nil }
    public var line: String {
        func size(_ bytes: Int64) -> String { String(format: "%.1f", Double(bytes) / 1_000_000) }
        var text = "\(size(done)) of \(size(total)) MB"
        if speed > 1000 { text += String(format: " · %.1f MB/s", speed / 1_000_000) }
        if let left = secondsLeft { text += left < 60 ? " · \(max(1, Int(left.rounded(.up)))) s left" : " · \(Int((left / 60).rounded(.up))) min left" }
        return text
    }
}
