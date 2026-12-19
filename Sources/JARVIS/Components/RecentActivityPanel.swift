import SwiftUI

struct RecentActivityPanel: View {
    private let items: [(color: Color, title: String, time: String)] = [
        (JARVISTheme.Colors.blue, "Analyzed your screen", "2m ago"),
        (JARVISTheme.Colors.statusOnline, "Completed task: Open Chrome", "3m ago"),
        (Color.purple.opacity(0.8), "Updated memory", "5m ago")
    ]

    var body: some View {
        GlassPanel(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("RECENT ACTIVITY", systemImage: "clock")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .tracking(0.6)
                    Spacer()
                    Text("See all →")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items, id: \.title) { item in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(item.color)
                                .frame(width: 6, height: 6)
                            Text(item.title)
                                .font(JARVISTheme.Typography.caption)
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            Spacer()
                            Text(item.time)
                                .font(JARVISTheme.Typography.micro)
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        }
                    }
                }
            }
        }
    }
}
