import Foundation

public enum PlanStepKind: String, Codable, Sendable, Equatable {
    case observe
    case reason
    case act
    case verify
    case waitForUser
    case branch
}

public enum PlanStepStatus: String, Codable, Sendable, Equatable {
    case pending
    case ready
    case running
    case succeeded
    case failed
    case skipped
    case cancelled
}

public struct PlanPrecondition: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var description: String
    public var isSatisfied: Bool?
    public var relatedEntityID: UUID?

    public init(
        id: UUID = UUID(),
        description: String,
        isSatisfied: Bool? = nil,
        relatedEntityID: UUID? = nil
    ) {
        self.id = id
        self.description = description
        self.isSatisfied = isSatisfied
        self.relatedEntityID = relatedEntityID
    }
}

public struct PlanStep: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var kind: PlanStepKind
    public var title: String
    public var detail: String
    public var dependsOn: [UUID]
    public var preconditions: [PlanPrecondition]
    public var expectedOutcome: String
    public var status: PlanStepStatus
    public var requiresConfirmation: Bool
    public var isReversible: Bool

    public init(
        id: UUID = UUID(),
        kind: PlanStepKind,
        title: String,
        detail: String = "",
        dependsOn: [UUID] = [],
        preconditions: [PlanPrecondition] = [],
        expectedOutcome: String = "",
        status: PlanStepStatus = .pending,
        requiresConfirmation: Bool = false,
        isReversible: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.dependsOn = dependsOn
        self.preconditions = preconditions
        self.expectedOutcome = expectedOutcome
        self.status = status
        self.requiresConfirmation = requiresConfirmation
        self.isReversible = isReversible
    }
}

public struct GoalSpecification: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var statement: String
    public var desiredOutcome: String
    public var constraints: [String]
    public var completionCriteria: [String]
    public var missingInformation: [String]
    public var relatedEntityIDs: [UUID]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        statement: String,
        desiredOutcome: String = "",
        constraints: [String] = [],
        completionCriteria: [String] = [],
        missingInformation: [String] = [],
        relatedEntityIDs: [UUID] = [],
        createdAt: Date = .now
    ) {
        self.id = id
        self.statement = statement
        self.desiredOutcome = desiredOutcome.isEmpty ? statement : desiredOutcome
        self.constraints = constraints
        self.completionCriteria = completionCriteria
        self.missingInformation = missingInformation
        self.relatedEntityIDs = relatedEntityIDs
        self.createdAt = createdAt
    }
}

public struct ExecutionPlan: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var goalID: UUID
    public var title: String
    public var steps: [PlanStep]
    public var alternativeStrategyIDs: [UUID]
    public var status: TaskLifecycleState
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        goalID: UUID,
        title: String,
        steps: [PlanStep] = [],
        alternativeStrategyIDs: [UUID] = [],
        status: TaskLifecycleState = .planned,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.goalID = goalID
        self.title = title
        self.steps = steps
        self.alternativeStrategyIDs = alternativeStrategyIDs
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var readySteps: [PlanStep] {
        let completed = Set(steps.filter { $0.status == .succeeded || $0.status == .skipped }.map(\.id))
        return steps.filter { step in
            step.status == .pending || step.status == .ready
        }.filter { step in
            step.dependsOn.allSatisfy { completed.contains($0) }
        }
    }
}
