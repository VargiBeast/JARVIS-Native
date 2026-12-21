import AppKit
import SwiftUI
import JARVISServices
import JARVISCore

struct HUDCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("Floating assistant") { openWindow(id: "hud") }
                .keyboardShortcut("j", modifiers: [.command, .shift])
        }
    }
}

struct FloatingHUD: View {
    @EnvironmentObject private var core: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @State private var draft = ""
    @State private var reveal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("J.A.R.V.I.S.", systemImage: "waveform.circle")
                    .font(.headline).foregroundStyle(JARVISTheme.Colors.cyanBright)
                Spacer()
                Text(core.emergencyStopped ? "Control stopped" : core.assistantState.displayName)
                    .font(.caption)
                if core.isGenerating {
                    Text(String(format: "%.1f s", core.liveElapsedSeconds)).font(.caption.monospacedDigit())
                }
            }
            Label(core.configuration.displayName, systemImage: core.configuration.usesGemini ? "cloud" : "cpu")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if core.autonomyProgress?.needsApproval == true {
                Text("Review pending in Computer").foregroundStyle(.orange)
            }
            if reveal, let message = core.activeConversation?.messages.last, message.role == .assistant {
                ScrollView {
                    Text(message.errorMessage ?? message.content)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 96)
            }
            TextField("Ask J.A.R.V.I.S.", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    voice.stopSpeaking()
                    core.sendMessage(draft)
                    draft = ""
                }
            HStack {
                Toggle("Show response", isOn: $reveal).toggleStyle(.switch)
                Spacer()
                Button("Emergency stop", role: .destructive) {
                    voice.stopSpeaking()
                    Task {
                        await core.emergencyStopComputerControl()
                        await voice.cancelListening()
                    }
                }
            }.controlSize(.small)
        }
        .padding(16).frame(width: 380)
        .background(.ultraThinMaterial)
        .background(FloatingWindowLevel())
        .onDisappear { reveal = false }
    }
}

private struct FloatingWindowLevel: NSViewRepresentable {
    final class Host: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.level = .floating
            window?.isExcludedFromWindowsMenu = false
        }
    }
    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ nsView: Host, context: Context) {}
}
