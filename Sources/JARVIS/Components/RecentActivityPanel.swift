import SwiftUI

/// Recent activity — empty until Task Engine / Observation produce real events.
struct RecentActivityPanel: View {
    var body: some View {
        GlassPanel(padding: JARVISTheme.Spacing.sm) {
            VStack(alignment: .leading, spacing: JARVISTheme.Spacing.xs) {
                HStack {
                    Label("RECENT ACTIVITY", systemImage: "clock")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .tracking(0.6)
                    Spacer()
                    Text("None yet")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("No activity recorded.")
                        .font(JARVISTheme.Typography.caption)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    Text("Events will appear here once the Task Engine and Observation systems are connected.")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
    }
}
