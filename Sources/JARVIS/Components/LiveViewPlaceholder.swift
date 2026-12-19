import SwiftUI

/// Live View panel structure. Explicitly not connected to ScreenCaptureKit yet.
struct LiveViewPlaceholder: View {
    var body: some View {
        GlassPanel(padding: JARVISTheme.Spacing.sm) {
            VStack(alignment: .leading, spacing: JARVISTheme.Spacing.xs) {
                HStack {
                    Label("LIVE VIEW", systemImage: "camera.viewfinder")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .tracking(0.6)

                    Spacer()

                    HStack(spacing: 4) {
                        Circle()
                            .fill(JARVISTheme.Colors.statusNeutral)
                            .frame(width: 6, height: 6)
                        Text("Not active")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                    }
                }

                RoundedRectangle(cornerRadius: JARVISTheme.Radius.md, style: .continuous)
                    .fill(JARVISTheme.Colors.backgroundPrimary)
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "rectangle.dashed.badge.record")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            Text("ScreenCaptureKit")
                                .font(JARVISTheme.Typography.caption)
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            Text("Not implemented")
                                .font(JARVISTheme.Typography.micro)
                                .foregroundStyle(JARVISTheme.Colors.statusWarning)
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: JARVISTheme.Radius.md, style: .continuous)
                            .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 1)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text("Requires Screen Recording permission")
                    .font(JARVISTheme.Typography.micro)
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
            }
        }
    }
}
