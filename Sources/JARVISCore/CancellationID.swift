import Foundation

public struct CancellationID: Hashable, Identifiable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init() {
        rawValue = UUID()
    }

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }

    public var id: UUID {
        rawValue
    }

    public var description: String {
        rawValue.uuidString
    }
}
