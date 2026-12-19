import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            leftColumn
                .frame(width: 220)
                .padding(.leading, 8)

            centerColumn
                .frame(maxWidth: .infinity)

            rightColumn
                .frame(width: 320)
                .padding(.trailing, 12)
        }
        .padding(.vertical, 8)
    }

    // MARK: - Left

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassPanel(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(JARVISTheme.Colors.statusOnline)
                            .frame(width: 6, height: 6)
                        Text("SYSTEM STATUS")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .tracking(0.8)
                    }

                    metricRow("cpu", "CPU", "12%")
                    metricRow("memorychip", "Memory", "28%")
                    metricRow("internaldrive", "Disk", "42%")
                    metricRow("network", "Network", "531 Mbps")
                }
            }

            GlassPanel(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(JARVISTheme.Colors.cyan)
                            .frame(width: 6, height: 6)
                        Text("ACTIVE TASK")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .tracking(0.8)
                    }

                    Text("Monitoring system…")
                        .font(JARVISTheme.Typography.callout)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)

                    HStack(spacing: 3) {
                        ForEach(0..<14, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(JARVISTheme.Colors.cyan.opacity(i < 8 ? 0.7 : 0.15))
                                .frame(width: 7, height: CGFloat(8 + (i % 5) * 3))
                        }
                    }
                }
            }

            GlassPanel(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\u{201C}")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.5))
                    Text("The future is built by those who never stop.")
                        .font(JARVISTheme.Typography.body)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("— J.A.R.V.I.S.")
                        .font(JARVISTheme.Typography.caption)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func metricRow(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                .frame(width: 14)
            Text(label)
                .font(JARVISTheme.Typography.caption)
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
            Spacer()
            Text(value)
                .font(JARVISTheme.Typography.mono)
                .foregroundStyle(JARVISTheme.Colors.textPrimary)
        }
    }

    // MARK: - Center

    private var centerColumn: some View {
        GeometryReader { geometry in
            let available = min(geometry.size.width, geometry.size.height)
            let globeSize = min(max(available * 0.88, 380), 760)

            ZStack {
                OrbVisualizerView(state: appState.assistantState)
                    .frame(width: globeSize, height: globeSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Right

    private var rightColumn: some View {
        VStack(spacing: 10) {
            LiveViewPlaceholder()
                .frame(height: 180)

            QuickActionsPanel()

            RecentActivityPanel()

            Spacer(minLength: 0)
        }
    }
}
