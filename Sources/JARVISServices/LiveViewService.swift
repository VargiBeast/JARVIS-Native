import Foundation
import Vision
import JARVISCore

/// Continuous screen observation with throttling, change detection, World Model sync.
public actor LiveViewService {
    private let capturer: any ScreenCapturing
    private let worldModel: InMemoryWorldModel
    private var status: LiveViewStatus
    private var loopTask: Task<Void, Never>?
    private var revision = 0
    private var capturing: Int?
    private var lastHash: String?
    private var minimumInterval: Double
    private var visionModelName: String?

    public init(
        capturer: any ScreenCapturing,
        worldModel: InMemoryWorldModel = InMemoryWorldModel(),
        observationIntervalSeconds: Double = 1.0
    ) {
        self.capturer = capturer
        self.worldModel = worldModel
        self.minimumInterval = max(0.35, observationIntervalSeconds)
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
        stop()
        let session = revision
        status.state = .requestingPermission
        let permitted = await capturer.requestPermission()
        guard session == revision, !Task.isCancelled else { throw CancellationError() }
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
        revision += 1
        status.isProcessingVision = false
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
        revision += 1
        lastHash = nil
        status.target = nil
        status.lastObservation = nil
        status.state = .stopping
        loopTask?.cancel()
        loopTask = nil
        status.state = .inactive
        status.isProcessingVision = false
        status.lastFramePNG = nil
    }

    private func startLoop() {
        loopTask?.cancel()
        loopTask = Task { [weak self, minimumInterval] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(minimumInterval)) } catch { return }
                guard await self?.readState() == .active else { return }
                await self?.captureOnce()
            }
        }
    }

    private func readState() -> LiveViewState { status.state }

    // Keep spatial counts only. No text, pixels or window titles go to a model.
    private static func layout(_ data: Data) async -> String? {
        let request = VNDetectTextRectanglesRequest()
        request.reportCharacterBoxes = false
        do {
            try VNImageRequestHandler(data: data, options: [:]).perform([request])
            let boxes = request.results ?? []
            let left = boxes.filter { $0.boundingBox.midX < 0.5 }.count
            return "\(boxes.count) text regions · \(left) left · \(boxes.count - left) right"
        } catch { return nil }
    }

    public func captureOnce() async {
        guard status.state == .active || status.state == .paused else { return }
        guard let target = status.target, capturing != revision else { return }
        let session = revision
        capturing = session
        defer { if capturing == session { capturing = nil } }
        do {
            let (data, width, height, hash) = try await capturer.captureFrame(target: target)
            guard session == revision, !Task.isCancelled else { return }
            status.framesCaptured += 1
            let changed = (lastHash == nil) || (lastHash != hash)
            if !changed, var previous = status.lastObservation {
                previous.capturedAt = .now
                previous.changeFromPrevious = false
                status.lastObservation = previous
                return
            }

            status.lastFramePNG = data

            var observation = ScreenObservation(
                target: target,
                contentHash: hash,
                width: width,
                height: height,
                changeFromPrevious: changed,
                visionModel: nil,
                provenance: .observed
            )

            if changed {
                status.isProcessingVision = true
                status.visionInvocations += 1
                let summary = await Self.layout(data)
                guard session == revision else { return }
                observation.summary = summary ?? "\(width)×\(height) · layout unavailable"
                observation.detectedAppName = target.applicationName
                observation.detectedWindowTitle = target.kind == .applicationWindow ? target.displayName : nil
                observation.visionModel = summary == nil ? nil : "Apple Vision"
                try await syncWorldModel(observation)
                guard session == revision else { return }
                lastHash = hash
                status.isProcessingVision = false
            }

            status.lastObservation = observation
            status.lastError = nil
        } catch is CancellationError {
            guard session == revision else { return }
            status.isProcessingVision = false
        } catch {
            guard session == revision else { return }
            status.lastFramePNG = nil
            status.lastObservation = nil
            status.lastError = error.localizedDescription
            status.state = .failed
            status.isProcessingVision = false
        }
    }

    private func syncWorldModel(_ observation: ScreenObservation) async throws {
        var observed: [WorldEntity] = []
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
            observed.append(app)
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
            observed.append(window)
        }
        try await worldModel.replaceDesktopEntities(observed, source: "live")
        await worldModel.recordHistorySnapshot(label: "live-view-\(observation.id.uuidString.prefix(8))")
    }
}
