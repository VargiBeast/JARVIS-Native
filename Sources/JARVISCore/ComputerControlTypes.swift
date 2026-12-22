import Foundation

// MARK: - Actions

public enum ComputerActionKind: String, Codable, Sendable, Equatable, CaseIterable {
    case moveMouse
    case click
    case doubleClick
    case typeText
    case keyShortcut
    case scroll
    case activateApp
    case openURL
    case draw
    case focusElement
    case wait
    case observe
    case verify
}

public enum ComputerActionStatus: String, Codable, Sendable, Equatable {
    case pending
    case running
    case succeeded
    case failed
    case cancelled
    case blockedBySafety
    case needsApproval
    case unverified
}

public struct ScreenPoint: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct ComputerAction: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var kind: ComputerActionKind
    public var description: String
    public var point: ScreenPoint?
    public var text: String?
    public var keyCode: Int?
    public var modifiers: [String]
    public var scrollDelta: Double?
    public var appBundleID: String?
    public var elementRole: String?
    public var elementLabel: String?
    public var preconditions: [String]
    public var expectedOutcome: String
    public var requiresApproval: Bool
    public var isReversible: Bool
    public var status: ComputerActionStatus
    public var errorMessage: String?
    public var verified: Bool?

    public init(
        id: UUID = UUID(),
        kind: ComputerActionKind,
        description: String,
        point: ScreenPoint? = nil,
        text: String? = nil,
        keyCode: Int? = nil,
        modifiers: [String] = [],
        scrollDelta: Double? = nil,
        appBundleID: String? = nil,
        elementRole: String? = nil,
        elementLabel: String? = nil,
        preconditions: [String] = [],
        expectedOutcome: String = "",
        requiresApproval: Bool = false,
        isReversible: Bool = true,
        status: ComputerActionStatus = .pending,
        errorMessage: String? = nil,
        verified: Bool? = nil
    ) {
        self.id = id
        self.kind = kind
        self.description = description
        self.point = point
        self.text = text
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.scrollDelta = scrollDelta
        self.appBundleID = appBundleID
        self.elementRole = elementRole
        self.elementLabel = elementLabel
        self.preconditions = preconditions
        self.expectedOutcome = expectedOutcome
        self.requiresApproval = requiresApproval
        self.isReversible = isReversible
        self.status = status
        self.errorMessage = errorMessage
        self.verified = verified
    }
}

// MARK: - Perception

public struct UIElementSnapshot: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var role: String
    public var title: String?
    public var value: String?
    public var description: String?
    public var isEnabled: Bool
    public var frame: CGRectCodable?
    public var appName: String?

    public init(
        id: UUID = UUID(),
        role: String,
        title: String? = nil,
        value: String? = nil,
        description: String? = nil,
        isEnabled: Bool = true,
        frame: CGRectCodable? = nil,
        appName: String? = nil
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.value = value
        self.description = description
        self.isEnabled = isEnabled
        self.frame = frame
        self.appName = appName
    }
}

public struct CGRectCodable: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var center: ScreenPoint {
        ScreenPoint(x: x + width / 2, y: y + height / 2)
    }
}

public struct PerceptionSnapshot: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var capturedAt: Date
    public var frontmostAppName: String?
    public var frontmostAppBundleID: String?
    public var focusedWindowTitle: String?
    public var elements: [UIElementSnapshot]
    public var notes: [String]
    public var contentFingerprint: String

    public init(
        id: UUID = UUID(),
        capturedAt: Date = .now,
        frontmostAppName: String? = nil,
        frontmostAppBundleID: String? = nil,
        focusedWindowTitle: String? = nil,
        elements: [UIElementSnapshot] = [],
        notes: [String] = [],
        contentFingerprint: String = ""
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.frontmostAppName = frontmostAppName
        self.frontmostAppBundleID = frontmostAppBundleID
        self.focusedWindowTitle = focusedWindowTitle
        self.elements = elements
        self.notes = notes
        self.contentFingerprint = contentFingerprint
    }
}

// MARK: - Autonomy task

public enum AutonomyPhase: String, Codable, Sendable, Equatable {
    case idle
    case observing
    case understanding
    case imagining
    case planning
    case awaitingApproval
    case executing
    case verifying
    case recovering
    case completed
    case failed
    case cancelled
}

public struct AutonomyTaskProgress: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var goal: String
    public var phase: AutonomyPhase
    public var plan: ExecutionPlan?
    public var actions: [ComputerAction]
    public var perception: PerceptionSnapshot?
    public var simulationLikelihood: Double?
    public var statusMessage: String
    public var needsApproval: Bool
    public var approvedActionIDs: Set<UUID>
    public var metrics: AutonomyMetrics
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        goal: String,
        phase: AutonomyPhase = .idle,
        plan: ExecutionPlan? = nil,
        actions: [ComputerAction] = [],
        perception: PerceptionSnapshot? = nil,
        simulationLikelihood: Double? = nil,
        statusMessage: String = "",
        needsApproval: Bool = false,
        approvedActionIDs: Set<UUID> = [],
        metrics: AutonomyMetrics = AutonomyMetrics(),
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.goal = goal
        self.phase = phase
        self.plan = plan
        self.actions = actions
        self.perception = perception
        self.simulationLikelihood = simulationLikelihood
        self.statusMessage = statusMessage
        self.needsApproval = needsApproval
        self.approvedActionIDs = approvedActionIDs
        self.metrics = metrics
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct AutonomyMetrics: Codable, Sendable, Equatable {
    public var perceptionMs: Double?
    public var planningMs: Double?
    public var firstActionMs: Double?
    public var totalMs: Double?
    public var actionsAttempted: Int
    public var actionsVerified: Int

    public init(
        perceptionMs: Double? = nil,
        planningMs: Double? = nil,
        firstActionMs: Double? = nil,
        totalMs: Double? = nil,
        actionsAttempted: Int = 0,
        actionsVerified: Int = 0
    ) {
        self.perceptionMs = perceptionMs
        self.planningMs = planningMs
        self.firstActionMs = firstActionMs
        self.totalMs = totalMs
        self.actionsAttempted = actionsAttempted
        self.actionsVerified = actionsVerified
    }
}

// MARK: - Safety

public enum SafetyPolicy {
    /// Heuristic: destructive / external / irreversible operations need approval.
    public static func requiresApproval(for text: String) -> Bool {
        let lower = text.lowercased()
        let keywords = [
            "delete", "remove", "trash", "purchase", "buy", "pay",
            "send email", "send message", "post ", "publish",
            "password", "security", "format", "erase",
            "sudo", "rm -rf", "drop table"
        ]
        return keywords.contains { lower.contains($0) }
    }

    public static func classifyAction(_ action: ComputerAction) -> ComputerAction {
        var a = action
        if requiresApproval(for: action.description) || requiresApproval(for: action.text ?? "") {
            a.requiresApproval = true
            a.isReversible = false
        }
        if ![.observe, .verify, .wait, .activateApp].contains(action.kind) {
            a.requiresApproval = true
        }
        return a
    }
}

public enum ComputerControlError: Error, LocalizedError, Sendable, Equatable {
    case accessibilityDenied
    case permissionDenied(String)
    case elementNotFound(String)
    case executionFailed(String)
    case verificationFailed(String)
    case cancelled
    case needsApproval(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .accessibilityDenied:
            return "Accessibility permission denied. System Settings → Privacy & Security → Accessibility."
        case .permissionDenied(let m): return m
        case .elementNotFound(let m): return "Element not found: \(m)"
        case .executionFailed(let m): return "Action failed: \(m)"
        case .verificationFailed(let m): return "Verification failed: \(m)"
        case .cancelled: return "Computer control cancelled."
        case .needsApproval(let m): return "Approval required: \(m)"
        case .unsupported(let m): return "Unsupported: \(m)"
        }
    }
}
