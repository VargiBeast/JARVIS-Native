import SwiftUI
import AppKit
import Foundation
import JARVISCore
import JARVISServices

/// Independent of service initialization. A sparse precision dial builds,
/// sequential status lines appear, then the same live field ignites.
struct LaunchSequence: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @ObservedObject var battery: BatteryLink
    let finish: () -> Void
    @State private var startedAt = ProcessInfo.processInfo.systemUptime
    @State private var revealed = 0
    @State private var fading = false

    private var model: String {
        switch intelligence.backendStatus {
        case .connected: "REACHABLE"
        case .connecting: "CHECKING"
        case .notConfigured: "NOT CHECKED"
        case .disconnected: "OFFLINE"
        case .unavailable: "UNAVAILABLE"
        }
    }

    private var mic: String {
        if voice.status.phase == .error { return "ATTENTION" }
        if voice.status.microphonePermissionGranted == false { return "DENIED" }
        return voice.status.microphonePermissionGranted == true ? "PERMITTED" : "STANDBY"
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let dial = min(420, min(width*0.43, geometry.size.height*0.69))
            let info = min(242, max(128, (width-dial-104)/2))
            ZStack {
                CommandPalette.background
                // Restrained neutral wash, with amber light kept inside core.
                RadialGradient(colors: [Color(red: 0.20, green: 0.19, blue: 0.19).opacity(0.40), .clear],
                               center: .topLeading, startRadius: 20, endRadius: 740)
                RadialGradient(colors: [Color(red: 0.13, green: 0.15, blue: 0.22).opacity(0.42), .clear],
                               center: .bottomTrailing, startRadius: 0, endRadius: 550)

                HStack(alignment: .center, spacing: 18) {
                    statusTable
                        .frame(width: info, alignment: .leading)
                        .opacity(fading ? 0 : 1)
                    CommandCore(level: 0, phase: .idle, bootStartedAt: startedAt)
                        .frame(width: dial, height: dial)
                    identity
                        .frame(width: info, alignment: .leading)
                        .opacity(fading ? 0 : 1)
                }
                .padding(.horizontal, 28)
                LaunchParticleBurst(startedAt: startedAt, orbDiameter: dial)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                VStack {
                    HStack {
                        HStack(spacing: 7) {
                            Circle().fill(CommandPalette.gold).frame(width: 4, height: 4)
                            Text("NATIVE  /  INITIALIZATION")
                                .font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.5)
                        }
                        .foregroundStyle(CommandPalette.muted)
                        Spacer()
                        Button(action: { runtime.sounds.endStartup(); finish() }) {
                            Label("Skip", systemImage: "forward.end")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(CommandPalette.muted)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel("Skip intro")
                    }
                    Spacer()
                    HStack(spacing: 9) {
                        Rectangle().fill(CommandPalette.gold.opacity(0.55)).frame(width: 24, height: 1)
                        Text(fading ? "COMMAND INTERFACE" : revealed >= 6 ? "INTERFACE INITIALIZED" : "INITIALIZING")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .tracking(2)
                            .foregroundStyle(CommandPalette.gold)
                        Rectangle().fill(CommandPalette.gold.opacity(0.55)).frame(width: 24, height: 1)
                    }
                }
                .padding(25)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            // SwiftUI can present the intro before AppKit activates the window.
            // Start the score and animation together after the activation settles.
            for _ in 0..<10 {
                if NSApp.isActive { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            runtime.refreshSoundscape()
            runtime.sounds.beginStartup()
            startedAt = ProcessInfo.processInfo.systemUptime
            revealed = 0; fading = false
            do {
                // Rows are discrete view updates, not rebuilt at display FPS.
                try await Task.sleep(for: .milliseconds(180))
                for i in 1...6 {
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.14)) { revealed = i }
                    try await Task.sleep(for: .milliseconds(310))
                }
                try await Task.sleep(for: .milliseconds(730))
                withAnimation(.easeInOut(duration: 0.50)) { fading = true }
                try await Task.sleep(for: .milliseconds(2330))
            } catch { return }
            guard !Task.isCancelled else { return }
            runtime.sounds.endStartup()
            finish()
        }
        .onDisappear { runtime.sounds.endStartup() }
    }

    private var statusTable: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("LOCAL DIAGNOSTICS")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.8).foregroundStyle(CommandPalette.gold)
                .padding(.bottom, 5)
            row("CORE", "INITIALIZED", 1, ready: true)
            row("VOICE", mic, 2, ready: voice.status.microphonePermissionGranted == true)
            row("AI SERVICE", model, 3, ready: intelligence.backendStatus.isConnected)
            row("TELEMETRY", appState.systemMetrics != nil ? "RECEIVED" :
                    appState.systemMetricsError == nil ? "SAMPLING" : "UNAVAILABLE", 4,
                ready: appState.systemMetrics != nil)
            row("PHONE", !runtime.preferences.phoneSharing ? "DISABLED" :
                    battery.current != nil ? "REPORT VALID" : "WAITING", 5, ready: battery.current != nil)
            row("MEMORY", intelligence.memoryError != nil ? "UNAVAILABLE" :
                    intelligence.activity.contains(where: { $0.title == "Local memory opened" }) ? "LOADED" : "CHECKING",
                6, ready: intelligence.activity.contains(where: { $0.title == "Local memory opened" }))
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("J.A.R.V.I.S.")
                .font(.system(size: 24, weight: .medium, design: .monospaced))
                .tracking(2.7).lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(CommandPalette.ivory)
            Text("PERSONAL ASSISTANT")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.1).foregroundStyle(CommandPalette.muted)
            Rectangle().fill(CommandPalette.divider).frame(height: 1)
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                VStack(alignment: .leading, spacing: 3) {
                    Text(timeline.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 31, weight: .light, design: .monospaced))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.70)
                    Text(timeline.date.formatted(date: .abbreviated, time: .omitted).uppercased())
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(CommandPalette.muted)
                }
            }
        }
    }

    private func row(_ label: String, _ status: String, _ index: Int, ready: Bool) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(CommandPalette.muted)
            Rectangle().fill(CommandPalette.divider).frame(height: 1)
            Text(status).foregroundStyle(ready ? CommandPalette.ivory : CommandPalette.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            Circle().fill(ready ? CommandPalette.gold : CommandPalette.muted.opacity(0.42))
                .frame(width: 3.5, height: 3.5)
        }
        .font(.system(size: 10, weight: .medium, design: .monospaced))
        .opacity(revealed >= index ? 1 : 0)
        .offset(y: revealed >= index ? 0 : 3)
        .accessibilityHidden(revealed < index)
    }
}
