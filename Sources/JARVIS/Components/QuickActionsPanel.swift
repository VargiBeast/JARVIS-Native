import SwiftUI

struct QuickActionsPanel: View {
    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 13,
            tint: JARVISTheme.Colors.blue.opacity(0.50),
            glowIntensity: 0.95
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(JARVISTheme.Colors.cyanBright)
                        Text("ACTIONS · NOT AVAILABLE")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                            .tracking(0.8)
                    }

                    Spacer()

                    Text("More →")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.88))
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    QuickActionTile(title: "Open Chrome") {
                        ChromeBadgeIcon()
                    }
                    QuickActionTile(title: "Play Music") {
                        MusicBadgeIcon()
                    }
                    QuickActionTile(title: "Run Terminal") {
                        TerminalBadgeIcon()
                    }
                    QuickActionTile(title: "Take Screenshot") {
                        ScreenshotBadgeIcon()
                    }
                }
            }
        }
    }
}

private struct QuickActionTile<Icon: View>: View {
    let title: String
    @ViewBuilder var icon: () -> Icon
    @State private var isHovered = false

    var body: some View {
        Button {
            // Connected in Computer Engine milestone
        } label: {
            HStack(spacing: 8) {
                icon()
                    .frame(width: 23, height: 23)

                Text(title)
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.90)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.08, green: 0.17, blue: 0.36).opacity(isHovered ? 0.72 : 0.48),
                                Color(red: 0.03, green: 0.08, blue: 0.20).opacity(isHovered ? 0.80 : 0.62)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isHovered
                                    ? JARVISTheme.Colors.cyanBright.opacity(0.55)
                                    : JARVISTheme.Colors.borderMedium.opacity(0.65),
                                lineWidth: 0.9
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(true)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Faithful Colorful App Badge Icons

private struct ChromeBadgeIcon: View {
    var body: some View {
        ZStack {
            Circle().trim(from: 0.0, to: 0.33).stroke(Color(red: 0.20, green: 0.66, blue: 0.33), lineWidth: 5.5).rotationEffect(.degrees(120))
            Circle().trim(from: 0.0, to: 0.33).stroke(Color(red: 0.98, green: 0.74, blue: 0.02), lineWidth: 5.5).rotationEffect(.degrees(0))
            Circle().trim(from: 0.0, to: 0.34).stroke(Color(red: 0.92, green: 0.26, blue: 0.21), lineWidth: 5.5).rotationEffect(.degrees(-120))
            Circle().fill(Color.white).frame(width: 11, height: 11)
            Circle().fill(Color(red: 0.26, green: 0.52, blue: 0.96)).frame(width: 8, height: 8)
        }
        .padding(3)
    }
}

private struct MusicBadgeIcon: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(red: 1.0, green: 0.28, blue: 0.42), Color(red: 0.92, green: 0.14, blue: 0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            )
    }
}

private struct TerminalBadgeIcon: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(red: 0.08, green: 0.12, blue: 0.18))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
            )
            .overlay(
                Text(">_")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.92))
            )
    }
}

private struct ScreenshotBadgeIcon: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.34, green: 0.46, blue: 0.64), Color(red: 0.20, green: 0.28, blue: 0.42)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                Image(systemName: "camera.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
            )
    }
}
