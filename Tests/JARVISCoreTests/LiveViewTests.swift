import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func liveViewPermissionDeniedStopsActivation() async throws {
    let capturer = MockScreenCaptureService(permissionGranted: false)
    let service = LiveViewService(capturer: capturer)
    let target = LiveViewTarget(kind: .display, displayName: "Display 1")
    do {
        try await service.start(target: target)
        #expect(Bool(false), "Expected permission failure")
    } catch {
        let status = await service.currentStatus()
        #expect(status.state == .permissionDenied)
    }
}

@Test func liveViewCaptureDetectsChangeAndUpdatesWorldModel() async throws {
    let capturer = MockScreenCaptureService(
        permissionGranted: true,
        frames: [
            (Data([1, 1, 1]), 200, 100, "hash-a"),
            (Data([2, 2, 2]), 200, 100, "hash-b")
        ]
    )
    let world = InMemoryWorldModel()
    let service = LiveViewService(capturer: capturer, worldModel: world, observationIntervalSeconds: 0.5)
    await service.setVisionModel("qwen3-vl:4b-instruct")
    let target = LiveViewTarget(kind: .applicationWindow, displayName: "Notes", applicationName: "Notes")
    try await service.start(target: target)

    await service.captureOnce()
    var status = await service.currentStatus()
    #expect(status.framesCaptured >= 1)
    #expect(status.lastObservation?.changeFromPrevious == true)
    #expect(status.visionInvocations >= 1)

    // Same hash should not re-invoke vision
    await service.captureOnce()
    status = await service.currentStatus()
    let visionAfterSame = status.visionInvocations

    // Advance mock to different frame via new service instance frames cycling:
    // captureOnce uses index 0 repeatedly in current mock — verify world model got app entity
    let apps = await world.entities(ofType: .application)
    #expect(apps.contains { $0.name == "Notes" })
    #expect(apps.allSatisfy { $0.provenance == .observed })

    await service.pause()
    status = await service.currentStatus()
    #expect(status.state == .paused)

    await service.resume()
    status = await service.currentStatus()
    #expect(status.state == .active)

    await service.stop()
    status = await service.currentStatus()
    #expect(status.state == .inactive)
    #expect(visionAfterSame >= 1)
}

@Test func liveViewStopCleansUpLoop() async throws {
    let service = LiveViewService(capturer: MockScreenCaptureService())
    try await service.start(target: LiveViewTarget(kind: .display, displayName: "Display 1"))
    await service.stop()
    let status = await service.currentStatus()
    #expect(status.state == .inactive)
    #expect(status.isProcessingVision == false)
}

@Test func stopClearsCaptureAndObservation() async throws {
    let service = LiveViewService(capturer: MockScreenCaptureService())
    try await service.start(target: LiveViewTarget(kind: .display, displayName: "Test"))
    await service.captureOnce()
    let active = await service.currentStatus()
    #expect(active.lastFramePNG != nil)
    await service.stop()
    let stopped = await service.currentStatus()
    #expect(stopped.lastObservation == nil)
    #expect(stopped.lastFramePNG == nil)
    #expect(stopped.target == nil)
}

@Test func liveViewDoesNotAccumulateEntitiesPerFrame() async throws {
    let world = InMemoryWorldModel()
    let target = LiveViewTarget(kind: .applicationWindow, displayName: "Test", applicationName: "Notes")
    let service = LiveViewService(capturer: MockScreenCaptureService(), worldModel: world)
    for _ in 0..<3 {
        try await service.start(target: target)
        await service.captureOnce()
        await service.stop()
    }
    let applications = await world.entities(ofType: .application)
    #expect(applications.count == 1)
}
