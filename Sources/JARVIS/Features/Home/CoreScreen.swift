import SwiftUI
import JARVISCore
import JARVISServices

/// What is inside one core: its content, and everything that can be set for it.
struct CoreScreen: View {
    enum Tab: String, Identifiable {
        case inbox, calendar, rewind, notes, overview, missions, talk, settings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .notes: "Kept notes"
            case .overview: "Overview"
            default: rawValue.capitalized
            }
        }
    }
    @EnvironmentObject private var runtime: AmbientRuntime
    let area: SpaceCore
    @State private var tab: Tab

    init(area: SpaceCore) {
        self.area = area
        _tab = State(initialValue: Self.tabs(area)[0])
    }
    private static func tabs(_ area: SpaceCore) -> [Tab] {
        switch area {
        case .today: [.inbox, .calendar, .settings]
        case .memory: [.rewind, .notes, .settings]
        case .devices: [.overview, .settings]
        case .missions: [.missions, .settings]
        case .mind: [.settings]
        case .voice: [.talk, .settings]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { runtime.sounds.play(.navigate); runtime.space.leave() } label: { Label("Space", systemImage: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(CommandPalette.gold)
                    .keyboardShortcut(.cancelAction).help("Back to the space (Esc)")
                Label(area.title, systemImage: area.icon).font(.title2.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 8)
                if Self.tabs(area).count > 1 {
                    Picker("Part", selection: $tab) { ForEach(Self.tabs(area)) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            Rectangle().fill(CommandPalette.divider).frame(height: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(CommandPalette.elevated.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(CommandPalette.divider))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .inbox: WorkspacePage(workspace: runtime.workspace, kind: .mail).id("mail")
        case .calendar: WorkspacePage(workspace: runtime.workspace, kind: .calendar).id("calendar")
        case .rewind: RewindView()
        case .notes: MemoryView()
        case .overview: DeviceOverview(battery: runtime.battery)
        case .missions: MissionsView()
        case .talk: TalkPage()
        case .settings: SettingsView(area: area)
        }
    }
}

private struct WorkspacePage: View {
    @ObservedObject var workspace: NativeWorkspace
    let kind: WorkspaceKind
    var body: some View {
        Group {
            if workspace.embeddedKind == kind { workspace.embeddedContent() }
            else { Button("Open \(kind.title)") { workspace.showEmbedded(kind) } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if workspace.embeddedKind != kind { workspace.showEmbedded(kind) } }
        .onDisappear { if workspace.embeddedKind == kind { workspace.closeEmbedded() } }
    }
}

private struct DeviceOverview: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var runtime: AmbientRuntime
    @ObservedObject var battery: BatteryLink
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                group("This Mac", "desktopcomputer") {
                    if let metrics = appState.systemMetrics {
                        row("Processor", metrics.formattedCPUUsage, metrics.cpuUsageFraction)
                        row("Memory", metrics.formattedMemoryUsage, metrics.memoryUsageFraction)
                        row("Disk", metrics.formattedDiskUsage, metrics.diskUsageFraction)
                        row("Network", metrics.formattedNetworkRates, nil)
                    } else { Text("Measuring…").foregroundStyle(.secondary) }
                }
                group("iPhone", "iphone") {
                    if let phone = battery.devices.values.max(by: { $0.observedAt < $1.observedAt }) {
                        row(phone.deviceName, "\(phone.percent)%" + (phone.charging ? ", charging" : ""), Double(phone.percent) / 100)
                        Text("Last heard from \(phone.observedAt.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                    } else { Text("No iPhone is paired yet. You can do it under Settings, above.").foregroundStyle(.secondary) }
                }
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func group<Content: View>(_ title: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline)
            content()
        }
    }
    private func row(_ title: String, _ value: String?, _ share: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(title); Spacer(); Text(value ?? "—").monospacedDigit().foregroundStyle(.secondary) }
            if let share { ProgressView(value: min(1, max(0, share))).tint(share > 0.9 ? .orange : CommandPalette.gold) }
        }.accessibilityElement(children: .combine)
    }
}

private struct TalkPage: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var voice: VoiceCoordinator
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Button(runtime.continuousVoiceActive ? "End live mic" : "Start live mic", systemImage: runtime.continuousVoiceActive ? "stop.circle.fill" : "waveform.circle") { runtime.toggleContinuousVoice() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    Button("What was that sound?", systemImage: "ear") { runtime.submit("What was that sound?") }.controlSize(.large)
                }
                Text(voice.status.phase == .idle ? "Talk and JARVIS answers. Click the microphone to cut it off." : voice.status.phase.rawValue.capitalized).foregroundStyle(.secondary)
                if let error = voice.status.lastError { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
                if let heard = voice.status.lastTranscript, !heard.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Last heard").font(.headline)
                        Text(heard).textSelection(.enabled)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("JARVIS may listen to").font(.headline)
                    Toggle("Sounds in the room", isOn: $runtime.preferences.earsEnabled)
                    Toggle("Music, videos and other apps", isOn: $runtime.preferences.macSoundEnabled)
                    Toggle("You, while JARVIS is talking, so you can interrupt it", isOn: $runtime.preferences.interruptByTalking)
                }.toggleStyle(.switch)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
