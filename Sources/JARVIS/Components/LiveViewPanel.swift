import SwiftUI
import AppKit
import JARVISCore
import JARVISServices

/// Functional Live View panel wired to ApplicationCore (ScreenCaptureKit / mock).
struct LiveViewPanel: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var isBusy = false
    @State private var choosing = false
    @State private var availableTargets: [LiveViewTarget] = []

    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 12,
            tint: JARVISTheme.Colors.blue.opacity(0.58),
            glowIntensity: 1.05
        ) {
            VStack(alignment: .leading, spacing: 10) {
                header
                previewFrame
                controls
                if let error = intelligence.liveViewError {
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .lineLimit(2)
                }
            }
        }
        .task {
            await intelligence.refreshLiveViewStatus()
        }
        .onDisappear { Task { await intelligence.stopLiveView() } }
        .sheet(isPresented: $choosing) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Choose a capture source").font(.title2.bold())
                Text("Frames are analyzed locally while Home is visible. Selecting a display includes all visible windows.")
                    .font(.callout).foregroundStyle(.secondary)
                List(availableTargets) { target in
                    Button {
                        choosing = false
                        Task { await intelligence.startLiveView(target: target) }
                    } label: {
                        Label([target.applicationName, target.displayName].compactMap { $0 }.joined(separator: " · "),
                              systemImage: target.kind == .display ? "display" : "macwindow")
                    }
                    .buttonStyle(.plain)
                }
                if availableTargets.isEmpty {
                    Button("Screen Recording settings") { openScreenRecordingSettings() }
                }
                Button("Cancel", role: .cancel) { choosing = false }
            }.padding(22).frame(width: 460, height: 420)
        }
        .task(id: intelligence.liveViewStatus.state) {
            guard intelligence.liveViewStatus.state == .active else { return }
            while !Task.isCancelled {
                await intelligence.refreshLiveViewStatus()
                try? await Task.sleep(nanoseconds: 400_000_000)
                if intelligence.liveViewStatus.state != .active { break }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "camera.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.cyanBright)

            Text("LIVE VIEW")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.95))
                .tracking(0.8)

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: statusColor.opacity(0.75), radius: 4)
                Text(statusLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.07))
                    .overlay(Capsule().strokeBorder(JARVISTheme.Colors.borderMedium, lineWidth: 0.9))
            )
        }
    }

    private var previewFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.04, green: 0.10, blue: 0.22),
                            Color(red: 0.02, green: 0.05, blue: 0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if let data = intelligence.liveViewStatus.lastFramePNG,
               let nsImage = NSImage(data: data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        if let obs = intelligence.liveViewStatus.lastObservation {
                            Text(obs.summary ?? "\(obs.width)×\(obs.height)")
                                .font(.system(size: 10, weight: .semibold).monospaced())
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.45)))
                                .padding(10)
                        }
                    }
            } else if let obs = intelligence.liveViewStatus.lastObservation {
                VStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright)
                    Text(obs.detectedAppName ?? obs.target.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    Text(obs.summary ?? "\(obs.width)×\(obs.height)")
                        .font(.system(size: 11.5, weight: .medium).monospaced())
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: previewIcon)
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.95))
                        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.55), radius: 8)

                    Text(idleHeadline)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)

                    Text(idleMessage)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    if intelligence.liveViewStatus.state == .permissionDenied {
                        Button {
                            openScreenRecordingSettings()
                        } label: {
                            Text("Open Privacy Settings")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    } else if intelligence.liveViewStatus.state == .inactive {
                        Button {
                            Task { await start() }
                        } label: {
                            Label("Choose source", systemImage: "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(isBusy)
                    }
                }
                .padding(14)
            }

            GeometryReader { geo in
                let inset: CGFloat = 10
                let len: CGFloat = 16
                Path { path in
                    path.move(to: CGPoint(x: inset, y: inset + len))
                    path.addLine(to: CGPoint(x: inset, y: inset))
                    path.addLine(to: CGPoint(x: inset + len, y: inset))
                    path.move(to: CGPoint(x: geo.size.width - inset - len, y: inset))
                    path.addLine(to: CGPoint(x: geo.size.width - inset, y: inset))
                    path.addLine(to: CGPoint(x: geo.size.width - inset, y: inset + len))
                    path.move(to: CGPoint(x: inset, y: geo.size.height - inset - len))
                    path.addLine(to: CGPoint(x: inset, y: geo.size.height - inset))
                    path.addLine(to: CGPoint(x: inset + len, y: geo.size.height - inset))
                    path.move(to: CGPoint(x: geo.size.width - inset - len, y: geo.size.height - inset))
                    path.addLine(to: CGPoint(x: geo.size.width - inset, y: geo.size.height - inset))
                    path.addLine(to: CGPoint(x: geo.size.width - inset, y: geo.size.height - inset - len))
                }
                .stroke(JARVISTheme.Colors.cyanBright.opacity(0.55), lineWidth: 1.4)
            }
            .padding(2)
            .allowsHitTesting(false)
        }
        .aspectRatio(16 / 10, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(JARVISTheme.Colors.borderMedium.opacity(0.85), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var controls: some View {
        HStack(spacing: 6) {
            iconButton("play.fill", enabled: !isBusy && intelligence.liveViewStatus.state != .active, help: "Start") {
                await start()
            }
            iconButton("pause.fill", enabled: intelligence.liveViewStatus.state == .active, help: "Pause") {
                isBusy = true
                await intelligence.pauseLiveView()
                isBusy = false
            }
            iconButton("arrow.clockwise", enabled: intelligence.liveViewStatus.state == .paused, help: "Resume") {
                isBusy = true
                await intelligence.resumeLiveView()
                isBusy = false
            }
            iconButton("stop.fill", enabled: intelligence.liveViewStatus.state != .inactive, help: "Stop") {
                isBusy = true
                await intelligence.stopLiveView()
                isBusy = false
            }
            iconButton("camera.viewfinder", enabled: intelligence.liveViewStatus.state == .active || intelligence.liveViewStatus.state == .paused, help: "Capture once") {
                isBusy = true
                await intelligence.captureLiveViewOnce()
                isBusy = false
            }

            Spacer(minLength: 4)

            HStack(spacing: 12) {
                metric("Frames", "\(intelligence.liveViewStatus.framesCaptured)")
                metric("Vision", "\(intelligence.liveViewStatus.visionInvocations)")
            }
        }
    }

    private func iconButton(_ systemImage: String, enabled: Bool, help: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 26)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(!enabled)
        .help(help)
    }

    private func start() async {
        isBusy = true
        defer { isBusy = false }
        availableTargets = await intelligence.listLiveViewTargets()
        choosing = true
    }

    private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.textPrimary)
                .lineLimit(1)
        }
    }

    private var statusLabel: String {
        switch intelligence.liveViewStatus.state {
        case .inactive: "Idle"
        case .requestingPermission: "Permission…"
        case .active: "Live"
        case .paused: "Paused"
        case .stopping: "Stopping"
        case .permissionDenied: "Denied"
        case .failed: "Failed"
        }
    }

    private var statusColor: Color {
        switch intelligence.liveViewStatus.state {
        case .active: JARVISTheme.Colors.statusOnline
        case .paused, .requestingPermission: JARVISTheme.Colors.cyanBright
        case .permissionDenied, .failed: JARVISTheme.Colors.statusError
        default: JARVISTheme.Colors.textSecondary
        }
    }

    private var previewIcon: String {
        switch intelligence.liveViewStatus.state {
        case .active: "eye.fill"
        case .paused: "eye.slash"
        case .permissionDenied: "lock.fill"
        case .failed: "exclamationmark.triangle.fill"
        default: "display"
        }
    }

    private var idleHeadline: String {
        switch intelligence.liveViewStatus.state {
        case .permissionDenied: "Screen Recording required"
        case .failed: "Capture failed"
        case .paused: "Live View paused"
        default: "Observe the screen"
        }
    }

    private var idleMessage: String {
        switch intelligence.liveViewStatus.state {
        case .permissionDenied:
            "Enable Screen Recording in System Settings → Privacy & Security."
        case .failed:
            "Retry Start after checking permissions and display availability."
        case .paused:
            "Resume to continue syncing the World Model."
        default:
            "Choose a window or display for local analysis."
        }
    }
}
