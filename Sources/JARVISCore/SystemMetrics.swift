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
        guard memoryTotalBytes > 0 else { return nil }
        return min(1, Double(memoryUsedBytes) / Double(memoryTotalBytes))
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
}
