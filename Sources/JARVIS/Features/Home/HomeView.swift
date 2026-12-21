import SwiftUI
import JARVISServices

struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore

    var body: some View {
        GeometryReader { bounds in
            HStack(alignment: .top, spacing: 14) {
                ScrollView { leftColumn }
                .scrollIndicators(.hidden)
                .frame(width: min(234, bounds.size.width * 0.235))
                .padding(.top, 10)

            centerColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ScrollView { rightColumn }
                    .scrollIndicators(.hidden)
                    .frame(width: min(336, max(286, bounds.size.width * 0.30)))
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 4)
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassPanel(
                cornerRadius: 16,
                padding: 16,
                tint: JARVISTheme.Colors.blue.opacity(0.58),
                glowIntensity: 1.05
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(systemStatusColor)
                            .frame(width: 8, height: 8)
                            .shadow(color: systemStatusColor.opacity(0.85), radius: 5)
                        Text("SYSTEM STATUS")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.94))
                            .tracking(0.8)
                    }

                    VStack(spacing: 12) {
                        metricRow("cpu", "CPU", appState.systemMetrics?.formattedCPUUsage ?? samplingLabel)
                        metricRow("cylinder.split.1x2.fill", "Memory", appState.systemMetrics?.formattedMemoryUsage ?? metricsValueFallbackLabel)
                        metricRow("internaldrive.fill", "Home disk", appState.systemMetrics?.formattedDiskUsage ?? metricsValueFallbackLabel)
                        metricRow("globe", "Network", networkRate)
                    }

                    if let error = appState.systemMetricsError {
                        Text("Metrics unavailable: \(error)")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            GlassPanel(
                cornerRadius: 16,
                padding: 16,
                tint: JARVISTheme.Colors.cyan.opacity(0.48),
                glowIntensity: 1.0
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(taskDotColor)
                            .frame(width: 8, height: 8)
                            .shadow(color: taskDotColor.opacity(0.7), radius: 4)
                        Text("ACTIVE TASK")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.94))
                            .tracking(0.8)
                    }

                    Text(taskSummary)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .lineLimit(2)

                    if intelligence.isGenerating {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(intelligence.liveElapsedSeconds, format: .number.precision(.fractionLength(1)))
                            Text("seconds")
                        }.font(.caption.monospacedDigit())
                    } else {
                        Text(intelligence.backendStatus.title)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            GlassPanel(
                cornerRadius: 16,
                padding: 16,
                tint: JARVISTheme.Colors.blue.opacity(0.45),
                glowIntensity: 0.95
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\u{201C}")
                        .font(.system(size: 34, weight: .bold, design: .serif))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.90))
                        .frame(height: 22, alignment: .center)
                        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.55), radius: 6)

                    Text("The future is\nbuilt by those who\nnever stop.")
                        .font(.system(size: 14.5, weight: .regular).italic())
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("— J.A.R.V.I.S.")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary.opacity(0.80))
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
    }

    private func metricRow(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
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
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.88))

            Spacer(minLength: 4)

            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.96))
                .monospacedDigit()
        }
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
        appState.systemMetrics?.formattedNetworkRates ?? samplingLabel
    }

    private var systemStatusColor: Color {
        if appState.systemMetricsError != nil {
            JARVISTheme.Colors.statusError
        } else if appState.systemMetrics == nil {
            JARVISTheme.Colors.cyanBright
        } else {
            JARVISTheme.Colors.statusOnline
        }
    }

    private var taskSummary: String {
        if intelligence.emergencyStopped { return "Computer control stopped" }
        if intelligence.autonomyProgress?.needsApproval == true { return "Review in Computer" }
        if intelligence.intelligenceTask != nil {
            return "Intelligence task in progress…"
        }
        switch intelligence.assistantState {
        case .thinking: return "Reasoning…"
        case .speaking: return "Responding…"
        case .error: return "Attention required"
        default: return "Monitoring system…"
        }
    }

    private var taskDotColor: Color {
        if intelligence.intelligenceTask != nil || intelligence.assistantState == .thinking || intelligence.assistantState == .speaking {
            return JARVISTheme.Colors.statusOnline
        }
        return JARVISTheme.Colors.cyanBright
    }

    private var centerColumn: some View {
        GeometryReader { geometry in
            OrbVisualizerView(state: intelligence.assistantState)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(y: -4)
        }
    }

    private var rightColumn: some View {
        VStack(spacing: 14) {
            LiveViewPanel()
                .frame(minHeight: 268)

            QuickActionsPanel()

            RecentActivityPanel()

            Spacer(minLength: 0)
        }
    }
}
