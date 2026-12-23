public enum NavigationDestination: String, CaseIterable, Identifiable, Hashable, Sendable {
    case home
    case conversations
    case computer
    case camera
    case memory
    case activity
    case skills
    case intelligence
    case settings

    public var id: String { rawValue }
}
