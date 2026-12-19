import SwiftUI

struct RecentActivityPanel: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 13,
            tint: JARVISTheme.Colors.blue.opacity(0.48),
            glowIntensity: 0.92
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "clock")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.86))
                        Text("RECENT ACTIVITY")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                            .tracking(0.8)
                    }

                    Spacer()

                    Button {
                        withAnimation(JARVISTheme.Animation.quick) {
                            appState.selectedDestination = .activity
                        }
                    } label: {
                        Text("See all →")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.88))
                    }
                    .buttonStyle(.plain)
                }

                Text("No activity recorded yet.")
                    .font(.system(size: 12.2, weight: .regular))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
            }
        }
    }
}
