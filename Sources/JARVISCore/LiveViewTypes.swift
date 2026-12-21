import Foundation

public enum LiveViewState: String, Codable, Sendable, Equatable {
    case inactive
    case requestingPermission
    case active
    case paused
    case stopping
    case permissionDenied
    case failed
}

public enum LiveViewTargetKind: String, Codable, Sendable, Equatable {
    case display
    case applicationWindow
}

public struct LiveViewTarget: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var kind: LiveViewTargetKind
    public var displayName: String
    public var applicationName: String?
    public let captureID: UInt32?
    public let ownerPID: Int32?

    public init(
        id: UUID = UUID(),
        kind: LiveViewTargetKind,
        displayName: String,
        applicationName: String? = nil,
        captureID: UInt32? = nil,
        ownerPID: Int32? = nil
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.applicationName = applicationName
        self.captureID = captureID
        self.ownerPID = ownerPID
    }
}

public struct ScreenObservation: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var capturedAt: Date
    public var target: LiveViewTarget
    public var contentHash: String
    public var width: Int
    public var height: Int
    public var summary: String?
    public var detectedAppName: String?
    public var detectedWindowTitle: String?
    public var changeFromPrevious: Bool
    public var visionModel: String?
    public var provenance: KnowledgeProvenance

    public init(
        id: UUID = UUID(),
        capturedAt: Date = .now,
        target: LiveViewTarget,
        contentHash: String,
        width: Int,
        height: Int,
        summary: String? = nil,
        detectedAppName: String? = nil,
        detectedWindowTitle: String? = nil,
        changeFromPrevious: Bool = true,
        visionModel: String? = nil,
        provenance: KnowledgeProvenance = .observed
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.target = target
        self.contentHash = contentHash
        self.width = width
        self.height = height
        self.summary = summary
        self.detectedAppName = detectedAppName
        self.detectedWindowTitle = detectedWindowTitle
        self.changeFromPrevious = changeFromPrevious
        self.visionModel = visionModel
        self.provenance = provenance
    }
}

public struct LiveViewStatus: Codable, Sendable, Equatable {
    public var state: LiveViewState
    public var target: LiveViewTarget?
    public var lastObservation: ScreenObservation?
    /// Latest captured frame as PNG bytes for the Live View preview.
    public var lastFramePNG: Data?
    public var activeVisionModel: String?
    public var isProcessingVision: Bool
    public var framesCaptured: Int
    public var visionInvocations: Int
    public var lastError: String?
    public var observationIntervalSeconds: Double

    public init(
        state: LiveViewState = .inactive,
        target: LiveViewTarget? = nil,
        lastObservation: ScreenObservation? = nil,
        lastFramePNG: Data? = nil,
        activeVisionModel: String? = nil,
        isProcessingVision: Bool = false,
        framesCaptured: Int = 0,
        visionInvocations: Int = 0,
        lastError: String? = nil,
        observationIntervalSeconds: Double = 1.5
    ) {
        self.state = state
        self.target = target
        self.lastObservation = lastObservation
        self.lastFramePNG = lastFramePNG
        self.activeVisionModel = activeVisionModel
        self.isProcessingVision = isProcessingVision
        self.framesCaptured = framesCaptured
        self.visionInvocations = visionInvocations
        self.lastError = lastError
        self.observationIntervalSeconds = observationIntervalSeconds
    }
}
