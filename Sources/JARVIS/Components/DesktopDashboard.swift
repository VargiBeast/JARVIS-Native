import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class DesktopDashboard: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    func restore(runtime: AmbientRuntime) {
        if UserDefaults.standard.bool(forKey: "jarvis.dashboard.open") { show(runtime: runtime) }
    }
    func show(runtime: AmbientRuntime) {
        if let panel { panel.makeKeyAndOrderFront(nil); return }
        let window = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 370, height: 400),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .utilityWindow],
                             backing: .buffered, defer: false)
        window.title = "J.A.R.V.I.S. Desktop HUD"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 300, height: 205)
        window.delegate = self
        window.level = UserDefaults.standard.object(forKey: "jarvis.dashboard.pin") as? Bool == false ? .normal : .floating
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.contentView = NSHostingView(rootView: DesktopDashboardView(runtime: runtime, voice: runtime.voice, appState: runtime.appState, battery: runtime.battery) { [weak window] pinned in
            window?.level = pinned ? .floating : .normal
        })
        window.center()
        window.setFrameAutosaveName("jarvis.dashboard.frame")
        panel = window
        UserDefaults.standard.set(true, forKey: "jarvis.dashboard.open")
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "jarvis.dashboard.open")
        panel = nil
    }
}

private struct DesktopDashboardView: View {
    @ObservedObject var runtime: AmbientRuntime
    @ObservedObject var voice: VoiceCoordinator
    @ObservedObject var appState: AppState
    @ObservedObject var battery: BatteryLink
    let pinChanged: (Bool) -> Void
    @AppStorage("jarvis.dashboard.pin") private var pinned = true
    @AppStorage("jarvis.dashboard.compact") private var compact = false
    @State private var music = "Unavailable"
    @State private var draft = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(voice.status.phase.rawValue.uppercased()).font(.caption.monospaced()).foregroundStyle(.cyan)
                    Spacer()
                    Button { pinned.toggle(); pinChanged(pinned) } label: { Image(systemName: pinned ? "pin.fill" : "pin") }.help("Always on top")
                    Button { compact.toggle() } label: { Image(systemName: compact ? "chevron.down" : "chevron.up") }.help("Collapse telemetry")
                }.buttonStyle(.plain)
                HStack {
                    Button { runtime.pressVoiceButton() } label: {
                        AmbientCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel,
                                    active: voice.status.phase != .idle, phase: voice.status.phase)
                            .frame(width: compact ? 54 : 108, height: compact ? 54 : 108)
                    }.buttonStyle(.plain).help("Talk to JARVIS")
                    VStack(alignment: .leading) {
                        Text("CPU  " + (appState.systemMetrics?.formattedCPUUsage ?? "—")).monospacedDigit()
                        Text("RAM  " + (appState.systemMetrics?.formattedMemoryUsage ?? "—")).monospacedDigit()
                        Text(battery.current.map { "iPhone  \($0.percent)%" } ?? "iPhone  unavailable").font(.caption)
                    }
                }
                if !compact {
                    Label(music, systemImage: "music.note").font(.caption).lineLimit(3)
                    Button("Call me", systemImage: "phone") { runtime.submit("Call me") }.buttonStyle(.bordered)
                }
                TextField("Ask JARVIS", text: $draft).textFieldStyle(.roundedBorder).onSubmit {
                    let text = draft; draft = ""; runtime.submit(text)
                }
                if !runtime.contextualResponse.isEmpty { Text(runtime.contextualResponse).font(.caption).lineLimit(compact ? 2 : 6) }
            }.padding(16)
        }
        .background(DesktopGlass()).jarvisGlass(cornerRadius: 18, tint: .cyan.opacity(0.2), glowIntensity: 0.6)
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
