import Foundation
import JARVISCore
import Testing

@Test func assistantStateLabelsAndTransitions() {
    #expect(AssistantState.idle.displayName == "Idle")
    #expect(AssistantState.listening.displayName == "Listening")
    #expect(AssistantState.thinking.displayName == "Thinking")
    #expect(AssistantState.speaking.displayName == "Speaking")
    #expect(AssistantState.executing.displayName == "Executing")
    #expect(AssistantState.waiting.displayName == "Waiting")
    #expect(AssistantState.error.displayName == "Error")

    #expect(AssistantState.idle.canTransition(to: .thinking))
    #expect(AssistantState.speaking.canTransition(to: .listening))
    #expect(AssistantState.error.canTransition(to: .idle))
    #expect(AssistantState.idle.canTransition(to: .idle))
    #expect(AssistantState.idle.canTransition(to: .speaking) == false)
    #expect(AssistantState.error.canTransition(to: .thinking) == false)
}

@Test func backendStatusesExposeHonestLabelsAndConnectivity() {
    #expect(BackendStatus.notConfigured.title == "Ollama")
    #expect(BackendStatus.notConfigured.detail == "Not checked")
    #expect(BackendStatus.notConfigured.isConnected == false)
    #expect(BackendStatus.connecting.title == "Checking Ollama")
    #expect(BackendStatus.connecting.detail == "Checking local service")
    #expect(BackendStatus.connecting.isConnected == false)
    #expect(BackendStatus.connected.title == "Ollama connected")
    #expect(BackendStatus.connected.detail == "Local service reachable")
    #expect(BackendStatus.connected.isConnected)
    #expect(BackendStatus.disconnected.title == "Ollama disconnected")
    #expect(BackendStatus.disconnected.detail == "Local service not reachable")
    #expect(BackendStatus.disconnected.isConnected == false)
    #expect(BackendStatus.unavailable.title == "Ollama unavailable")
    #expect(BackendStatus.unavailable.detail == "Service returned an invalid response")
    #expect(BackendStatus.unavailable.isConnected == false)
}

@Test func systemMetricsFormatValidValuesAndRejectInvalidCapacity() {
    let metrics = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: 0.756,
        memoryUsedBytes: 75,
        memoryTotalBytes: 100,
        diskAvailableBytes: 25,
        diskTotalBytes: 100,
        networkReceivedBytesPerSecond: 1_290,
        networkSentBytesPerSecond: 1_500_000
    )

    #expect(metrics.formattedCPUUsage == "76%")
    #expect(metrics.formattedMemoryUsage == "75%")
    #expect(metrics.formattedDiskUsage == "75%")
    #expect(metrics.formattedNetworkRates == "↓ 1.3 KB/s  ↑ 1.5 MB/s")

    let invalidCapacity = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: .nan,
        memoryUsedBytes: 101,
        memoryTotalBytes: 100,
        diskAvailableBytes: 101,
        diskTotalBytes: 100,
        networkReceivedBytesPerSecond: -.infinity,
        networkSentBytesPerSecond: 0
    )
    #expect(invalidCapacity.memoryUsageFraction == nil)
    #expect(invalidCapacity.diskUsageFraction == nil)
    #expect(invalidCapacity.formattedCPUUsage == nil)
    #expect(invalidCapacity.formattedMemoryUsage == nil)
    #expect(invalidCapacity.formattedDiskUsage == nil)
    #expect(invalidCapacity.formattedNetworkRates == nil)

    let zeroCapacity = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: 1,
        memoryUsedBytes: 0,
        memoryTotalBytes: 0,
        diskAvailableBytes: 0,
        diskTotalBytes: 0,
        networkReceivedBytesPerSecond: 0,
        networkSentBytesPerSecond: 0
    )
    #expect(zeroCapacity.memoryUsageFraction == nil)
    #expect(zeroCapacity.diskUsageFraction == nil)
    #expect(zeroCapacity.formattedCPUUsage == "100%")
    #expect(zeroCapacity.formattedMemoryUsage == nil)
    #expect(zeroCapacity.formattedDiskUsage == nil)
    #expect(zeroCapacity.formattedNetworkRates == "↓ 0 B/s  ↑ 0 B/s")

    let negativeDiskCapacity = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: nil,
        memoryUsedBytes: 0,
        memoryTotalBytes: 1,
        diskAvailableBytes: -1,
        diskTotalBytes: 100,
        networkReceivedBytesPerSecond: nil,
        networkSentBytesPerSecond: nil
    )
    #expect(negativeDiskCapacity.diskUsageFraction == nil)

    let unavailableDiskCapacity = SystemMetrics(
        sampledAt: Date(timeIntervalSince1970: 0),
        cpuUsageFraction: nil,
        memoryUsedBytes: 0,
        memoryTotalBytes: 1,
        diskAvailableBytes: nil,
        diskTotalBytes: nil,
        networkReceivedBytesPerSecond: nil,
        networkSentBytesPerSecond: nil
    )
    #expect(unavailableDiskCapacity.diskUsageFraction == nil)
    #expect(unavailableDiskCapacity.formattedDiskUsage == nil)
}

@Test func taskLifecycleLabelsAndTerminalClassification() {
    #expect(TaskLifecycleState.planned.displayName == "Planned")
    #expect(TaskLifecycleState.running.displayName == "Running")
    #expect(TaskLifecycleState.completed.displayName == "Completed")
    #expect(TaskLifecycleState.failed.displayName == "Failed")
    #expect(TaskLifecycleState.cancelled.displayName == "Cancelled")
    #expect(TaskLifecycleState.unverified.displayName == "Unverified")

    #expect(TaskLifecycleState.planned.isTerminal == false)
    #expect(TaskLifecycleState.running.isTerminal == false)
    #expect(TaskLifecycleState.unverified.isTerminal == false)
    #expect(TaskLifecycleState.completed.isTerminal)
    #expect(TaskLifecycleState.failed.isTerminal)
    #expect(TaskLifecycleState.cancelled.isTerminal)
}

@Test func activityItemKeepsIdentityAndBuildsDisplayText() {
    let id = UUID()
    let timestamp = Date(timeIntervalSince1970: 1_000)
    let item = ActivityItem(
        id: id,
        title: "Task verified",
        detail: "Calculator is open",
        occurredAt: timestamp
    )

    #expect(item.id == id)
    #expect(item.occurredAt == timestamp)
    #expect(item.displayText == "Task verified: Calculator is open")

    let copy = ActivityItem(id: id, title: item.title, detail: item.detail, occurredAt: timestamp)
    #expect(copy == item)
    #expect(ActivityItem(id: id, title: "Idle", occurredAt: timestamp).displayText == "Idle")
}

@Test func taskSummaryReflectsLifecycleState() {
    let id = UUID()
    let createdAt = Date(timeIntervalSince1970: 1_000)
    let runningTask = TaskSummary(
        id: id,
        title: "Open Calculator",
        state: .running,
        createdAt: createdAt,
        updatedAt: createdAt.addingTimeInterval(5)
    )

    #expect(runningTask.id == id)
    #expect(runningTask.title == "Open Calculator")
    #expect(runningTask.isTerminal == false)
    #expect(runningTask.stateLabel == "Running")

    let completedTask = TaskSummary(
        id: id,
        title: runningTask.title,
        state: .completed,
        createdAt: createdAt,
        updatedAt: createdAt.addingTimeInterval(10)
    )
    #expect(completedTask.isTerminal)
    #expect(completedTask.stateLabel == "Completed")

    let cancelledTask = TaskSummary(
        title: "Open Calculator",
        state: .cancelled,
        createdAt: createdAt,
        updatedAt: createdAt.addingTimeInterval(6)
    )
    #expect(cancelledTask.isTerminal)
    #expect(cancelledTask.stateLabel == "Cancelled")
}

@Test func cancellationIDIsStableAndDistinctWhenGenerated() {
    let uuid = UUID()
    let id = CancellationID(rawValue: uuid)
    let sameID = CancellationID(rawValue: uuid)

    #expect(id.id == uuid)
    #expect(id.description == uuid.uuidString)
    #expect(id == sameID)
    #expect(CancellationID() != CancellationID())
}

@Test func engineErrorsExposeCancellationAndUsefulDescriptions() {
    let cancellationID = CancellationID()
    let cancelled = EngineError.cancelled(cancellationID)
    #expect(cancelled.cancellationID == cancellationID)
    #expect(cancelled.errorDescription == "Operation cancelled.")

    let unavailable = EngineError.unavailable(engine: "Vision Engine")
    #expect(unavailable.cancellationID == nil)
    #expect(unavailable.errorDescription == "Vision Engine is unavailable.")

    let invalidResponse = EngineError.invalidResponse(engine: "Model", reason: "missing content")
    #expect(invalidResponse.errorDescription == "Model returned an invalid response: missing content")

    let operationFailed = EngineError.operationFailed(engine: "Memory Engine", reason: "database locked")
    #expect(operationFailed.errorDescription == "Memory Engine failed: database locked")
}

@Test func jarvisIdentityProvidesStableApplicationValues() {
    #expect(JARVISIdentity.displayName == "J.A.R.V.I.S.")
    #expect(JARVISIdentity.version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil)
    #expect(JARVISIdentity.bundleIdentifier == "com.jarvis.native")
    let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let plist = try? Data(contentsOf: packageRoot.appendingPathComponent("Packaging/Info.plist"))
    let metadata = plist.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
    #expect(metadata?["CFBundleShortVersionString"] as? String == JARVISIdentity.version)
    #expect(metadata?["CFBundleIdentifier"] as? String == JARVISIdentity.bundleIdentifier)
}
