import SwiftUI
import JARVISCore
import JARVISServices

struct ConversationsView: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var isRenaming = false
    @State private var renameTitle = ""
    @State private var deletingID: UUID?
    @State private var note: ConversationMessage?
    @State private var noteTitle = ""
    @State private var noteBody = ""

    private var activeMessages: [ConversationMessage] {
        intelligence.activeConversation?.messages ?? []
    }

    private var latestContent: String {
        activeMessages.last?.content ?? ""
    }

    nonisolated private static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        return String(format: "%.1fs", seconds)
    }

    var body: some View {
        HStack(spacing: 14) {
            conversationList
                .frame(width: 230)

            conversationDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(item: $note) { _ in
            VStack(alignment: .leading, spacing: 12) {
                Text("Save a long-term note").font(.title2.bold())
                Text("Review the content before saving. Recall stays off until enabled in Memory.")
                    .font(.callout).foregroundStyle(.secondary)
                TextField("Title", text: $noteTitle)
                TextEditor(text: $noteBody).frame(height: 150)
                if let error = intelligence.memoryError { Text(error).foregroundStyle(.red) }
                HStack {
                    Button("Cancel", role: .cancel) { note = nil }
                    Spacer()
                    Button("Save note") {
                        Task {
                            await intelligence.createMemory(title: noteTitle, content: noteBody)
                            if intelligence.memoryError == nil { note = nil }
                        }
                    }.buttonStyle(.borderedProminent)
                    .disabled(noteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              noteBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.frame(width: 450).padding(22)
        }
    }

    private var conversationList: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 12,
            tint: JARVISTheme.Colors.blue.opacity(0.5),
            glowIntensity: 0.8
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("CONVERSATIONS")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    Spacer()
                    Button {
                        intelligence.createConversation()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .help("New conversation")
                }

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(intelligence.conversations) { conversation in
                            Button {
                                intelligence.selectConversation(conversation.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(conversation.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(2)
                                    Text("\(conversation.messages.count) messages")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9)
                                .background(
                                    RoundedRectangle(cornerRadius: 9)
                                        .fill(
                                            conversation.id == intelligence.activeConversationID
                                                ? JARVISTheme.Colors.blue.opacity(0.38)
                                                : Color.clear
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(JARVISTheme.Colors.textPrimary)
                        }
                    }
                }
            }
        }
    }

    private var conversationDetail: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 16,
            tint: JARVISTheme.Colors.blue.opacity(0.42),
            glowIntensity: 0.85
        ) {
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(intelligence.activeConversation?.title ?? "Conversation")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary)
                        Text("\(intelligence.configuration.model) · \(intelligence.performanceProfile.displayName)")
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    }
                    Spacer()
                    if intelligence.isGenerating {
                        ProgressView()
                            .controlSize(.small)
                            .tint(JARVISTheme.Colors.cyanBright)
                        Text("\(intelligence.assistantState.displayName) · \(Self.formatDuration(intelligence.liveElapsedSeconds))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(JARVISTheme.Colors.cyanBright)
                    } else {
                        Text(intelligence.assistantState.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    }
                }

                HStack(spacing: 8) {
                    Button(intelligence.activeConversation?.isSaved == true ? "Saved" : "Save conversation") {
                        let conversationID = intelligence.activeConversationID
                        let nextSaved = intelligence.activeConversation?.isSaved != true
                        Task {
                            await intelligence.setConversationSaved(conversationID, isSaved: nextSaved)
                        }
                    }
                    .disabled(intelligence.activeConversation == nil)
                    .buttonStyle(.bordered)

                    Button("Rename") {
                        guard let conversation = intelligence.activeConversation else { return }
                        renameTitle = conversation.title
                        isRenaming = true
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("Delete", role: .destructive) {
                        guard let conversationID = intelligence.activeConversation?.id else { return }
                        deletingID = conversationID
                    }
                    .confirmationDialog("Delete this conversation and its search entries?", isPresented: Binding(
                        get: { deletingID != nil }, set: { if !$0 { deletingID = nil } }
                    ), presenting: deletingID) { id in
                        Button("Delete permanently", role: .destructive) {
                            Task { await intelligence.deleteConversation(id) }
                        }
                    }
                    .alert("Rename conversation", isPresented: $isRenaming) {
                        TextField("Title", text: $renameTitle)
                        Button("Cancel", role: .cancel) {}
                        Button("Rename") {
                            guard let conversationID = intelligence.activeConversation?.id else { return }
                            Task {
                                await intelligence.renameConversation(conversationID, title: renameTitle)
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }

                Rectangle()
                    .fill(JARVISTheme.Colors.borderSubtle)
                    .frame(height: 1)

                if let model = intelligence.lastRoutedModel {
                    Text(([model] + intelligence.recalledTitles).joined(separator: "  ·  "))
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                        .lineLimit(2).help("Latest chat model and recalled notes")
                }
                let messages = activeMessages
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if messages.isEmpty {
                                ContentUnavailableView(
                                    "Start a conversation",
                                    systemImage: "bubble.left.and.bubble.right",
                                    description: Text("Enter a message below. J.A.R.V.I.S. will respond using the configured local Ollama model.")
                                )
                                .frame(maxWidth: .infinity, minHeight: 300)
                            } else {
                                ForEach(messages) { message in
                                    ConversationMessageBubble(message: message)
                                        .id(message.id)
                                        .contextMenu {
                                            if message.status == .complete {
                                                Button("Review and save as note…") {
                                                    noteTitle = String(message.content.prefix(42))
                                                    noteBody = message.content
                                                    note = message
                                                }
                                            }
                                        }
                                }
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .onChange(of: latestContent) { _, _ in
                        guard let lastID = messages.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }

                if let error = intelligence.lastError, messages.last?.errorMessage != error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

private struct ConversationMessageBubble: View {
    let message: ConversationMessage

    nonisolated private var isUser: Bool { message.role == .user }
    nonisolated private static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        return String(format: "%.1fs", seconds)
    }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 50) }
            VStack(alignment: .leading, spacing: 6) {
                Text(isUser ? "YOU" : "J.A.R.V.I.S.")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(isUser ? JARVISTheme.Colors.cyanBright : JARVISTheme.Colors.textSecondary)
                if message.content.isEmpty && message.status == .streaming {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Thinking…")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                } else {
                    Text(message.content)
                        .font(.system(size: 13))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let error = message.errorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                }
                if message.status == .cancelled {
                    Text("Generation stopped")
                        .font(.system(size: 10.5))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                } else if message.status == .complete && !isUser {
                    Label("Complete", systemImage: "checkmark.circle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
                if !isUser, let duration = message.responseDurationSeconds {
                    HStack(spacing: 8) {
                        Text(Self.formatDuration(duration))
                        if let ttft = message.timeToFirstTokenSeconds {
                            Text("TTFT \(Self.formatDuration(ttft))")
                        }
                        if let throughput = message.tokensPerSecond {
                            Text(String(format: "%.1f tok/s", throughput))
                        }
                        if let load = message.modelLoadDurationSeconds {
                            Text("load \(Self.formatDuration(load))")
                        }
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                }
            }
            .padding(12)
            .frame(maxWidth: 650, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isUser ? JARVISTheme.Colors.blue.opacity(0.28) : Color.white.opacity(0.045))
            )
            if !isUser { Spacer(minLength: 50) }
        }
        .frame(maxWidth: .infinity)
    }
}
