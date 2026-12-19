import SwiftUI

struct RecentActivityPanel: View {
    @EnvironmentObject private var appState: AppState

    private let items: [(color: Color, title: String, time: String)] = [
        (JARVISTheme.Colors.blueElectric, "Analyzed your screen", "2m ago"),
        (JARVISTheme.Colors.statusOnline, "Completed task: Open Chrome", "3m ago"),
        (JARVISTheme.Colors.purpleSubtle, "Updated memory", "5m ago")
    ]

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

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(items, id: \.title) { item in
                        HStack(spacing: 9) {
                            Circle()
                                .fill(item.color)
                                .frame(width: 8, height: 8)
                                .shadow(color: item.color.opacity(0.8), radius: 4)

                            Text(item.title)
                                .font(.system(size: 12.2, weight: .regular))
                                .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.88))
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Text(item.time)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        }
                    }
                }
            }
        }
    }
}
