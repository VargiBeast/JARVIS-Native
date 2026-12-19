import Foundation

public struct SystemMetrics: Equatable, Sendable {
    public let sampledAt: Date
    public let cpuUsageFraction: Double?
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let diskAvailableBytes: Int64?
    public let diskTotalBytes: Int64?
    public let networkReceivedBytesPerSecond: Double?
    public let networkSentBytesPerSecond: Double?

    public init(
        sampledAt: Date,
        cpuUsageFraction: Double?,
        memoryUsedBytes: UInt64,
        memoryTotalBytes: UInt64,
        diskAvailableBytes: Int64?,
        diskTotalBytes: Int64?,
        networkReceivedBytesPerSecond: Double?,
        networkSentBytesPerSecond: Double?
    ) {
        self.sampledAt = sampledAt
        self.cpuUsageFraction = cpuUsageFraction
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.diskAvailableBytes = diskAvailableBytes
        self.diskTotalBytes = diskTotalBytes
        self.networkReceivedBytesPerSecond = networkReceivedBytesPerSecond
        self.networkSentBytesPerSecond = networkSentBytesPerSecond
    }

    public var memoryUsageFraction: Double? {
        guard memoryTotalBytes > 0, memoryUsedBytes <= memoryTotalBytes else { return nil }
        return Double(memoryUsedBytes) / Double(memoryTotalBytes)
    }

    public var diskUsageFraction: Double? {
        guard let available = diskAvailableBytes,
              let total = diskTotalBytes,
              total > 0,
              available >= 0,
              available <= total else {
            return nil
        }
        return Double(total - available) / Double(total)
    }

    public var formattedCPUUsage: String? {
        Self.formattedPercentage(cpuUsageFraction)
    }

    public var formattedMemoryUsage: String? {
        Self.formattedPercentage(memoryUsageFraction)
    }

    public var formattedDiskUsage: String? {
        Self.formattedPercentage(diskUsageFraction)
    }

    public var formattedNetworkRates: String? {
        guard let received = Self.formattedByteRate(networkReceivedBytesPerSecond),
              let sent = Self.formattedByteRate(networkSentBytesPerSecond) else {
            return nil
        }
        return "↓ \(received)  ↑ \(sent)"
    }

    private static func formattedPercentage(_ fraction: Double?) -> String? {
        guard let fraction, fraction.isFinite, (0...1).contains(fraction) else { return nil }
        return "\(Int((fraction * 100).rounded()))%"
    }

    private static func formattedByteRate(_ bytesPerSecond: Double?) -> String? {
        guard let bytesPerSecond, bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return nil }

        let locale = Locale(identifier: "en_US_POSIX")
        if bytesPerSecond >= 1_000_000_000 {
            return String(format: "%.1f GB/s", locale: locale, bytesPerSecond / 1_000_000_000)
        }
        if bytesPerSecond >= 1_000_000 {
            return String(format: "%.1f MB/s", locale: locale, bytesPerSecond / 1_000_000)
        }
        if bytesPerSecond >= 1_000 {
            return String(format: "%.1f KB/s", locale: locale, bytesPerSecond / 1_000)
        }
        return String(format: "%.0f B/s", locale: locale, bytesPerSecond)
    }
}
