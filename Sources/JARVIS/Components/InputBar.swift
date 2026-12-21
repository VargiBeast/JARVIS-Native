import SwiftUI
import JARVISCore
import JARVISServices

struct InputBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            if voice.status.phase != .idle || intelligence.isGenerating || intelligence.autonomyProgress?.needsApproval == true {
            HStack {
                VoiceStatusChip()
                Spacer()
                if intelligence.autonomyProgress?.needsApproval == true {
                    Button("Review action") { appState.selectedDestination = .computer }
                }
                if intelligence.isGenerating || intelligence.autonomyProgress?.needsApproval == true {
                    Button("Emergency stop") {
                        voice.stopSpeaking()
                        Task { await intelligence.emergencyStopComputerControl() }
                    }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                    .tint(.red)
                }
                if voice.status.phase == .speaking {
                    Button { voice.stopSpeaking() } label: {
                        Label("Stop", systemImage: "stop.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(JARVISTheme.Colors.statusError)
                }
            }
            .padding(.horizontal, 4)
            }

            HStack(spacing: 14) {
                PushToTalkButton()
                    .background(controlRing)

                ZStack(alignment: .leading) {
                    if draft.isEmpty {
                        Text(placeholder)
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
                        voice.stopSpeaking()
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
                        .foregroundStyle(canSend ? JARVISTheme.Colors.cyanBright : JARVISTheme.Colors.cyan.opacity(0.8))
                        .frame(width: 42, height: 46)
                }
                .background(controlRing)
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help("Send message")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 64)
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
            .overlay(Capsule().stroke(.cyan.opacity(0.57), lineWidth: 1).shadow(color: .blue, radius: 6).allowsHitTesting(false))
            .shadow(color: JARVISTheme.Colors.cyan.opacity(0.22), radius: 24, x: 0, y: 5)
        }
        .onAppear { isFocused = true }
        .onChange(of: intelligence.isGenerating) { _, generating in
            guard !generating else { voice.stopSpeaking(); return }
            voice.markProcessingComplete()
            guard voice.configuration.autoSpeakEnabled,
                  let message = intelligence.activeConversation?.messages.last,
                  message.role == .assistant, message.status == .complete,
                  !message.content.isEmpty, intelligence.lastRoutedModel != nil,
                  voice.status.phase != .listening && voice.status.phase != .transcribing else { return }
            voice.speak(message.content)
        }
    }

    private var controlRing: some View {
        Circle().fill(.blue.opacity(0.16))
            .overlay(Circle().stroke(.cyan.opacity(0.7), lineWidth: 1))
            .overlay {
                if !reduced && scenePhase == .active {
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { tick in
                        let seconds = tick.date.timeIntervalSinceReferenceDate
                        Circle().trim(from: 0, to: 0.18)
                            .stroke(.cyan, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(seconds.truncatingRemainder(dividingBy: 5) * 72))
                    }.allowsHitTesting(false)
                }
            }
            .shadow(color: .blue, radius: 6)
    }

    private var placeholder: String {
        switch voice.status.phase {
        case .listening: "Listening…"
        case .transcribing: "Transcribing…"
        case .speaking: "Speaking…"
        default: "Ask J.A.R.V.I.S. anything…"
        }
    }

    private func send() {
        guard canSend else { return }
        let message = draft
        draft = ""
        voice.stopSpeaking()
        intelligence.sendMessage(message)
        appState.selectedDestination = .conversations
        isFocused = true
    }
}
