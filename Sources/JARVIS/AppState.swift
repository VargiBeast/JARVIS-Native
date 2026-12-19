import SwiftUI
import Combine

/// Central application state. Future engines will publish into this object.
@MainActor
final class AppState: ObservableObject {

    // MARK: - Navigation

    @Published var selectedDestination: NavigationDestination = .home

    // MARK: - Assistant

    @Published var assistantState: AssistantState = .idle

    // MARK: - Connection status

    @Published var isBackendConnected: Bool = false

    // MARK: - Chat (Phase 4)

    struct ChatMessage: Identifiable, Sendable {
        let id = UUID()
        let role: String   // "user" | "assistant"
        var content: String
        let timestamp = Date()
    }

    @Published var messages: [ChatMessage] = []
    @Published var currentModel: String = "llama3.2"   // changeable later

    private let ollama = OllamaClient()

    // MARK: - Window / UI

    @Published var isLiveViewExpanded: Bool = false

    // MARK: - Diagnostics

    @Published var lastError: String?

    func clearError() {
        lastError = nil
    }

    var statusLabel: String {
        if isBackendConnected {
            return "Online · \(currentModel)"
        }
        return "Ollama offline · start with `ollama serve`"
    }

    // MARK: - Lifecycle

    init() {
        Task { await refreshBackendStatus() }
    }

    func refreshBackendStatus() async {
        isBackendConnected = await ollama.isAvailable()
    }

    // MARK: - Chat

    func sendMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Add user message immediately
        messages.append(ChatMessage(role: "user", content: trimmed))

        // Placeholder assistant message we will stream into
        let assistantIndex = messages.count
        messages.append(ChatMessage(role: "assistant", content: ""))

        assistantState = .thinking
        lastError = nil

        Task {
            do {
                let history = messages.dropLast().map {
                    OllamaClient.ChatMessage(role: $0.role, content: $0.content)
                }

                let stream = await ollama.streamChat(model: currentModel, messages: history)

                for try await delta in stream {
                    if assistantIndex < messages.count {
                        messages[assistantIndex].content += delta
                    }
                    assistantState = .speaking
                }

                assistantState = .idle
            } catch {
                lastError = error.localizedDescription
                assistantState = .error
                if assistantIndex < messages.count && messages[assistantIndex].content.isEmpty {
                    messages[assistantIndex].content = "Error: \(error.localizedDescription)"
                }
            }
        }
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

    var subtitle: String {
        switch self {
        case .home: return "Your AI command center"
        case .conversations: return "Chat with J.A.R.V.I.S."
        case .computer: return "Control your Mac"
        case .memory: return "Your knowledge base"
        case .activity: return "Live system activity"
        case .skills: return "Specialized capabilities"
        case .intelligence: return "Advanced AI systems"
        case .settings: return "Customize J.A.R.V.I.S."
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .conversations: return "bubble.left.and.bubble.right.fill"
        case .computer: return "desktopcomputer"
        case .memory: return "cylinder.fill"
        case .activity: return "waveform.path.ecg"
        case .skills: return "star.fill"
        case .intelligence: return "brain.head.profile"
        case .settings: return "gearshape.fill"
        }
    }
}
