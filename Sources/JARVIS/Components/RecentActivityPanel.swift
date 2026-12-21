import SwiftUI
import JARVISServices

struct RecentActivityPanel: View {
    @EnvironmentObject private var appState: AppState

    @EnvironmentObject private var core: ApplicationCore

    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 14,
            tint: JARVISTheme.Colors.blue.opacity(0.50),
            glowIntensity: 1.0
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "clock")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.90))
                        Text("RECENT ACTIVITY")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.94))
                            .tracking(0.7)
                    }

                    Spacer()

                    Button {
                        withAnimation(JARVISTheme.Animation.quick) {
                            appState.selectedDestination = .activity
                        }
                    } label: {
                        Text("See all →")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.92))
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 9) {
                    if core.activity.isEmpty { Text("No events yet").foregroundStyle(.secondary) }
                    ForEach(core.activity.prefix(3)) { row in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(JARVISTheme.Colors.cyanBright)
                                .frame(width: 7, height: 7)
                                .shadow(color: JARVISTheme.Colors.cyanBright.opacity(0.7), radius: 4)

                            Text(row.displayText)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(row.occurredAt, style: .relative)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }
}
