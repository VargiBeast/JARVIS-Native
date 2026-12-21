import AppKit
import SwiftUI

struct QuickActionsPanel: View {
    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 14,
            tint: JARVISTheme.Colors.blue.opacity(0.52),
            glowIntensity: 1.0
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(JARVISTheme.Colors.cyanBright)
                        Text("QUICK ACTIONS")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.94))
                            .tracking(0.7)
                    }

                    Spacer()

                    Text("More →")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.90))
                }

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                    spacing: 10
                ) {
                    QuickActionTile(title: "Open Chrome", action: { openApp(bundleIDs: ["com.google.Chrome", "com.google.Chrome.beta"]) }) {
                        ChromeBadgeIcon()
                    }
                    QuickActionTile(title: "Play Music", action: { openApp(bundleIDs: ["com.apple.Music"]) }) {
                        MusicBadgeIcon()
                    }
                    QuickActionTile(title: "Run Terminal", action: { openApp(bundleIDs: ["com.apple.Terminal"]) }) {
                        TerminalBadgeIcon()
                    }
                    QuickActionTile(title: "Take Screenshot", action: takeScreenshot) {
                        ScreenshotBadgeIcon()
                    }
                }
            }
        }
    }

    private func openApp(bundleIDs: [String]) {
        for id in bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
        if let name = bundleIDs.first?.components(separatedBy: ".").last {
            NSWorkspace.shared.launchApplication(name)
        }
    }

    private func takeScreenshot() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-i", "-x"]
        try? task.run()
    }
}

private struct QuickActionTile<Icon: View>: View {
    let title: String
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                icon()
                    .frame(width: 24, height: 24)

                Text(title)
                    .font(.system(size: 12.2, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.10, green: 0.20, blue: 0.42).opacity(isHovered ? 0.80 : 0.55),
                                Color(red: 0.04, green: 0.10, blue: 0.24).opacity(isHovered ? 0.88 : 0.68)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isHovered
                                    ? JARVISTheme.Colors.cyanBright.opacity(0.65)
                                    : JARVISTheme.Colors.borderMedium.opacity(0.75),
                                lineWidth: 1.0
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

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
