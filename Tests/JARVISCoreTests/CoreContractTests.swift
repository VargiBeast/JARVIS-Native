import Foundation
import JARVISCore
import Testing

@Test func taskLifecycleDistinguishesTerminalFromUnfinishedStates() {
    #expect(TaskLifecycleState.planned.isTerminal == false)
    #expect(TaskLifecycleState.running.isTerminal == false)
    #expect(TaskLifecycleState.unverified.isTerminal == false)
    #expect(TaskLifecycleState.completed.isTerminal)
    #expect(TaskLifecycleState.failed.isTerminal)
}

@Test func systemMetricsCalculateUsageOnlyWithValidCapacity() {
    let metrics = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: nil,
        memoryUsedBytes: 75,
        memoryTotalBytes: 100,
        diskAvailableBytes: 25,
        diskTotalBytes: 100,
        networkReceivedBytesPerSecond: nil,
        networkSentBytesPerSecond: nil
    )

    #expect(metrics.memoryUsageFraction == 0.75)
    #expect(metrics.diskUsageFraction == 0.75)

    let unavailableDiskMetrics = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: nil,
        memoryUsedBytes: 0,
        memoryTotalBytes: 0,
        diskAvailableBytes: nil,
        diskTotalBytes: 0,
        networkReceivedBytesPerSecond: nil,
        networkSentBytesPerSecond: nil
    )
    #expect(unavailableDiskMetrics.memoryUsageFraction == nil)
    #expect(unavailableDiskMetrics.diskUsageFraction == nil)

    let invalidDiskMetrics = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: nil,
        memoryUsedBytes: 0,
        memoryTotalBytes: 1,
        diskAvailableBytes: 101,
        diskTotalBytes: 100,
        networkReceivedBytesPerSecond: nil,
        networkSentBytesPerSecond: nil
    )
    #expect(invalidDiskMetrics.diskUsageFraction == nil)

    let overCapacityMetrics = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: nil,
        memoryUsedBytes: 101,
        memoryTotalBytes: 100,
        diskAvailableBytes: nil,
        diskTotalBytes: nil,
        networkReceivedBytesPerSecond: nil,
        networkSentBytesPerSecond: nil
    )
    #expect(overCapacityMetrics.memoryUsageFraction == 1)
}
