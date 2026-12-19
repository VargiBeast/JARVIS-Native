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
                            .fill(JARVISTheme.Colors.statusOnline)
                            .frame(width: 8, height: 8)
                            .shadow(color: JARVISTheme.Colors.statusOnline.opacity(0.8), radius: 5)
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
                        metricRow("cpu", "CPU", "12%")
                        metricRow("cylinder.split.1x2.fill", "Memory", "28%")
                        metricRow("internaldrive.fill", "Disk", "42%")
                        metricRow("globe", "Network", "531 Mbps")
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

                    Text("Monitoring system…")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.84))

                    TaskEqualizerView()
                        .frame(height: 36)
                        .padding(.top, 2)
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

// MARK: - Equalizer Activity Bars

private struct TaskEqualizerView: View {
    private let bars: [CGFloat] = [
        0.10, 0.14, 0.18, 0.12, 0.22, 0.16, 0.44, 0.24,
        0.30, 0.14, 0.40, 0.26, 0.56, 0.22, 0.72, 0.48,
        0.64, 0.88, 0.36, 0.18
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(JARVISTheme.Colors.cyan.opacity(0.22))
                .frame(height: 1)

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<bars.count, id: \.self) { i in
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    JARVISTheme.Colors.cyanBright.opacity(0.95),
                                    JARVISTheme.Colors.blueElectric.opacity(0.75),
                                    JARVISTheme.Colors.blueDeep.opacity(0.28)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: max(3, bars[i] * 34))
                        .shadow(color: JARVISTheme.Colors.cyan.opacity(bars[i] > 0.4 ? 0.55 : 0.18), radius: 3)
                }
            }
            .padding(.bottom, 1)
        }
    }
}
