import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 0) {
            // Center: Orb + identity
            VStack(spacing: JARVISTheme.Spacing.lg) {
                Spacer()

                OrbVisualizerView(state: appState.assistantState)
                    .frame(width: 280, height: 280)

                VStack(spacing: JARVISTheme.Spacing.xs) {
                    Text("J.A.R.V.I.S.")
                        .font(JARVISTheme.Typography.largeTitle)
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)

                    Text(appState.assistantState.displayName.uppercased())
                        .font(JARVISTheme.Typography.caption)
                        .tracking(1.5)
                        .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.8))
                }

                // Quick status row (foundation)
                HStack(spacing: JARVISTheme.Spacing.md) {
                    StatusChip(title: "System", value: "Ready")
                    StatusChip(title: "Model", value: "—")
                    StatusChip(title: "Live View", value: "Pending")
                }
                .padding(.top, JARVISTheme.Spacing.sm)

                Spacer()
            }
            .frame(maxWidth: .infinity)

            // Right: Live View placeholder
            LiveViewPlaceholder()
                .frame(width: 320)
                .padding(.trailing, JARVISTheme.Spacing.md)
                .padding(.vertical, JARVISTheme.Spacing.md)
        }
    }
}

private struct StatusChip: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(JARVISTheme.Typography.caption)
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
            Text(value)
                .font(JARVISTheme.Typography.callout)
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
        }
        .padding(.horizontal, JARVISTheme.Spacing.sm)
        .padding(.vertical, JARVISTheme.Spacing.xs)
        .background(
            RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                .fill(JARVISTheme.Colors.glassFill)
                .overlay(
                    RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                        .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 1)
                )
        )
    }
}
