import SwiftUI

/// Floating Liquid Glass command input.
/// Phase 4: text send is live (Ollama streaming). Voice still pending.
struct InputBar: View {
    @EnvironmentObject private var appState: AppState
    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: JARVISTheme.Spacing.sm) {
            // Microphone (still disabled)
            Button {
                // Voice later
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .disabled(true)
            .opacity(0.65)
            .help("Voice input — coming in a later phase")

            // Text field
            TextField("Ask J.A.R.V.I.S. anything…", text: $draft)
                .textFieldStyle(.plain)
                .font(JARVISTheme.Typography.body)
                .foregroundStyle(JARVISTheme.Colors.textPrimary)
                .focused($isFocused)
                .onSubmit { send() }
                .disabled(appState.assistantState == .thinking || appState.assistantState == .speaking)

            // Send
            Button {
                send()
            } label: {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(canSend ? JARVISTheme.Colors.cyan : JARVISTheme.Colors.cyan.opacity(0.4))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .help("Send")
        }
        .padding(.horizontal, JARVISTheme.Spacing.sm)
        .padding(.vertical, 6)
        .jarvisGlass(cornerRadius: JARVISTheme.Radius.xl, tint: JARVISTheme.Colors.cyan.opacity(0.15), interactive: false)
        .overlay(
            RoundedRectangle(cornerRadius: JARVISTheme.Radius.xl, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyan.opacity(0.35),
                            JARVISTheme.Colors.blue.opacity(0.15),
                            JARVISTheme.Colors.cyan.opacity(0.25)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.12), radius: 16, x: 0, y: 4)
        .onAppear { isFocused = true }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        appState.assistantState != .thinking &&
        appState.assistantState != .speaking
    }

    private func send() {
        guard canSend else { return }
        let text = draft
        draft = ""
        appState.sendMessage(text)
    }
}
