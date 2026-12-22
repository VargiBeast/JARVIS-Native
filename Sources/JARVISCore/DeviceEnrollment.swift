import Foundation

public struct DeviceRegistration: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var deviceID: UUID?
    public var name: String
    public var enrolledAt: Date?
    public var account: String { "mac.device." + id.uuidString }
    public init(id: UUID = UUID(), deviceID: UUID? = nil, name: String, enrolledAt: Date? = nil) {
        self.id = id; self.deviceID = deviceID; self.name = name; self.enrolledAt = enrolledAt
    }
    /// The authenticated credential identifies a slot. A revoked slot, a
    /// different installation, or a duplicate identity across slots is rejected.
    public static func acceptedIndex(slot: UUID, device: UUID, in registry: [Self]) -> Int? {
        guard let index = registry.firstIndex(where: { $0.id == slot }),
              (registry[index].deviceID == nil || registry[index].deviceID == device),
              !registry.contains(where: { $0.id != slot && $0.deviceID == device }) else { return nil }
        return index
    }
}
