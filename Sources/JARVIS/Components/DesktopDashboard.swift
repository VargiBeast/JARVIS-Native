import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class DesktopDashboard: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    func restore(runtime: AmbientRuntime) {
        if UserDefaults.standard.bool(forKey: "jarvis.dashboard.open") { show(runtime: runtime, activate: false) }
    }
    func show(runtime: AmbientRuntime, activate: Bool = true) {
        if let panel {
            if activate { panel.makeKeyAndOrderFront(nil); NSApp.activate() }
            else { panel.orderFront(nil) }
            return
        }
        let window = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 490),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .utilityWindow],
                             backing: .buffered, defer: false)
        window.title = "J.A.R.V.I.S. Desktop HUD"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 320, height: 265)
        window.delegate = self
        window.level = UserDefaults.standard.object(forKey: "jarvis.dashboard.pin") as? Bool == false ? .normal : .floating
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.contentView = NSHostingView(rootView: DesktopDashboardView(runtime: runtime, sounds: runtime.sounds, voice: runtime.voice, appState: runtime.appState, battery: runtime.battery, intelligence: runtime.intelligence, phone: runtime.sipPhone) { [weak window] pinned in
            window?.level = pinned ? .floating : .normal
        })
        if let frame = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: frame.maxX - window.frame.width - 20,
                                          y: frame.maxY - window.frame.height - 20))
        } else { window.center() }
        window.setFrameAutosaveName("jarvis.dashboard.frame")
        _ = window.setFrameUsingName("jarvis.dashboard.frame")

        panel = window
        UserDefaults.standard.set(true, forKey: "jarvis.dashboard.open")
        if activate { window.makeKeyAndOrderFront(nil); NSApp.activate() }
        else { window.orderFront(nil) }
    }
    func windowWillClose(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "jarvis.dashboard.open")
        panel = nil
    }
}

private struct DesktopDashboardView: View {
    @ObservedObject var runtime: AmbientRuntime
    @ObservedObject var sounds: Soundscape
    @ObservedObject var voice: VoiceCoordinator
    @ObservedObject var appState: AppState
    @ObservedObject var battery: BatteryLink
    @ObservedObject var intelligence: ApplicationCore
    @ObservedObject var phone: SIPPhoneBridge
    let pinChanged: (Bool) -> Void
    @AppStorage("jarvis.dashboard.pin") private var pinned = true
    @AppStorage("jarvis.dashboard.compact") private var compact = false
    @State private var music = "Unavailable"
    @State private var draft = ""
    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }; draft = ""; runtime.submit(text)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("J.A.R.V.I.S.").font(.headline.monospaced()).tracking(2)
                        Label(voice.status.phase.rawValue.capitalized, systemImage: "waveform")
                            .font(.caption).foregroundStyle(.cyan)
                    }
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(context.date, style: .time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Button { sounds.preferences.enabled.toggle() } label: {
                        Image(systemName: sounds.preferences.enabled ? "speaker.wave.2" : "speaker.slash")
                            .foregroundStyle(sounds.preferences.enabled ? Color.cyan : Color.secondary)
                    }.help(sounds.preferences.enabled ? "Mute interface audio" : "Enable interface audio")
                    Button { runtime.sounds.play(.click); pinned.toggle(); pinChanged(pinned) } label: {
                        Image(systemName: pinned ? "pin.fill" : "pin").foregroundStyle(pinned ? Color.cyan : Color.secondary)
                    }.help(pinned ? "Unpin from desktop" : "Keep above other windows")
                    Button { runtime.sounds.play(.navigate); compact.toggle() } label: { Image(systemName: compact ? "chevron.down" : "chevron.up") }.help("Collapse telemetry")
                }.buttonStyle(.plain)
                HStack(spacing: 12) {
                    Button { runtime.pressVoiceButton() } label: {
                        AmbientCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel,
                                    active: voice.status.phase != .idle, phase: voice.status.phase)
                            .frame(width: compact ? 54 : 102, height: compact ? 54 : 102)
                    }.buttonStyle(.plain).help("Talk to JARVIS")
                    VStack(alignment: .leading, spacing: 6) {
                        Label(intelligence.backendStatus.isConnected ? "AI connected" : "AI not connected", systemImage: "circle.fill")
                            .foregroundStyle(intelligence.backendStatus.isConnected ? Color.green : Color.orange)
                        if !compact {
                            Label(appState.systemMetrics?.formattedCPUUsage ?? "—", systemImage: "cpu")
                            Label(appState.systemMetrics?.formattedMemoryUsage ?? "—", systemImage: "memorychip")
                            Label(battery.current.map { "iPhone \($0.percent)%" } ?? "iPhone unavailable", systemImage: "iphone")
                        }
                    }.font(.caption.monospacedDigit())
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Button { runtime.toggleContinuousVoice() } label: {
                        Label(runtime.continuousVoiceActive ? "End continuous mic" : "Continuous mic",
                              systemImage: runtime.continuousVoiceActive ? "mic.fill" : "mic")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(runtime.continuousVoiceActive ? .orange : .cyan)
                    Button { runtime.stopAll() } label: { Label("Stop", systemImage: "stop.fill") }
                        .buttonStyle(.bordered).tint(.orange)
                }
                if voice.status.phase == .speaking || intelligence.isGenerating {
                    Button("Interrupt and talk", systemImage: "waveform.badge.mic") { runtime.interruptVoice() }
                        .buttonStyle(.bordered).tint(.cyan)
                }
                HStack {
                    Button { runtime.submit("show tasks") } label: {
                        Label("Tasks (\(runtime.pendingWorkCount))", systemImage: "checklist")
                    }.buttonStyle(.bordered)
                    Button("Work mode", systemImage: "briefcase") { runtime.submit("start work mode") }
                        .buttonStyle(.bordered)
                    Spacer()
                }
                if runtime.continuousVoiceActive {
                    Text("Continuous conversation active · ends on lock or sleep").font(.caption).foregroundStyle(.orange)
                }
                if !compact {
                    Divider().overlay(Color.cyan.opacity(0.12))
                    HStack {
                        Label(phone.registered ? "Phone connected" : "Phone offline", systemImage: "phone")
                            .font(.caption).foregroundStyle(phone.registered ? Color.green : Color.secondary)
                        Spacer()
                        Button("Call me", systemImage: "phone.arrow.up.right") { runtime.submit("Call me") }
                            .buttonStyle(.bordered).disabled(!phone.registered || phone.inCall)
                    }
                    if runtime.preferences.musicEnabled {
                        Label(music, systemImage: "music.note").font(.caption).lineLimit(2)
                    }
                }
                HStack {
                    TextField("Ask JARVIS", text: $draft).textFieldStyle(.roundedBorder).onSubmit { send() }
                    Button { send() } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .buttonStyle(.plain).foregroundStyle(.cyan).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Send message")
                }
                if !runtime.contextualResponse.isEmpty { Text(runtime.contextualResponse).font(.caption).lineLimit(compact ? 2 : 6) }
            }.padding(16)
        }
        .background(Color.black.opacity(0.55)).background(DesktopGlass()).jarvisGlass(cornerRadius: 18, tint: .cyan.opacity(0.26), glowIntensity: 0.8)
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                await appState.refreshSystemMetrics()
                if runtime.preferences.musicEnabled {
                    music = (try? await AmbientData.music().speech) ?? "Apple Music unavailable"
                } else { music = "Music access disabled" }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}
