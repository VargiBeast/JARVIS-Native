import Foundation

/// Measured facts about a stretch of sound. These come from the signal itself, not from a guess by a model.
public struct SoundSense: Equatable, Sendable {
    public var seconds: Double
    public var loudness: Double
    public var bass: Double
    public var middle: Double
    public var treble: Double
    public var tempo: Double?
    /// Where the energy jumps the most, such as a drop.
    public var riseAt: Double?
    public var riseDecibels: Double

    public static func measure(_ samples: [Float], rate: Double) -> SoundSense? {
        guard rate >= 8000, samples.count >= Int(rate / 2) else { return nil }
        let hop = max(1, Int(rate / 100))
        let low = 1 - exp(-2 * Double.pi * 180 / rate), high = 1 - exp(-2 * Double.pi * 3000 / rate)
        var lowState = 0.0, highState = 0.0
        var totals = (bass: 0.0, middle: 0.0, treble: 0.0, all: 0.0)
        var frames: [Double] = []
        frames.reserveCapacity(samples.count / hop)
        var frame = 0.0, filled = 0
        for sample in samples {
            let x = sample.isFinite ? Double(sample) : 0
            lowState += low * (x - lowState)
            highState += high * (x - highState)
            let middle = highState - lowState, treble = x - highState
            totals.bass += lowState * lowState; totals.middle += middle * middle
            totals.treble += treble * treble; totals.all += x * x
            frame += x * x; filled += 1
            if filled == hop { frames.append(10 * log10(frame / Double(hop) + 1e-9)); frame = 0; filled = 0 }
        }
        let parts = max(1e-12, totals.bass + totals.middle + totals.treble)
        let rise = biggestRise(frames)
        return .init(seconds: Double(samples.count) / rate, loudness: 10 * log10(totals.all / Double(samples.count) + 1e-9),
                     bass: totals.bass / parts, middle: totals.middle / parts, treble: totals.treble / parts,
                     tempo: tempo(frames), riseAt: rise.map { $0.time }, riseDecibels: rise?.decibels ?? 0)
    }

    private static func biggestRise(_ frames: [Double]) -> (time: Double, decibels: Double)? {
        let window = 50
        guard frames.count >= window * 3 else { return nil }
        var prefix = [0.0]
        for value in frames { prefix.append(prefix[prefix.count - 1] + max(-70, value)) }
        var best = (index: 0, value: 0.0)
        for index in window..<(frames.count - window) {
            let jump = (prefix[index + window] - prefix[index] - (prefix[index] - prefix[index - window])) / Double(window)
            if jump > best.value { best = (index, jump) }
        }
        return best.value >= 5 ? (Double(best.index) / 100, best.value) : nil
    }

    private static func tempo(_ frames: [Double]) -> Double? {
        guard frames.count >= 400 else { return nil }
        var onset = [Double](repeating: 0, count: frames.count)
        for index in 1..<frames.count { onset[index] = max(0, max(-60, frames[index]) - max(-60, frames[index - 1])) }
        let mean = onset.reduce(0, +) / Double(onset.count)
        onset = onset.map { $0 - mean }
        let power = onset.reduce(0) { $0 + $1 * $1 }
        guard power > 1 else { return nil }
        var best = (lag: 0, value: 0.0)
        for lag in 33...100 { // 180 down to 60 beats per minute
            var sum = 0.0
            for index in lag..<onset.count { sum += onset[index] * onset[index - lag] }
            // A mild pull toward everyday tempos settles half and double time.
            let bpm = 6000 / Double(lag), weight = exp(-0.5 * pow(log2(bpm / 115) / 0.9, 2))
            if sum * weight > best.value { best = (lag, sum * weight) }
        }
        return best.value / power > 0.18 ? 6000 / Double(best.lag) : nil
    }

    public var description: String {
        var lines = [String(format: "Length %.1f s, average loudness %.0f dBFS.", seconds, loudness),
                     String(format: "Balance: bass %.0f%%, middle %.0f%%, treble %.0f%%.", bass * 100, middle * 100, treble * 100)]
        if let tempo { lines.append(String(format: "Steady beat near %.0f BPM (could also be felt at half or double).", tempo)) }
        if let riseAt { lines.append(String(format: "The biggest jump in energy is %.0f dB, %.1f s in.", riseDecibels, riseAt)) }
        return lines.joined(separator: " ")
    }
}

/// Decides when a pause means the person is finished, not thinking.
public enum SpeechEnd {
    private static let unfinished: Set<String> = [
        "and", "or", "but", "so", "because", "then", "that", "the", "a", "an", "to", "of", "with", "for", "in", "on", "my", "is", "if", "when", "uh", "um", "like",
        "og", "eller", "men", "så", "fordi", "at", "som", "den", "det", "en", "et", "ei", "å", "av", "med", "på", "til", "i", "min", "er", "hvis", "når", "eh", "øh", "liksom"
    ]
    public static func looksComplete(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasSuffix(","), !trimmed.hasSuffix("-"), !trimmed.hasSuffix("..."), !trimmed.hasSuffix("…") else { return false }
        guard let last = trimmed.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last else { return false }
        return !unfinished.contains(String(last))
    }
}

/// Turns a growing reply into finished sentences, so speech can start before the reply is done.
public struct SentenceFeed: Sendable {
    private var used = 0
    public init() {}
    public mutating func push(_ text: String, isFinal: Bool) -> [String] {
        let characters = Array(text)
        guard characters.count > used else { return [] }
        var result: [String] = [], start = used
        for index in used..<characters.count {
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            // "3.5" and an ending that is still being written are not sentence ends.
            let ends = characters[index] == "\n" || [".", "!", "?"].contains(characters[index]) && next.map { $0.isWhitespace } == true
            guard ends, index - start >= 11 || characters[index] == "\n" else { continue }
            let sentence = String(characters[start...index]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { result.append(sentence) }
            start = index + 1
        }
        if isFinal {
            let tail = String(characters[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty { result.append(tail) }
            start = characters.count
        }
        used = start
        return result
    }
}

/// Notices a person talking over JARVIS. The first moments set the level of whatever echo is left.
public struct BargeInDetector: Sendable {
    private var elapsed = 0.0, baseline = 0.0, spoken = 0.0
    public init() {}
    public mutating func ingest(level: Double, seconds: Double) -> Bool {
        guard level.isFinite, seconds > 0 else { return false }
        elapsed += seconds
        if elapsed <= 0.4 { baseline = max(baseline, level); return false }
        if level > max(0.025, baseline * 2.5) { spoken += seconds }
        else { spoken = max(0, spoken - seconds * 2); baseline = baseline * 0.98 + level * 0.02 }
        return spoken >= 0.24
    }
}

/// Keeps the few sounds worth mentioning and drops repeats.
public struct SoundNotes: Sendable {
    private var last: [String: Double] = [:]
    public private(set) var notes: [String] = []
    private static let ordinary: Set<String> = ["speech", "silence", "breathing", "background noise", "typing", "computer keyboard", "click"]
    public init() {}
    public mutating func add(_ scene: LiveSoundScene, at now: Double, clock: String) {
        for sound in scene.recent(at: now, maximumAge: 3) where sound.confidence >= 0.75 && !Self.ordinary.contains(sound.displayLabel) {
            if let previous = last[sound.label], now - previous < 60 { continue }
            last[sound.label] = now
            notes.append("\(clock) Heard what sounds like \(sound.displayLabel).")
        }
        if notes.count > 12 { notes.removeFirst(notes.count - 12) }
    }
    public mutating func clear() { notes = []; last = [:] }
}
