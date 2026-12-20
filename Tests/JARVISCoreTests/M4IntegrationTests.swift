import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func applicationCoreLiveViewPermissionDeniedSurfacesError() async throws {
    let capturer = MockScreenCaptureService(permissionGranted: false)
    let core = await MainActor.run {
        ApplicationCore(capturer: capturer)
    }
    await core.startLiveView(target: LiveViewTarget(kind: .display, displayName: "Display 1"))
    let status = await MainActor.run { core.liveViewStatus }
    let error = await MainActor.run { core.liveViewError }
    #expect(status.state == .permissionDenied || error != nil)
}

@Test func applicationCoreLiveViewUpdatesWorldModelWithObservedProvenance() async throws {
    let capturer = MockScreenCaptureService(
        permissionGranted: true,
        frames: [
            (Data([9, 9, 9]), 1280, 720, "frame-hash-1")
        ]
    )
    let world = InMemoryWorldModel()
    let core = await MainActor.run {
        ApplicationCore(capturer: capturer, worldModel: world)
    }
    let target = LiveViewTarget(
        kind: .applicationWindow,
        displayName: "Document.txt",
        applicationName: "TextEdit"
    )
    await core.startLiveView(target: target)
    await core.captureLiveViewOnce()
    let status = await MainActor.run { core.liveViewStatus }
    #expect(status.framesCaptured >= 1)
    #expect(status.lastObservation?.provenance == .observed)

    let apps = await world.entities(ofType: .application)
    #expect(apps.contains { $0.name == "TextEdit" })
    #expect(apps.allSatisfy { $0.provenance == .observed })
}

@Test func applicationCoreIntelligenceUsesLiveObservationWhenRequested() async throws {
    let capturer = MockScreenCaptureService(
        permissionGranted: true,
        frames: [(Data([3, 4, 5]), 800, 600, "obs-hash")]
    )
    let world = InMemoryWorldModel()
    let core = await MainActor.run {
        ApplicationCore(capturer: capturer, worldModel: world)
    }
    let target = LiveViewTarget(
        kind: .applicationWindow,
        displayName: "Notes",
        applicationName: "Notes"
    )
    await core.startLiveView(target: target)
    await core.captureLiveViewOnce()

    await core.runIntelligenceGoal("Focus the Notes window", useLiveObservation: true)
    let task = await MainActor.run { core.intelligenceTask }
    #expect(task != nil)
    #expect(task?.candidateStrategyIDs.isEmpty == false)
    if task?.lastComparison != nil {
        #expect(task?.status == .completed || task?.status == .failed || task?.status == .planned)
    } else {
        #expect(task?.status == .unverified || task?.status == .planned)
    }
}

@Test func applicationCoreStopLiveViewClearsActiveState() async throws {
    let core = await MainActor.run {
        ApplicationCore(capturer: MockScreenCaptureService())
    }
    await core.startLiveView(target: LiveViewTarget(kind: .display, displayName: "Display 1"))
    await core.stopLiveView()
    let status = await MainActor.run { core.liveViewStatus }
    #expect(status.state == .inactive)
    #expect(status.isProcessingVision == false)
}
