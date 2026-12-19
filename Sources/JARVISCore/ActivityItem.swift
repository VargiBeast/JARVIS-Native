import Foundation

public struct ActivityItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let detail: String?
    public let occurredAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        detail: String? = nil,
        occurredAt: Date
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.occurredAt = occurredAt
    }

    public var displayText: String {
        guard let detail, !detail.isEmpty else { return title }
        return "\(title): \(detail)"
    }
}
