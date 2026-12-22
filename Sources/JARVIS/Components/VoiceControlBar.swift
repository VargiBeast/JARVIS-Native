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
                .lineLimit(1)
            if voice.status.phase != .error,
               let engine = voice.status.activeEngine ?? voice.status.metrics.engineUsed {
                Text(voice.status.usingFallback ? "· Fallback: \(engine)" : "· \(engine)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
                    .lineLimit(1)
            } else if voice.status.usingFallback && voice.status.phase != .error {
                Text("· Fallback TTS")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
            }
            if voice.status.phase == .listening {
                Capsule()
                    .fill(JARVISTheme.Colors.statusOnline.opacity(0.85))
                    .frame(width: max(4, CGFloat(voice.status.inputLevel) * 36), height: 4)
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
        .help(helpText)
    }

    private var helpText: String {
        if let err = voice.status.lastError, !err.isEmpty { return err }
        return phaseLabel
    }

    /// Prefer the real error message when phase is `.error` so "Voice error" is not a dead end.
    private var phaseLabel: String {
        if voice.status.phase == .error {
            if let err = voice.status.lastError, !err.isEmpty {
                // Keep chip readable — full text is in tooltip / Settings.
                if err.count > 48 {
                    return String(err.prefix(45)) + "…"
                }
                return err
            }
            return "Voice error"
        }
        switch voice.status.phase {
        case .idle: return "Voice ready"
        case .requestingMicrophone: return "Mic…"
        case .listening: return "Listening"
        case .transcribing: return "Transcribing"
        case .processing: return "Thinking"
        case .speaking: return "Speaking"
        case .error: return "Voice error"
        }
    }

    private var phaseColor: Color {
        switch voice.status.phase {
        case .listening: return JARVISTheme.Colors.statusOnline
        case .transcribing, .processing: return JARVISTheme.Colors.cyanBright
        case .speaking: return JARVISTheme.Colors.blue
        case .error: return JARVISTheme.Colors.statusError
        default: return JARVISTheme.Colors.textSecondary
        }
    }
}

struct PushToTalkButton: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @State private var held = false
    @State private var continuousGesture = false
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
                        guard !held else { return }
                        held = true
                        continuousGesture = runtime.prefersContinuousVoice || runtime.continuousVoiceActive
                        if continuousGesture { runtime.toggleContinuousVoice(); return }
                        if voice.status.phase != .listening
                            && voice.status.phase != .requestingMicrophone
                            && voice.status.phase != .transcribing {
                            Task { await voice.beginListening() }
                        }
                    }
                    .onEnded { _ in
                        guard held else { return }; held = false
                        if continuousGesture { continuousGesture = false; return }
                        Task { await finishTalk() }
                    }
            )
            .help(voice.status.lastError ?? "Hold to talk · releases on silence")
            .animation(.easeInOut(duration: 0.15), value: voice.status.phase)
    }

    private var iconName: String {
        switch voice.status.phase {
        case .listening: return "waveform"
        case .transcribing, .processing: return "ellipsis.circle.fill"
        case .speaking: return "speaker.wave.2.fill"
        case .error: return "mic.slash.fill"
        default: return "mic.fill"
        }
    }

    private var iconColor: Color {
        switch voice.status.phase {
        case .listening: return JARVISTheme.Colors.statusOnline
        case .speaking: return JARVISTheme.Colors.cyanBright
        case .error: return JARVISTheme.Colors.statusError
        default: return JARVISTheme.Colors.cyanBright
        }
    }

    private func finishTalk() async {
        if voice.status.phase == .speaking {
            voice.stopSpeaking()
            return
        }
        // Already finishing via VAD or a previous release — do not double-stop.
        guard voice.status.phase == .listening || voice.status.phase == .requestingMicrophone else {
            return
        }
        guard let transcript = await voice.endListeningAndTranscribe() else { return }
        runtime.receiveVoiceTranscript(transcript)
    }
}
