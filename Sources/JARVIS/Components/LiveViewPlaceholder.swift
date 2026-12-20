import SwiftUI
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
            tint: JARVISTheme.Colors.blue.opacity(0.55),
            glowIntensity: 1.0
        ) {
            VStack(alignment: .leading, spacing: 10) {
                header
                preview
                controls
                if let error = intelligence.liveViewError {
                    Text(error)
                        .font(.system(size: 10.5, weight: .medium))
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
                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.9))

            Text("LIVE VIEW")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                .tracking(0.8)

            Spacer()

            Text(statusLabel)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            Capsule().strokeBorder(JARVISTheme.Colors.borderMedium, lineWidth: 0.8)
                        )
                )
        }
    }

    private var preview: some View {
        VStack(spacing: 8) {
            Image(systemName: previewIcon)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.9))

            if let obs = intelligence.liveViewStatus.lastObservation {
                Text(obs.detectedAppName ?? obs.target.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                Text("\(obs.width)×\(obs.height) · hash \(obs.contentHash.prefix(8))")
                    .font(.system(size: 10.5, weight: .medium).monospaced())
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                if let summary = obs.summary {
                    Text(summary)
                        .font(.system(size: 10.5))
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .lineLimit(2)
                }
            } else {
                Text(idleMessage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                metric("Frames", "\(intelligence.liveViewStatus.framesCaptured)")
                metric("Vision", "\(intelligence.liveViewStatus.visionInvocations)")
                if let model = intelligence.liveViewStatus.activeVisionModel {
                    metric("Model", model)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.black.opacity(0.2))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 0.8)
                )
        )
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                Task { await start() }
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(isBusy || intelligence.liveViewStatus.state == .active)

            Button {
                Task {
                    isBusy = true
                    await intelligence.pauseLiveView()
                    isBusy = false
                }
            } label: {
                Label("Pause", systemImage: "pause.fill")
            }
            .controlSize(.small)
            .disabled(intelligence.liveViewStatus.state != .active)

            Button {
                Task {
                    isBusy = true
                    await intelligence.resumeLiveView()
                    isBusy = false
                }
            } label: {
                Label("Resume", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
            .disabled(intelligence.liveViewStatus.state != .paused)

            Button {
                Task {
                    isBusy = true
                    await intelligence.stopLiveView()
                    isBusy = false
                }
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .controlSize(.small)
            .disabled(intelligence.liveViewStatus.state == .inactive)

            Spacer()

            Button {
                Task {
                    isBusy = true
                    await intelligence.captureLiveViewOnce()
                    isBusy = false
                }
            } label: {
                Image(systemName: "camera.viewfinder")
            }
            .controlSize(.small)
            .disabled(intelligence.liveViewStatus.state != .active && intelligence.liveViewStatus.state != .paused)
        }
        .font(.system(size: 11, weight: .medium))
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

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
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

    private var idleMessage: String {
        switch intelligence.liveViewStatus.state {
        case .permissionDenied:
            "Screen Recording permission denied. Enable it in System Settings → Privacy & Security."
        case .failed:
            "Capture failed. Retry Start after checking permissions."
        default:
            "Start Live View to observe the screen and sync the World Model."
        }
    }
}

/// Backward-compatible name used by HomeView.
struct LiveViewPlaceholder: View {
    var body: some View {
        LiveViewPanel()
    }
}
