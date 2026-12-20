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
        HStack(spacing: 12) {
            Menu {
                Picker("Performance", selection: $intelligence.performanceProfile) {
                    ForEach(PerformanceProfile.allCases) { profile in
                        Text(profile.displayName).tag(profile)
                    }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.cyanBright)
                    .frame(width: 40, height: 44)
            }
            .menuStyle(.borderlessButton)
            .disabled(intelligence.isGenerating)
            .help("Performance profile: \(intelligence.performanceProfile.displayName)")

            ZStack(alignment: .leading) {
                if draft.isEmpty {
                    Text("Ask J.A.R.V.I.S. anything…")
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(Color(red: 0.78, green: 0.86, blue: 0.96).opacity(0.62))
                        .allowsHitTesting(false)
                }

                TextField("", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5, weight: .regular))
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
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(.plain)
                .help("Stop generation")
            }

            Button(action: send) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(canSend ? JARVISTheme.Colors.cyanBright : JARVISTheme.Colors.textTertiary)
                    .frame(width: 40, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .help("Send message")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 62)
        .onAppear {
            isFocused = true
        }
        .jarvisGlass(
            cornerRadius: JARVISTheme.Radius.pill,
            tint: JARVISTheme.Colors.cyan.opacity(0.45),
            glowIntensity: 1.15
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyanBright.opacity(0.75),
                            JARVISTheme.Colors.blue.opacity(0.35),
                            JARVISTheme.Colors.cyan.opacity(0.55),
                            JARVISTheme.Colors.blue.opacity(0.35),
                            JARVISTheme.Colors.cyanBright.opacity(0.65)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.15
                )
                .allowsHitTesting(false)
        )
        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.18), radius: 22, x: 0, y: 4)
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
