import SwiftUI
import AppKit
import JARVISCore
import JARVISServices

/// Functional Live View panel wired to ApplicationCore (ScreenCaptureKit / mock).
struct LiveViewPanel: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var isBusy = false
    @State private var selectedTarget: LiveViewTarget?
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
            availableTargets = await intelligence.listLiveViewTargets()
            if selectedTarget == nil {
                selectedTarget = availableTargets.first ?? LiveViewTarget(kind: .display, displayName: "Primary Display")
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

            if let obs = intelligence.liveViewStatus.lastObservation {
                VStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright)
                        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.6), radius: 8)

                    Text(obs.detectedAppName ?? obs.target.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)

                    Text("\(obs.width)×\(obs.height)")
                        .font(.system(size: 11.5, weight: .medium).monospaced())
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)

                    if let summary = obs.summary {
                        Text(summary)
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }
                }
                .padding(12)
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
                            Label("Enable Live View", systemImage: "play.fill")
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
        HStack(spacing: 8) {
            controlButton("Start", "play.fill", enabled: !isBusy && intelligence.liveViewStatus.state != .active) {
                await start()
            }
            controlButton("Pause", "pause.fill", enabled: intelligence.liveViewStatus.state == .active) {
                isBusy = true
                await intelligence.pauseLiveView()
                isBusy = false
            }
            controlButton("Resume", "arrow.clockwise", enabled: intelligence.liveViewStatus.state == .paused) {
                isBusy = true
                await intelligence.resumeLiveView()
                isBusy = false
            }
            controlButton("Stop", "stop.fill", enabled: intelligence.liveViewStatus.state != .inactive) {
                isBusy = true
                await intelligence.stopLiveView()
                isBusy = false
            }

            Spacer()

            HStack(spacing: 10) {
                metric("Frames", "\(intelligence.liveViewStatus.framesCaptured)")
                metric("Vision", "\(intelligence.liveViewStatus.visionInvocations)")
            }
        }
        .font(.system(size: 11.5, weight: .medium))
    }

    private func controlButton(_ title: String, _ systemImage: String, enabled: Bool, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: systemImage)
        }
        .controlSize(.small)
        .disabled(!enabled)
    }

    private func start() async {
        isBusy = true
        defer { isBusy = false }
        availableTargets = await intelligence.listLiveViewTargets()
        let target = selectedTarget
            ?? availableTargets.first
            ?? LiveViewTarget(kind: .display, displayName: "Primary Display")
        selectedTarget = target
        await intelligence.startLiveView(target: target)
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
            "Start Live View to capture the display and feed the World Model."
        }
    }
}

/// Backward-compatible name used by HomeView.
struct LiveViewPlaceholder: View {
    var body: some View {
        LiveViewPanel()
    }
}
