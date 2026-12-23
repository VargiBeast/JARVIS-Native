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
        let window = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 372, height: 338),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .utilityWindow],
                             backing: .buffered, defer: false)
        window.title = "J.A.R.V.I.S. Desktop HUD"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 330, height: 235)
        window.delegate = self
        window.level = UserDefaults.standard.object(forKey: "jarvis.dashboard.pin") as? Bool == false ? .normal : .floating
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.contentView = NSHostingView(rootView:
            DesktopDashboardView(runtime: runtime, sounds: runtime.sounds, voice: runtime.voice,
                                 appState: runtime.appState, battery: runtime.battery, intelligence: runtime.intelligence, phone: runtime.sipPhone,
                                 pinChanged: { [weak window] pinned in window?.level = pinned ? .floating : .normal },
                                 close: { [weak window] in window?.close() },
                                 compactChanged: { [weak window] compact in
                                     guard let window else { return }
                                     var frame = window.frame
                                     let height: CGFloat = compact ? 248 : 338
                                     frame.origin.y += frame.height - height
                                     frame.size.height = height
                                     window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
                                 }))
        // A new autosave key avoids restoring the oversized v1.1 dashboard.
        if let frame = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: frame.maxX - window.frame.width - 22, y: frame.maxY - window.frame.height - 22))
        } else { window.center() }
        window.setFrameAutosaveName("jarvis.dashboard.glass.frame")
        let restored = window.setFrameUsingName("jarvis.dashboard.glass.frame")
        if !restored && UserDefaults.standard.bool(forKey: "jarvis.dashboard.compact") {
            var frame = window.frame
            frame.origin.y += frame.height - 248; frame.size.height = 248
            window.setFrame(frame, display: false)
        }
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

/// One native behind-window material, restrained highlights, no nested black
/// panels or bright rectangular buttons. Controls remain legible over the desktop.
private struct DesktopDashboardView: View {
    @ObservedObject var runtime: AmbientRuntime
    @ObservedObject var sounds: Soundscape
    @ObservedObject var voice: VoiceCoordinator
    @ObservedObject var appState: AppState
    @ObservedObject var battery: BatteryLink
    @ObservedObject var intelligence: ApplicationCore
    @ObservedObject var phone: SIPPhoneBridge
    let pinChanged: (Bool) -> Void
    let close: () -> Void
    let compactChanged: (Bool) -> Void
    @AppStorage("jarvis.dashboard.pin") private var pinned = true
    @AppStorage("jarvis.dashboard.compact") private var compact = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var idleMic: Bool { runtime.continuousVoiceActive && voice.status.phase == .listening }
    private var busy: Bool { runtime.contextualBusy || intelligence.isGenerating || voice.status.phase == .speaking }
    private var accent: Color { voice.status.phase == .error ? .orange : Color(red: 0.53, green: 0.88, blue: 1) }
    private var micLabel: String {
        if runtime.continuousVoiceActive {
            if idleMic { return "Live mic on" }
            return "Live mic paused"
        }
        return "Live mic"
    }
    private var phaseLabel: String {
        switch voice.status.phase {
        case .listening: return runtime.continuousVoiceActive ? "Listening live" : "Listening"
        case .requestingMicrophone: return "Opening microphone"
        case .transcribing, .processing: return "Understanding"
        case .speaking: return "Speaking"
        case .error: return "Mic needs attention"
        case .idle: return intelligence.isGenerating || runtime.contextualBusy ? "Thinking" : "Ready"
        }
    }
    private var caption: String {
        guard idleMic else { return runtime.continuousVoiceActive ? "Mic resumes after response" : "Local voice assistant" }
        if let scene = voice.soundScene, scene.available {
            if let sound = scene.recent(at: ProcessInfo.processInfo.systemUptime).first {
                return "Possible " + sound.displayLabel
            }
            return "Listening for speech and sounds"
        }
        if let scene = voice.soundScene, !scene.available { return "Speech live · sound classifier unavailable" }
        return voice.soundAwarenessEnabled ? "Listening · sound classifier warming" : "Speech listening"
    }
    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""; runtime.submit(text)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                header
                liveCore
                controls
                if !compact {
                    telemetry
                    actions
                }
                composer
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .fill(.black.opacity(0.10))
            DesktopGlass()
                .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        }
        .jarvisGlass(cornerRadius: 25, tint: Color(red: 0.20, green: 0.36, blue: 0.47).opacity(0.27), glowIntensity: 0.28)
        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                await appState.refreshSystemMetrics()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Text("JARVIS").font(.system(size: 17, weight: .semibold)).tracking(1.8)
            Spacer()
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(context.date, style: .time)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            iconButton(sounds.preferences.enabled ? "speaker.wave.2" : "speaker.slash",
                       sounds.preferences.enabled ? "Mute interface audio" : "Enable interface audio") {
                sounds.preferences.enabled.toggle()
            }
            iconButton(pinned ? "pin.fill" : "pin",
                       pinned ? "Unpin" : "Keep above windows", selected: pinned) {
                runtime.sounds.play(.click); pinned.toggle(); pinChanged(pinned)
            }
            iconButton(compact ? "chevron.down" : "chevron.up", compact ? "Expand HUD" : "Compact HUD") {
                runtime.sounds.play(.navigate); compact.toggle(); compactChanged(compact)
            }
            iconButton("xmark", "Close HUD", action: close)
        }
    }

    private var liveCore: some View {
        HStack(spacing: 14) {
            Button { runtime.pressVoiceButton() } label: {
                AmbientCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel,
                            active: voice.status.phase != .idle, phase: voice.status.phase)
                    .frame(width: compact ? 52 : 67, height: compact ? 52 : 67)
            }.buttonStyle(.plain).accessibilityLabel("Speak to JARVIS")
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(accent).frame(width: 5, height: 5)
                    Text(phaseLabel).font(.system(size: 14, weight: .medium))
                }
                Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(1).help(caption)
                if idleMic {
                    ProgressView(value: Double(VoiceAudio.meter(voice.status.inputLevel)))
                        .progressViewStyle(.linear).tint(accent).frame(maxWidth: 114)
                        .accessibilityLabel("Actual microphone level")
                }
            }
            Spacer(minLength: 0)
            Image(systemName: intelligence.backendStatus.isConnected ? "checkmark.icloud" : "exclamationmark.icloud")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(intelligence.backendStatus.isConnected ? accent : Color.secondary)
                .help(intelligence.backendStatus.isConnected ? "AI connected" : "AI not connected")
                .accessibilityLabel(intelligence.backendStatus.isConnected ? "AI connected" : "AI not connected")
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button { runtime.toggleContinuousVoice() } label: {
                HStack(spacing: 7) {
                    Image(systemName: runtime.continuousVoiceActive ? "waveform" : "mic")
                    Text(micLabel).fontWeight(.medium)
                    Spacer(minLength: 3)
                    if runtime.continuousVoiceActive {
                        Circle().fill(idleMic ? accent : Color.white.opacity(0.4)).frame(width: 6, height: 6)
                    }
                }.font(.system(size: 12)).padding(.horizontal, 12).frame(height: 34)
                .background(accent.opacity(runtime.continuousVoiceActive ? 0.16 : 0.08), in: Capsule())
                .overlay(Capsule().strokeBorder(accent.opacity(0.25), lineWidth: 0.7))
            }.buttonStyle(.plain).foregroundStyle(accent)
                .help(runtime.continuousVoiceActive ? "End live listening" : "Start live microphone")
            if busy {
                iconButton("waveform.badge.mic", "Interrupt and talk") { runtime.interruptVoice() }
            }
            iconButton("stop.fill", "Stop all activity") { runtime.stopAll() }
        }
    }

    private var telemetry: some View {
        HStack(spacing: 0) {
            metric("cpu", "CPU", appState.systemMetrics?.formattedCPUUsage ?? "—")
            metric("memorychip", "Memory", appState.systemMetrics?.formattedMemoryUsage ?? "—")
            metric("iphone", "iPhone", battery.current.map { "\($0.percent)%" } ?? "—")
        }
        .padding(.vertical, 8)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
    }

    private var actions: some View {
        HStack(spacing: 7) {
            action("checklist", runtime.pendingWorkCount > 0 ? "Tasks \(runtime.pendingWorkCount)" : "Tasks") { runtime.submit("show tasks") }
            action("briefcase", "Work") { runtime.submit("start work mode") }
            action("phone", "Call me") { runtime.submit("Call me") }
                .disabled(!phone.registered || phone.inCall)
                .opacity(phone.registered && !phone.inCall ? 1 : 0.48)
                .help(phone.registered ? "Call your Linphone account" : "Connect phone calling in Settings")
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Ask JARVIS…", text: $draft)
                .textFieldStyle(.plain).font(.system(size: 13))
                .focused($focused).onSubmit { send() }
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 27, height: 27)
                    .background(accent.opacity(0.15), in: Circle())
            }.buttonStyle(.plain).foregroundStyle(accent)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send message")
        }
        .padding(.leading, 13).padding(.trailing, 5).padding(.vertical, 4)
        .background(.black.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0.28 : 0.12), lineWidth: 0.8))
    }

    private func iconButton(_ icon: String, _ title: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .background(.white.opacity(selected ? 0.12 : 0.055), in: Circle())
        }.buttonStyle(.plain).foregroundStyle(selected ? accent : Color.white.opacity(0.76))
            .help(title).accessibilityLabel(title)
    }

    private func metric(_ icon: String, _ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Label(title, systemImage: icon).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)
        }.frame(maxWidth: .infinity)
    }

    private func action(_ icon: String, _ title: String, operation: @escaping () -> Void) -> some View {
        Button(action: operation) {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity).frame(height: 29)
                .background(.white.opacity(0.065), in: Capsule())
        }.buttonStyle(.plain).foregroundStyle(.primary)
    }
}
