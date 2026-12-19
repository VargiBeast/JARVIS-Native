import SwiftUI

/// Explicit placeholder for the real ScreenCaptureKit Live View.
/// This view intentionally does not claim to show the user's screen.
struct LiveViewPlaceholder: View {
    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: JARVISTheme.Spacing.sm) {
                HStack {
                    Text("Live View")
                        .font(JARVISTheme.Typography.headline)
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    Spacer()
                    Text("Not implemented")
                        .font(JARVISTheme.Typography.caption)
                        .foregroundStyle(JARVISTheme.Colors.statusWarning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(JARVISTheme.Colors.statusWarning.opacity(0.15))
                        )
                }

                RoundedRectangle(cornerRadius: JARVISTheme.Radius.md, style: .continuous)
                    .fill(JARVISTheme.Colors.backgroundPrimary)
                    .overlay(
                        VStack(spacing: JARVISTheme.Spacing.sm) {
                            Image(systemName: "rectangle.dashed.badge.record")
                                .font(.system(size: 28))
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            Text("ScreenCaptureKit integration\nwill appear here")
                                .font(JARVISTheme.Typography.caption)
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                                .multilineTextAlignment(.center)
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: JARVISTheme.Radius.md, style: .continuous)
                            .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 1)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text("Requires Screen Recording permission")
                    .font(JARVISTheme.Typography.caption)
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
            }
        }
        .frame(maxHeight: .infinity)
    }
}
