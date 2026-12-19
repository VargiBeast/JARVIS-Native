import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            leftColumn
                .frame(width: 228)
                .padding(.top, 18)

            centerColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            rightColumn
                .frame(width: 356)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Left Column (System Status, Active Task, Quote)

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            // SYSTEM STATUS
            GlassPanel(
                cornerRadius: 16,
                padding: 15,
                tint: JARVISTheme.Colors.blue.opacity(0.55),
                glowIntensity: 0.95
            ) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(appState.systemMetricsError == nil ? JARVISTheme.Colors.cyanBright : JARVISTheme.Colors.statusError)
                            .frame(width: 8, height: 8)
                            .shadow(
                                color: (appState.systemMetricsError == nil ? JARVISTheme.Colors.cyanBright : JARVISTheme.Colors.statusError)
                                    .opacity(0.8),
                                radius: 5
                            )
                        Text("SYSTEM STATUS")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                            .tracking(0.8)
                        Circle()
                            .fill(JARVISTheme.Colors.cyanBright)
                            .frame(width: 5, height: 5)
                            .shadow(color: JARVISTheme.Colors.cyan.opacity(0.8), radius: 4)
                    }

                    VStack(spacing: 11) {
                        metricRow(
                            "cpu",
                            "CPU",
                            percentage(appState.systemMetrics?.cpuUsageFraction, fallback: samplingLabel)
                        )
                        metricRow(
                            "cylinder.split.1x2.fill",
                            "Memory",
                            percentage(appState.systemMetrics?.memoryUsageFraction, fallback: metricsValueFallbackLabel)
                        )
                        metricRow(
                            "internaldrive.fill",
                            "Home disk",
                            percentage(appState.systemMetrics?.diskUsageFraction, fallback: metricsValueFallbackLabel)
                        )
                        metricRow("globe", "Network", networkRate)
                    }

                    if let error = appState.systemMetricsError {
                        Text("Metrics unavailable: \(error)")
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // ACTIVE TASK
            GlassPanel(
                cornerRadius: 16,
                padding: 15,
                tint: JARVISTheme.Colors.cyan.opacity(0.45),
                glowIntensity: 0.95
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(JARVISTheme.Colors.cyanBright)
                            .frame(width: 8, height: 8)
                            .shadow(color: JARVISTheme.Colors.cyan.opacity(0.85), radius: 5)
                        Text("ACTIVE TASK")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                            .tracking(0.8)
                    }

                    Text("No active tasks")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.84))
                }
            }

            // QUOTE
            GlassPanel(
                cornerRadius: 16,
                padding: 16,
                tint: JARVISTheme.Colors.blue.opacity(0.42),
                glowIntensity: 0.85
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\u{201C}")
                        .font(.system(size: 32, weight: .bold, design: .serif))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.85))
                        .frame(height: 20, alignment: .center)
                        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.55), radius: 6)

                    Text("The future is\nbuilt by those who\nnever stop.")
                        .font(.system(size: 14, weight: .regular, design: .default).italic())
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.90))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("— J.A.R.V.I.S.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary.opacity(0.75))
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
    }

    private func metricRow(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(
                    LinearGradient(
                        colors: [JARVISTheme.Colors.cyanBright, JARVISTheme.Colors.blueElectric],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 18)
                .shadow(color: JARVISTheme.Colors.cyan.opacity(0.45), radius: 4)

            Text(label)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.86))

            Spacer(minLength: 4)

            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.95))
                .monospacedDigit()
        }
    }

    private func percentage(_ fraction: Double?, fallback: String) -> String {
        guard let fraction, fraction.isFinite else { return fallback }
        return "\(Int((fraction * 100).rounded()))%"
    }

    private var samplingLabel: String {
        appState.systemMetricsError == nil ? "Sampling…" : "Unavailable"
    }

    private var metricsValueFallbackLabel: String {
        guard appState.systemMetricsError == nil, appState.systemMetrics == nil else {
            return "Unavailable"
        }
        return "Collecting…"
    }

    private var networkRate: String {
        guard let received = appState.systemMetrics?.networkReceivedBytesPerSecond,
              let sent = appState.systemMetrics?.networkSentBytesPerSecond else {
            return samplingLabel
        }
        return "↓ \(formatBytes(received))  ↑ \(formatBytes(sent))"
    }

    private func formatBytes(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value >= 1_000_000 {
            return String(format: "%.1f MB/s", value / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: "%.1f KB/s", value / 1_000)
        }
        return String(format: "%.0f B/s", value)
    }

    // MARK: - Center Column (Earth + Pedestal)

    private var centerColumn: some View {
        GeometryReader { geometry in
            OrbVisualizerView(state: appState.assistantState)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(y: -8)
        }
    }

    // MARK: - Right Column (Live View, Quick Actions, Recent Activity)

    private var rightColumn: some View {
        VStack(spacing: 14) {
            LiveViewPlaceholder()
                .frame(height: 248)

            QuickActionsPanel()

            RecentActivityPanel()

            Spacer(minLength: 0)
        }
    }
}
