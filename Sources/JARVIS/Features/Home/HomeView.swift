import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(alignment: .top, spacing: JARVISTheme.Spacing.md) {
            // Left contextual panels
            leftColumn
                .frame(width: 200)
                .padding(.leading, JARVISTheme.Spacing.sm)
                .padding(.top, JARVISTheme.Spacing.md)

            // Center: Orb
            centerColumn
                .frame(maxWidth: .infinity)

            // Right: Live View + Quick Actions + Activity
            rightColumn
                .frame(width: 300)
                .padding(.trailing, JARVISTheme.Spacing.md)
                .padding(.top, JARVISTheme.Spacing.md)
        }
        .padding(.bottom, JARVISTheme.Spacing.xs)
    }

    // MARK: - Left column

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: JARVISTheme.Spacing.sm) {
            // System status — honest: not instrumented yet
            GlassPanel(padding: JARVISTheme.Spacing.sm) {
                VStack(alignment: .leading, spacing: JARVISTheme.Spacing.xs) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(JARVISTheme.Colors.statusNeutral)
                            .frame(width: 6, height: 6)
                        Text("SYSTEM STATUS")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .tracking(0.8)
                    }

                    statusRow(icon: "cpu", label: "CPU", value: "—")
                    statusRow(icon: "memorychip", label: "Memory", value: "—")
                    statusRow(icon: "internaldrive", label: "Disk", value: "—")
                    statusRow(icon: "network", label: "Network", value: "—")

                    Text("Metrics not instrumented")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .padding(.top, 2)
                }
            }

            // Active task — honest empty state
            GlassPanel(padding: JARVISTheme.Spacing.sm) {
                VStack(alignment: .leading, spacing: JARVISTheme.Spacing.xs) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(JARVISTheme.Colors.cyan.opacity(0.5))
                            .frame(width: 6, height: 6)
                        Text("ACTIVE TASK")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            .tracking(0.8)
                    }

                    Text("No active task")
                        .font(JARVISTheme.Typography.callout)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)

                    // Empty progress bars (visual only)
                    HStack(spacing: 3) {
                        ForEach(0..<12, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 1)
                                .fill(JARVISTheme.Colors.cyan.opacity(i < 2 ? 0.35 : 0.08))
                                .frame(width: 8, height: 16)
                        }
                    }
                    .padding(.top, 4)
                }
            }

            // Quote / identity
            GlassPanel(padding: JARVISTheme.Spacing.sm) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 12))
                        .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.6))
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

    private func statusRow(icon: String, label: String, value: String) -> some View {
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

    // MARK: - Center column

    private var centerColumn: some View {
        VStack(spacing: JARVISTheme.Spacing.md) {
            Spacer(minLength: 20)

            OrbVisualizerView(state: appState.assistantState)
                .frame(width: 340, height: 340)

            VStack(spacing: 4) {
                Text("J.A.R.V.I.S.")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    .tracking(3)

                Text("YOUR PERSONAL AI ASSISTANT")
                    .font(JARVISTheme.Typography.micro)
                    .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.75))
                    .tracking(1.6)
            }

            Spacer(minLength: 20)
        }
    }

    // MARK: - Right column

    private var rightColumn: some View {
        VStack(spacing: JARVISTheme.Spacing.sm) {
            LiveViewPlaceholder()
                .frame(height: 180)

            QuickActionsPanel()

            RecentActivityPanel()

            Spacer(minLength: 0)
        }
    }
}
