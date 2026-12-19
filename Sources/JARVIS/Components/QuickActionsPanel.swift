import SwiftUI

struct QuickActionsPanel: View {
    private let actions: [(title: String, icon: String, color: Color)] = [
        ("Open Chrome", "globe", Color(red: 0.25, green: 0.55, blue: 1.0)),
        ("Play Music", "music.note", Color(red: 1.0, green: 0.25, blue: 0.35)),
        ("Run Terminal", "terminal.fill", Color(red: 0.35, green: 0.85, blue: 0.45)),
        ("Take Screenshot", "camera.fill", Color(red: 0.7, green: 0.7, blue: 0.75))
    ]

    var body: some View {
        GlassPanel(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("QUICK ACTIONS", systemImage: "bolt.fill")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .tracking(0.6)
                    Spacer()
                    Text("More →")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(actions, id: \.title) { action in
                        Button {
                            // Visual only
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: action.icon)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(action.color)
                                Text(action.title)
                                    .font(JARVISTheme.Typography.caption)
                                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
