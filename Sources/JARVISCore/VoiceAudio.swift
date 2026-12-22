import Foundation

/// Shared, hardware-independent capture and fallback contracts.
public enum VoiceAudio {
    public static func wav16(samples: [Int16], sampleRate: Int = 16_000) -> Data {
        guard (8_000...192_000).contains(sampleRate), !samples.isEmpty, samples.count <= 20_000_000 else { return Data() }
        let bytes = UInt32(samples.count * 2)
        var result = Data()
        func put<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { result.append(contentsOf: $0) }
        }
        result.append(contentsOf: "RIFF".utf8); put(UInt32(36) + bytes)
        result.append(contentsOf: "WAVEfmt ".utf8); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sampleRate)); put(UInt32(sampleRate * 2)); put(UInt16(2)); put(UInt16(16))
        result.append(contentsOf: "data".utf8); put(bytes)
        for sample in samples { put(sample) }
        return result
    }
    public static func validWAV(_ data: Data) -> Bool {
        guard data.count > 44, data.prefix(4) == Data("RIFF".utf8), data[8..<12] == Data("WAVE".utf8) else { return false }
        func value(_ offset: Int, _ count: Int) -> UInt32 {
            (0..<count).reduce(0) { $0 | (UInt32(data[offset + $1]) << ($1 * 8)) }
        }
        guard Int(value(4, 4)) + 8 <= data.count else { return false }
        var offset = 12, formatOK = false, audio = false
        while offset + 8 <= data.count {
            let size = Int(value(offset + 4, 4))
            guard size <= data.count - offset - 8 else { return false }
            if data[offset..<offset+4] == Data("fmt ".utf8), size >= 16 {
                formatOK = value(offset + 8, 2) == 1 && (1...2).contains(value(offset + 10, 2)) &&
                    (8_000...192_000).contains(value(offset + 12, 4)) && value(offset + 22, 2) == 16
            } else if data[offset..<offset+4] == Data("data".utf8) { audio = size >= 2 && size.isMultiple(of: 2) }
            offset += 8 + size + (size % 2)
        }
        return formatOK && audio
    }
    public static func meter(_ rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return 0 }
        // Perceptual amplitude scaling, not a fabricated waveform.
        return min(1, max(0, (20 * log10(rms) + 55) / 55))
    }
}

/// Retry delay for transient phone discovery failures. Repeated successes reset it.
public struct BatteryRetry: Sendable {
    public private(set) var failures = 0
    public init() {}
    public mutating func succeeded() { failures = 0 }
    public mutating func failed() { failures = min(6, failures + 1) }
    public var delay: TimeInterval { failures == 0 ? 15 : min(120, pow(2, Double(failures)) * 2) }
}
