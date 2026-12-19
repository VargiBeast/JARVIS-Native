import SwiftUI

/// Quick action buttons — visual only until Computer Engine exists.
struct QuickActionsPanel: View {
    private let actions: [(title: String, icon: String, color: Color)] = [
        ("Open Chrome", "globe", Color(red: 0.3, green: 0.7, blue: 1.0)),
        ("Play Music", "music.note", Color(red: 1.0, green: 0.3, blue: 0.4)),
        ("Run Terminal", "terminal.fill", Color(red: 0.4, green: 0.9, blue: 0.5)),
        ("Screenshot", "camera.fill", Color(red: 0.6, green: 0.6, blue: 0.7))
    ]

    var body: some View {
        GlassPanel(padding: JARVISTheme.Spacing.sm) {
            VStack(alignment: .leading, spacing: JARVISTheme.Spacing.xs) {
                HStack {
                    Label("QUICK ACTIONS", systemImage: "bolt.fill")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .tracking(0.6)
                    Spacer()
                    Text("Soon")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(actions, id: \.title) { action in
                        Button {
                            // Not implemented
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: action.icon)
                                    .font(.system(size: 11, weight: .semibold))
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
                                RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                                    .fill(Color.white.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                                            .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(true)
                        .opacity(0.75)
                        .help("Not implemented yet")
                    }
                }
            }
        }
    }
}
