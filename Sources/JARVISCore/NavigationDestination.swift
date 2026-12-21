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

    public var title: String {
        switch self {
        case .home: "Home"
        case .conversations: "Conversations"
        case .computer: "Computer"
        case .camera: "Camera"
        case .memory: "Memory"
        case .activity: "Activity"
        case .skills: "Skills"
        case .intelligence: "Intelligence"
        case .settings: "Settings"
        }
    }

    public var subtitle: String {
        switch self {
        case .home: "Your AI command center"
        case .conversations: "Chat with J.A.R.V.I.S."
        case .computer: "Control your Mac"
        case .camera: "See and draw"
        case .memory: "Your knowledge base"
        case .activity: "Live system activity"
        case .skills: "Specialized capabilities"
        case .intelligence: "Advanced AI systems"
        case .settings: "Customize J.A.R.V.I.S."
        }
    }

    public var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .conversations: "bubble.left.and.bubble.right.fill"
        case .computer: "desktopcomputer"
        case .camera: "camera.fill"
        case .memory: "cylinder.fill"
        case .activity: "waveform.path.ecg"
        case .skills: "star.fill"
        case .intelligence: "brain.head.profile"
        case .settings: "gearshape.fill"
        }
    }
}
