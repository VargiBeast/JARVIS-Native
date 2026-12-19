import SwiftUI
import Combine

/// Central application state. Future engines will publish into this object.
@MainActor
final class AppState: ObservableObject {

    // MARK: - Navigation

    @Published var selectedDestination: NavigationDestination = .home

    // MARK: - Assistant (foundation only — not yet connected to real AI / audio)

    @Published var assistantState: AssistantState = .idle

    // MARK: - Window / UI

    @Published var isLiveViewExpanded: Bool = false

    // MARK: - Diagnostics (placeholder)

    @Published var lastError: String?

    func clearError() {
        lastError = nil
    }
}

enum AssistantState: String, CaseIterable, Identifiable {
    case idle
    case listening
    case thinking
    case speaking
    case executing
    case waiting
    case error

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .idle: return "Idle"
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
        case .executing: return "Executing"
        case .waiting: return "Waiting"
        case .error: return "Error"
        }
    }
}

enum NavigationDestination: String, CaseIterable, Identifiable, Hashable {
    case home
    case conversations
    case computer
    case memory
    case activity
    case skills
    case intelligence
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .conversations: return "Conversations"
        case .computer: return "Computer"
        case .memory: return "Memory"
        case .activity: return "Activity"
        case .skills: return "Skills"
        case .intelligence: return "Intelligence"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .conversations: return "bubble.left.and.bubble.right.fill"
        case .computer: return "desktopcomputer"
        case .memory: return "brain.head.profile"
        case .activity: return "waveform.path.ecg"
        case .skills: return "puzzlepiece.extension.fill"
        case .intelligence: return "cpu.fill"
        case .settings: return "gearshape.fill"
        }
    }
}
