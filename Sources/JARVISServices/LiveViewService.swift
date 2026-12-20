import Foundation
import JARVISCore

/// Continuous screen observation with throttling, change detection, World Model sync.
public actor LiveViewService {
    private let capturer: any ScreenCapturing
    private let worldModel: InMemoryWorldModel
    private var status: LiveViewStatus
    private var loopTask: Task<Void, Never>?
    private var lastHash: String?
    private var minimumInterval: Double
    private var visionModelName: String?

    public init(
        capturer: any ScreenCapturing,
        worldModel: InMemoryWorldModel = InMemoryWorldModel(),
        observationIntervalSeconds: Double = 1.5
    ) {
        self.capturer = capturer
        self.worldModel = worldModel
        self.minimumInterval = max(0.5, observationIntervalSeconds)
        self.status = LiveViewStatus(observationIntervalSeconds: self.minimumInterval)
    }

    public func currentStatus() -> LiveViewStatus { status }

    public func setVisionModel(_ name: String?) {
        visionModelName = name
        status.activeVisionModel = name
    }

    public func listTargets() async throws -> [LiveViewTarget] {
        try await capturer.listTargets()
    }

    public func start(target: LiveViewTarget) async throws {
        status.state = .requestingPermission
        let permitted = await capturer.requestPermission()
        guard permitted else {
            status.state = .permissionDenied
            status.lastError = ScreenCaptureError.permissionDenied.localizedDescription
            throw ScreenCaptureError.permissionDenied
        }

        status.target = target
        status.state = .active
        status.lastError = nil
        startLoop()
    }

    public func pause() {
        guard status.state == .active else { return }
        status.state = .paused
        loopTask?.cancel()
        loopTask = nil
    }

    public func resume() {
        guard status.state == .paused, status.target != nil else { return }
        status.state = .active
        startLoop()
    }

    public func stop() {
        status.state = .stopping
        loopTask?.cancel()
        loopTask = nil
        status.state = .inactive
        status.isProcessingVision = false
    }

    private func startLoop() {
        loopTask?.cancel()
        loopTask = Task { [minimumInterval] in
            while !Task.isCancelled {
                await self.captureOnce()
                let state = await self.currentStatus().state
                if state != .active { break }
                try? await Task.sleep(nanoseconds: UInt64(minimumInterval * 1_000_000_000))
            }
        }
    }

    public func captureOnce() async {
        guard status.state == .active || status.state == .paused else { return }
        guard let target = status.target else { return }
        do {
            let (data, width, height, hash) = try await capturer.captureFrame(target: target)
            status.framesCaptured += 1
            let changed = (lastHash == nil) || (lastHash != hash)
            lastHash = hash

            var observation = ScreenObservation(
                target: target,
                contentHash: hash,
                width: width,
                height: height,
                changeFromPrevious: changed,
                visionModel: nil,
                provenance: .observed
            )

            // Only invoke vision path on meaningful change; record local metadata always.
            if changed {
                status.isProcessingVision = true
                observation.summary = "Frame \(width)x\(height) hash=\(hash.prefix(8))"
                observation.detectedAppName = target.applicationName
                observation.detectedWindowTitle = target.kind == .applicationWindow ? target.displayName : nil
                observation.visionModel = visionModelName
                status.visionInvocations += 1
                try await syncWorldModel(observation)
                status.isProcessingVision = false
            }

            status.lastObservation = observation
            status.lastError = nil
            _ = data // retained for future vision payload plumbing
        } catch is CancellationError {
            status.lastError = ScreenCaptureError.cancelled.localizedDescription
        } catch {
            status.lastError = error.localizedDescription
            if status.state == .active {
                status.state = .failed
            }
            status.isProcessingVision = false
        }
    }

    private func syncWorldModel(_ observation: ScreenObservation) async throws {
        if let appName = observation.detectedAppName, !appName.isEmpty {
            let app = WorldEntity(
                type: .application,
                name: appName,
                properties: [
                    WorldProperty(key: "source", value: "live-view", provenance: .observed)
                ],
                stateKind: .current,
                provenance: .observed,
                confidence: 0.85
            )
            try await worldModel.upsertEntity(app)
        }
        if let title = observation.detectedWindowTitle, !title.isEmpty {
            let window = WorldEntity(
                type: .window,
                name: title,
                properties: [
                    WorldProperty(key: "contentHash", value: observation.contentHash, provenance: .observed),
                    WorldProperty(key: "size", value: "\(observation.width)x\(observation.height)", provenance: .observed)
                ],
                stateKind: .current,
                provenance: .observed,
                confidence: 0.8
            )
            try await worldModel.upsertEntity(window)
        }
        await worldModel.recordHistorySnapshot(label: "live-view-\(observation.id.uuidString.prefix(8))")
    }
}
