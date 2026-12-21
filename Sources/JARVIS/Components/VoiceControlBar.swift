import SwiftUI
import JARVISCore
import JARVISServices

struct VoiceStatusChip: View {
    @EnvironmentObject private var voice: VoiceCoordinator

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(phaseColor)
                .frame(width: 7, height: 7)
                .shadow(color: phaseColor.opacity(0.7), radius: 4)
            Text(phaseLabel)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(phaseColor)
            if voice.status.usingFallback {
                Text("· Fallback TTS")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.06))
                .overlay(Capsule().strokeBorder(JARVISTheme.Colors.borderMedium, lineWidth: 0.8))
        )
        .opacity(voice.status.phase == .idle && voice.status.lastError == nil ? 0.55 : 1)
    }

    private var phaseLabel: String {
        switch voice.status.phase {
        case .idle: "Voice ready"
        case .requestingMicrophone: "Mic…"
        case .listening: "Listening"
        case .transcribing: "Transcribing"
        case .processing: "Thinking"
        case .speaking: "Speaking"
        case .error: "Voice error"
        }
    }

    private var phaseColor: Color {
        switch voice.status.phase {
        case .listening: JARVISTheme.Colors.statusOnline
        case .transcribing, .processing: JARVISTheme.Colors.cyanBright
        case .speaking: JARVISTheme.Colors.blue
        case .error: JARVISTheme.Colors.statusError
        default: JARVISTheme.Colors.textSecondary
        }
    }
}

struct PushToTalkButton: View {
    @EnvironmentObject private var voice: VoiceCoordinator
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Image(systemName: iconName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(iconColor)
            .frame(width: 42, height: 46)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if voice.status.phase != .listening && voice.status.phase != .requestingMicrophone {
                            Task { await voice.beginListening() }
                        }
                    }
                    .onEnded { _ in
                        Task { await finishTalk() }
                    }
            )
            .help("Hold to talk")
            .animation(.easeInOut(duration: 0.15), value: voice.status.phase)
    }

    private var iconName: String {
        switch voice.status.phase {
        case .listening: "waveform"
        case .transcribing, .processing: "ellipsis.circle.fill"
        case .speaking: "speaker.wave.2.fill"
        case .error: "mic.slash.fill"
        default: "mic.fill"
        }
    }

    private var iconColor: Color {
        switch voice.status.phase {
        case .listening: JARVISTheme.Colors.statusOnline
        case .speaking: JARVISTheme.Colors.cyanBright
        case .error: JARVISTheme.Colors.statusError
        default: JARVISTheme.Colors.cyanBright
        }
    }

    private func finishTalk() async {
        if voice.status.phase == .speaking {
            voice.stopSpeaking()
            return
        }
        guard let transcript = await voice.endListeningAndTranscribe() else { return }
        intelligence.sendMessage(transcript)
        appState.selectedDestination = .conversations
    }
}
