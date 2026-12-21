import SwiftUI
import JARVISCore
import JARVISServices

struct InputBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 14) {
            Button {
                isFocused = true
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.cyanBright)
                    .frame(width: 42, height: 46)
            }
            .buttonStyle(.plain)
            .help("Voice input (coming soon)")

            ZStack(alignment: .leading) {
                if draft.isEmpty {
                    Text("Ask J.A.R.V.I.S. anything…")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color(red: 0.78, green: 0.86, blue: 0.96).opacity(0.62))
                        .allowsHitTesting(false)
                }

                TextField("", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    .lineLimit(1...4)
                    .focused($isFocused)
                    .onSubmit(send)
                    .accessibilityLabel("Message J.A.R.V.I.S.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if intelligence.isGenerating {
                Button {
                    intelligence.stopGeneration()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .frame(width: 42, height: 46)
                }
                .buttonStyle(.plain)
                .help("Stop generation")
            }

            Button(action: send) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(canSend ? JARVISTheme.Colors.cyanBright : JARVISTheme.Colors.textTertiary)
                    .frame(width: 42, height: 46)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .help("Send message")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 68)
        .onAppear {
            isFocused = true
        }
        .jarvisGlass(
            cornerRadius: JARVISTheme.Radius.pill,
            tint: JARVISTheme.Colors.cyan.opacity(0.48),
            glowIntensity: 1.2
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyanBright.opacity(0.80),
                            JARVISTheme.Colors.blue.opacity(0.40),
                            JARVISTheme.Colors.cyan.opacity(0.60),
                            JARVISTheme.Colors.blue.opacity(0.40),
                            JARVISTheme.Colors.cyanBright.opacity(0.72)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.2
                )
                .allowsHitTesting(false)
        )
        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.22), radius: 24, x: 0, y: 5)
    }

    private func send() {
        guard canSend else { return }
        let message = draft
        draft = ""
        intelligence.sendMessage(message)
        appState.selectedDestination = .conversations
        isFocused = true
    }
}
