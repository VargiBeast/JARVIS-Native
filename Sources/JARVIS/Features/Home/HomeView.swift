import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Left contextual panels
            leftColumn
                .frame(width: 210)
                .padding(.leading, 8)

            // Center: Earth + title
            centerColumn
                .frame(maxWidth: .infinity)

            // Right column
            rightColumn
                .frame(width: 300)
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
                            .fill(JARVISTheme.Colors.statusNeutral)
                            .frame(width: 6, height: 6)
                        Text("SYSTEM STATUS")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .tracking(0.8)
                    }

                    metricRow("cpu", "CPU", "—")
                    metricRow("memorychip", "Memory", "—")
                    metricRow("internaldrive", "Disk", "—")
                    metricRow("network", "Network", "—")

                    Text("Metrics not instrumented")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
            }

            GlassPanel(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(JARVISTheme.Colors.cyan.opacity(0.6))
                            .frame(width: 6, height: 6)
                        Text("ACTIVE TASK")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .tracking(0.8)
                    }

                    Text("No active task")
                        .font(JARVISTheme.Typography.callout)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)

                    // Visual bars only
                    HStack(spacing: 3) {
                        ForEach(0..<14, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(JARVISTheme.Colors.cyan.opacity(i < 3 ? 0.4 : 0.1))
                                .frame(width: 7, height: 18)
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
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
        }
    }

    // MARK: - Center

    private var centerColumn: some View {
        VStack {
            Spacer(minLength: 0)
            OrbVisualizerView(state: appState.assistantState)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Right

    private var rightColumn: some View {
        VStack(spacing: 10) {
            LiveViewPlaceholder()
                .frame(height: 168)

            QuickActionsPanel()

            RecentActivityPanel()

            Spacer(minLength: 0)
        }
    }
}
